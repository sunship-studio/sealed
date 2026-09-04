import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:sealed_app/core/constants.dart' show SEALED_DEBUG;
import 'package:sealed_app/core/service_locator.dart' show syncStateProvider;
import 'package:sealed_app/providers/app_info_provider.dart';
import 'package:sealed_app/providers/runtime_env_provider.dart';
import 'package:sealed_app/providers/wallet_provider.dart'
    show walletAddressProvider;

/// Dev-only diagnostics bundle + sync controls. Read-only fields plus a
/// "reset sync cursor" action. No secrets are surfaced.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  String _lastSync = '…';
  String _appVersion = '…';

  @override
  void initState() {
    super.initState();
    _loadLastSync();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final v = await ref.read(appVersionProvider.future);
      if (mounted) setState(() => _appVersion = v);
    } catch (e) {
      if (mounted) setState(() => _appVersion = 'err: $e');
    }
  }

  Future<void> _loadLastSync() async {
    try {
      final t = await ref.read(syncStateProvider).lastSyncTime;
      if (mounted) {
        setState(() {
          _lastSync = t.millisecondsSinceEpoch == 0
              ? 'never'
              : t.toIso8601String();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _lastSync = 'err: $e');
    }
  }

  Map<String, String> _fields() {
    final env = ref.read(runtimeEnvProvider);
    return {
      'App version': _appVersion,
      'SEALED_DEBUG': '$SEALED_DEBUG',
      'Network': env.networkLabel,
      'App ID': '${env.sealedAppId}',
      'Algod': env.algodUrl,
      'Indexer URL': env.indexerBaseUrl,
      'OHTTP': env.indexerUsesOhttp ? 'on' : 'OFF (plaintext)',
      'Wallet': ref.read(walletAddressProvider) ?? '—',
      'Last sync': _lastSync,
    };
  }

  @override
  Widget build(BuildContext context) {
    final fields = _fields();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Copy all',
            icon: const Icon(Icons.copy_all),
            onPressed: () async {
              final bundle = fields.entries
                  .map((e) => '${e.key}: ${e.value}')
                  .join('\n');
              await Clipboard.setData(ClipboardData(text: bundle));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Diagnostics copied')),
                );
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final e in fields.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: Text(e.key)),
                  Expanded(
                    flex: 3,
                    child: SelectableText(e.value, textAlign: TextAlign.right),
                  ),
                ],
              ),
            ),
          const Divider(height: 32),
          OutlinedButton.icon(
            icon: const Icon(Icons.restart_alt),
            label: const Text('Reset sync cursor'),
            onPressed: () async {
              await ref.read(syncStateProvider).reset();
              await _loadLastSync();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Sync cursor reset to 0')),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
