// MiMC Tornado membership-path construction (SPEC-onchain-mimc-tornado, F2).
//
// The redeeming client fetches the ordered leaf set from the indexer
// (GET /mimc/leaves), finds its own leaf, and rebuilds the Merkle path here —
// then verifies the resulting root against the on-chain recent-roots ring BEFORE
// proving (trustless: a lying indexer yields a root not in the ring). Mirrors
// the web client's pathFromLeaves (tornado-core.ts).

import 'mimc_bn254.dart';
import 'mimc_tree.dart';

class MimcMerklePath {
  const MimcMerklePath({
    required this.pathElements,
    required this.pathIndices,
    required this.root,
  });

  /// Sibling at each of the 16 levels.
  final List<BigInt> pathElements;

  /// Per level: 0 = current node is the left child, 1 = right child.
  final List<int> pathIndices;

  /// Root produced by walking the path (the tree's current root).
  final BigInt root;
}

/// Index of [leaf] in the ordered list, or -1 if absent (not yet indexed).
int mimcFindLeafIndex(List<BigInt> leaves, BigInt leaf) {
  for (int i = 0; i < leaves.length; i++) {
    if (leaves[i] == leaf) return i;
  }
  return -1;
}

/// Build the membership path for the leaf at [leafIndex] from the full ordered
/// leaf list. Pads each level with the level's zero, hashing with mimc2 exactly
/// as the contract's incremental tree does. The returned root is the CURRENT
/// tree root (after every deposit in [leaves]) — the value to check against the
/// on-chain ring and prove against.
MimcMerklePath mimcPathFromLeaves(List<BigInt> leaves, int leafIndex) {
  if (leafIndex < 0 || leafIndex >= leaves.length) {
    throw ArgumentError('leafIndex $leafIndex out of range (${leaves.length})');
  }
  final List<BigInt> pathElements = <BigInt>[];
  final List<int> pathIndices = <int>[];

  List<BigInt> level = List<BigInt>.of(leaves);
  int idx = leafIndex;

  for (int h = 0; h < mimcTreeHeight; h++) {
    final int isRight = idx & 1;
    final int siblingIdx = isRight == 1 ? idx - 1 : idx + 1;
    final BigInt sibling =
        siblingIdx < level.length ? level[siblingIdx] : mimcZeros[h];
    pathElements.add(sibling);
    pathIndices.add(isRight);

    // Build the next level up.
    final List<BigInt> next = <BigInt>[];
    for (int i = 0; i < level.length; i += 2) {
      final BigInt l = level[i];
      final BigInt r = i + 1 < level.length ? level[i + 1] : mimcZeros[h];
      next.add(mimc2(l, r));
    }
    level = next.isNotEmpty ? next : <BigInt>[mimcZeros[h + 1]];
    idx >>= 1;
  }

  return MimcMerklePath(
    pathElements: pathElements,
    pathIndices: pathIndices,
    root: level[0],
  );
}
