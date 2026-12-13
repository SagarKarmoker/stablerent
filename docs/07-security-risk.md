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

## 4. Disclaimers (ship in UI + README verbatim in spirit)

- Sepolia testnet only; test tokens have no monetary value and no redemption rights.
- Borrowing involves liquidation risk: collateral can be seized if health factor < 1.
- Rates are variable and can change; past/testnet rates predict nothing.
- Smart contracts can contain bugs; do not use real funds with this deployment under any circumstances.
- Not financial advice; not affiliated with Aave.
