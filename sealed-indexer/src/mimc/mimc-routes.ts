/**
 * MiMC Tornado leaf API (SPEC-onchain-mimc-tornado).
 *
 *   GET /mimc/state                 — leaf count + latest index/root.
 *   GET /mimc/leaves[?sinceIndex=N] — ordered leaf set (dense by index).
 *
 * A redeeming client fetches the leaves, finds its own leaf (= MiMCHash(secret)),
 * rebuilds the incremental Merkle path locally, and verifies the resulting root
 * against the on-chain recent-roots ring before proving. The indexer never sees
 * a secret, never builds the path, and cannot lie undetected — it only relays
 * public chain data faster than a full-chain rebuild. `sinceIndex` lets a client
 * that already cached a prefix fetch only the tail.
 *
 * OHTTP-friendly like GET /roots: deterministic body (store returns idx-ordered
 * rows), no Vary/cookies, public max-age so relay caches dedupe concurrent
 * fetches into one origin hit.
 */
import { Router, Request, Response } from 'express';
import { z } from 'zod';
import type { Logger } from 'pino';
import type { MimcLeafStore } from './mimc-leaf-store';

const sinceIndexSchema = z.coerce.number().int().nonnegative().optional();

export interface CreateMimcRoutesOptions {
  store: MimcLeafStore;
  logger: Logger;
}

export function createMimcRoutes(opts: CreateMimcRoutesOptions): Router {
  const router = Router();
  const { store, logger } = opts;

  // No Vary, no per-request timestamps — keep responses byte-stable for caches.
  const cacheable = (res: Response) => {
    res.removeHeader('Vary');
    res.set('Cache-Control', 'public, max-age=15');
  };

  // GET /mimc/state
  router.get('/state', (_req: Request, res: Response) => {
    const state = store.state();
    cacheable(res);
    res.json(state);
  });

  // GET /mimc/leaves[?sinceIndex=N]
  router.get('/leaves', (req: Request, res: Response) => {
    const parsed = sinceIndexSchema.safeParse(req.query.sinceIndex);
    if (!parsed.success) {
      res.status(400).json({ error: 'sinceIndex must be a non-negative integer' });
      return;
    }
    const sinceIndex = parsed.data ?? 0;
    const leaves = store.listLeaves(sinceIndex);
    const state = store.state();
    cacheable(res);
    // Deterministic body: leaves are already idx-ordered from the store.
    res.json({
      leafCount: state.leafCount,
      latestIndex: state.latestIndex,
      latestRoot: state.latestRoot,
      sinceIndex,
      leaves: leaves.map((l) => ({
        index: l.index,
        leaf: l.leaf,
        root: l.root,
        round: l.round,
      })),
    });
    logger.debug(
      { sinceIndex, returned: leaves.length, leafCount: state.leafCount },
      'mimc-routes: served leaves',
    );
  });

  return router;
}
