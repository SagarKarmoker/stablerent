# 01 — Requirements (SRS)

| Item | Value |
|---|---|
| Product | StableRent (SRENT) |
| Version | MVP 1.0 |
| Network | Ethereum **Sepolia testnet (11155111) only** — mainnet explicitly out of scope |
| Source | [`desc.md`](../desc.md) |

## 1. Product overview

StableRent is a non-custodial, overcollateralised lending protocol (Aave-style):
users supply collateral assets, borrow stablecoins against them at variable rates,
earn interest on supplies, and earn SRENT rewards for supplying. Users' keys and
funds stay in their own wallet; the protocol contracts hold supplied assets.

### Assets (fixed for MVP)

| Asset | Role | Decimals* | Notes |
|---|---|---|---|
| WBTC | Supply / collateral | 8 | ERC-20 (Sepolia token / mock) |
| WETH | Supply / collateral | 18 | ERC-20 wrapped Ether |
| ETH | Supply / collateral | 18 | Native; supplied via payable path, wrapped internally (D-2) |
| USDC | Borrow | 6 | ERC-20 (Sepolia / mock) |
| USDT | Borrow | 6 | ERC-20 (Sepolia / mock) |
| SRENT | Reward / platform token | 18 | ERC-20, fixed supply (D-5) |

\*Decimals are always read from the token contract at runtime; values above are the expected config.

**Liquidity note (important):** MVP does not accept USDC/USDT *deposits*, so borrow
liquidity is seeded on Sepolia by the protocol treasury/admin (faucet-minted/mocked
testnet tokens) and recycled via borrows/repays + interest. See D-3 in §7.

## 2. Actors

| Actor | Description |
|---|---|
| Supplier/Borrower ("User") | Connects a wallet (e.g. MetaMask); supplies, borrows, repays, withdraws, claims. Same wallet can be both. |
| Liquidator | Any wallet that repays an unhealthy borrower's debt to seize collateral at a bonus. |
| Admin (testnet deployer) | Deploys/configures contracts, seeds borrow liquidity, sets risk params & reward emissions, can pause. Multisig-ready interface, single EOA acceptable on testnet. |
| Oracle | Chainlink price-feed contracts (external dependency). |
| Flywheel bots (off-chain, future) | Health-factor monitoring/alerts only in MVP; liquidation is permissionless on-chain. |

## 3. User stories

| ID | Story | Acceptance criteria |
|---|---|---|
| US-1 | As a user I connect my wallet and see Sepolia + my balances | Wrong network → explicit "Switch to Sepolia" prompt, no tx path shown. Disconnected → read-only market view with Connect CTA. |
| US-2 | As a user I deposit WBTC, WETH or ETH | Amount > 0, ≤ wallet balance; ERC-20 approve step handled; ETH path takes native value. Supply credited immediately; supply APY + SRENT accrual start. UI shows resulting balance. |
| US-3 | As a user I borrow USDC or USDT against my collateral | Borrow allowed only if post-borrow Health Factor ≥ 1.0 and amount ≤ available borrow liquidity & borrow power. Variable APR shown before signing. |
| US-4 | As a user I repay my USDC/USDT borrow (partial or full) | Repay ≤ debt (excess refunded/not taken beyond debt+approval handling per spec). Debt & interest reduce first, then withdraw unlocks. |
| US-5 | As a user I withdraw WBTC/WETH/ETH after repaying | Withdraw blocked/reduced if it would drop HF < 1.0 while debt outstanding. Full withdraw after full repay returns principal + accrued interest minus any debt. |
| US-6 | As a user I earn SRENT for depositing WBTC/WETH/ETH | Rewards accrue continuously (streamed) while supplied; claimable any time; unclaimed amount visible in UI; claiming does not affect position. |
| US-7 | As a liquidator I liquidate an unhealthy position | HF < 1.0 → repay up to 50% of debt, receive collateral + liquidation bonus. HF ≥ 1.0 → revert. |
| US-8 | As an admin I configure risk & pause | Only admin sets LTV/threshold/bonus/caps/rates/emissions; pause halts borrow/withdraw but **not repay/liquidate** (see §7/D-6). |
| US-9 | As a visitor I understand testnet risks | Persistent testnet banner; risks/liquidation/testnet disclaimer on landing + help pages. |

## 4. Functional requirements

