/// BiometricService — optional Face ID / fingerprint unlock for the DEK.
///
/// ⚠️ INTERIM — GATE MODEL (Phase 0). The biometric KEK seed is stored in
/// flutter_secure_storage as plaintext and gated only by local_auth's boolean
/// `authenticate()`. This is NOT the end state:
///   - a rooted / jailbroken device can read the seed without passing the
///     sensor (the biometric check is advisory, not cryptographic), and
///   - the seed is not invalidated when the enrolled biometric set changes.
/// Phase 1 (plan task P1.1) replaces this with a hardware-bound key
/// (biometric_storage → Secure Enclave / Android Keystore). DO NOT ship this
/// gate model to production. See the combined biometric plan.
///
/// Wrapping reuses the DEK layer: the reserved `dek_wrapped_bio` slot
/// ([DekStorageKeys.dekWrappedBio]) holds DEK ⊕ KEK_bio via [DekManager].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:sealed_app/infra/crypto/secure_random.dart';
import 'package:sealed_app/infra/local/dek_manager.dart';

class BiometricException implements Exception {
  final String message;
  final String? code;
  BiometricException(this.message, {this.code});
  @override
  String toString() =>
      'BiometricException: $message${code != null ? ' ($code)' : ''}';
}

class BiometricService {
  final LocalAuthentication _auth;
  final DekManager _dek;
  final FlutterSecureStorage _storage;

  BiometricService({
    required DekManager dekManager,
    required FlutterSecureStorage storage,
    LocalAuthentication? auth,
  }) : _dek = dekManager,
       _storage = storage,
       _auth = auth ?? LocalAuthentication();

  /// INTERIM plaintext KEK_bio seed (replaced by a hardware-bound key in P1.1).
  static const _kekBioSeedKey = 'bio_kek_seed';

  /// True iff the device has biometric hardware AND the user has enrolled a
  /// fingerprint / face. Never throws — capability probes are best-effort.
  Future<bool> canUse() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      if (!await _auth.canCheckBiometrics) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// True iff a biometric wrap is currently set up on this install.
  Future<bool> isEnrolled() async {
    final seed = await _storage.read(
      key: _kekBioSeedKey,
      iOptions: kDekAnyAccessibilityIOptions,
    );
    return seed != null;
  }

  /// Enroll: prompt biometric, then wrap the live [dek] under a fresh KEK_bio.
  /// Throws [BiometricException] if the user cancels or auth fails — caller
  /// keeps the toggle off.
  Future<void> enroll(Uint8List dek) async {
    final ok = await _authenticate('Confirm to enable biometric login');
    if (!ok) {
      throw BiometricException('authentication failed', code: 'AUTH_FAILED');
    }
    // Delete-first discipline (mirrors DekManager.bootstrapIfNeeded): secure-
    // storage v10 includes kSecAttrAccessible in the write's lookup query, so
    // writing over a seed/wrap left under a different accessibility era fails
    // with errSecDuplicateItem (-25299) and the value silently doesn't update.
    // The iOS Simulator preserves the keychain across app reinstalls, so a
    // stale enrol from a previous install is common in dev and would otherwise
    // leave the new wrap and seed mismatched (unlock then yields the wrong DEK)
    // or unwritten (Settings shows "Disabled" right after enabling).
    await _storage.delete(
      key: _kekBioSeedKey,
      iOptions: kDekAnyAccessibilityIOptions,
    );
    await _dek.deleteWrap(DekStorageKeys.dekWrappedBio);
    final kek = secureRandomBytes(32);
    // Default accessibility (whenUnlocked), exactly like `dek_wrapped`; the
    // read side uses kDekAnyAccessibilityIOptions (accessibility: null), which
    // matches any era.
    await _storage.write(key: _kekBioSeedKey, value: base64.encode(kek));
    await _dek.rewrap(dek, kek, wrappedKey: DekStorageKeys.dekWrappedBio);
  }

  /// Unlock: prompt biometric, then unwrap and return the DEK. Returns null on
  /// cancel / no-match / missing wrap. NEVER throws to the caller — the lock
  /// screen falls back to PIN on null without burning a strike.
  Future<Uint8List?> unlock() async {
    try {
      final ok = await _authenticate('Unlock Sealed');
      if (!ok) return null;
      final seedB64 = await _storage.read(
        key: _kekBioSeedKey,
        iOptions: kDekAnyAccessibilityIOptions,
      );
      if (seedB64 == null) return null;
      final kek = Uint8List.fromList(base64.decode(seedB64));
      return await _dek.unwrapWithKek(
        kek,
        wrappedKey: DekStorageKeys.dekWrappedBio,
      );
    } catch (_) {
      // Cancel / lockout / missing-wrap all collapse to "fall back to PIN".
      return null;
    }
  }

  /// Disable: drop the biometric seed + wrap. Idempotent.
  Future<void> disable() async {
    await _storage.delete(
      key: _kekBioSeedKey,
      iOptions: kDekAnyAccessibilityIOptions,
    );
    await _dek.deleteWrap(DekStorageKeys.dekWrappedBio);
  }

  Future<bool> _authenticate(String reason) {
    return _auth.authenticate(
      localizedReason: reason,
      options: const AuthenticationOptions(
        biometricOnly: true,
        stickyAuth: true,
      ),
    );
  }
}
