# MiMC Tornado — TestNet E2E runbook

Fresh, throwaway TestNet app. **Touches nothing on mainnet.** Uses a distinct
key var (`SEALED_TESTNET_MNEMONIC` in `.env.testnet`, gitignored) — never the
mainnet `SEALED_TREASURY_MNEMONIC`.

## 1. Build the contract (current MiMC source)

```bash
cd programs/sealed
npm run build        # regenerates out/Sealed.arc56.json + out/TreasuryEscrow.teal
```

## 2. Generate a throwaway testnet wallet

```bash
node --import tsx/esm src/scripts/deploy-testnet-mimc.ts
```
First run prints a new address + faucet URL and writes the mnemonic to
`.env.testnet`. Fund it with **~20 testnet ALGO** (≈15 to deploy + ≈6 for the
E2E buyer/redeemer funding):

  https://bank.testnet.algorand.network/?account=<ADDRESS>

(Faucet gives ~10 ALGO/request — hit it twice.)

## 3. Deploy + init the tree

```bash
node --import tsx/esm src/scripts/deploy-testnet-mimc.ts   # rerun, now funded
```
Deploys app + escrow, `initMimcTree(500)`, writes `.mimc-testnet.json`
(appId, escrowProgramB64, price). Prints the Lora explorer link.

## 4. Run the web-client E2E (deposit → prove → redeem)

```bash
cd ../../sealed-lp/sealed-landing-page
npx tsx src/services/tornado/_e2e-testnet.ts
```
Funds an ephemeral buyer + fresh redeemer from the testnet wallet, deposits a
leaf, proves in-process (same snarkjs as the browser), redeems via the escrow
group, and asserts **500 credits** granted. Repeatable (uses on-chain frontier).

Expected tail:
```
TESTNET E2E OK — deposit -> prove -> redeem granted 500 credits (app <id>)
```

## Notes
- Dev vk (`redeem_mimc_dev.zkey`) — TESTNET ONLY, forgeable. PROD ceremony is
  human-gated before any mainnet path.
- To reset state, rerun step 3 (fresh app id). The funded wallet is reused.
- The Flutter app redeem (PLAN-flutter-mimc-redeem.md F6) points `runtime_env`
  testnet config at this same app id.
