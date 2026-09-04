// MiMC Tornado tree primitives (SPEC-onchain-mimc-tornado). Derives the deposit
// leaf + redeem nullifier and the 16-level zero ladder, all over the MiMC hash
// so they match the circuit, the AVM opcode, and the web client byte-for-byte.
//
// Membership-path construction from a leaf list lives in the redeem feature
// (F2); this file is the hash-level contract only.

import 'mimc_bn254.dart';

/// NULL_TAG = bytes("SEALED_NULL_V1__") as Fr (redeem.circom line 95). Domain
/// separation so the nullifier can't collide with a leaf. Matches poseidon.dart.
final BigInt mimcNullTag = BigInt.parse('110815058874449983093867477470989876063');

/// On-chain incremental tree height.
const int mimcTreeHeight = 16;

/// leaf = MiMCHash(preimage). Submitted on-chain as the deposit leaf.
BigInt mimcLeafFromPreimage(BigInt preimage) => mimc1(preimage);

/// nullifier = MiMCHash(preimage, NULL_TAG). Public signal; double-spend guard.
BigInt mimcNullifierFromPreimage(BigInt preimage) => mimc2(preimage, mimcNullTag);

/// Zero ladder: zeros[0] = 0, zeros[k+1] = mimc(zeros[k] || zeros[k]).
/// zeros[height] is the empty-tree root. Computed once.
final List<BigInt> mimcZeros = _buildZeros();

List<BigInt> _buildZeros() {
  final List<BigInt> z = <BigInt>[BigInt.zero];
  for (int i = 0; i < mimcTreeHeight; i++) {
    z.add(mimc2(z[i], z[i]));
  }
  return z;
}
