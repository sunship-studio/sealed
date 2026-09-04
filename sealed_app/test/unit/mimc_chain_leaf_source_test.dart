import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/infra/zk/mimc_chain_leaf_source.dart';

/// Build a 76-byte Deposited log: prefix(4) | leaf(32) | leafIndex(8 BE) | root(32).
Uint8List _depositedLog({
  required int index,
  required int leafByte,
  required int rootByte,
  List<int>? prefix,
}) {
  final log = Uint8List(76);
  final pfx = prefix ?? MimcChainLeafSource.depositedEventPrefix;
  for (var i = 0; i < 4; i++) {
    log[i] = pfx[i];
  }
  for (var i = 4; i < 36; i++) {
    log[i] = leafByte;
  }
  // leafIndex uint64 BE at 36..44
  for (var i = 0; i < 8; i++) {
    log[36 + (7 - i)] = (index >> (8 * i)) & 0xff;
  }
  for (var i = 44; i < 76; i++) {
    log[i] = rootByte;
  }
  return log;
}

void main() {
  group('MimcChainLeafSource.parseDepositedLogs', () {
    test('empty input → empty response', () {
      final r = MimcChainLeafSource.parseDepositedLogs(const []);
      expect(r.leafCount, 0);
      expect(r.latestIndex, -1);
      expect(r.latestRootHex, isNull);
      expect(r.leaves, isEmpty);
    });

    test('orders by leaf index regardless of input order', () {
      final logs = [
        _depositedLog(index: 2, leafByte: 0xcc, rootByte: 0x33),
        _depositedLog(index: 0, leafByte: 0xaa, rootByte: 0x11),
        _depositedLog(index: 1, leafByte: 0xbb, rootByte: 0x22),
      ];
      final r = MimcChainLeafSource.parseDepositedLogs(logs);
      expect(r.leafCount, 3);
      expect(r.latestIndex, 2);
      expect(r.leaves[0].index, 0);
      expect(r.leaves[0].leafHex, 'aa' * 32);
      expect(r.leaves[1].leafHex, 'bb' * 32);
      expect(r.leaves[2].leafHex, 'cc' * 32);
      expect(r.latestRootHex, '33' * 32);
      // BigInt conversion works for the path builder.
      expect(r.leafBigInts.length, 3);
    });

    test('ignores non-Deposited logs (wrong prefix / wrong length)', () {
      final logs = [
        _depositedLog(index: 0, leafByte: 0xaa, rootByte: 0x11),
        _depositedLog(
          index: 1,
          leafByte: 0xbb,
          rootByte: 0x22,
          prefix: [0x00, 0x11, 0x22, 0x33],
        ),
        Uint8List(10), // too short
      ];
      final r = MimcChainLeafSource.parseDepositedLogs(logs);
      expect(r.leafCount, 1);
      expect(r.leaves.single.index, 0);
    });

    test('identical duplicate index is harmless', () {
      final logs = [
        _depositedLog(index: 0, leafByte: 0xaa, rootByte: 0x11),
        _depositedLog(index: 0, leafByte: 0xaa, rootByte: 0x11),
      ];
      final r = MimcChainLeafSource.parseDepositedLogs(logs);
      expect(r.leafCount, 1);
    });

    test('conflicting duplicate index throws', () {
      final logs = [
        _depositedLog(index: 0, leafByte: 0xaa, rootByte: 0x11),
        _depositedLog(index: 0, leafByte: 0xbb, rootByte: 0x11),
      ];
      expect(
        () => MimcChainLeafSource.parseDepositedLogs(logs),
        throwsA(isA<MimcLeafReconstructionException>()),
      );
    });

    test('index gap throws (incomplete set, never a silent wrong tree)', () {
      final logs = [
        _depositedLog(index: 0, leafByte: 0xaa, rootByte: 0x11),
        _depositedLog(index: 2, leafByte: 0xcc, rootByte: 0x33), // missing 1
      ];
      expect(
        () => MimcChainLeafSource.parseDepositedLogs(logs),
        throwsA(isA<MimcLeafReconstructionException>()),
      );
    });
  });
}
