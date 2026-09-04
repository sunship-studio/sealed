import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:sealed_app/core/constants.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/infra/network/ohttp/ohttp_client.dart';
import 'package:sealed_app/infra/network/ohttp/ohttp_interceptor.dart';

/// A no-network OhttpClient: its underlying HTTP client throws on any call, so a
/// request that PASSES the whitelist gate fails fast (with a non-"refusing host"
/// error) instead of hitting the wire. The whitelist gate runs before any
/// network use, so this is enough to test it.
OhttpClient _stubClient() => OhttpClient(
  httpClient: MockClient((_) async => throw Exception('no network in test')),
);

void main() {
  // The factories build a closure (`_rewrite`) we can exercise without network.
  // We reach it indirectly by driving onRequest with a stub client is overkill;
  // instead we assert the construction + host whitelist via a public probe:
  // the interceptor rejects off-whitelist hosts synchronously inside onRequest.

  group('OhttpInterceptor.algo env wiring', () {
    test('default (no env) accepts mainnet algonode hosts', () async {
      final interceptor = OhttpInterceptor.algo(ohttpClient: _stubClient());
      final rejected = await _rewriteThrows(
        interceptor,
        'https://evil.example.com/v2/status',
      );
      expect(rejected, isTrue, reason: 'off-whitelist host must be refused');

      // Mainnet algod host is on the default whitelist (won't be refused at the
      // whitelist gate — it proceeds to encapsulation, which the stub fails,
      // but NOT with a "refusing host" error).
      final refusedMain = await _refusedHost(
        interceptor,
        Uri.parse(ALGO_ALGOD_URL).replace(path: '/v2/status').toString(),
      );
      expect(refusedMain, isFalse);
    });

    test(
      'testnet env whitelists testnet algonode hosts, refuses mainnet',
      () async {
        const env = RuntimeEnv(
          network: AlgoNetwork.testnet,
          indexer: IndexerTarget.mainnet,
        );
        final interceptor = OhttpInterceptor.algo(
          ohttpClient: _stubClient(),
          env: env,
        );

        // Testnet algod host passes the whitelist gate.
        final refusedTestnet = await _refusedHost(
          interceptor,
          'https://testnet-api.algonode.cloud/v2/status',
        );
        expect(refusedTestnet, isFalse);

        // Mainnet host is now OFF the (testnet) whitelist → refused.
        final refusedMainnet = await _refusedHost(
          interceptor,
          '${ALGO_ALGOD_URL}/v2/status',
        );
        expect(refusedMainnet, isTrue);
      },
    );
  });

  group('OhttpInterceptor.indexer env wiring', () {
    test('default whitelist = INDEXER_BASE_URL host', () async {
      final interceptor = OhttpInterceptor.indexer(ohttpClient: _stubClient());
      final refused = await _refusedHost(
        interceptor,
        '$INDEXER_BASE_URL/roots',
      );
      expect(refused, isFalse);
      final refusedOther = await _refusedHost(
        interceptor,
        'https://nope.example.com/roots',
      );
      expect(refusedOther, isTrue);
    });
  });
}

/// Drive [interceptor.onRequest] and report whether it rejected with a
/// "refusing host" OhttpException (the fail-closed whitelist gate). Any other
/// failure (e.g. the stub client failing encapsulation) counts as NOT refused.
Future<bool> _refusedHost(OhttpInterceptor interceptor, String url) async {
  final handler = _CapturingHandler();
  // onRequest is fire-and-forget async (returns void); drive it then drain the
  // microtask/timer queue so the reject (whitelist throw, or stub network fail)
  // has settled.
  interceptor.onRequest(
    RequestOptions(path: url, method: 'GET', baseUrl: ''),
    handler,
  );
  await pumpEventQueue();
  final err = handler.error?.error;
  return err is OhttpException && err.message.contains('refusing host');
}

Future<bool> _rewriteThrows(OhttpInterceptor interceptor, String url) =>
    _refusedHost(interceptor, url);

class _CapturingHandler extends RequestInterceptorHandler {
  DioException? error;
  @override
  void reject(DioException err, [bool callFollowingErrorInterceptor = false]) {
    error = err;
  }
}
