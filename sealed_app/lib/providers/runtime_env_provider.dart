import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sealed_app/core/constants.dart';
import 'package:sealed_app/core/log.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/core/service_locator.dart';
import 'package:sealed_app/features/settings/debug_settings_service.dart';
import 'package:sealed_app/infra/local/database.dart';
import 'package:sealed_app/infra/local/network_scope.dart';

/// Bootstrap env resolved synchronously in `main()` BEFORE `runApp`, so the very
/// first provider build (and the PIN/DEK bootstrap, which probes the DB via the
/// static [LocalDatabase.dbFileName]) already sees the selected network. Without
/// this, an async hydrate races the auth bootstrap → a testnet DEK probes the
/// mainnet DB file → key mismatch → "Something went wrong" on Create passcode.
/// Null in production (and until set) → [RuntimeEnv.defaults].
RuntimeEnv? _bootstrapEnv;

/// Resolve + apply the persisted debug env once at startup. No-op unless
/// `SEALED_DEBUG`. Sets the bootstrap env, the scoped DB filename, and the
/// verbose-log flag — all synchronously after the (awaited) prefs load, so the
/// network is fully in place before any provider or DB probe runs.
void bootstrapRuntimeEnv(SharedPreferences prefs) {
  if (!SEALED_DEBUG) return;
  final service = DebugSettingsService(prefs: prefs);
  final env = service.load();
  _bootstrapEnv = env;
  LocalDatabase.dbFileName = NetworkScope.dbFileName(env);
  Log.verbose = service.verboseLogs;
}

/// Current runtime environment. Synchronous so client-construction providers can
/// read it directly. Seeded from [_bootstrapEnv] (set in `main()`), falling back
/// to [RuntimeEnv.defaults] (== shipped consts) so production is byte-identical.
///
/// Mutators persist and update state; dependent providers
/// (`indexerClientProvider`, `sealedChainClientProvider`) watch this and rebuild.
/// The wallet/DEK/DB providers watch only `.network` (restart-only), so a live
/// indexer toggle does NOT churn the auth/DB graph.
class RuntimeEnvNotifier extends Notifier<RuntimeEnv> {
  @override
  RuntimeEnv build() => _bootstrapEnv ?? RuntimeEnv.defaults();

  /// Persist a network change for the NEXT launch WITHOUT applying it live.
  /// The network owns the wallet/DEK/DB namespace; swapping it mid-session would
  /// desync the open DB handle + DEK session, so the app restarts to re-bootstrap
  /// cleanly. The caller surfaces a "restart to apply" prompt.
  Future<void> persistNetworkForRestart(AlgoNetwork network) async {
    if (!SEALED_DEBUG) return;
    final prefs = await ref.read(sharedPreferencesProvider.future);
    await DebugSettingsService(prefs: prefs).saveNetwork(network);
  }

  /// Persist an indexer change for the NEXT launch WITHOUT applying it live.
  /// Applying live would tear down + rebuild the indexer→message→chat provider
  /// stack and re-sync, freezing the UI (the chat stack re-inits on every
  /// toggle). The bootstrap path wires the selected indexer cleanly on restart.
  /// The caller surfaces a "restart to apply" hint.
  Future<void> persistIndexerForRestart(
    IndexerTarget indexer,
    String? override,
  ) async {
    if (!SEALED_DEBUG) return;
    final prefs = await ref.read(sharedPreferencesProvider.future);
    await DebugSettingsService(prefs: prefs).saveIndexer(indexer, override);
  }
}

final runtimeEnvProvider = NotifierProvider<RuntimeEnvNotifier, RuntimeEnv>(
  RuntimeEnvNotifier.new,
);
