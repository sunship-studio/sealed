/**
 * MiMC Tornado leaf-cache tests (SPEC-onchain-mimc-tornado):
 *
 *   1. deposit ingest path: fake on-chain `deposit` txn (with its Deposited
 *      ARC28 event log) → deposit-watcher → leaf store.
 *   2. event-log parsing (selector + tuple offsets) + arg/event cross-check.
 *   3. GET /mimc/leaves + /mimc/state serve the ordered set, sinceIndex tail.
 *
 * Fake-subscriber driven (no algod), matching the roots test harness.
 */
import express from 'express';
import request from 'supertest';
import { mkdtempSync, rmSync } from 'fs';
import { join } from 'path';
import { tmpdir } from 'os';
import { createMimcLeafStore } from '../src/mimc/mimc-leaf-store';
import {
  createDepositWatcher,
  DEPOSIT_SELECTOR,
  DEPOSITED_EVENT_PREFIX,
  parseDepositedLog,
} from '../src/mimc/deposit-watcher';
import { createMimcRoutes } from '../src/mimc/mimc-routes';
import type { CursorStore } from '../src/notifications/cursor-store';
import type {
  SubscriberFactoryConfig,
  SubscriberLike,
  SubscribedTxn,
} from '../src/chain/chain-subscription';

const APP_ID = 51_863n;

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function silentLogger(): any {
  const fn = jest.fn();
  return { info: fn, debug: fn, warn: fn, error: fn, fatal: fn, trace: fn, child: () => silentLogger() };
}

function inMemoryCursor(): CursorStore {
  let value: bigint | null = null;
  return {
    getRound: () => value,
    setRound: (r) => { value = r; },
    reset: () => { value = null; },
    close: () => {},
  };
}

function uint64BE(n: number): Buffer {
  const buf = Buffer.alloc(8);
  buf.writeUInt32BE(Math.floor(n / 0x1_0000_0000), 0);
  buf.writeUInt32BE(n >>> 0, 4);
  return buf;
}

/** Build the 76-byte Deposited ARC28 event log: prefix||leaf||index||root. */
function depositedLog(leafHex: string, index: number, rootHex: string): Uint8Array {
  return new Uint8Array(
    Buffer.concat([
      DEPOSITED_EVENT_PREFIX,
      Buffer.from(leafHex, 'hex'),
      uint64BE(index),
      Buffer.from(rootHex, 'hex'),
    ]),
  );
}

function makeDepositTxn(opts: {
  leafHex: string;
  index: number;
  rootHex: string;
  confirmedRound: bigint;
  id?: string;
  logLeafHex?: string; // override event leaf to force a mismatch
}): SubscribedTxn {
  return {
    id: opts.id ?? `TX${opts.leafHex.slice(0, 6)}`,
    sender: 'BUYERWALLET1234567890123456789012345678901234567890123456',
    confirmedRound: opts.confirmedRound,
    roundTime: 1_700_000_000,
    applicationTransaction: {
      applicationId: APP_ID,
      applicationArgs: [
        new Uint8Array(DEPOSIT_SELECTOR),
        new Uint8Array(Buffer.from(opts.leafHex, 'hex')),
      ],
    },
    logs: [depositedLog(opts.logLeafHex ?? opts.leafHex, opts.index, opts.rootHex)],
  };
}

function makeFakeSubscriber() {
  const handlers = new Map<string, (t: SubscribedTxn) => void | Promise<void>>();
  const sub: SubscriberLike = {
    on: (name, h) => { handlers.set(name, h); },
    onError: () => {},
    start: () => {},
    stop: async () => {},
  };
  return {
    sub,
    async fire(filterName: string, txn: SubscribedTxn) {
      const h = handlers.get(filterName);
      if (!h) throw new Error(`no handler for ${filterName}`);
      await h(txn);
    },
  };
}

const LEAF0 = '11'.repeat(32);
const ROOT0 = 'a1'.repeat(32);
const LEAF1 = '22'.repeat(32);
const ROOT1 = 'b2'.repeat(32);

