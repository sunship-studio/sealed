// MiMC redeem witness construction (F3.2). Assembles the snarkjs circuit input
// for redeemWithProofMimc, identical in SHAPE to the Poseidon redeem witness
// (credits_service.dart) — only the hashes (MiMC) and the bound assets differ.
// The field order/names must match circuits/redeem.circom.

import 'mimc_path.dart';
import 'mimc_tree.dart';
import 'poseidon.dart' show bytesToFr;

/// Bundled MiMC dev artifacts (TESTNET ONLY until the prod ceremony).
const String mimcZkeyAssetKey = 'assets/snark/redeem_mimc_dev.zkey';
const String mimcWasmAssetKey = 'assets/snark/redeem_mimc.wasm';

/// recipient = bytesToFr(pubkey) mod p, forced non-zero (matches the circuit's
/// non-zero constraint + the web client's recipientFromPubkey).
BigInt mimcRecipientFromPubkey(List<int> pubkey) {
  final BigInt r = bytesToFr(pubkey);
  return r == BigInt.zero ? BigInt.one : r;
}

/// Build the snarkjs witness input for a MiMC redeem proof. Decimal strings,
/// matching gen-mimc-vectors.mjs / the web client's buildRedeemInput.
Map<String, dynamic> buildMimcRedeemInput({
  required BigInt preimage,
  required BigInt recipient,
  required BigInt denomination,
  required MimcMerklePath path,
}) {
  return <String, dynamic>{
    'root': path.root.toString(),
    'nullifier': mimcNullifierFromPreimage(preimage).toString(),
    'recipient': recipient.toString(),
    'denomination': denomination.toString(),
    'preimage': preimage.toString(),
    'pathElements': <String>[for (final BigInt e in path.pathElements) e.toString()],
    'pathIndices': <String>[for (final int i in path.pathIndices) i.toString()],
  };
}
