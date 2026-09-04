import 'package:dio/dio.dart';

import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/infra/network/ohttp/ohttp_interceptor.dart';

/// Result of the OHTTP IP self-test.
///
/// [directIp] is the client's real public IP (fetched WITHOUT OHTTP).
/// [tunnelIp] is the IP the backend sees for a request sent THROUGH the OHTTP
/// tunnel — which should be the gateway/relay egress, never the client. If the
/// two differ, OHTTP is hiding the client IP (PASS). If they match, that is a
/// leak (FAIL).
class IpSelfTestResult {
  const IpSelfTestResult({this.directIp, this.tunnelIp, this.error});

  final String? directIp;
  final String? tunnelIp;
  final String? error;

  bool get pass =>
      directIp != null &&
      tunnelIp != null &&
      directIp!.isNotEmpty &&
      tunnelIp!.isNotEmpty &&
      directIp != tunnelIp;
}

/// Fetch the client's real IP directly, then the IP the indexer sees through
/// the OHTTP tunnel, and compare. Only meaningful when the indexer channel uses
/// OHTTP (not the localhost debug target).
Future<IpSelfTestResult> runOhttpIpSelfTest(RuntimeEnv env) async {
  if (!env.indexerUsesOhttp) {
    return const IpSelfTestResult(
      error: 'OHTTP is OFF (localhost indexer) — nothing to test here.',
    );
  }

  String? direct;
  String? tunnel;
  String? error;

  // 1. Real client IP — plain HTTPS, no OHTTP.
  try {
    final plain = Dio(BaseOptions(receiveTimeout: const Duration(seconds: 15)));
    final r = await plain.get<dynamic>(
      'https://api.ipify.org',
      queryParameters: const {'format': 'json'},
    );
    final data = r.data;
    direct = (data is Map ? data['ip'] : null)?.toString();
  } catch (e) {
    error = 'direct IP fetch failed: $e';
  }

  // 2. IP the indexer sees through the OHTTP tunnel.
  try {
    final dio = Dio(BaseOptions(receiveTimeout: const Duration(seconds: 25)))
      ..interceptors.add(OhttpInterceptor.indexer(env: env));
    final r = await dio.get<dynamic>('${env.indexerBaseUrl}/whoami');
    final data = r.data;
    tunnel = (data is Map ? data['ip'] : null)?.toString();
  } catch (e) {
    error = error == null ? 'tunnel /whoami failed: $e' : '$error; tunnel: $e';
  }

  return IpSelfTestResult(directIp: direct, tunnelIp: tunnel, error: error);
}
