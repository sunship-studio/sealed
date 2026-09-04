import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/core/runtime_env.dart';
import 'package:sealed_app/infra/local/network_scope.dart';
import 'package:sealed_app/infra/local/scoped_secure_storage.dart';

/// In-memory FlutterSecureStorage double. Only the 5 methods the decorator
/// exercises are implemented; everything else routes through noSuchMethod
/// (never hit by these tests).
class _MemStorage implements FlutterSecureStorage {
  final Map<String, String> store = {};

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
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.remove(key);

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => Map.of(store);

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.clear();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('NetworkScope', () {
    test('mainnet prefix is empty (back-compat); testnet is prefixed', () {
      expect(NetworkScope.prefixFor(RuntimeEnv.defaults()), '');
      expect(
        NetworkScope.prefixFor(
          const RuntimeEnv(
            network: AlgoNetwork.testnet,
            indexer: IndexerTarget.mainnet,
          ),
        ),
        'testnet_',
      );
    });

    test('mainnet keeps the historical db filename', () {
      expect(
        NetworkScope.dbFileName(RuntimeEnv.defaults()),
        'sealed_messages.db',
      );
      expect(
        NetworkScope.dbFileName(
          const RuntimeEnv(
            network: AlgoNetwork.testnet,
            indexer: IndexerTarget.mainnet,
          ),
        ),
        'sealed_messages_testnet.db',
      );
    });
  });

  group('ScopedSecureStorage', () {
    test('empty prefix is an exact passthrough', () async {
      final mem = _MemStorage();
      final s = ScopedSecureStorage(inner: mem, prefix: '');
      await s.write(key: 'algo_mnemonic', value: 'seed');
      expect(mem.store.containsKey('algo_mnemonic'), isTrue);
      expect(await s.read(key: 'algo_mnemonic'), 'seed');
      await s.delete(key: 'algo_mnemonic');
      expect(mem.store.containsKey('algo_mnemonic'), isFalse);
    });

    test('non-empty prefix namespaces every key', () async {
      final mem = _MemStorage();
      final s = ScopedSecureStorage(inner: mem, prefix: 'testnet_');
      await s.write(key: 'algo_mnemonic', value: 'seed');
      expect(mem.store.containsKey('testnet_algo_mnemonic'), isTrue);
      expect(mem.store.containsKey('algo_mnemonic'), isFalse);
      expect(await s.read(key: 'algo_mnemonic'), 'seed');
    });

    test('two scopes over one keychain do not collide', () async {
      final mem = _MemStorage();
      final main = ScopedSecureStorage(inner: mem, prefix: '');
      final test = ScopedSecureStorage(inner: mem, prefix: 'testnet_');
      await main.write(key: 'algo_mnemonic', value: 'MAIN');
      await test.write(key: 'algo_mnemonic', value: 'TEST');
      expect(await main.read(key: 'algo_mnemonic'), 'MAIN');
      expect(await test.read(key: 'algo_mnemonic'), 'TEST');
    });

    test(
      'scoped deleteAll only clears its namespace; mainnet keys survive',
      () async {
        final mem = _MemStorage();
        final main = ScopedSecureStorage(inner: mem, prefix: '');
        final test = ScopedSecureStorage(inner: mem, prefix: 'testnet_');
        await main.write(key: 'algo_mnemonic', value: 'MAIN');
        await test.write(key: 'algo_mnemonic', value: 'TEST');
        await test.deleteAll();
        expect(await main.read(key: 'algo_mnemonic'), 'MAIN');
        expect(await test.read(key: 'algo_mnemonic'), isNull);
      },
    );

    test('empty-prefix deleteAll forwards a full wipe', () async {
      final mem = _MemStorage();
      final main = ScopedSecureStorage(inner: mem, prefix: '');
      await main.write(key: 'a', value: '1');
      await mem.write(key: 'testnet_b', value: '2');
      await main.deleteAll();
      expect(mem.store, isEmpty);
    });
  });
}
