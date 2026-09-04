import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/features/settings/debug_settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<DebugSettingsService> service([
    Map<String, Object> seed = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(seed);
    final prefs = await SharedPreferences.getInstance();
    return DebugSettingsService(prefs: prefs);
  }

  group('DebugSettingsService', () {
    test('load returns defaults when no keys present', () async {
      final s = await service();
      final env = s.load();
      expect(env, RuntimeEnv.defaults());
      expect(s.verboseLogs, isFalse);
    });

    test('save then load round-trips a testnet + localhost env', () async {
      final s = await service();
      const env = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.localhost,
        indexerUrlOverride: 'http://192.168.1.9:3000',
      );
      await s.save(env);
      expect(s.load(), env);
    });

    test('clearing override removes the key', () async {
      final s = await service();
      await s.save(
        const RuntimeEnv(
          network: AlgoNetwork.testnet,
          indexer: IndexerTarget.localhost,
          indexerUrlOverride: 'http://x:3000',
        ),
      );
      await s.save(
        const RuntimeEnv(
          network: AlgoNetwork.testnet,
          indexer: IndexerTarget.mainnet,
        ),
      );
      expect(s.load().indexerUrlOverride, isNull);
    });

    test('invalid persisted enum names fall back to defaults', () async {
      final s = await service({
        'debug_algo_network': 'bogus',
        'debug_indexer_target': 'nonsense',
      });
      final env = s.load();
      expect(env.network, AlgoNetwork.mainnet);
      expect(env.indexer, IndexerTarget.mainnet);
    });

    test('verbose flag round-trips', () async {
      final s = await service();
      await s.setVerboseLogs(true);
      expect(s.verboseLogs, isTrue);
    });
  });
}
