/**
 * On-chain `deposit` watcher (SPEC-onchain-mimc-tornado).
 *
 * Subscribes to `deposit(byte[32])void` calls on the unified Sealed app and
 * ingests the authoritative `Deposited(byte[32],uint64,byte[32])` ARC28 event
 * (leaf, leafIndex, post-insert root) into the MiMC leaf store. The leaf API
 * then serves the ordered set so a redeeming client rebuilds its membership
 * path off-chain (verified against the on-chain root — trustless accelerator).
 *
 * Its own cursor row keeps a deposit-only backfill rewind from replaying
 * unrelated message-event push notifications.
 *
 * Logging discipline: counts + rounds + truncated leaf/root prefixes only — a
 * full leaf or root is public chain data, but we keep logs terse and
 * non-correlatable by default.
 */

import type { Logger } from 'pino';
import type { CursorStore } from '../notifications/cursor-store';
import type { MimcLeafStore } from './mimc-leaf-store';
import {
  createChainSubscription,
  type AbiCallSchema,
  type ChainSubscription,
  type DecodedAbiCall,
  type SubscribedTxn,
} from '../chain/chain-subscription';

// Selector = sha512/256("deposit(byte[32])void")[0..4] = 0xc7d12872.
const DEPOSIT_SELECTOR = Buffer.from([0xc7, 0xd1, 0x28, 0x72]);
const DEPOSIT_METHOD = 'deposit(byte[32])void';

// ARC28 event prefix = sha512/256("Deposited(byte[32],uint64,byte[32])")[0..4].
const DEPOSITED_EVENT_PREFIX = Buffer.from([0xd8, 0x17, 0xd5, 0x5a]);
// 4 (prefix) + 32 (leaf) + 8 (leafIndex uint64) + 32 (root).
const DEPOSITED_LOG_LEN = 76;

const DEPOSIT_SCHEMA = {
  selector: DEPOSIT_SELECTOR,
  args: {
    leaf: { kind: 'fixedBytes' as const, len: 32 },
  },
  requireSenderLog: false,
} satisfies AbiCallSchema<{ leaf: { kind: 'fixedBytes'; len: number } }>;

export interface DepositWatcherOptions {
  readonly algodUrl: string;
  readonly algodToken?: string;
  readonly sealedAppId: bigint;
  readonly cursor: CursorStore;
  readonly store: MimcLeafStore;
  readonly startRound?: bigint;
  readonly logger: Logger;
  /** Test seam — same shape as chain-subscription. */
  readonly subscriberFactory?: Parameters<typeof createChainSubscription>[0]['subscriberFactory'];
}

export type DepositWatcher = ChainSubscription;

function bytesToHex(b: Uint8Array): string {
  return Buffer.from(b).toString('hex');
}

function readUint64BE(b: Uint8Array): number {
  const buf = Buffer.from(b);
  const hi = buf.readUInt32BE(0);
  const lo = buf.readUInt32BE(4);
  return hi * 0x1_0000_0000 + lo;
}

/** Decode the Deposited ARC28 event from a txn's logs. Returns null if absent
 *  or malformed (a deposit always emits exactly one). */
interface DepositedEvent {
  leaf: string;
  leafIndex: number;
  root: string;
}
function parseDepositedLog(
  logs: ReadonlyArray<Uint8Array | string> | undefined,
): DepositedEvent | null {
  if (!logs) return null;
  for (const entry of logs) {
    const buf =
      typeof entry === 'string' ? Buffer.from(entry, 'base64') : Buffer.from(entry);
    if (buf.length !== DEPOSITED_LOG_LEN) continue;
    if (!buf.subarray(0, 4).equals(DEPOSITED_EVENT_PREFIX)) continue;
    return {
      leaf: bytesToHex(buf.subarray(4, 36)),
      leafIndex: readUint64BE(buf.subarray(36, 44)),
      root: bytesToHex(buf.subarray(44, 76)),
    };
  }
  return null;
}

export function createDepositWatcher(
  opts: DepositWatcherOptions,
): DepositWatcher {
  const { logger, store, sealedAppId, ...rest } = opts;

  const filter = {
    name: 'deposit-calls',
    methodSignature: DEPOSIT_METHOD,
    schema: DEPOSIT_SCHEMA,
    onDecoded: (
      decoded: DecodedAbiCall<typeof DEPOSIT_SCHEMA.args>,
      txn: SubscribedTxn,
    ) => {
      const round = Number(decoded.confirmedRound ?? 0n);
      const ev = parseDepositedLog(txn.logs);
      if (!ev) {
        logger.warn(
          { txId: txn.id, round },
          'deposit-watcher: deposit txn missing/malformed Deposited event log',
        );
        return;
      }
      // Cross-check the appcall arg against the event leaf — they must agree.
      const argLeaf = bytesToHex(decoded.args.leaf);
      if (argLeaf !== ev.leaf) {
        logger.warn(
          { txId: txn.id, argLeafPrefix: argLeaf.slice(0, 8), evLeafPrefix: ev.leaf.slice(0, 8) },
          'deposit-watcher: arg leaf disagrees with event leaf — dropping',
        );
        return;
      }
      try {
        store.appendLeaf({
          index: ev.leafIndex,
          leaf: ev.leaf,
          root: ev.root,
          round,
        });
      } catch (err) {
        logger.error(
          { err, leafIndex: ev.leafIndex, txId: txn.id },
          'deposit-watcher: failed to persist leaf',
        );
        return;
      }
      logger.info(
        {
          leafIndex: ev.leafIndex,
          leafPrefix: ev.leaf.slice(0, 8),
          rootPrefix: ev.root.slice(0, 8),
          round,
        },
        'deposit-watcher: ingested deposit',
      );
    },
  };

  const sub: ChainSubscription = createChainSubscription({
    algodUrl: rest.algodUrl,
    algodToken: rest.algodToken,
    appId: sealedAppId,
    cursor: rest.cursor,
    startRound: rest.startRound,
    logger,
    filters: [filter],
    subscriberFactory: opts.subscriberFactory,
  });

  return sub;
}

export const DEPOSIT_METHOD_SIGNATURE = DEPOSIT_METHOD;
export { DEPOSIT_SELECTOR, DEPOSIT_SCHEMA, DEPOSITED_EVENT_PREFIX, parseDepositedLog };
