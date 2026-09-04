import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_gap/flutter_gap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:sealed_app/core/log.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/core/service_locator.dart'
    show sharedPreferencesProvider;
import 'package:sealed_app/features/settings/debug_settings_service.dart';
import 'package:sealed_app/providers/runtime_env_provider.dart';
import 'package:sealed_app/providers/wallet_provider.dart'
    show walletAddressProvider;
import 'package:sealed_app/ui/settings/screens/debug/diagnostics_screen.dart';
import 'package:sealed_app/ui/settings/screens/debug/log_viewer_screen.dart';
import 'package:sealed_app/ui/settings/screens/debug/ohttp_ip_self_test_screen.dart';
import 'package:sealed_app/ui/settings/screens/settings.dart'
    show SettingsSection;
import 'package:sealed_app/ui/shared/theme.dart';

/// Developer-only Debug section. Rendered in Settings ONLY when `SEALED_DEBUG`
/// (the caller gates it). Lets a dev retarget the Algorand network and the
/// sealed-indexer.
///
/// Both switches are PERSIST-THEN-RESTART (applied by the boot path on next
/// launch), so neither mutates live provider state:
/// - **Network** (mainnet/testnet) owns the per-network wallet/DEK/DB namespace
///   (scoped via `NetworkScope`); both networks' state persists independently.
/// - **Indexer** (local/testnet/mainnet) — a live swap would tear down + re-sync
///   the indexer→message→chat stack and freeze the UI, so it also waits for a
///   restart. Independent of the chain network.
class DebugSection extends ConsumerWidget {
  const DebugSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final env = ref.watch(runtimeEnvProvider);

    return SettingsSection(
      label: "Debug (dev only)",
      children: [
        if (!env.indexerUsesOhttp) const _InsecureBanner(),

        _ControlLabel("Algorand network"),
        Gap(6.h),
        SegmentedButton<AlgoNetwork>(
          segments: const [
            ButtonSegment(value: AlgoNetwork.mainnet, label: Text("mainnet")),
            ButtonSegment(value: AlgoNetwork.testnet, label: Text("testnet")),
          ],
          selected: {env.network},
          showSelectedIcon: false,
          onSelectionChanged: (s) =>
              _confirmNetworkSwitch(context, ref, env.network, s.first),
        ),
        Gap(14.h),

        _ControlLabel("Indexer target"),
        Gap(6.h),
        _IndexerControl(
          active: env.indexer,
          activeOverride: env.indexerUrlOverride,
        ),

        Gap(16.h),
        _ControlLabel("Wallet (${env.networkLabel})"),
        Gap(6.h),
        const _WalletBlock(),

        Gap(16.h),
        _Readout("App ID", "${env.sealedAppId}"),
        _Readout("Indexer URL", env.indexerBaseUrl),
        _Readout("OHTTP", env.indexerUsesOhttp ? "on" : "OFF (plaintext)"),

        Gap(16.h),
        _ControlLabel("Tools"),
        Gap(6.h),
        const _VerboseLogSwitch(),
        _toolButton(
          context,
          'OHTTP IP self-test',
          Icons.vpn_lock_outlined,
          const OhttpIpSelfTestScreen(),
        ),
        _toolButton(
          context,
          'Logs',
          Icons.article_outlined,
          const LogViewerScreen(),
        ),
        _toolButton(
          context,
          'Diagnostics',
          Icons.bug_report_outlined,
          const DiagnosticsScreen(),
        ),
      ],
    );
  }
}

Widget _toolButton(
  BuildContext context,
  String label,
  IconData icon,
  Widget screen,
) => Padding(
  padding: EdgeInsets.symmetric(vertical: 4.h),
  child: SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      icon: Icon(icon, size: 18.w),
      label: Align(alignment: Alignment.centerLeft, child: Text(label)),
      onPressed: () =>
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)),
    ),
  ),
);

/// Indexer target selector. Persist-then-restart (like the network switch) — a
/// live swap re-inits the indexer→message→chat stack and freezes the UI. Local
/// pending state reflects the tap immediately + shows the URL field for local;
/// the choice applies on next launch.
class _IndexerControl extends ConsumerStatefulWidget {
  const _IndexerControl({required this.active, required this.activeOverride});
  final IndexerTarget active;
  final String? activeOverride;

  @override
  ConsumerState<_IndexerControl> createState() => _IndexerControlState();
}

class _IndexerControlState extends ConsumerState<_IndexerControl> {
  late IndexerTarget _pending = widget.active;
  late String? _pendingOverride = widget.activeOverride;

  bool get _dirty =>
      _pending != widget.active || _pendingOverride != widget.activeOverride;