| ID | Requirement | Priority |
|---|---|---|
| FR-1 | Supply WBTC/WETH/ETH (ETH via native-value path); mint receipt/aToken-equivalent balance 1:1-tracked with interest index | Must |
| FR-2 | Borrow USDC/USDT up to borrow power (collateral value × LTV, oracle-priced), HF ≥ 1 after borrow | Must |
| FR-3 | Variable interest on borrows; interest accrues on supplies from borrow utilisation (index/streamed, per-second) | Must |
| FR-4 | Repay partial/full (principal + accrued interest) | Must |
| FR-5 | Withdraw supply (partial/full), revert/limit if post-withdraw HF < 1 with outstanding debt | Must |
| FR-6 | Stream SRENT rewards to WBTC/WETH/ETH suppliers; on-chain claim; per-asset emissions configurable by admin | Must |
| FR-7 | Health-factor computation from oracle prices; liquidation (≤50% close factor, bonus %) when HF < 1 | Must |
| FR-8 | Admin: configure assets/params, seed borrow liquidity, pause/unpause, set reward rates | Must |
| FR-9 | Events for every state change (Supply, Borrow, Repay, Withdraw, Liquidate, Claim, Pause, Config) | Must |
| FR-10 | Faucet page/instructions for Sepolia test tokens (off-chain link + mock mint on local fork) | Should |
| FR-11 | Supply/borrow caps per asset | Should |
| FR-12 | Reserve factor (share of interest to treasury) | Could (default 10%, configurable) |

## 5. Non-functional requirements

| ID | Requirement |
|---|---|
| NFR-1 | **Security first:** no eval of user input on-chain; `Checks-Effects-Interactions`, `ReentrancyGuard`, SafeERC20 for USDT-style tokens; no `tx.origin`. |
| NFR-2 | **Testnet only:** contracts/UI refuse mainnet chain-ids (UI blocks; deploy scripts assert Sepolia/anvil). |
| NFR-3 | **Oracle safety:** Chainlink staleness check (heartbeat per feed); stale/invalid price → borrow/liquidate paths revert (repay/withdraw-of-healthy paths follow spec §03). |
| NFR-4 | **Gas sanity:** core user flows ≤ ~250k gas on Sepolia at MVP params (measured in tests `forge test --gas-report`). |
| NFR-5 | **Frontend perf:** market/dashboard data loads < 3s on a typical connection (RPC + Query cache); numbers never rendered from stale cache without `isFetching` indicator after tx. |
| NFR-6 | **Accessibility:** WCAG 2.1 AA target (see design.md §8). |
| NFR-7 | **Reproducibility:** `forge install`, `forge build`, `forge test` green from a clean clone; deterministic deploy script. |
| NFR-8 | **Observability:** events + subgraph-ready indexing; frontend links every tx to Sepolia Etherscan. |

## 6. Out of scope (MVP)

Mainnet · USDC/USDT deposits · flash loans · asset swaps · eMode/isolation modes ·
credit delegation · governance/quorum · staking SRENT · mobile apps · KYC/fiat rails ·
cross-chain bridging. (Listed so they are deliberate non-goals, not omissions.)

## 7. Decisions & assumptions

| ID | Decision | Rationale / consequence |
|---|---|---|
| D-1 | **Sepolia** as the sole network | Canonical ETH testnet with Chainlink feeds, WETH, faucets. Deploy scripts hard-assert chain 11155111 (or local anvil 31337 for tests). |
| D-2 | Native ETH deposits are wrapped to WETH inside the pool (`depositETH()` payable) and credited to the WETH market; UI labels it "ETH". Withdraw returns WETH (unwrap option in UI: receive ETH). | Avoids a separate native-asset accounting path. Spec'd in doc 03. |
| D-3 | Borrow liquidity (USDC/USDT) is **seeded** by admin treasury on Sepolia; repayments + interest replenish it. | Follows desc.md literally (stablecoins are borrow-only). Limits borrows to seeded amount — shown in UI as "available liquidity". Phase-2 candidate: allow stablecoin supply. |
| D-4 | Single variable rate mode; kinked utilisation curves per asset. | Aave-style simplicity; no stable-rate debt tokens. |
| D-5 | SRENT: fixed-supply ERC-20 (e.g. 100M, 18dp), minted once to RewardDistributor/treasury at deploy; emissions streamed, not mint-on-claim (configurable cap). | Predictable supply; claim never depends on mint permissions. |
| D-6 | Pause semantics: pause blocks Supply/Borrow/Withdraw; Repay + Liquidation + Claim always allowed. | Users can always de-risk; matches Aave pause philosophy. |
| D-7 | Integer maths in ray (1e27) for indices/rates, wad (1e18) for HF — see doc 03. | Aave-proven precision conventions. |

## 8. Risks (product-level; detail in doc 07)

Oracle failure/manipulation · smart-contract bug on testnet (funds are valueless test
tokens, but bugs must still be caught) · liquidation cascade in volatile markets ·
SRENT emission draining reward pool early · USDT non-standard ERC-20 behaviour
(approve race, missing return value) — handled via SafeERC20. **No real funds at any stage.**
