// Pure-Dart MiMC over BN254 (Fr), Miyaguchi-Preneel mode.
//
// Mirrors go-algorand's `mimc BN254Mp110` opcode (gnark-crypto
// ecc/bn254/fr/mimc), circuits/mimc_bn254.circom, and the web client's
// mimc-bn254.ts byte-for-byte. Used to compute the deposit leaf + redeem
// nullifier client-side. Any divergence breaks on-chain leaves / proofs — the
// parity test (test/zk/mimc_bn254_test.dart) guards this against the committed
// golden vectors.
//
// Spec: p = BN254 Fr, 110 rounds, S-box x^5, Miyaguchi-Preneel over 32-byte
// big-endian blocks. Round constants in mimc_constants.dart (legacy keccak256
// chain, c[0] = keccak256(keccak256("seed")) mod p). encrypt(m, key=h):
// for i in 0..110 { m = (m + h + c[i])^5 } return m + h. Per block:
// h = encrypt(m_i, h) + h + m_i.

import 'mimc_constants.dart';

/// BN254 scalar field modulus (Fr). Same value as poseidon.dart's frModulus.
final BigInt mimcFrModulus = BigInt.parse(
  '21888242871839275222246405745257275088548364400416034343698204186575808495617',
);

const int _rounds = 110;

BigInt _mod(BigInt x) {
  final BigInt r = x % mimcFrModulus;
  return r.isNegative ? r + mimcFrModulus : r;
}

BigInt _pow5(BigInt a) {
  final BigInt a2 = _mod(a * a);
  final BigInt a4 = _mod(a2 * a2);
  return _mod(a4 * a);
}

BigInt _encrypt(BigInt m, BigInt h) {
  for (int i = 0; i < _rounds; i++) {
    final BigInt t = _mod(_mod(m + h) + mimcRoundConstants[i]);
    m = _pow5(t);
  }
  return _mod(m + h);
}

/// Big-endian 32-byte encoding of a field element (must be < p).
List<int> bigintTo32BE(BigInt x) {
  if (x.isNegative || x >= mimcFrModulus) {
    throw ArgumentError('out of range for Fr: $x');
  }
  final List<int> out = List<int>.filled(32, 0);
  BigInt v = x;
  final BigInt mask = BigInt.from(0xff);
  for (int i = 31; i >= 0; i--) {
    out[i] = (v & mask).toInt();
    v = v >> 8;
  }
  return out;
}

BigInt _be32ToBigint(List<int> bytes) {
  BigInt v = BigInt.zero;
  for (final int b in bytes) {
    v = (v << 8) | BigInt.from(b & 0xff);
  }
  return v;
}

/// Hash a multiple-of-32-byte big-endian input. Throws on a non-canonical block
/// (value >= p) — mirrors the AVM opcode, which REJECTS rather than reduces.
List<int> mimcBN254(List<int> bytes) {
  if (bytes.length % 32 != 0) {
    throw ArgumentError(
      'input length must be a multiple of 32, got ${bytes.length}',
    );
  }
  BigInt h = BigInt.zero;
  for (int off = 0; off < bytes.length; off += 32) {
    final BigInt raw = _be32ToBigint(bytes.sublist(off, off + 32));
    if (raw >= mimcFrModulus) {
      throw ArgumentError(
        'non-canonical block at offset $off: value >= field modulus (AVM rejects)',
      );
    }
    h = _mod(_mod(_encrypt(raw, h) + h) + raw);
  }
  return bigintTo32BE(h);
}

/// mimc over a single 32B field element (== circom MiMCHash(1), the deposit leaf).
BigInt mimc1(BigInt a) => _be32ToBigint(mimcBN254(bigintTo32BE(_mod(a))));

/// mimc over two 32B field elements (== circom MiMCHash(2), tree node / nullifier).
BigInt mimc2(BigInt a, BigInt b) {
  final List<int> buf = <int>[...bigintTo32BE(_mod(a)), ...bigintTo32BE(_mod(b))];
  return _be32ToBigint(mimcBN254(buf));
}
