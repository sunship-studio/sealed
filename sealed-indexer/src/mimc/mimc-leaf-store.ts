/**
 * MiMC Tornado leaf store (SPEC-onchain-mimc-tornado).
 *
 * Append-only mirror of the on-chain incremental Merkle tree's leaves. The
 * deposit-watcher writes one row per `Deposited` event; the leaf API serves the
 * ordered set so a redeeming client can rebuild its membership path WITHOUT
 * scanning the whole chain. The indexer is a trustless accelerator only — it
 * relays public chain data; the client always re-derives the root from the
 * leaves and checks it against the on-chain recent-roots ring, so a lying or
 * stale indexer cannot forge a path or deanonymise anyone.
 *
 *   mimc_leaves(idx PK, leaf, root, round)
 *     - idx   : authoritative on-chain leafIndex (from the event)
 *     - leaf  : 64-char lowercase hex, == MiMCHash(secret)
 *     - root  : 64-char lowercase hex post-insert root (lands in the ring)
 *     - round : Algorand round the deposit confirmed in
 *
 * INSERT OR IGNORE on the idx PK keeps ingestion idempotent under at-least-once
 * chain replay. Roots/leaves are hex for stable ASCII JSON through OHTTP caches.
 */
import Database from 'better-sqlite3';

export interface LeafRecord {
  /** On-chain leaf index (0-based, dense). */
  index: number;
  /** 64-char lowercase hex of the 32-byte leaf. */
  leaf: string;
  /** 64-char lowercase hex of the 32-byte post-insert root. */
  root: string;
  /** Round the deposit confirmed in. */
  round: number;
}

export interface MimcState {
  /** Number of leaves ingested (== next free index if dense). */
  leafCount: number;
  /** Highest ingested index, or -1 if empty. */
  latestIndex: number;
  /** Post-insert root of the latest leaf, or null if empty. */
  latestRoot: string | null;
}

export interface MimcLeafStore {
  appendLeaf(rec: LeafRecord): void;
  listLeaves(sinceIndex?: number): LeafRecord[];
  state(): MimcState;
  /** True if `root` matches any ingested post-insert root. */
  hasRoot(root: string): boolean;
  count(): number;
  close(): void;
}

const DDL = `
  CREATE TABLE IF NOT EXISTS mimc_leaves (
    idx    INTEGER PRIMARY KEY,
    leaf   TEXT NOT NULL,
    root   TEXT NOT NULL,
    round  INTEGER NOT NULL
  );
  CREATE INDEX IF NOT EXISTS idx_mimc_leaves_root ON mimc_leaves(root);
`;

interface Row {
  idx: number;
  leaf: string;
  root: string;
  round: number;
}

const HEX64 = /^[a-f0-9]{64}$/;

function assertHex64(s: string, label: string): void {
  if (!HEX64.test(s)) {
    throw new Error(`mimc-leaf-store: ${label} must be 64-char lowercase hex`);
  }
}

export function createMimcLeafStore(dbPath: string): MimcLeafStore {
  const db = new Database(dbPath);
  db.exec(DDL);

  const insertStmt = db.prepare(
    `INSERT OR IGNORE INTO mimc_leaves (idx, leaf, root, round) VALUES (?, ?, ?, ?)`,
  );
  const listAllStmt = db.prepare(`SELECT * FROM mimc_leaves ORDER BY idx`);
  const listSinceStmt = db.prepare(
    `SELECT * FROM mimc_leaves WHERE idx >= ? ORDER BY idx`,
  );
  const countStmt = db.prepare(`SELECT COUNT(*) AS n FROM mimc_leaves`);
  const latestStmt = db.prepare(
    `SELECT * FROM mimc_leaves ORDER BY idx DESC LIMIT 1`,
  );
  const hasRootStmt = db.prepare(
    `SELECT 1 FROM mimc_leaves WHERE root = ? LIMIT 1`,
  );

  const toRec = (r: Row): LeafRecord => ({
    index: r.idx,
    leaf: r.leaf,
    root: r.root,
    round: r.round,
  });

  return {
    appendLeaf(rec) {
      if (!Number.isInteger(rec.index) || rec.index < 0) {
        throw new Error('mimc-leaf-store: index must be a non-negative integer');
      }
      if (!Number.isInteger(rec.round) || rec.round < 0) {
        throw new Error('mimc-leaf-store: round must be a non-negative integer');
      }
      assertHex64(rec.leaf, 'leaf');
      assertHex64(rec.root, 'root');
      insertStmt.run(rec.index, rec.leaf, rec.root, rec.round);
    },

    listLeaves(sinceIndex) {
      const rows =
        sinceIndex && sinceIndex > 0
          ? (listSinceStmt.all(sinceIndex) as Row[])
          : (listAllStmt.all() as Row[]);
      return rows.map(toRec);
    },

    state() {
      const n = (countStmt.get() as { n: number }).n;
      const latest = latestStmt.get() as Row | undefined;
      return {
        leafCount: n,
        latestIndex: latest ? latest.idx : -1,
        latestRoot: latest ? latest.root : null,
      };
    },

    hasRoot(root) {
      assertHex64(root, 'root');
      return hasRootStmt.get(root) !== undefined;
    },

    count() {
      return (countStmt.get() as { n: number }).n;
    },

    close() {
      db.close();
    },
  };
}
