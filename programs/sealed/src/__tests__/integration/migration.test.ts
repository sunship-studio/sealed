/**
 * State-migration admin surface (new-app cutover) — adminPutUser / adminPutName
 * / closeMigration.
 *
 *   (a) admin adminPutUser writes w:<wallet> verbatim → box value == raw
 *   (b) admin adminPutName writes n:<key> → box value == owner address
 *   (c) overwrite of an existing w: box → EXISTS
 *   (d) non-admin adminPutUser → NOT_ADMIN
 *   (e) closeMigration then adminPutUser → MIGRATION_CLOSED
 *
 * The put is a blind raw box write (no UserState parse on put), so arbitrary
 * bytes exercise the mechanics; real UserState validity is covered by the live
 * migration reading actual source-app bytes.
 *
 * Requires `algokit localnet start`. Skips automatically if LocalNet is down.
 */

import { AlgorandClient } from "@algorandfoundation/algokit-utils";
import algosdk from "algosdk";
import { randomBytes } from "node:crypto";
import { beforeAll, describe, expect, it } from "vitest";
import { adminPutName, adminPutUser, closeMigration } from "../../lib/admin.js";
import { deploySealed, type DeployedSealed } from "./_deploy.js";

let algorand: AlgorandClient;
let dispenser: algosdk.Account;
let app: DeployedSealed;
let localNetUp = false;

async function fundAccount(
  funder: algosdk.Account,
  receiver: string,
  amount: bigint,
): Promise<void> {
  const sp = await algorand.client.algod.getTransactionParams().do();
  const txn = algosdk.makePaymentTxnWithSuggestedParamsFromObject({
    sender: funder.addr,
    receiver,
    amount: Number(amount),
    suggestedParams: sp,
  });
  await algosdk.waitForConfirmation(
    algorand.client.algod,
    (await algorand.client.algod.sendRawTransaction(txn.signTxn(funder.sk)).do())
      .txid,
    4,
  );
}

async function boxValue(appId: bigint, name: Uint8Array): Promise<Uint8Array> {
  const res = await algorand.client.algod.getApplicationBoxByName(Number(appId), name).do();
  return res.value;
}

function nameBytes(prefix: string, suffix: Uint8Array): Uint8Array {
  const p = new TextEncoder().encode(prefix);
  const out = new Uint8Array(p.length + suffix.length);
  out.set(p, 0);
  out.set(suffix, p.length);
  return out;
}

beforeAll(async () => {
  try {
    algorand = AlgorandClient.defaultLocalNet();
    await algorand.client.algod.status().do();
    localNetUp = true;
  } catch {
    console.warn("LocalNet not running — skipping migration integration tests.");
    return;
  }
  const d = await algorand.account.localNetDispenser();
  dispenser = d.account ?? (d as unknown as algosdk.Account);
  app = await deploySealed({ algorand, dispenser });
});

describe("migration — adminPutUser / adminPutName / closeMigration", () => {
  it("(a) admin adminPutUser writes w:<wallet> verbatim", async () => {
    if (!localNetUp) return;
    const walletKey = new Uint8Array(randomBytes(32));
    const raw = new Uint8Array(randomBytes(96));
    await adminPutUser({ algorand, appId: app.appId, admin: app.admin, walletKey, raw });
    const v = await boxValue(app.appId, nameBytes("w:", walletKey));
    expect(Buffer.from(v).equals(Buffer.from(raw))).toBe(true);
  });

  it("(b) admin adminPutName writes n:<key> → owner", async () => {
    if (!localNetUp) return;
    const nameKey = new Uint8Array(randomBytes(32));
    const owner = algosdk.generateAccount();
    await adminPutName({
      algorand,
      appId: app.appId,
      admin: app.admin,
      nameKey,
      owner: owner.addr.toString(),
    });
    const v = await boxValue(app.appId, nameBytes("n:", nameKey));
    expect(Buffer.from(v).equals(Buffer.from(algosdk.decodeAddress(owner.addr.toString()).publicKey))).toBe(true);
  });

  it("(c) overwrite existing w: box reverts EXISTS", async () => {
    if (!localNetUp) return;
    const walletKey = new Uint8Array(randomBytes(32));
    await adminPutUser({
      algorand, appId: app.appId, admin: app.admin, walletKey,
      raw: new Uint8Array(randomBytes(40)),
    });
    await expect(
      adminPutUser({
        algorand, appId: app.appId, admin: app.admin, walletKey,
        raw: new Uint8Array(randomBytes(40)),
      }),
    ).rejects.toThrow(/EXISTS|assert failed/);
  });

  it("(d) non-admin adminPutUser reverts NOT_ADMIN", async () => {
    if (!localNetUp) return;
    const imposter = algosdk.generateAccount();
    await fundAccount(dispenser, imposter.addr.toString(), 2_000_000n);
    await expect(
      adminPutUser({
        algorand, appId: app.appId, admin: imposter,
        walletKey: new Uint8Array(randomBytes(32)),
        raw: new Uint8Array(randomBytes(40)),
      }),
    ).rejects.toThrow(/NOT_ADMIN|assert failed/);
  });

  it("(e) closeMigration disables further puts (MIGRATION_CLOSED)", async () => {
    if (!localNetUp) return;
    // Fresh app so prior tests' open window doesn't matter.
    const a = await deploySealed({ algorand, dispenser });
    await closeMigration({ algorand, appId: a.appId, admin: a.admin });
    await expect(
      adminPutUser({
        algorand, appId: a.appId, admin: a.admin,
        walletKey: new Uint8Array(randomBytes(32)),
        raw: new Uint8Array(randomBytes(40)),
      }),
    ).rejects.toThrow(/MIGRATION_CLOSED|assert failed/);
  });
});
