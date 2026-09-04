import 'package:sealed_app/core/runtime_env.dart';

/// Per-network namespacing for local state (secure storage, SharedPreferences,
/// SQLite file). The keystone of Phase C isolation.
///
/// **mainnet → empty prefix / historical filename.** Existing production keys
/// and the existing DB file are therefore UNCHANGED — zero migration, zero
/// production risk. testnet gets a parallel, fully separate keyspace + file.
class NetworkScope {
  /// Key prefix for [env]'s network. Mainnet is `''` (back-compat); testnet is
  /// `'testnet_'`. Applied to secure-storage keys (via [ScopedSecureStorage])
  /// and to chain-coupled SharedPreferences keys.
  static String prefixFor(RuntimeEnv env) => prefixForNetwork(env.network);

  /// Key prefix for [network] directly — used where only the network is in hand
  /// (e.g. a `select((e) => e.network)` watch).
  static String prefixForNetwork(AlgoNetwork network) =>
      network == AlgoNetwork.mainnet ? '' : '${_label(network)}_';

  /// SQLite filename for [env]. Mainnet keeps the historical name so the
  /// existing database opens unchanged.
  static String dbFileName(RuntimeEnv env) => dbFileNameForNetwork(env.network);

  /// SQLite filename for [network] directly.
  static String dbFileNameForNetwork(AlgoNetwork network) =>
      network == AlgoNetwork.mainnet
      ? 'sealed_messages.db'
      : 'sealed_messages_${_label(network)}.db';

  static String _label(AlgoNetwork network) =>
      network == AlgoNetwork.mainnet ? 'mainnet' : 'testnet';
}
