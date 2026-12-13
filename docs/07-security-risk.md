# 07 — Security & Risk

> StableRent runs **only on Sepolia testnet with valueless test tokens**. Security
> rigour here is for learning/professional practice and future readiness — it does
> not make this safe for real funds. Never deploy this code to mainnet without a
> full professional audit cycle.

## 1. Threat model

| # | Threat | Vector | Mitigation (spec) | Residual risk |
|---|---|---|---|---|
| T-1 | Oracle manipulation / stale price | Borrow/withdraw against wrong collateral value; blocked liquidation | Chainlink + staleness & round checks (doc 03 §6); revert paths; conservative LTV < threshold | Medium — testnet feeds can be flaky; fallback prices admin-only |
| T-2 | Reentrancy (ETH legs, ERC-777-style tokens, liquidate) | Drain pool mid-transfer | `ReentrancyGuard` on all money-moving fns; CEI ordering; SafeERC20; ETH via checked low-level call | Low (tested doc 05) |
| T-3 | Rounding / scaled-balance leakage | Dust theft, index drift | Ray-math library tests; fuzz+invariant dust bounds (doc 05 §1.2–1.3); consistent mint/burn-in-scaled | Low–Med |
| T-4 | Privilege abuse (admin EOA) | Malicious param/emission/pause griefing | Timelock-ready admin interface (single EOA on testnet, documented); events on every config change; pause never blocks repay/liquidate/claim | **High on testnet by design** — disclosed; multisig is Phase-2 |
| T-5 | Liquidation griefing / self-liquidation | Avoid bonus via own alt wallet | Self-liquidation reverts; bonus sized so third-party liquidation is profitable; close factor caps seizure | Low |
| T-6 | USDT quirks | Approve race, no return value → stuck funds | SafeERC20 everywhere; mock-USDT tests (doc 05); UI reset-approve flow | Low |
| T-7 | Reward drain | Emission bug minting/claiming beyond budget | Fixed-supply SRENT pre-funded to distributor; index-settle-before-change; invariant `claimed+pending ≤ budget` | Low |
| T-8 | Frontend phishing / wrong network | Mainnet wallet signing testnet-intended txs (or vice versa) | Chain-id guard (Sepolia only UI), contract addresses from deploy artifact only, tx preview with HF + Etherscan links | Medium — user education; banner discipline |
| T-9 | Bad debt (collateral crash > bonus buffer) | Pool insolvent, suppliers can't withdraw full | LTV/threshold gaps + bonus (doc 03 §5); supply caps; seeded liquidity sized to testnet scale | Medium (market risk, inherent) |
| T-10 | Key management (ops) | Leaked deployer key in repo/CI logs | Env-only secrets, `.gitignore` + secret-scanning in CI, fresh testnet wallet per deploy | Low if followed |

## 2. Secure-development checklist (per PR touching contracts)

- [ ] No new `external` fn without access-control review · [ ] CEI + nonReentrant on value flows
- [ ] SafeERC20 for all token legs · [ ] Custom errors (gas + clarity) · [ ] Events on state changes
- [ ] Fuzz/invariant updated for new paths · [ ] `forge snapshot` diff reviewed · [ ] Slither clean (or waived with comment)

## 3. Pre-mainnet gate (explicitly NOT met by MVP)

Independent audit(s) + public bug bounty · formal invariants review · multisig + timelock ·
governance · mainnet oracle redundancy (multiple feeds + deviation checks) · emergency module ·
legal review. Listed so "testnet works" is never mistaken for "production ready".

## 4. External audit — 2026-12-14 (three parallel reviewers, all findings triaged)

No unprivileged Criticals found. Fixes applied the same day (69 tests, incl. 9 regression tests):

| Finding | Fix |
|---|---|
| Anyone could borrow/withdraw `onBehalfOf` any user (forced debt → liquidation extraction) | `msg.sender == onBehalfOf` enforced on borrow/withdraw/withdrawETH |
| Sepolia deploy silently fell back to permissionless mock tokens + static prices | Deploy now **requires** real token/feed/`TREASURY_ADDRESS` env on Sepolia; mocks only on anvil (loud `MOCK MODE` log) |
| Static fallback price never expired; feed could be cleared to activate it | Fallbacks expire after 7 days (`StalePrice`); `setFeed(0)` rejected; bounded values |
| Config setters unbounded (`reserveFactor > RAY` bricked repay/liquidate; `ltv > threshold`) | Bounds in IRM (`reserveFactor`, `optimalUtilisation`, rates ≤ cap), Pool (`ltv ≤ LT ≤ 1e18`, bonus ≤ 20%), Oracle (heartbeat ≤ 7d, default ≠ 0, feed decimals ≤ 18, future `updatedAt`/`roundId 0` rejected) |
| Reward budget exhaustion permanently locked late claimers | Partial payout (`min(accrued, balance)`), residual stays claimable |
| Distributor repointable wiring desynced pool settle | One-time `setPool`/`setRewardToken`; `registerAsset` settles first + verifies receipt `underlying()`; pool `setDistributor` verifies back-reference |
| Deploy seeding used raw `approve` (silently failed for real USDT) | `SafeERC20.forceApprove` |
| Surplus/donations + stranded ETH locked forever; no skim | `skimSurplus` (surplus above net claims only — user claims unreachable), `rescueETH`; `receive()` restricted to WETH callbacks |
| Scaled tokens: `approve` succeeded but unusable; dust mints credited 0 | `approve` reverts, `allowance()` returns 0; `DustAmount` reverts on supply/borrow/depositETH |
| Borrow/withdraw recomputed rates before tokens moved | Rates recomputed after outer transfer |
| Liquidation capped-path could mismatch seized vs paid | `seized` recomputed from final clamped `debtCovered` |
| HF ∞ for dust debt flooring to $0 | HF infinite only when scaled debt is truly zero; debt USD rounds up |
| Missing `nonReentrant` on `claimRewards`/`settle`; `setWeth(0)`; unbounded reserve list | Guards added; zero checks; 20-reserve cap; IRM-configured required for borrowable listings |

**Accepted residuals (documented, testnet-appropriate):** single-EOA ownership
(use `OWNER_ADDRESS` in Deploy to hand ownership to a multisig before any
value-bearing use — still single-step `Ownable`); Aave-style linear-index
materialisation compounding (bounded by interaction frequency, spec updated);
standard-token assumption (no fee-on-transfer/rebasing listings); `claimAll`
all-or-nothing across assets (per-asset claim is the workaround).

## 5. Disclaimers (ship in UI + README verbatim in spirit)

- Sepolia testnet only; test tokens have no monetary value and no redemption rights.
- Borrowing involves liquidation risk: collateral can be seized if health factor < 1.
- Rates are variable and can change; past/testnet rates predict nothing.
- Smart contracts can contain bugs; do not use real funds with this deployment under any circumstances.
- Not financial advice; not affiliated with Aave.
