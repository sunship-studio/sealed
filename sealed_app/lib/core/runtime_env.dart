import 'package:sealed_app/core/constants.dart';

/// Algorand chain network. Selects algod/indexer hosts, the Sealed app id, and
/// the OHTTP target rewrites. Network-coupled local state (DB, wallet) is
/// isolated per value of this enum.
enum AlgoNetwork { mainnet, testnet }

/// Which sealed-indexer the app talks to. Independent of the chain network — a
/// dev can run e.g. testnet chain + localhost indexer, or testnet chain +
/// mainnet indexer.
///
/// - [mainnet] — production indexer at `gw.sealed.channel`, via OHTTP. Default.
/// - [testnet] — second indexer at `gw-testnet.sealed.channel`, via OHTTP
///   (debug-only, for CEO/testers).
/// - [localhost] — a dev box over PLAINTEXT HTTP, OHTTP DISABLED (a relay cannot
///   reach localhost, and wrapping a local plaintext box in OHTTP is
///   meaningless). Debug-only; never reachable in production builds.
enum IndexerTarget { localhost, testnet, mainnet }

/// Runtime-resolved environment configuration. Replaces direct reads of the
/// compile-time consts at client-construction sites so the app can be retargeted
/// at runtime (dev builds only — see `SEALED_DEBUG`).
///
/// INVARIANT: [RuntimeEnv.defaults] resolves to exactly today's compile-time
/// consts (mainnet + VPS), so production behavior is byte-for-byte unchanged
/// when the debug surface is off.
class RuntimeEnv {
  final AlgoNetwork network;
  final IndexerTarget indexer;

  /// Override host for the sealed-indexer. Used when [indexer] is [localhost]
  /// (device-host addressing varies: Android emulator `10.0.2.2`, iOS sim
  /// `localhost`, physical device the host LAN IP) or for ad-hoc targeting.
  final String? indexerUrlOverride;

  const RuntimeEnv({
    required this.network,
    required this.indexer,
    this.indexerUrlOverride,
  });

  /// Production default — MUST equal the current compile-time consts.
  factory RuntimeEnv.defaults() => const RuntimeEnv(
    network: AlgoNetwork.mainnet,
    indexer: IndexerTarget.mainnet,
  );

  bool get isMainnet => network == AlgoNetwork.mainnet;

  /// Namespace token for per-network local state (DB filename, mnemonic key).
  String get networkLabel => isMainnet ? 'mainnet' : 'testnet';

  // --- Algorand chain endpoints + app id -------------------------------------

  String get algodUrl => isMainnet ? _mainnetAlgod : _testnetAlgod;
  String get algoIndexerUrl =>
      isMainnet ? _mainnetAlgoIndexer : _testnetAlgoIndexer;
  int get sealedAppId => isMainnet ? _mainnetAppId : _testnetAppId;

  // --- OHTTP target rewrites for the algo channel ----------------------------
  // The algo OHTTP interceptor rewrites the algod/indexer host to the gateway's
  // upstream target; that upstream differs per network.

  String get ohttpTargetRpcUrl =>
      isMainnet ? _mainnetOhttpRpc : _testnetOhttpRpc;
  String get ohttpTargetIndexerUrl =>
      isMainnet ? _mainnetOhttpIdx : _testnetOhttpIdx;

  // --- Sealed-indexer target (independent of the chain network) --------------

  /// True when the indexer target is the testnet VPS (selects the gw-testnet
  /// OHTTP channel). Distinct from the chain [network].
  bool get _indexerIsTestnet => indexer == IndexerTarget.testnet;

  String get indexerBaseUrl {
    switch (indexer) {
      case IndexerTarget.localhost:
        return indexerUrlOverride ?? _defaultLocalhostIndexer;
      case IndexerTarget.testnet:
        return INDEXER_BASE_URL_TESTNET;
      case IndexerTarget.mainnet:
        return INDEXER_BASE_URL;
    }
  }

