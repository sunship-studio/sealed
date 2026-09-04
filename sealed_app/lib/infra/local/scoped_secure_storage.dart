import 'package:flutter/foundation.dart' show ValueChanged;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A [FlutterSecureStorage] decorator that prepends [prefix] to every key,
/// giving each Algorand network its own keyspace inside the one keychain.
///
/// Because it IS a [FlutterSecureStorage], the services that hold a storage
/// handle (`AlgorandWallet`, `KeyService`, `DekManager`, `AliasKeyService`)
/// take it without any signature change. With an empty [prefix] it is an exact
/// passthrough, so mainnet (prefix `''`) is byte-for-byte unchanged.
///
/// `deleteAll` is scoped: an empty prefix forwards verbatim (historical full
/// wipe), a non-empty prefix deletes only that namespace's keys.
class ScopedSecureStorage implements FlutterSecureStorage {
  ScopedSecureStorage({
    required FlutterSecureStorage inner,
    required this.prefix,
  }) : _inner = inner;

  final FlutterSecureStorage _inner;
  final String prefix;

  String _k(String key) => '$prefix$key';

  // --- option fields delegate to the inner instance -------------------------
  @override
  IOSOptions get iOptions => _inner.iOptions;
  @override
  AndroidOptions get aOptions => _inner.aOptions;
  @override
  LinuxOptions get lOptions => _inner.lOptions;
  @override
  WindowsOptions get wOptions => _inner.wOptions;
  @override
  WebOptions get webOptions => _inner.webOptions;
  @override
  AppleOptions get mOptions => _inner.mOptions;

  @override
  Map<String, List<ValueChanged<String?>>> get getListeners {
    // ignore: invalid_use_of_visible_for_testing_member
    return _inner.getListeners;
  }

  // --- listeners (key-prefixed) ---------------------------------------------
  @override
  void registerListener({
    required String key,
    required ValueChanged<String?> listener,
  }) => _inner.registerListener(key: _k(key), listener: listener);

  @override
  void unregisterListener({
    required String key,
    required ValueChanged<String?> listener,
  }) => _inner.unregisterListener(key: _k(key), listener: listener);

  @override
  void unregisterAllListenersForKey({required String key}) =>
      _inner.unregisterAllListenersForKey(key: _k(key));

  @override
  void unregisterAllListeners() => _inner.unregisterAllListeners();

  // --- key-bearing operations (prefixed) ------------------------------------
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _inner.write(
    key: _k(key),
    value: value,
    iOptions: iOptions,
    aOptions: aOptions,
    lOptions: lOptions,
    webOptions: webOptions,
    mOptions: mOptions,
    wOptions: wOptions,
  );

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _inner.read(
    key: _k(key),
    iOptions: iOptions,
    aOptions: aOptions,
    lOptions: lOptions,
    webOptions: webOptions,
    mOptions: mOptions,
    wOptions: wOptions,
  );

  @override
  Future<bool> containsKey({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _inner.containsKey(
    key: _k(key),
    iOptions: iOptions,
    aOptions: aOptions,
    lOptions: lOptions,
    webOptions: webOptions,
    mOptions: mOptions,
    wOptions: wOptions,
  );

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _inner.delete(
    key: _k(key),
    iOptions: iOptions,
    aOptions: aOptions,
    lOptions: lOptions,
    webOptions: webOptions,
    mOptions: mOptions,
    wOptions: wOptions,
  );

  // readAll/deleteAll have no key argument — handle the namespace explicitly.
  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _inner.readAll(
    iOptions: iOptions,
    aOptions: aOptions,
    lOptions: lOptions,
    webOptions: webOptions,
    mOptions: mOptions,
    wOptions: wOptions,
  );

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    // Empty prefix → historical full wipe (unchanged production behavior).
    if (prefix.isEmpty) {
      return _inner.deleteAll(
        iOptions: iOptions,
        aOptions: aOptions,
        lOptions: lOptions,
        webOptions: webOptions,
        mOptions: mOptions,
        wOptions: wOptions,
      );
    }
    // Scoped wipe: only this namespace's keys.
    final all = await _inner.readAll(
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
    for (final key in all.keys) {
      if (key.startsWith(prefix)) {
        await _inner.delete(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        );
      }
    }
  }

  @override
  Stream<bool>? get onCupertinoProtectedDataAvailabilityChanged =>
      _inner.onCupertinoProtectedDataAvailabilityChanged;

  @override
  Future<bool?> isCupertinoProtectedDataAvailable() =>
      _inner.isCupertinoProtectedDataAvailable();
}
