import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/providers/runtime_env_provider.dart';
import 'package:sealed_app/ui/settings/widgets/debug_section.dart';

class _FixedEnv extends RuntimeEnvNotifier {
  _FixedEnv(this._env);
  final RuntimeEnv _env;
  @override
  RuntimeEnv build() => _env;
}

Widget _wrap(RuntimeEnv env) => ProviderScope(
  overrides: [runtimeEnvProvider.overrideWith(() => _FixedEnv(env))],
  child: ScreenUtilInit(
    designSize: const Size(360, 752),
    builder: (_, __) => const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: DebugSection())),
    ),
  ),
);

void main() {
  testWidgets('mainnet indexer: no INSECURE banner, OHTTP on, 3-way control', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(RuntimeEnv.defaults()));
    await tester.pumpAndSettle();

    expect(find.textContaining('INSECURE'), findsNothing);
    expect(find.text('on'), findsOneWidget);
    // 3-way indexer control present.
    expect(find.text('local'), findsOneWidget);
    expect(find.byType(SegmentedButton<IndexerTarget>), findsOneWidget);
  });

  testWidgets('localhost indexer: INSECURE banner + OHTTP OFF + url field', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const RuntimeEnv(
          network: AlgoNetwork.testnet,
          indexer: IndexerTarget.localhost,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('INSECURE'), findsOneWidget);
    expect(find.text('OFF (plaintext)'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('shows the resolved (testnet) app id readout', (tester) async {
    const env = RuntimeEnv(
      network: AlgoNetwork.testnet,
      indexer: IndexerTarget.mainnet,
    );
    await tester.pumpWidget(_wrap(env));
    await tester.pumpAndSettle();
    // Assert against the resolved value, not a hardcoded number.
    expect(find.text('${env.sealedAppId}'), findsOneWidget);
  });
}
