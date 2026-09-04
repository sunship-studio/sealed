/**
 * Admin helpers for Sealed.
 *
 * Wraps `withdrawTreasury(uint64,address)void` and `setTreasury(address)void`.
 *
 * `withdrawTreasury` issues an inner-pay from the contract account; caller
 * fee-pools both txns (own fee + inner-txn fee).
 *
 * `setTreasury` rotates the `treasuryAddress` global; creator-only.
 */

import { AlgorandClient } from "@algorandfoundation/algokit-utils";
import { AlgoAmount } from "@algorandfoundation/algokit-utils/types/amount";
import algosdk from "algosdk";
import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ARC56_PATH = resolve(__dirname, "../../out/Sealed.arc56.json");

export interface WithdrawTreasuryParams {
  algorand: AlgorandClient;
  appId: bigint;
  admin: algosdk.Account;
  amount: bigint;
  receiver: string;
}

export async function withdrawTreasury(
  p: WithdrawTreasuryParams,
): Promise<string> {
  const appSpec = readFileSync(ARC56_PATH, "utf-8");
  p.algorand.setSignerFromAccount(p.admin);
  const client = p.algorand.client.getAppClientById({
    appSpec,
    appId: p.appId,
    defaultSender: p.admin.addr,
  });

  const result = await client.send.call({
    method: "withdrawTreasury(uint64,address)void",
    args: [p.amount, p.receiver],
    sender: p.admin.addr,
    // Own fee + inner-pay fee.
    staticFee: AlgoAmount.MicroAlgo(2000n),
  });
  return result.txIds[0];
}

export interface SetTreasuryParams {
  algorand: AlgorandClient;
  appId: bigint;
  creator: algosdk.Account;
  newEscrow: string;
}

export async function setTreasury(p: SetTreasuryParams): Promise<string> {
  const appSpec = readFileSync(ARC56_PATH, "utf-8");
  p.algorand.setSignerFromAccount(p.creator);
  const client = p.algorand.client.getAppClientById({
    appSpec,
    appId: p.appId,
    defaultSender: p.creator.addr,
  });

  const result = await client.send.call({
    method: "setTreasury(address)void",
    args: [p.newEscrow],
    sender: p.creator.addr,
    staticFee: AlgoAmount.MicroAlgo(1000n),
  });
  return result.txIds[0];
}

// --- State-migration admin surface (new-app cutover, one-shot) --------------

function adminClient(algorand: AlgorandClient, appId: bigint, admin: algosdk.Account) {
  const appSpec = readFileSync(ARC56_PATH, "utf-8");
  algorand.setSignerFromAccount(admin);
  return algorand.client.getAppClientById({
    appSpec,
    appId,
    defaultSender: admin.addr,
  });
}

function concatBytes(prefix: string, suffix: Uint8Array): Uint8Array {
  const p = new TextEncoder().encode(prefix);
  const out = new Uint8Array(p.length + suffix.length);
  out.set(p, 0);
  out.set(suffix, p.length);
  return out;
}

export interface AdminPutUserParams {
  algorand: AlgorandClient;
  appId: bigint;
  admin: algosdk.Account;
  /** 32-byte wallet address bytes (the `w:` box key suffix). */
  walletKey: Uint8Array;
  /** Verbatim UserState value bytes copied from the source app. */
  raw: Uint8Array;
}

/**
 * Blind-write a `w:<wallet>` UserState box during migration. Box MBR is paid
 * from the app account; a box reference for `w:<walletKey>` is included so the
 * AVM can create/resize it (one ref per 1024 bytes — UserState is well under).
 */
export async function adminPutUser(p: AdminPutUserParams): Promise<string> {
  const client = adminClient(p.algorand, p.appId, p.admin);
  const name = concatBytes("w:", p.walletKey);
  const refs = Math.max(1, Math.ceil(p.raw.length / 1024));
  const result = await client.send.call({
    method: "adminPutUser(byte[],byte[])void",
    args: [p.walletKey, p.raw],
    sender: p.admin.addr,
    boxReferences: Array.from({ length: refs }, () => ({ appId: p.appId, name })),
    staticFee: AlgoAmount.MicroAlgo(1000n),
  });
  return result.txIds[0];
}

export interface AdminPutNameParams {
  algorand: AlgorandClient;
  appId: bigint;
  admin: algosdk.Account;
  /** 32-byte sha256(username) — the `n:` box key suffix copied from source. */
  nameKey: Uint8Array;
  /** Owner wallet address (the box value). */
  owner: string;
}

/** Recreate an `n:<sha256(username)>` → owner reverse-index box during migration. */
export async function adminPutName(p: AdminPutNameParams): Promise<string> {
  const client = adminClient(p.algorand, p.appId, p.admin);
  const name = concatBytes("n:", p.nameKey);
  const result = await client.send.call({
    method: "adminPutName(byte[],address)void",
    args: [p.nameKey, p.owner],
    sender: p.admin.addr,
    boxReferences: [{ appId: p.appId, name }],
    staticFee: AlgoAmount.MicroAlgo(1000n),
  });
  return result.txIds[0];
}

export interface CloseMigrationParams {
  algorand: AlgorandClient;
  appId: bigint;
  admin: algosdk.Account;
}

/** One-shot: permanently close the migration window. */
export async function closeMigration(p: CloseMigrationParams): Promise<string> {
  const client = adminClient(p.algorand, p.appId, p.admin);
  const result = await client.send.call({
    method: "closeMigration()void",
    args: [],
    sender: p.admin.addr,
    staticFee: AlgoAmount.MicroAlgo(1000n),
  });
  return result.txIds[0];
}
