// F3.2 + O1: the code->preimage contract matches the web client, and the MiMC
// witness builder reproduces the golden vector's circuit input.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/features/wallet/credits_service.dart';
import 'package:sealed_app/infra/zk/mimc_bn254.dart';
import 'package:sealed_app/infra/zk/mimc_path.dart';
import 'package:sealed_app/infra/zk/poseidon.dart' show bytesToFr;
import 'package:sealed_app/infra/zk/mimc_redeem_witness.dart';

const String _vectorsDir = '../programs/sealed/test/snark-vectors';

Map<String, dynamic> _loadVector(String name) =>
    jsonDecode(File('$_vectorsDir/$name').readAsStringSync())
        as Map<String, dynamic>;

List<int> _hexToBytes(String hex) {
  final List<int> out = <int>[];
  for (int i = 0; i < hex.length; i += 2) {
    out.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return out;
}

void main() {
  test('O1: app preimage matches the web client (cross-client vector)', () {
    // Web tornado-core.ts computed this for code "23456789ABCDEFGH":
    //   preimage = BE-bigint(sha256(utf8(normalize(code)))[0..16]) mod p.
    // The app derives the SAME via CreditsService.preimageFromCode (Crockford).
    const code = '23456789ABCDEFGH';
    final appPreimage = bytesToFr(CreditsService.preimageFromCode(code));
    expect(
      appPreimage,
      BigInt.parse('41649179970581365969106553525058846240'),
    );
    // normalize maps confusables + dashes/case, byte-identical to web.
    final viaMessy = bytesToFr(
      CreditsService.preimageFromCode('2345-6789-abcd-efgh'),
    );
    expect(viaMessy, appPreimage);
  });

  test('witness builder reproduces the golden vector input', () {
    final Map<String, dynamic> v = _loadVector('vector-01-basic.json');
    final Map<String, dynamic> pub = v['publicInputs'] as Map<String, dynamic>;
    final Map<String, dynamic> priv = v['privateInputs'] as Map<String, dynamic>;
    final Map<String, dynamic> meta = v['meta'] as Map<String, dynamic>;

    final BigInt preimage = BigInt.parse(priv['preimage'] as String);
    final BigInt leaf = BigInt.parse(v['leaf'] as String);
    final BigInt denom = BigInt.parse(pub['denomination'] as String);

    // recipient from the vector's seeded sender pubkey.
    final List<int> pubkey = _hexToBytes(meta['senderPubkeyHex'] as String);
    final BigInt recipient = mimcRecipientFromPubkey(pubkey);
    expect(recipient, BigInt.parse(pub['recipient'] as String),
        reason: 'recipient derivation');

    // index-0 path for the single-leaf tree.
    final MimcMerklePath path = mimcPathFromLeaves(<BigInt>[leaf], 0);

    final Map<String, dynamic> input = buildMimcRedeemInput(
      preimage: preimage,
      recipient: recipient,
      denomination: denom,
      path: path,
    );

    expect(input['root'], pub['root']);
    expect(input['nullifier'], pub['nullifier']);
    expect(input['recipient'], pub['recipient']);
    expect(input['denomination'], pub['denomination']);
    expect(input['preimage'], priv['preimage']);
    expect(input['pathElements'], priv['pathElements']);
    expect(input['pathIndices'], priv['pathIndices']);

    // asset keys point at the bundled MiMC artifacts.
    expect(mimcZkeyAssetKey, 'assets/snark/redeem_mimc_dev.zkey');
    expect(mimcWasmAssetKey, 'assets/snark/redeem_mimc.wasm');
  });
}
