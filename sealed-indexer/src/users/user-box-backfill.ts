// One-shot boot backfill: seed the user directory from on-chain `w:` UserState
// boxes, so EVERY existing user is searchable — not just those who emit a
// claimUsername/publishKeys txn AFTER the watcher's skip-to-tip. This is the
// authoritative seed; the event-driven user-watcher keeps it live thereafter.
//
// Needed because (a) the user-watcher jumps to tip with no historical backfill,
// and (b) state migrated via raw box writes (adminPutUser/adminPutName during a
// new-app cutover) emits no events at all. Both are invisible to an event-only
// watcher; the boxes are the source of truth.
//
// UserState wire layout (ARC4 struct, v2 and v3 share the fixed head):
//   ver(1) | unameOff u16(2) | batchCount(1) | batchesOff u16(2)
//   | enc 32 | scan 32 | pqHash 32 | [v3: bioOff u16(2)] | <dynamic tail>
// enc/scan/pqHash sit at fixed offsets 6/38/70 in BOTH versions; the username is
// a DynamicBytes at the offset stored at byte 1. We only need username + enc +
// scan here (pq full key is null — it lives in the KeysPublished event, not the
// box; clients refresh it when the user republishes).

import algosdk from "algosdk";
import type { UserDirectoryStore } from "./user-store";

interface MinimalLogger {
  // Loose to accept a pino Logger (overloaded info/warn) without coupling to it.
  info: (...args: any[]) => void;
  warn: (...args: any[]) => void;
}

function readU16BE(b: Uint8Array, off: number): number {
  return ((b[off] << 8) | b[off + 1]) >>> 0;
}

/** Decode username + enc/scan from a UserState box value. Returns null if the
 *  value is too short to be a valid (≥ v2) UserState. */
export function decodeUserStateBox(
  v: Uint8Array,
): { username: string; enc: Buffer; scan: Buffer } | null {
  // Minimum v2 head = ver(1)+unameOff(2)+batchCount(1)+batchesOff(2)+32+32+32 = 102.
  if (v.length < 102) return null;
  const enc = Buffer.from(v.subarray(6, 38));
  const scan = Buffer.from(v.subarray(38, 70));
  const unameOff = readU16BE(v, 1);
  let username = "";
  if (unameOff + 2 <= v.length) {
    const len = readU16BE(v, unameOff);
    const start = unameOff + 2;
    if (len > 0 && start + len <= v.length) {
      try {
        username = Buffer.from(v.subarray(start, start + len)).toString("utf8");
      } catch {
        username = "";
      }
    }
  }
  return { username, enc, scan };
}

export interface BoxBackfillParams {
  algodUrl: string;
  algodToken: string;
  appId: bigint;
  store: UserDirectoryStore;
  /** observedAt stamp for seeded rows; real events (higher rounds) override. */
  observedAt: number;
  logger: MinimalLogger;
}

/** Enumerate `w:<wallet>` boxes and upsert username + keys into the directory.
 *  Idempotent — safe to run every boot. Errors on individual boxes are logged
 *  and skipped; the function never throws so a backfill failure can't crash boot. */
export async function backfillUsersFromBoxes(
  p: BoxBackfillParams,
): Promise<{ scanned: number; seeded: number }> {
  const algod = new algosdk.Algodv2(p.algodToken, p.algodUrl, "");
  const appId = Number(p.appId);
  let scanned = 0;
  let seeded = 0;

  let resp: { boxes?: Array<{ name: Uint8Array }> };
  try {
    // Box names are cheap (just descriptors); one high-max call covers realistic
    // user counts. If this ever truncates, paginate via the `next` token.
    resp = (await algod.getApplicationBoxes(appId).max(100_000).do()) as {
      boxes?: Array<{ name: Uint8Array }>;
    };
  } catch (e) {
    p.logger.warn({ err: String(e) }, "user box-backfill: getApplicationBoxes failed; skipping");
    return { scanned, seeded };
  }

  const boxes = resp.boxes ?? [];
  for (const bx of boxes) {
    const name = bx.name;
    // w: prefix (0x77 0x3a) + 32-byte address.
    if (name.length !== 34 || name[0] !== 0x77 || name[1] !== 0x3a) continue;
    scanned++;
    const addr = algosdk.encodeAddress(name.subarray(2));
    let value: Uint8Array;
    try {
      const box = (await algod.getApplicationBoxByName(appId, name).do()) as {
        value: Uint8Array;
      };
      value = box.value;
    } catch (e) {
      p.logger.warn({ addr, err: String(e) }, "user box-backfill: box read failed");
      continue;
    }
    const decoded = decodeUserStateBox(value);
    if (!decoded) continue;
    try {
      if (decoded.username.length > 0) {
        p.store.upsertUsername(addr, decoded.username, p.observedAt);
      }
      p.store.upsertKeys(addr, decoded.enc, decoded.scan, null, null, p.observedAt);
      seeded++;
    } catch (e) {
      p.logger.warn({ addr, err: String(e) }, "user box-backfill: upsert failed");
    }
  }

  p.logger.info({ scanned, seeded }, "user box-backfill complete");
  return { scanned, seeded };
}
