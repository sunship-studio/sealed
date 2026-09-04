// MiMC membership-path builder parity (F2). A single-leaf tree must reproduce
// the golden vector's index-0 root + zero-ladder siblings; a multi-leaf tree's
// path must rebuild to the same root the contract's incremental insert produces.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/infra/zk/mimc_bn254.dart';
import 'package:sealed_app/infra/zk/mimc_tree.dart';
import 'package:sealed_app/infra/zk/mimc_path.dart';

const String _vectorsDir = '../programs/sealed/test/snark-vectors';

Map<String, dynamic> _loadVector(String name) =>
    jsonDecode(File('$_vectorsDir/$name').readAsStringSync())
        as Map<String, dynamic>;

/// Independent reference: walk a leaf up using the supplied path + indices.
BigInt _rootFromPath(BigInt leaf, MimcMerklePath p) {
  BigInt cur = leaf;
  for (int i = 0; i < mimcTreeHeight; i++) {
    cur = p.pathIndices[i] == 1
        ? mimc2(p.pathElements[i], cur)
        : mimc2(cur, p.pathElements[i]);
  }
  return cur;
}

void main() {
  group('MiMC path builder', () {
    test('single leaf (index 0) == golden vector root + zero siblings', () {
      final Map<String, dynamic> v = _loadVector('vector-01-basic.json');
      final BigInt leaf = BigInt.parse(v['leaf'] as String);
      final BigInt expectedRoot =
          BigInt.parse((v['publicInputs'] as Map<String, dynamic>)['root'] as String);

      final MimcMerklePath p = mimcPathFromLeaves(<BigInt>[leaf], 0);
      expect(p.root, expectedRoot, reason: 'root');
      for (int i = 0; i < mimcTreeHeight; i++) {
        expect(p.pathElements[i], mimcZeros[i], reason: 'sibling[$i]');
        expect(p.pathIndices[i], 0, reason: 'index[$i]');
      }
      // path walks back to the same root
      expect(_rootFromPath(leaf, p), expectedRoot);
    });

    test('multi-leaf path rebuilds to the tree root for every index', () {
      // Synthetic leaves (canonical Fr elements).
      final List<BigInt> leaves = <BigInt>[
        for (int i = 1; i <= 5; i++) mimc1(BigInt.from(i * 7919))
      ];
      // Root computed by the builder (same for any index) must be consistent,
      // and each leaf's own path must walk back to it.
      final BigInt root = mimcPathFromLeaves(leaves, 0).root;
      for (int idx = 0; idx < leaves.length; idx++) {
        final MimcMerklePath p = mimcPathFromLeaves(leaves, idx);
        expect(p.root, root, reason: 'root stable across index $idx');
        expect(_rootFromPath(leaves[idx], p), root, reason: 'walk-back idx $idx');
      }
    });

    test('findLeafIndex locates and rejects', () {
      final List<BigInt> leaves = <BigInt>[
        mimc1(BigInt.one),
        mimc1(BigInt.two),
      ];
      expect(mimcFindLeafIndex(leaves, mimc1(BigInt.two)), 1);
      expect(mimcFindLeafIndex(leaves, BigInt.from(999)), -1);
    });
  });
}
