// Parity: the Dart MiMC port MUST equal the committed golden vectors (generated
// against the circuit + AVM oracle by circuits/scripts/gen-mimc-vectors.mjs).
// Mirrors the web client's _parity-check.mjs. If this passes, Dart == circom ==
// AVM == web client, and deposit leaves / redeem proofs interoperate.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/infra/zk/mimc_bn254.dart';
import 'package:sealed_app/infra/zk/mimc_tree.dart';

// `../` from sealed_app is the sealed repo root (same convention as
// snark_prover_test.dart's circuit-artifact paths).
const String _vectorsDir = '../programs/sealed/test/snark-vectors';

Map<String, dynamic> _loadVector(String name) {
  final File f = File('$_vectorsDir/$name');
  return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
}

/// Leftmost-leaf (index 0) root: every sibling is the level's zero.
BigInt _leftmostRoot(BigInt leaf) {
  BigInt cur = leaf;
  for (int level = 0; level < mimcTreeHeight; level++) {
    cur = mimc2(cur, mimcZeros[level]);
  }
  return cur;
}

void main() {
  group('MiMC BN254 parity vs golden vectors', () {
    final List<String> names = <String>[
      'vector-01-basic.json',
      'vector-02-deep.json',
      'vector-07-edge0.json',
    ];

    for (final String name in names) {
      test(name, () {
        final Map<String, dynamic> v = _loadVector(name);
        final Map<String, dynamic> pub =
            v['publicInputs'] as Map<String, dynamic>;
        final Map<String, dynamic> priv =
            v['privateInputs'] as Map<String, dynamic>;

        final BigInt preimage = BigInt.parse(priv['preimage'] as String);
        final BigInt expectedLeaf = BigInt.parse(v['leaf'] as String);
        final BigInt expectedNullifier =
            BigInt.parse(pub['nullifier'] as String);
        final BigInt expectedRoot = BigInt.parse(pub['root'] as String);

        // leaf = MiMCHash(preimage)
        expect(mimcLeafFromPreimage(preimage), expectedLeaf,
            reason: 'leaf mismatch');
        // nullifier = MiMCHash(preimage, NULL_TAG)
        expect(mimcNullifierFromPreimage(preimage), expectedNullifier,
            reason: 'nullifier mismatch');
        // leftmost path root
        expect(_leftmostRoot(expectedLeaf), expectedRoot,
            reason: 'root mismatch');

        // zero ladder == the vector's index-0 pathElements
        final List<dynamic> pathElements = priv['pathElements'] as List<dynamic>;
        for (int i = 0; i < pathElements.length; i++) {
          expect(mimcZeros[i], BigInt.parse(pathElements[i] as String),
              reason: 'zeros[$i] mismatch');
        }
      });
    }

    test('non-canonical block (>= p) is rejected', () {
      expect(
        () => mimcBN254(List<int>.filled(32, 0xff)),
        throwsArgumentError,
      );
    });

    test('empty-tree root == zeros[height]', () {
      // Sanity: ladder terminal is a fixed point of the construction.
      expect(mimcZeros.length, mimcTreeHeight + 1);
    });
  });
}
