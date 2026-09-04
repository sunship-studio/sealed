import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;

const MAX_MESSAGE_SIZE = 1024;
const MAX_MESSAGE_CHARS = 300;

double topPadding(BuildContext context) {
  final mediaQuery = MediaQuery.of(context);
  return mediaQuery.padding.top;
}

double bottomPadding(BuildContext context) {
  final mediaQuery = MediaQuery.of(context);
  return mediaQuery.padding.bottom;
}

const HORIZONTAL_PADDING = 18.0;

/// Developer debug surface gate. Defaults to [kDebugMode]; force on for a
/// profile/release dev build with `--dart-define=SEALED_DEBUG=true`. MUST stay
/// false in production releases (the kDebugMode default handles that). Gates the
/// Settings → Debug section and every runtime env switch.
const bool SEALED_DEBUG = bool.fromEnvironment(
  'SEALED_DEBUG',
  defaultValue: kDebugMode,
);

// Algorand MainNet (testnet values kept below for revert)
const ALGO_ALGOD_URL = 'https://mainnet-api.algonode.cloud';
const ALGO_ALGOD_TOKEN = ''; // AlgoNode is public, no token
const ALGO_INDEXER_URL = 'https://mainnet-idx.algonode.cloud';
// TESTNET: 'https://testnet-api.algonode.cloud' / 'https://testnet-idx.algonode.cloud'
const ALGO_MIN_BALANCE = 100000; // 0.1 ALGO in microAlgos
const ALGO_TX_FEE = 1000; // 0.001 ALGO min fee

// Active chain selection
const PRIMARY_CHAIN = 'algorand';

const SEALED_APP_ID =
    3615523287; // mainnet MiMC app (supersedes 3604741332; testnet: 765017002, see runtime_env.dart)

// Feature flag: route on-chain actions through SealedMessage AppCall instead
// of plain payment-tx-with-note. Fee is unchanged (0.001 ALGO). When false,
// the legacy payment-tx path is used (kept for migration-window rollback).
const USE_APPCALL_FOR_MESSAGES = true;

// Global wallet address that receives all alias chat transactions.
// This is a service-controlled address funded with minimum balance (0.1 ALGO).
// Set to your deployed global wallet address before going to production.
const ALIAS_GLOBAL_WALLET =
    'PEUKRNEW4PG7ONIZDCUR4PJARNI7PUIXNRNAQUQMI7MOTIYZZXOLNEOYEU';

// HMAC label strings for alias key-exchange tag derivation.
// The inviteSecret is the shared secret; these labels make invite/accept tags
// distinct from each other while keeping notes indistinguishable from regular
// message traffic on-chain.
const ALIAS_INVITE_TAG_LABEL = 'alias-invite-tag-v1';
const ALIAS_ACCEPT_TAG_LABEL = 'alias-accept-tag-v1';

// OHTTP (Oblivious HTTP) — Anonymous RPC routing
// Gateway publishes its HPKE public key config at this URL
const OHTTP_GATEWAY_CONFIG_URL = 'https://ohttp.nodely.io/ohttp-configs';
// Relay forwards encrypted requests without seeing content
const OHTTP_RELAY_URL = 'https://relay.oblivious.network/great-apple-60';
// Target RPC server (gateway proxies to this after decryption)
const OHTTP_TARGET_RPC_URL =
    'https://mainnet-api.4160.nodely.dev'; // testnet: testnet-api.4160.nodely.dev
// Target indexer server reachable through the same OHTTP gateway. Used by
// the OhttpInterceptor to rewrite Algorand public-indexer requests
// (testnet-idx.algonode.cloud) so they flow through the great-apple relay
// alongside algod traffic.
const OHTTP_TARGET_INDEXER_URL =
    'https://mainnet-idx.4160.nodely.dev'; // testnet: testnet-idx.4160.nodely.dev

