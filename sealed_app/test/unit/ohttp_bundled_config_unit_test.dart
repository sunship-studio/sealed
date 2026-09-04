import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sealed_app/infra/network/ohttp/ohttp_client.dart';
import 'package:sealed_app/infra/network/ohttp/ohttp_config.dart';

/// Privacy invariant for the VPS/indexer OHTTP channel: in bundled-key mode the
/// client must NEVER do a plaintext GET to the gateway for its config (that
/// would terminate a TCP connection at the VPS and leak the client IP). The
/// bundled key is used directly and refreshes ride the OHTTP relay.
void main() {
  const bundledHex =
      '8100209cf2b505fb3b20028d2c2b1177b3c3057165e5fed848822b46ad635234ad7004000400010001';
  const gatewayConfigUrl = 'https://gw.sealed.channel/ohttp-configs';
  const relayUrl = 'https://relay.oblivious.network/alter-ball-33';
  const refreshUrl = 'https://gw.sealed.channel/ohttp-configs';

  test(
    'bundled mode never plaintext-GETs the gateway; refresh uses the relay',
    () async {
      final requests = <http.BaseRequest>[];

      final mock = MockClient((http.Request req) async {
        requests.add(req);
        if (req.method == 'GET' && req.url.toString() == gatewayConfigUrl) {
          // Must never happen in bundled mode — fail loudly if it does.
          return http.Response('LEAK: plaintext gateway GET', 500);
        }
        // Relay POST: return a well-formed-looking but undecryptable body so the
        // tunnel refresh fails and the bundled key is retained.
        return http.Response.bytes(
          Uint8List(64),
          200,
          headers: {'content-type': 'message/ohttp-res'},
        );
      });

      final client = OhttpClient(
        gatewayConfigUrl: gatewayConfigUrl,
        relayUrl: relayUrl,
        bundledConfig: OhttpConfig.fromHex(bundledHex),
        configRefreshUrl: refreshUrl,
        httpClient: mock,
      );

      final config = await client.getConfig();

      // Falls back to the bundled key (keyId 0x81) when refresh can't decrypt.
      expect(config.keyId, 0x81);

      // No plaintext GET to the gateway config endpoint.
      final plaintextGets = requests.where(
        (r) => r.method == 'GET' && r.url.toString() == gatewayConfigUrl,
      );
      expect(
        plaintextGets,
        isEmpty,
        reason: 'bundled mode must not GET the gateway config in plaintext',
      );

      // The refresh attempt rode the relay.
      final relayPosts = requests.where(
        (r) => r.method == 'POST' && r.url.toString() == relayUrl,
      );
      expect(
        relayPosts,
        isNotEmpty,
        reason: 'config refresh must go through the OHTTP relay',
      );
    },
  );

  test(
    'legacy mode (no bundled config) still plaintext-fetches the gateway',
    () async {
      // Build a minimal valid config the legacy GET path can parse.
      final builder = BytesBuilder()
        ..addByte(0x01)
        ..add([0x00, 0x20])
        ..add(List.filled(32, 0xAB))
        ..add([0x00, 0x04])
        ..add([0x00, 0x01])
        ..add([0x00, 0x01]);
      final configBytes = builder.toBytes();

      var gatewayGets = 0;
      final mock = MockClient((http.Request req) async {
        if (req.method == 'GET' && req.url.toString() == gatewayConfigUrl) {
          gatewayGets++;
          return http.Response.bytes(configBytes, 200);
        }
        return http.Response('unexpected', 404);
      });

      final client = OhttpClient(
        gatewayConfigUrl: gatewayConfigUrl,
        relayUrl: relayUrl,
        httpClient: mock,
      );

      final config = await client.getConfig();
      expect(config.keyId, 0x01);
      expect(gatewayGets, 1);
    },
  );
}
