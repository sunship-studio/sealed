/**
 * Express routers for the user directory.
 *
 * Both are mounted in app.ts when opts.userDirectory is present, and both read
 * from the same UserDirectoryStore that user-watcher populates from
 * claimUsername / publishKeys / setBio txns:
 *
 *   GET /user/:wallet/pq-pubkey      — fetch ML-KEM-512 public key + on-chain hash.
 *   GET /username/search?q=&limit=   — fuzzy username search, ranked hits.
 *   GET /username/:name/available    — availability + username-grammar validation.
 */
import { Router, Request, Response } from 'express';
import { createHash } from 'crypto';
import { z } from 'zod';
import type { UserDirectoryStore } from './user-store';

// 58-char Algorand base32 address (A-Z, 2-7)
const algoAddrSchema = z.string().regex(/^[A-Z2-7]{58}$/, 'must be 58-char Algorand base32 address');

// Username grammar matches the contract: 3..20 chars, lowercase alnum + underscore,
// no leading/trailing underscore (leading digit allowed).
const usernameSchema = z
  .string()
  .regex(/^[a-z0-9][a-z0-9_]*[a-z0-9]$/, 'must match username grammar')
  .min(3)
  .max(20);

export function createUserRoutes(store: UserDirectoryStore): Router {
  const r = Router();

  /**
   * GET /:wallet/pq-pubkey
   *
   * Returns:
   *   200  { pqPubkey: base64, pqPubkeyHash: hex(sha256), publishedAtRound: number }
   *   400  { error: 'Invalid wallet address' }
   *   404  { error: 'NOT_PUBLISHED' }   — no row, or row with pq_pubkey IS NULL
   */
  r.get('/:wallet/pq-pubkey', (req: Request, res: Response) => {
    const parsed = algoAddrSchema.safeParse(req.params.wallet);
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid wallet address' });
    }

    const entry = store.byOwner(parsed.data);
    if (!entry || !entry.pqPubkey) {
      return res.status(404).json({ error: 'NOT_PUBLISHED' });
    }

    const pqPubkeyHash = createHash('sha256').update(entry.pqPubkey).digest('hex');

    return res.json({
      pqPubkey: entry.pqPubkey.toString('base64'),
      pqPubkeyHash,
      publishedAtRound: entry.pqPublishedRound ?? 0,
    });
  });

  return r;
}

export function createUsernameRoutes(store: UserDirectoryStore): Router {
  const r = Router();

  /**
   * GET /search?q=<query>&limit=<n>
   *
   * 200 { query, count, results: [{ username, wallet, bio }] }
   * (bio is display-only payload — search matches usernames, never bios)
   * 400 on missing/invalid query
   */
  r.get('/search', (req: Request, res: Response) => {
    const rawQ = (req.query.q as string | undefined)?.trim();
    if (!rawQ) {
      return res.status(400).json({ error: 'q query param required' });
    }
    const limit = Math.min(50, Math.max(1, Number(req.query.limit ?? 20) | 0));

    const hits = store.search(rawQ, limit);
    const results = hits
      .filter((h) => h.username !== null)
      .map((h) => ({ username: h.username, wallet: h.ownerPubkey, bio: h.bio }));

    return res.json({ query: rawQ, count: results.length, results });
  });

  /**
   * GET /:name/available
   *
   * 200 { available: boolean }
   * 400 on invalid grammar
   */
  r.get('/:name/available', (req: Request, res: Response) => {
    const parsed = usernameSchema.safeParse(req.params.name.toLowerCase());
    if (!parsed.success) {
      return res.status(400).json({ error: 'Invalid username format' });
    }
    // Exact search on the store. Trigram path may rank exact matches first;
    // grab the top result and check equality.
    const hits = store.search(parsed.data, 5);
    const taken = hits.some(
      (h) => h.username && h.username.toLowerCase() === parsed.data,
    );
    return res.json({ available: !taken });
  });

  return r;
}