// Bundled bootstrap config for the Algonode OHTTP channel (algod + Algorand
// indexer RPC). Same privacy rationale as INDEXER_OHTTP_BUNDLED_CONFIG_HEX: a
// plaintext GET to ohttp.nodely.io/ohttp-configs reveals the client IP to the
// Nodely gateway (which OHTTP is supposed to blind). Bundling kills that
// cold-start leak.
//
// CAVEAT — third-party gateway: we do NOT control Nodely's gateway, so a
// tunneled refresh only succeeds if Nodely permits its own config host as a
// target origin. If it doesn't, the bundled key is retained and a Nodely key
// rotation needs an app update. Regenerate on rotation:
//   curl -fsS https://ohttp.nodely.io/ohttp-configs | xxd -p | tr -d '\n'
const OHTTP_BUNDLED_CONFIG_HEX =
    '800020b7eeeb4e0d4751b1298eb45ccffd37e909a52368309f5499e1b19b8a9f9ac712000400010001';

// Indexer base URL — reached via the OHTTP gateway on the Hetzner VPS, fronted
// by Caddy at gw.sealed.channel. The relay (oblivious.network) sees ciphertext +
// client IP; the gateway sees plaintext request but not client IP. Overridable
// via --dart-define for smoke tests against another gateway.
const INDEXER_BASE_URL = String.fromEnvironment(
  'INDEXER_BASE_URL',
  defaultValue: 'https://gw.sealed.channel',
);

// Indexer OHTTP channel — distinct from the Algorand OHTTP channel above.
// Cloudflare app-gateway-go on the VPS; relay slug alter-ball-33 is pinned to
// gw.sealed.channel/gateway by Oblivious.Network. Do NOT reuse the Algonode
// gateway/relay constants — that gateway pins to Nodely upstreams and would
// route indexer requests to the wrong target.
//
// The PQ-hybrid config endpoint (`/.well-known/ohttp-gateway`) advertises
// KEM_X25519_KYBER768_DRAFT00 (0xc901), which our HPKE encapsulator does
// NOT support. We use the LEGACY config endpoint (`/ohttp-configs`)
// served by the same gateway binary — it advertises KEM_X25519 (0x0020),
// matching `OhttpEncapsulator`. Switch back to the PQ endpoint once the
// encapsulator gains Kyber768 support.
const INDEXER_OHTTP_GATEWAY_CONFIG_URL = String.fromEnvironment(
  'INDEXER_OHTTP_GATEWAY_CONFIG_URL',
  defaultValue: 'https://gw.sealed.channel/ohttp-configs',
);
const INDEXER_OHTTP_RELAY_URL = String.fromEnvironment(
  'INDEXER_OHTTP_RELAY_URL',
  defaultValue: 'https://relay.oblivious.network/alter-ball-33',
);
const INDEXER_OHTTP_GATEWAY_REQUEST_PATH = '/gateway';

// Bundled bootstrap OHTTP gateway key config for the VPS/indexer channel.
//
// Hex of the binary key config (RFC 9458 §3) served at
// gw.sealed.channel/ohttp-configs. Baked in so the app NEVER does a plaintext
// GET to the gateway — that GET would terminate a TCP connection at the VPS
// (and trigger a DNS lookup of gw.sealed.channel), revealing the client IP and
// defeating OHTTP's IP-blindness. With the key bundled, cold start makes ZERO
// direct gateway hits; the only party that ever sees the client IP is the
// relay (by design). The config is refreshed at runtime THROUGH the OHTTP
// tunnel (see [OhttpClient.getConfig] / INDEXER_OHTTP_CONFIG_REFRESH_URL).
//
// Regenerate after a gateway key rotation:
//   curl -fsS https://gw.sealed.channel/ohttp-configs | xxd -p | tr -d '\n'
// Rotation REQUIRES a key-overlap window on the gateway (old key stays valid
// until clients have refreshed via the tunnel). See infra/vps/RUNBOOK.md.
const INDEXER_OHTTP_BUNDLED_CONFIG_HEX =
    '8100209cf2b505fb3b20028d2c2b1177b3c3057165e5fed848822b46ad635234ad7004000400010001';

