import 'dart:typed_data';

import 'package:sealed_app/infra/network/mimc_leaves.dart';

/// Rebuilds the MiMC leaf set directly from chain — the indexer-independent
/// fallback for redeem when `GET /mimc/leaves` is unavailable.
///
/// Source of truth: each on-chain `deposit(byte[32])` app call emits an ARC28
/// `Deposited(byte[32],uint64,byte[32])` event log — the SAME event the
/// server's `deposit-watcher.ts` ingests. Layout (76 bytes):
///
///   prefix(4) = 0xd817d55a | leaf(32) | leafIndex(8, uint64 BE) | root(32)
///
/// The parser is pure + total over a list of raw log byte-arrays, so it is
/// fully unit-testable with crafted fixtures (no network). The rebuilt tree's
/// root is verified against the on-chain recent-roots ring before proving
/// (see `_tryRedeemViaMimc`), so a wrong reconstruction fails STALE_ROOT
/// (retryable) rather than producing a bad proof.
class MimcChainLeafSource {
  MimcChainLeafSource._();

  /// ARC28 event prefix = sha512/256("Deposited(byte[32],uint64,byte[32])")[0..4].
  static const List<int> depositedEventPrefix = [0xd8, 0x17, 0xd5, 0x5a];

  /// 4 (prefix) + 32 (leaf) + 8 (leafIndex) + 32 (root).
  static const int depositedLogLen = 76;

  /// Parse `Deposited` event logs into an ordered [MimcLeavesResponse].
  ///
  /// Filters to well-formed Deposited logs, orders by leaf index, and asserts a
  /// dense `0..n-1` index range (no gaps / duplicates with conflicting leaves).
  /// Throws [MimcLeafReconstructionException] on a gap or a duplicate index that
  /// disagrees — never returns a silently-wrong tree.
  static MimcLeavesResponse parseDepositedLogs(Iterable<Uint8List> logs) {
    final byIndex = <int, MimcLeafEntry>{};

    for (final log in logs) {
      if (log.length != depositedLogLen) continue;
      var prefixOk = true;
      for (var i = 0; i < 4; i++) {
        if (log[i] != depositedEventPrefix[i]) {
          prefixOk = false;
          break;
        }
      }
      if (!prefixOk) continue;

      final leafHex = _hex(log, 4, 36);
      final leafIndex = _readUint64BE(log, 36);
      final rootHex = _hex(log, 44, 76);

      final existing = byIndex[leafIndex];
      if (existing != null) {
        if (existing.leafHex != leafHex) {
          throw MimcLeafReconstructionException(
            'duplicate leaf index $leafIndex with conflicting leaves',
          );
        }
        continue; // identical duplicate — harmless
      }
      byIndex[leafIndex] = MimcLeafEntry(
        index: leafIndex,
        leafHex: leafHex,
        rootHex: rootHex,
        round: 0, // not carried in the log; unused by the path builder
      );
    }

    final count = byIndex.length;
    final leaves = <MimcLeafEntry>[];
    for (var i = 0; i < count; i++) {
      final entry = byIndex[i];
      if (entry == null) {
        throw MimcLeafReconstructionException(
          'leaf index gap at $i (have $count leaves) — incomplete deposit set',
        );
      }
      leaves.add(entry);
    }

    return MimcLeavesResponse(
      leafCount: count,
      latestIndex: count == 0 ? -1 : count - 1,
      latestRootHex: count == 0 ? null : leaves.last.rootHex,
      leaves: leaves,
    );
  }

  static String _hex(Uint8List buf, int start, int end) {
    final sb = StringBuffer();
    for (var i = start; i < end; i++) {
      sb.write(buf[i].toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static int _readUint64BE(Uint8List buf, int offset) {
    var value = 0;
    for (var i = 0; i < 8; i++) {
      value = value * 256 + buf[offset + i];
    }
    return value;
  }
}

/// Thrown when the on-chain deposit log set can't form a valid dense tree.
class MimcLeafReconstructionException implements Exception {
  MimcLeafReconstructionException(this.message);
  final String message;
  @override
  String toString() => 'MimcLeafReconstructionException: $message';
}
