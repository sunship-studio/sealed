// Group composition tests for `redeemWithProofMimc` (SPEC-onchain-mimc-tornado,
// F4). Exercises the static debugBuildRedeemWithProofMimcGroup seam — same code
// path the live submitter uses, minus algod params + signing. Asserts:
//   • 2-txn group (escrow self-pay txn 0, app-call txn 1)
//   • Escrow self-pay: amt=0, snd==rcv==escrow, fee == 250_000 µAlgo
//   • App-call ABI selector (98 84 e1 91, the 8-arg sig) + 8 ABI args
//   • Box refs: mqr, nb:<nullifier>, w:<wallet>, optional n:<sha256(name)>
//     (NOT r:<rootRef> — that is the Poseidon registry box)
//
// The 8-arg sig publishes the identity keys atomically (encPub/scanPub raw 32B,
// pqPub length-prefixed) — no separate publishKeys credit spend.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as pkg_crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:sealed_app/features/wallet/sealed_chain_client.dart';

Uint8List _bytes(int seed, int len) =>
    Uint8List.fromList(List.generate(len, (i) => (seed + i) & 0xff));

bool _eq(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  group('redeemWithProofMimc — group composition', () {
    final senderPubkey = _bytes(0xA0, 32);
    final escrowPubkey = _bytes(0xE0, 32);
    final rootRef = _bytes(0x10, 32);
    final nullifier = _bytes(0x20, 32);
    final proof = _bytes(0x30, 256);
    final pubInputs = _bytes(0x40, 128);
    final encryptionPubkey = _bytes(0x50, 32);
    final scanPubkey = _bytes(0x60, 32);
    final pqPubkey = _bytes(0x70, 64);
    final genesisHash = _bytes(0x99, 32);

    SealedChainClientDebugGroup build({String? username}) =>
        SealedChainClient.debugBuildRedeemWithProofMimcGroup(
          senderPubkey: senderPubkey,
          escrowPubkey: escrowPubkey,
          sealedAppId: 4242,
          rootRef: rootRef,
          nullifier: nullifier,
          proof: proof,
          pubInputs: pubInputs,
          encryptionPubkey: encryptionPubkey,
          scanPubkey: scanPubkey,
          pqPubkey: pqPubkey,
          username: username,
          firstValid: 100,
          lastValid: 1100,
          genesisId: 'dockernet-v1',
          genesisHash: genesisHash,
        );

    test('2-txn group: escrow self-pay (fee 250k) + app-call (fee 0)', () {
      final out = build();
      expect(out.escrowTxn['type'], 'pay');
      expect(out.escrowTxn['snd'], escrowPubkey);
      expect(out.escrowTxn['rcv'], escrowPubkey);
      expect(out.escrowTxn['amt'], isNull); // zero omitted
      expect(out.escrowTxn['fee'], SealedChainClient.redeemWithProofMimcFeePool);
      expect(out.escrowTxn['fee'], 250000);

      expect(out.appCallTxn['type'], 'appl');
      expect(out.appCallTxn['apid'], 4242);
      expect(out.appCallTxn['fee'], 0);
      expect(out.appCallTxn['snd'], senderPubkey);

      expect(out.escrowTxn['grp'], out.groupId);
      expect(out.appCallTxn['grp'], out.groupId);
    });

    test('ABI selector 98 84 e1 91 + 8 args (keys published atomically)', () {
      expect(
        SealedChainClient.redeemWithProofMimcSelector,
        orderedEquals([0x98, 0x84, 0xe1, 0x91]),
      );
      final apaa = (build().appCallTxn['apaa'] as List).cast<Uint8List>();
      // selector + 8 ABI args: rootRef, nullifier, proof, pubInputs, username,
      // encryptionPubkey, scanPubkey, pqPubkey.
      expect(apaa.length, 9);
      expect(apaa[0], SealedChainClient.redeemWithProofMimcSelector);
      // byte[32] args: raw 32B, no length prefix.
      expect(_eq(apaa[1], rootRef), isTrue);
      expect(_eq(apaa[2], nullifier), isTrue);
      // dynamic byte[] args: 2-byte BE length prefix + payload.
      expect(apaa[3].length, 2 + proof.length);
      expect((apaa[3][0] << 8) | apaa[3][1], proof.length);
      expect(_eq(apaa[3].sublist(2), proof), isTrue);
      expect(apaa[4].length, 2 + pubInputs.length);
      expect(_eq(apaa[4].sublist(2), pubInputs), isTrue);
      expect(apaa[5].length, 2); // empty username
      expect(apaa[5][0], 0);
      expect(apaa[5][1], 0);
      // encryptionPubkey / scanPubkey: raw 32B (like rootRef/nullifier).
      expect(_eq(apaa[6], encryptionPubkey), isTrue);
      expect(_eq(apaa[7], scanPubkey), isTrue);
      // pqPubkey: length-prefixed dynamic bytes.
      expect(apaa[8].length, 2 + pqPubkey.length);
      expect((apaa[8][0] << 8) | apaa[8][1], pqPubkey.length);
      expect(_eq(apaa[8].sublist(2), pqPubkey), isTrue);
    });

    test('boxes: mqr, nb:, w: (3 refs, no n:) without username', () {
      final boxes =
          (build().appCallTxn['apbx'] as List).cast<Map<String, dynamic>>();
      expect(boxes.length, 3);
      final keys = boxes.map((b) => b['n'] as Uint8List).toList();
      // mqr (the recent-roots ring) — fixed name, NOT r:<rootRef>
      expect(keys[0], orderedEquals(utf8.encode('mqr')));
      // nb:<nullifier>
      expect(keys[1].sublist(0, 3), orderedEquals([0x6e, 0x62, 0x3a]));
      expect(_eq(keys[1].sublist(3), nullifier), isTrue);
      // w:<senderPubkey>
      expect(keys[2].sublist(0, 2), orderedEquals([0x77, 0x3a]));
      expect(_eq(keys[2].sublist(2), senderPubkey), isTrue);
    });

    test('with username: adds n:<sha256(name)> (4 refs)', () {
      final boxes = (build(username: 'alice_mimc').appCallTxn['apbx'] as List)
          .cast<Map<String, dynamic>>();
      expect(boxes.length, 4);
      final nameKey = boxes[3]['n'] as Uint8List;
      expect(nameKey.sublist(0, 2), orderedEquals([0x6e, 0x3a])); // n:
      final expected =
          pkg_crypto.sha256.convert(utf8.encode('alice_mimc')).bytes;
      expect(_eq(nameKey.sublist(2), Uint8List.fromList(expected)), isTrue);
    });
  });
}

typedef SealedChainClientDebugGroup = ({
  Map<String, dynamic> escrowTxn,
  Map<String, dynamic> appCallTxn,
  Uint8List groupId,
});
