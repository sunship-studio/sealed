import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Marketing app version from the platform bundle, e.g. "2.0.3".
///
/// Sourced from `PackageInfo.fromPlatform()` so it always tracks `pubspec.yaml`
/// `version:` (CFBundleShortVersionString / versionName) — never hand-edit a
/// version string in the UI again. Build number is intentionally excluded.
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return info.version;
});
