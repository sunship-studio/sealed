import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/core/constants.dart';
import 'package:sealed_app/core/runtime_env.dart';

void main() {
  group('RuntimeEnv', () {
    test(
      'defaults resolve to today\'s compile-time consts (mainnet + VPS)',
      () {
        final env = RuntimeEnv.defaults();
        expect(env.network, AlgoNetwork.mainnet);
        expect(env.indexer, IndexerTarget.mainnet);
        expect(env.algodUrl, ALGO_ALGOD_URL);
        expect(env.algoIndexerUrl, ALGO_INDEXER_URL);
        expect(env.sealedAppId, SEALED_APP_ID);
        expect(env.ohttpTargetRpcUrl, OHTTP_TARGET_RPC_URL);
        expect(env.ohttpTargetIndexerUrl, OHTTP_TARGET_INDEXER_URL);
        expect(env.indexerBaseUrl, INDEXER_BASE_URL);
        expect(env.indexerUsesOhttp, isTrue);
        expect(env.networkLabel, 'mainnet');
      },
    );

    test('testnet resolves distinct endpoints + app id', () {
      const env = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.mainnet,
      );
      expect(env.algodUrl, 'https://testnet-api.algonode.cloud');
      expect(env.algoIndexerUrl, 'https://testnet-idx.algonode.cloud');
      expect(env.sealedAppId, 764760811); // testnet MiMC-tree app
      expect(env.sealedAppId, isNot(SEALED_APP_ID));
      expect(env.ohttpTargetRpcUrl, 'https://testnet-api.4160.nodely.dev');
      expect(env.ohttpTargetIndexerUrl, 'https://testnet-idx.4160.nodely.dev');
      expect(env.networkLabel, 'testnet');
    });

    test('indexer host + OHTTP channel resolve per indexer target', () {
      // mainnet indexer (default) → gw.sealed.channel channel
      final main = RuntimeEnv.defaults();
      expect(main.indexerBaseUrl, INDEXER_BASE_URL);
      expect(main.indexerGatewayConfigUrl, INDEXER_OHTTP_GATEWAY_CONFIG_URL);
      expect(main.indexerRelayUrl, INDEXER_OHTTP_RELAY_URL);
      expect(main.indexerBundledConfigHex, INDEXER_OHTTP_BUNDLED_CONFIG_HEX);
      expect(main.indexerUsesOhttp, isTrue);

      // testnet indexer → gw-testnet channel, INDEPENDENT of chain network
      // (here chain stays mainnet to prove decoupling).
      const t = RuntimeEnv(
        network: AlgoNetwork.mainnet,
        indexer: IndexerTarget.testnet,
      );
      expect(t.indexerBaseUrl, INDEXER_BASE_URL_TESTNET);
      expect(t.indexerBaseUrl, contains('gw-testnet'));
      expect(
        t.indexerGatewayConfigUrl,
        INDEXER_OHTTP_GATEWAY_CONFIG_URL_TESTNET,
      );
      expect(t.indexerRelayUrl, INDEXER_OHTTP_RELAY_URL_TESTNET);
      expect(t.indexerRelayUrl, isNot(INDEXER_OHTTP_RELAY_URL));
      expect(t.indexerUsesOhttp, isTrue);
    });

    test('localhost indexer disables OHTTP and uses the override/default', () {
      const dflt = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.localhost,
      );
      expect(dflt.indexerUsesOhttp, isFalse);
      expect(dflt.indexerBaseUrl, 'http://10.0.2.2:3000');

      const overridden = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.localhost,
        indexerUrlOverride: 'http://192.168.1.50:3000',
      );
      expect(overridden.indexerUsesOhttp, isFalse);
      expect(overridden.indexerBaseUrl, 'http://192.168.1.50:3000');
    });

    test('vps indexer keeps OHTTP regardless of override field', () {
      const env = RuntimeEnv(
        network: AlgoNetwork.mainnet,
        indexer: IndexerTarget.mainnet,
        indexerUrlOverride: 'http://ignored:3000',
      );
      expect(env.indexerUsesOhttp, isTrue);
      expect(env.indexerBaseUrl, INDEXER_BASE_URL);
    });

    test('copyWith updates fields and clears override explicitly', () {
      const base = RuntimeEnv(
        network: AlgoNetwork.mainnet,
        indexer: IndexerTarget.localhost,
        indexerUrlOverride: 'http://x:3000',
      );
      final toTestnet = base.copyWith(network: AlgoNetwork.testnet);
      expect(toTestnet.network, AlgoNetwork.testnet);
      expect(toTestnet.indexerUrlOverride, 'http://x:3000');

      final cleared = base.copyWith(indexerUrlOverride: null);
      expect(cleared.indexerUrlOverride, isNull);
    });

    test('equality + hashCode by value', () {
      const a = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.mainnet,
      );
      const b = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.mainnet,
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });
  });
}
