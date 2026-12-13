# 08 — Project Plan

Agile delivery in 1-week sprints; contracts and frontend progress in parallel once
interfaces (doc 03) are frozen. All milestones are Sepolia-testnet deliverables.

## 1. Phases & milestones

| Phase | Milestone | Deliverable | Exit check |
|---|---|---|---|
| 0. Foundations | M0 — Repo & tooling | Foundry init, deps pinned, CI skeleton, this docs pack approved | Clean-clone `forge build` green |
| 1. Core contracts | M1 — Pool MVP | `StableRentPool`, receipt/debt tokens, IRM, oracle adapter; supply/borrow/repay/withdraw unit tests | Doc 05 §1.1 supply/borrow/repay/withdraw green |
| 2. Risk & rewards | M2 — Liquidation + SRENT | Liquidation, HF views, `SrentToken`, `RewardDistributor`, pause/config | Liquidation + reward tests green; invariants added |
| 3. Frontend | M3 — dApp MVP | React app per doc 04 (markets, dashboard, action modal, rewards, faucet), design tokens per design.md | Playwright happy path on anvil; manual checklist (doc 05 §3) on fork |
| 4. Testnet release | M4 — Sepolia live | Deploy runbook executed, Etherscan-verified, seeded liquidity, Help-page contract links | Doc 06 release checklist complete |
| 5. Hardening | M5 — Review loop | Fork tests in CI, fuzz-raising, slither triage, monitoring script, known-issues published | Doc 05 exit criteria; security checklist (doc 07 §2) applied |

## 2. Backlog epics (maps to FRs in doc 01)

| Epic | Scope | FRs |
|---|---|---|
| E1 Supply engine | WBTC/WETH/ETH supply (incl. wrap/unwrap), indices, caps | FR-1, FR-9, FR-11 |
| E2 Borrow engine | USDC/USDT borrow, repay, variable rates, reserve factor | FR-2–FR-4, FR-12 |
| E3 Withdraw & safety | HF-gated withdraw, pause semantics | FR-5, FR-8 |
| E4 Liquidation | HF computation, liquidateCall, bonus/close-factor | FR-7 |
| E5 Rewards | SRENT token, distributor streaming + claim | FR-6 |
| E6 Frontend | All screens/flows in doc 04, wallet+network guard | US-1–US-6, US-9 |
| E7 Ops | Deploy/config scripts, CI, monitoring, runbooks | NFR-2, NFR-7, NFR-8 |

## 3. Definition of Done (per story)

Code merged with tests (contract and/or frontend per doc 05) · events emitted ·
UI (where applicable) shows correct state pre/post tx · docs updated if behaviour
changed (spec-first: update doc 03/04 *before* code) · gas snapshot reviewed for
contract changes · no new secrets/config committed.

## 4. Roles (small team)

Smart-contract engineer · frontend engineer · QA/reviewer (test plans + Sepolia manual pass) ·
Admin/ops (deploy keys, seeding, monitoring). One person may wear several hats; reviewer ≠ author for core-contract PRs.

## 5. Future (post-MVP, requires new requirements round)

Stablecoin deposits (removes seeding constraint D-3) · multisig/timelock admin ·
auto-liquidation monitoring bot · subgraphs/history views · governance over SRENT ·
additional testnets. Mainnet is a separate programme gated by doc 07 §3 — not a phase here.