  /// Whether the sealed-indexer channel is wrapped in OHTTP. False ONLY for
  /// [localhost] — a deliberate, debug-only privacy downgrade.
  bool get indexerUsesOhttp => indexer != IndexerTarget.localhost;

  // --- Indexer OHTTP channel (per indexer target) ----------------------------
  // mainnet → gw.sealed.channel; testnet → gw-testnet.sealed.channel (a second
  // deploy, for CEO/testers). Mainnet values are the shipped consts, so the
  // default env is byte-identical. (localhost uses no OHTTP channel.)

  String get indexerGatewayConfigUrl => _indexerIsTestnet
      ? INDEXER_OHTTP_GATEWAY_CONFIG_URL_TESTNET
      : INDEXER_OHTTP_GATEWAY_CONFIG_URL;
  String get indexerRelayUrl => _indexerIsTestnet
      ? INDEXER_OHTTP_RELAY_URL_TESTNET
      : INDEXER_OHTTP_RELAY_URL;
  String get indexerBundledConfigHex => _indexerIsTestnet
      ? INDEXER_OHTTP_BUNDLED_CONFIG_HEX_TESTNET
      : INDEXER_OHTTP_BUNDLED_CONFIG_HEX;
  String get indexerConfigRefreshUrl => _indexerIsTestnet
      ? INDEXER_OHTTP_CONFIG_REFRESH_URL_TESTNET
      : INDEXER_OHTTP_CONFIG_REFRESH_URL;

  RuntimeEnv copyWith({
    AlgoNetwork? network,
    IndexerTarget? indexer,
    Object? indexerUrlOverride = _sentinel,
  }) {
    return RuntimeEnv(
      network: network ?? this.network,
      indexer: indexer ?? this.indexer,
      indexerUrlOverride: indexerUrlOverride == _sentinel
          ? this.indexerUrlOverride
          : indexerUrlOverride as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RuntimeEnv &&
      other.network == network &&
      other.indexer == indexer &&
      other.indexerUrlOverride == indexerUrlOverride;

  @override
  int get hashCode => Object.hash(network, indexer, indexerUrlOverride);

  @override
  String toString() =>
      'RuntimeEnv(network: $networkLabel, indexer: ${indexer.name}, '
      'indexerBaseUrl: $indexerBaseUrl, ohttp: $indexerUsesOhttp)';

  static const _sentinel = Object();

  // Mainnet values delegate to constants.dart — single source of truth, so the
  // default stays in lockstep with the shipped consts.
  static const _mainnetAlgod = ALGO_ALGOD_URL;
  static const _mainnetAlgoIndexer = ALGO_INDEXER_URL;
  static const _mainnetAppId = SEALED_APP_ID;
  static const _mainnetOhttpRpc = OHTTP_TARGET_RPC_URL;
  static const _mainnetOhttpIdx = OHTTP_TARGET_INDEXER_URL;

  // Testnet values (mirrors of the testnet comments in constants.dart).
  static const _testnetAlgod = 'https://testnet-api.algonode.cloud';
  static const _testnetAlgoIndexer = 'https://testnet-idx.algonode.cloud';
  // MiMC Tornado testnet app (SPEC-onchain-mimc-tornado redeploy 2026-06-24) —
  // has the on-chain MiMC tree + redeemWithProofMimc. Owned by the testnet
  // treasury key (XROY2SQP…) so it is in-place updatable via update-app:testnet.
  // Supersedes 764760811 (creator key unavailable locally) and 764688742 (pre-MiMC).
  static const _testnetAppId = 765017002;
  static const _testnetOhttpRpc = 'https://testnet-api.4160.nodely.dev';
  static const _testnetOhttpIdx = 'https://testnet-idx.4160.nodely.dev';

  // Default localhost indexer: Android emulator loopback to the host. Override
  // for iOS sim (`http://localhost:3000`) or a physical device (host LAN IP).
  static const _defaultLocalhostIndexer = 'http://10.0.2.2:3000';
}
