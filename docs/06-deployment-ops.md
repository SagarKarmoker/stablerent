# 06 — Deployment & Operations (Sepolia testnet only)

## 1. Environments & config

| Var | Where | Purpose |
|---|---|---|
| `SEPOLIA_RPC_URL` | shell/CI secret | Deploy + fork tests (Alchemy/Infura/public) |
| `PRIVATE_KEY` (admin/testnet wallet) | local env / CI secret — **never committed, never frontend** | Deployments, seeding |
| `ETHERSCAN_API_KEY` | CI secret | Contract verification |
| `VITE_SEPOLIA_RPC_URL`, `VITE_WALLETCONNECT_PROJECT_ID` | frontend build env | Runtime reads/wallet |

Chain guard: deploy script asserts `block.chainid ∈ {31337 anvil, 11155111 Sepolia}` and reverts otherwise — **mainnet deploys are structurally impossible with this script.**

## 2. Deploy runbook (Sepolia)

```bash
forge install                              # deps (OpenZeppelin etc.) per foundry.lock/remappings
forge build && forge test                  # must be green (doc 05 exit criteria)
forge script script/Deploy.s.sol:Deploy \
  --rpc-url $SEPOLIA_RPC_URL --broadcast --verify
```

`Deploy.s.sol` sequence:
1. Deploy `SrentToken` (fixed supply → distributor budget + treasury).
2. Deploy `OracleAdapter` with Sepolia Chainlink feeds (WETH/WBTC/USDC/USDT) — addresses pinned in script, verified against Chainlink Sepolia docs at deploy time.
3. Deploy `InterestRateModel`, `ReceiptToken` (×2: WBTC, WETH), `DebtToken` (×2: USDC, USDT), `RewardDistributor`, `StableRentPool`.
4. Wire permissions: Pool is sole minter/burner; distributor funded with SRENT budget.
5. Configure reserves (doc 03 §5 params), enable flags, set emission rates.
6. **Seed borrow liquidity:** admin transfers testnet USDC/USDT (faucet/minted mocks) to Pool; emits `LiquiditySeeded`. Without this step borrows are impossible by design (D-3) — UI reflects available liquidity honestly.
7. Print/export addresses → `src/lib/addresses.ts` (Sepolia entry) + deploy JSON artifact committed under `deployments/sepolia.json`.
8. Verify on Etherscan (script `--verify`); record links in Help page contracts table.

Local dev equivalent: `anvil` + same script against `http://127.0.0.1:8545` with mock feeds/tokens and faucet minting enabled.

## 3. Frontend deployment

Static build (`npm run build`) → any static host. Steps:
1. Set build env vars (§1) and confirm `addresses.ts` Sepolia entry matches deployment artifact.
2. Deploy; smoke-test on Sepolia wallet (doc 05 §3 subset).
3. **Red-flag check before announcing:** testnet banner visible, network guard fires on mainnet wallet, no mainnet addresses anywhere in bundle (`grep` built assets for `1]` chain constants / known mainnet token addresses).

## 4. CI/CD (GitHub Actions)

| Job | Trigger | Steps |
|---|---|---|
| `contracts` | PR + push | `forge fmt --check`, `forge build`, `forge test` (fuzz default), `forge snapshot` artifact, size check |
| `fork` | nightly / manual | Sepolia fork tests with `SEPOLIA_RPC_URL` secret, fuzz runs raised |
| `frontend` | PR + push | lint, `tsc`, Vitest, build |
| `e2e` | manual / release branch | anvil + deploy script + Playwright happy path |

No auto-deploy to Sepolia from CI in MVP (manual, reviewed `--broadcast`) — testnet deploy is a deliberate human action.

## 5. Monitoring & operations

- **On-chain:** watch events (`Supply/Borrow/LiquidationCall/Paused/EmissionRateUpdated`) via Etherscan + a lightweight scheduled script (`cast`) or free tier indexer polling every ~1 min: total supplied/borrowed per asset, seeded liquidity remaining, reward budget remaining, accounts with HF < 1.2 (early warning list).
- **Alerts (manual runbook in MVP):** HF<1 account appears → notify (liquidation is permissionless; no auto-liquidator in MVP). Oracle stale → borrows already revert; announce + fix feed config. Reward budget < 5% → announce end-of-emissions or top up by redeploy decision.
- **Admin ops:** parameter changes via `Configure.s.sol` (each tx multisig/EOA-signed, reason recorded in PR/issue); pause runbook below.

## 6. Incident response & rollback

| Incident | Response |
|---|---|
| Suspected contract bug (Sepolia) | `setPaused(true)` immediately (repay/liquidate/claim still work) → communicate → patch → **redeploy new Pool on Sepolia** (no proxies in MVP, doc 03 §8) → migrate UI addresses → users move positions on old deployment (repay + withdraw, then supply on new) |
| Oracle feed wrong/stale | Borrows revert automatically; admin can repoint/remove fallback price; unpause only after feed sanity-checked against a second source |
| Reward distributor drained early | Claims revert `RewardsExhausted`; decide: accept end-of-rewards (communicate) or redeploy distributor budget (requires Pool rewiring — redeploy path) |
| Compromised admin key (testnet) | Pause, rotate by transferring ownership to fresh wallet before pausing attacker paths; redeploy if attacker acted. Testnet funds are valueless — priority is stopping further misuse + clear comms |
| RPC/frontend outage | Static frontend + public RPC fallback in config; contracts unaffected |

Rollback = redeploy previous script version to a fresh Sepolia deployment and repoint the frontend; there is no in-place downgrade (immutability is a feature on testnet; rebuild cost is minutes).

## 7. Release checklist

- [ ] Doc 05 exit criteria met · [ ] Deploy artifact `deployments/sepolia.json` committed
- [ ] Etherscan-verified contracts linked in Help page · [ ] Frontend built with matching addresses
- [ ] Faucet links tested · [ ] Testnet banner + disclaimers live · [ ] Known-issues (doc 07) published
