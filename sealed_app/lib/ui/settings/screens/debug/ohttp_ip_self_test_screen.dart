import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sealed_app/features/settings/ohttp_ip_self_test.dart';
import 'package:sealed_app/providers/runtime_env_provider.dart';

/// Dev-only screen that runs the OHTTP IP self-test: fetches the client's real
/// IP directly and the IP the indexer sees through the tunnel, then reports
/// whether OHTTP is hiding the client (PASS) or leaking it (FAIL).
class OhttpIpSelfTestScreen extends ConsumerStatefulWidget {
  const OhttpIpSelfTestScreen({super.key});

  @override
  ConsumerState<OhttpIpSelfTestScreen> createState() =>
      _OhttpIpSelfTestScreenState();
}

class _OhttpIpSelfTestScreenState extends ConsumerState<OhttpIpSelfTestScreen> {
  bool _running = false;
  IpSelfTestResult? _result;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _result = null;
    });
    final env = ref.read(runtimeEnvProvider);
    final result = await runOhttpIpSelfTest(env);
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('OHTTP IP self-test')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Direct fetch shows your real IP. The tunnel fetch shows the IP '
              'the backend sees through OHTTP — it should be the gateway/relay, '
              'NOT you. Different = OHTTP is hiding you (PASS). Same = leak.',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _running ? null : _run,
              child: Text(_running ? 'Running…' : 'Run self-test'),
            ),
            const SizedBox(height: 24),
            if (r != null) ...[
              if (r.error != null)
                Text(r.error!, style: const TextStyle(color: Colors.orange)),
              _row('Your real IP (direct)', r.directIp ?? '—'),
              _row('IP backend sees (tunnel)', r.tunnelIp ?? '—'),
              const SizedBox(height: 16),
              if (r.directIp != null && r.tunnelIp != null) _verdict(r.pass),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 2, child: Text(label)),
        Expanded(flex: 3, child: Text(value, textAlign: TextAlign.right)),
      ],
    ),
  );

  Widget _verdict(bool pass) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: (pass ? Colors.green : Colors.red).withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: pass ? Colors.green : Colors.red),
    ),
    child: Row(
      children: [
        Icon(
          pass ? Icons.check_circle : Icons.error,
          color: pass ? Colors.green : Colors.red,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            pass
                ? 'PASS — your IP is hidden by OHTTP.'
                : 'FAIL — backend sees your real IP. LEAK.',
            style: TextStyle(
              color: pass ? Colors.green : Colors.red,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    ),
  );
}