  Future<void> _persist() => ref
      .read(runtimeEnvProvider.notifier)
      .persistIndexerForRestart(_pending, _pendingOverride);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<IndexerTarget>(
          segments: const [
            ButtonSegment(value: IndexerTarget.localhost, label: Text("local")),
            ButtonSegment(value: IndexerTarget.testnet, label: Text("testnet")),
            ButtonSegment(value: IndexerTarget.mainnet, label: Text("mainnet")),
          ],
          selected: {_pending},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            setState(() => _pending = s.first);
            // ignore: discarded_futures
            _persist();
          },
        ),
        if (_pending == IndexerTarget.localhost) ...[
          Gap(10.h),
          _IndexerUrlField(
            initial: _pendingOverride ?? 'http://10.0.2.2:3001',
            onSubmit: (url) {
              setState(() => _pendingOverride = url);
              // ignore: discarded_futures
              _persist();
            },
          ),
        ],
        if (_dirty) ...[
          Gap(8.h),
          Text(
            '↻ Restart the app to apply the indexer change.',
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: Colors.orange),
          ),
        ],
      ],
    );
  }
}

/// Verbose-log toggle. Flips [Log.verbose] live and persists it (dev-only).
class _VerboseLogSwitch extends ConsumerStatefulWidget {
  const _VerboseLogSwitch();
  @override
  ConsumerState<_VerboseLogSwitch> createState() => _VerboseLogSwitchState();
}

class _VerboseLogSwitchState extends ConsumerState<_VerboseLogSwitch> {
  late bool _on = Log.verbose;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        'Verbose logs',
        style: Theme.of(context).textTheme.labelSmall,
      ),
      value: _on,
      onChanged: (v) async {
        setState(() => _on = v);
        Log.verbose = v;
        final prefs = await ref.read(sharedPreferencesProvider.future);
        await DebugSettingsService(prefs: prefs).setVerboseLogs(v);
      },
    );
  }
}

/// Current wallet for the active network + (testnet) a dispenser link. On a
/// fresh testnet there is no wallet yet — the normal onboarding creates one on
/// next launch; this just surfaces the address + funding once it exists.
class _WalletBlock extends ConsumerWidget {
  const _WalletBlock();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addr = ref.watch(walletAddressProvider);
    final style = Theme.of(context).textTheme.labelSmall;
    if (addr == null) {
      return Text(
        "No wallet on this network — onboarding creates one on next launch.",
        style: style?.copyWith(color: neutralColor),
      );
    }
    // Funding is done out-of-band by the treasury script
    // (programs/sealed/src/scripts/fund-tester.ts) — it funds ALGO + deposits a
    // redeem code in one shot. The tester just copies their address here and
    // redeems the printed code in-app. No in-app dispenser.
    return Row(
      children: [
        Expanded(
          child: Text(addr, style: style, overflow: TextOverflow.ellipsis),
        ),
        IconButton(
          icon: Icon(Icons.copy, size: 16.w, color: primaryColor),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: addr));
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Address copied')));
            }
          },
        ),
      ],
    );
  }
}

/// Network switch is persist-then-restart: the network owns the wallet/DEK/DB
/// namespace, so it is applied by the existing boot path on next launch rather
/// than swapped live (which would desync the open DB handle + DEK session).
Future<void> _confirmNetworkSwitch(
  BuildContext context,
  WidgetRef ref,
  AlgoNetwork current,
  AlgoNetwork next,
) async {
  if (next == current) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Switch to ${next.name}?'),
      content: const Text(
        'The network owns the wallet, keys and database. The app must be '
        'fully restarted to apply the switch. Your other network is kept '
        'intact on disk.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Switch'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await ref.read(runtimeEnvProvider.notifier).persistNetworkForRestart(next);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Restart required'),
      content: Text(
        'Saved. Fully close and reopen the app to load ${next.name}.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK')),
      ],
    ),
  );
}

class _ControlLabel extends StatelessWidget {
  const _ControlLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.labelSmall);
}

class _Readout extends StatelessWidget {
  const _Readout(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: style?.copyWith(color: neutralColor)),
          Gap(10.w),
          Expanded(
            child: Text(value, textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }
}

class _InsecureBanner extends StatelessWidget {
  const _InsecureBanner();
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: Colors.red.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.red, size: 18.w),
          Gap(8.w),
          Expanded(
            child: Text(
              "INSECURE — indexer on plaintext HTTP, OHTTP disabled. "
              "Your IP is exposed to the indexer. Dev only.",
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: Colors.red.shade100),
            ),
          ),
        ],
      ),
    );
  }
}

class _IndexerUrlField extends StatefulWidget {
  const _IndexerUrlField({required this.initial, required this.onSubmit});
  final String initial;
  final void Function(String?) onSubmit;

  @override
  State<_IndexerUrlField> createState() => _IndexerUrlFieldState();
}

class _IndexerUrlFieldState extends State<_IndexerUrlField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _controller.text.trim();
    widget.onSubmit(v.isEmpty ? null : v);
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: TextInputType.url,
      autocorrect: false,
      style: Theme.of(context).textTheme.labelSmall,
      decoration: InputDecoration(
        isDense: true,
        labelText: "Indexer URL (e.g. http://10.0.2.2:3000)",
        labelStyle: Theme.of(context).textTheme.labelSmall,
        suffixIcon: IconButton(
          icon: Icon(Icons.check, size: 18.w, color: primaryColor),
          onPressed: _submit,
        ),
      ),
      onSubmitted: (_) => _submit(),
    );
  }
}