// Inner-request target for refreshing the key config THROUGH the tunnel. The
// gateway's TARGET_REWRITES maps the gw.sealed.channel host → sealed-indexer:3000
// (host-keyed, path preserved), so the INDEXER must serve GET /ohttp-configs and
// return the gateway's current key bytes (T3B — see infra/vps/RUNBOOK.md). Until
// that route ships this refresh 404s and the bundled key is retained.
const INDEXER_OHTTP_CONFIG_REFRESH_URL = '$INDEXER_BASE_URL/ohttp-configs';

// =============================================================================
// TESTNET indexer OHTTP channel (debug-only — for CEO/testers over OHTTP).
// =============================================================================
// A SECOND OHTTP gateway + sealed-indexer deployment serving TESTNET, fronted at
// gw-testnet.sealed.channel. Mirrors the mainnet channel above. Used by the
// debug Network=testnet + Indexer=VPS combination so testers sync testnet over
// OHTTP (not localhost). See infra/vps/RUNBOOK.md "Testnet indexer deploy".
//
// Two values come from the live testnet gateway and MUST be set post-deploy via
// --dart-define (or edited here): the relay slug (pinned by Oblivious.Network to
// gw-testnet) and the bundled config hex (the testnet gateway's key). Until then
// they default to PLACEHOLDERS and testnet+VPS OHTTP will not decrypt — that is
// expected; the box must exist first.
const INDEXER_BASE_URL_TESTNET = String.fromEnvironment(
  'INDEXER_BASE_URL_TESTNET',
  defaultValue: 'https://gw-testnet.sealed.channel',
);
const INDEXER_OHTTP_GATEWAY_CONFIG_URL_TESTNET = String.fromEnvironment(
  'INDEXER_OHTTP_GATEWAY_CONFIG_URL_TESTNET',
  defaultValue: 'https://gw-testnet.sealed.channel/ohttp-configs',
);
// Live testnet relay slug — Oblivious.Network pins it to
// gw-testnet.sealed.channel/gateway.
const INDEXER_OHTTP_RELAY_URL_TESTNET = String.fromEnvironment(
  'INDEXER_OHTTP_RELAY_URL_TESTNET',
  defaultValue: 'https://relay.oblivious.network/are-foliage-22',
);
// Live testnet gateway key config (RFC 9458). Regenerate after a gateway key
// rotation:
//   curl -fsS https://gw-testnet.sealed.channel/ohttp-configs | xxd -p | tr -d '\n'
const INDEXER_OHTTP_BUNDLED_CONFIG_HEX_TESTNET = String.fromEnvironment(
  'INDEXER_OHTTP_BUNDLED_CONFIG_HEX_TESTNET',
  defaultValue:
      '8200203b05fada5d7192ee8b81911b5ad27cc7b4db98ade65546977530a8b61f730227000400010001',
);
const INDEXER_OHTTP_CONFIG_REFRESH_URL_TESTNET =
    '$INDEXER_BASE_URL_TESTNET/ohttp-configs';

// =============================================================================
// INDEXER DEPRECATION CONFIGURATION
// =============================================================================

/// Legacy indexer deprecation flag. When true, shows migration warnings
/// and disables legacy indexer features in favor of blockchain-only sync.
/// Set to true to begin deprecation process.
const bool INDEXER_LEGACY_DEPRECATED = true;

/// End-of-life date for legacy indexer service (ISO 8601 format)
const String INDEXER_SUNSET_DATE = '2024-12-31';

/// URL for indexer migration documentation
const String INDEXER_MIGRATION_GUIDE_URL =
    'https://github.com/sealed-channel/sealed/blob/main/docs/INDEXER_MIGRATION.md';

const bool kDebugPollingFallback = false;

/// Sealed website top-up page, opened in the external browser.
const String SEALED_TOPUP_URL = 'https://sealed.channel/top-up';
