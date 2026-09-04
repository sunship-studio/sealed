// Unit tests for BiometricService (Phase 0 gate model): enroll/unlock
// round-trip, cancel → null (no throw), disable clears wrap.

import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart'
    show AuthMessages;
import 'package:sealed_app/features/auth/biometric_service.dart';
import 'package:sealed_app/infra/local/dek_manager.dart';

import '../../helpers/mock_secure_storage.dart';

/// Fake LocalAuthentication — scriptable result + capability flags, no platform.
class _FakeLocalAuth implements LocalAuthentication {
  bool willSucceed = true;
  bool supported = true;
  bool canCheck = true;
  List<BiometricType> available = const [BiometricType.fingerprint];
  int authCalls = 0;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<AuthMessages> authMessages = const <AuthMessages>[],
    AuthenticationOptions options = const AuthenticationOptions(),
  }) async {
    authCalls++;
    return willSucceed;
  }

  @override
  Future<bool> get canCheckBiometrics async => canCheck;

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => available;

  @override
  Future<bool> stopAuthentication() async => true;

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('BiometricService (gate model)', () {
    late MockSecureStorage storage;
    late DekManager dek;
    late _FakeLocalAuth auth;
    late BiometricService bio;

    setUp(() async {
      storage = MockSecureStorage();
      dek = DekManager(storage: storage);
      await dek.bootstrapIfNeeded();
      auth = _FakeLocalAuth();
      bio = BiometricService(dekManager: dek, storage: storage, auth: auth);
    });

    test('canUse reflects device capability', () async {
      expect(await bio.canUse(), isTrue);
      auth.available = const [];
      expect(await bio.canUse(), isFalse);
      auth.available = const [BiometricType.face];
      auth.supported = false;
      expect(await bio.canUse(), isFalse);
    });

    test('enroll then unlock round-trips the DEK', () async {
      final original = await dek.unwrapWithDeviceSecret();
      expect(await bio.isEnrolled(), isFalse);

      await bio.enroll(original);
      expect(await bio.isEnrolled(), isTrue);

      final recovered = await bio.unlock();
      expect(recovered, isNotNull);
      expect(recovered, equals(original));
    });

    test('enroll throws when biometric auth fails', () async {
      final original = await dek.unwrapWithDeviceSecret();
      auth.willSucceed = false;
      expect(() => bio.enroll(original), throwsA(isA<BiometricException>()));
      expect(await bio.isEnrolled(), isFalse);
    });

    test('unlock returns null on cancel/no-match (never throws)', () async {
      final original = await dek.unwrapWithDeviceSecret();
      await bio.enroll(original);

      auth.willSucceed = false;
      expect(await bio.unlock(), isNull);
    });

    test('disable clears seed and wrap; unlock then yields null', () async {
      final original = await dek.unwrapWithDeviceSecret();
      await bio.enroll(original);
      expect(await bio.isEnrolled(), isTrue);

      await bio.disable();
      expect(await bio.isEnrolled(), isFalse);
      auth.willSucceed = true;
      expect(await bio.unlock(), isNull); // wrap gone → null
    });
  });
}
