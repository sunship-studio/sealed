import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/core/constants.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/providers/indexer_provider.dart';
import 'package:sealed_app/providers/runtime_env_provider.dart';

/// Notifier whose build() returns a fixed env — lets a test pin the runtime env
/// without going through the SEALED_DEBUG-gated mutators.
class _FixedEnv extends RuntimeEnvNotifier {
  _FixedEnv(this._env);
  final RuntimeEnv _env;
  @override
  RuntimeEnv build() => _env;
}

ProviderContainer _containerFor(RuntimeEnv env) => ProviderContainer(
  overrides: [runtimeEnvProvider.overrideWith(() => _FixedEnv(env))],
);

void main() {
  group('indexerClientProvider follows RuntimeEnv', () {
    test('default env → VPS base url (gw.sealed.channel, OHTTP path)', () {
      final c = _containerFor(RuntimeEnv.defaults());
      addTearDown(c.dispose);
      final client = c.read(indexerClientProvider);
      expect(client.baseUrl, contains('gw.sealed.channel'));
      expect(client.baseUrl, contains(Uri.parse(INDEXER_BASE_URL).host));
    });

    test('localhost env → override base url (plaintext, no OHTTP)', () {
      const env = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.localhost,
        indexerUrlOverride: 'http://192.168.1.42:3000',
      );
      final c = _containerFor(env);
      addTearDown(c.dispose);
      final client = c.read(indexerClientProvider);
      expect(client.baseUrl, contains('192.168.1.42'));
    });

    test('localhost env with no override → emulator default host', () {
      const env = RuntimeEnv(
        network: AlgoNetwork.testnet,
        indexer: IndexerTarget.localhost,
      );
      final c = _containerFor(env);
      addTearDown(c.dispose);
      final client = c.read(indexerClientProvider);
      expect(client.baseUrl, contains('10.0.2.2'));
    });
  });
}