describe('mimc: deposit ingest + leaf API', () => {
  let dir: string;
  let dbPath: string;

  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), 'mimc-test-'));
    dbPath = join(dir, 'indexer.db');
  });
  afterEach(() => rmSync(dir, { recursive: true, force: true }));

  it('parseDepositedLog decodes prefix + tuple offsets', () => {
    const ev = parseDepositedLog([depositedLog(LEAF0, 7, ROOT0)]);
    expect(ev).toEqual({ leaf: LEAF0, leafIndex: 7, root: ROOT0 });
    // wrong-length / wrong-prefix logs are ignored.
    expect(parseDepositedLog([new Uint8Array(10)])).toBeNull();
    expect(parseDepositedLog(undefined)).toBeNull();
  });

  it('ingests deposits in order and serves them via the leaf API', async () => {
    const store = createMimcLeafStore(dbPath);
    const fake = makeFakeSubscriber();
    const watcher = createDepositWatcher({
      algodUrl: 'http://unused',
      sealedAppId: APP_ID,
      cursor: inMemoryCursor(),
      store,
      logger: silentLogger(),
      subscriberFactory: (_cfg: SubscriberFactoryConfig) => fake.sub,
    });
    await watcher.start();

    await fake.fire('deposit-calls', makeDepositTxn({ leafHex: LEAF0, index: 0, rootHex: ROOT0, confirmedRound: 1000n }));
    await fake.fire('deposit-calls', makeDepositTxn({ leafHex: LEAF1, index: 1, rootHex: ROOT1, confirmedRound: 1010n }));

    expect(store.state()).toEqual({ leafCount: 2, latestIndex: 1, latestRoot: ROOT1 });
    expect(store.hasRoot(ROOT0)).toBe(true);
    expect(store.hasRoot('cc'.repeat(32))).toBe(false);

    const app = express().use('/mimc', createMimcRoutes({ store, logger: silentLogger() }));

    const all = await request(app).get('/mimc/leaves');
    expect(all.status).toBe(200);
    expect(all.body.leafCount).toBe(2);
    expect(all.body.leaves).toEqual([
      { index: 0, leaf: LEAF0, root: ROOT0, round: 1000 },
      { index: 1, leaf: LEAF1, root: ROOT1, round: 1010 },
    ]);

    const tail = await request(app).get('/mimc/leaves?sinceIndex=1');
    expect(tail.body.leaves).toEqual([{ index: 1, leaf: LEAF1, root: ROOT1, round: 1010 }]);

    const state = await request(app).get('/mimc/state');
    expect(state.body).toEqual({ leafCount: 2, latestIndex: 1, latestRoot: ROOT1 });
  });

  it('drops a deposit whose appcall arg leaf disagrees with the event leaf', async () => {
    const store = createMimcLeafStore(dbPath);
    const fake = makeFakeSubscriber();
    const watcher = createDepositWatcher({
      algodUrl: 'http://unused',
      sealedAppId: APP_ID,
      cursor: inMemoryCursor(),
      store,
      logger: silentLogger(),
      subscriberFactory: (_cfg: SubscriberFactoryConfig) => fake.sub,
    });
    await watcher.start();

    await fake.fire(
      'deposit-calls',
      makeDepositTxn({ leafHex: LEAF0, index: 0, rootHex: ROOT0, confirmedRound: 1000n, logLeafHex: LEAF1 }),
    );
    expect(store.count()).toBe(0);
  });

  it('is idempotent on replay of the same leaf index', async () => {
    const store = createMimcLeafStore(dbPath);
    const fake = makeFakeSubscriber();
    const watcher = createDepositWatcher({
      algodUrl: 'http://unused',
      sealedAppId: APP_ID,
      cursor: inMemoryCursor(),
      store,
      logger: silentLogger(),
      subscriberFactory: (_cfg: SubscriberFactoryConfig) => fake.sub,
    });
    await watcher.start();

    const txn = makeDepositTxn({ leafHex: LEAF0, index: 0, rootHex: ROOT0, confirmedRound: 1000n });
    await fake.fire('deposit-calls', txn);
    await fake.fire('deposit-calls', txn);
    expect(store.count()).toBe(1);
  });
});
