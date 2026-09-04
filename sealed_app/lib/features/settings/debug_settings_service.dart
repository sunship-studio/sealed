import 'package:shared_preferences/shared_preferences.dart';
import 'package:sealed_app/core/runtime_env.dart';

/// Persists the developer [RuntimeEnv] selection (and the verbose-log flag) to
/// SharedPreferences. Debug-only: when the `SEALED_DEBUG` surface is off these
/// keys are never written, so [load] returns [RuntimeEnv.defaults] and
/// production behavior is unchanged.
class DebugSettingsService {
  final SharedPreferences _prefs;

  static const _keyNetwork = 'debug_algo_network';
  static const _keyIndexer = 'debug_indexer_target';
  static const _keyIndexerUrl = 'debug_indexer_url_override';
  static const _keyVerboseLogs = 'debug_verbose_logs';

  DebugSettingsService({required SharedPreferences prefs}) : _prefs = prefs;

  /// Resolve the persisted env, falling back to [RuntimeEnv.defaults] for any
  /// absent/invalid key.
  RuntimeEnv load() {
    final network = _enumByName(
      _prefs.getString(_keyNetwork),
      AlgoNetwork.values,
      AlgoNetwork.mainnet,
    );
    final indexer = _enumByName(
      _prefs.getString(_keyIndexer),
      IndexerTarget.values,
      IndexerTarget.mainnet,
    );
    final override = _prefs.getString(_keyIndexerUrl);
    return RuntimeEnv(
      network: network,
      indexer: indexer,
      indexerUrlOverride: (override == null || override.isEmpty)
          ? null
          : override,
    );
  }

  Future<void> save(RuntimeEnv env) async {
    await _prefs.setString(_keyNetwork, env.network.name);
    await _prefs.setString(_keyIndexer, env.indexer.name);
    final override = env.indexerUrlOverride;
    if (override == null || override.isEmpty) {
      await _prefs.remove(_keyIndexerUrl);
    } else {
      await _prefs.setString(_keyIndexerUrl, override);
    }
  }

  /// Persist ONLY the network selection (applied on next launch). Kept separate
  /// from [saveIndexer] so a live indexer toggle never clobbers a network change
  /// that is pending a restart.
  Future<void> saveNetwork(AlgoNetwork network) async {
    await _prefs.setString(_keyNetwork, network.name);
  }

  /// Persist ONLY the indexer selection (applied live).
  Future<void> saveIndexer(IndexerTarget indexer, String? override) async {
    await _prefs.setString(_keyIndexer, indexer.name);
    if (override == null || override.isEmpty) {
      await _prefs.remove(_keyIndexerUrl);
    } else {
      await _prefs.setString(_keyIndexerUrl, override);
    }
  }

  bool get verboseLogs => _prefs.getBool(_keyVerboseLogs) ?? false;

  Future<void> setVerboseLogs(bool enabled) async {
    await _prefs.setBool(_keyVerboseLogs, enabled);
  }

  static T _enumByName<T extends Enum>(
    String? name,
    List<T> values,
    T fallback,
  ) {
    if (name == null) return fallback;
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }
}
