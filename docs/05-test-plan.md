# 05 — Test Plan

Tooling: Foundry (`forge test`, fuzz, invariant, fork), Vitest (frontend units), Playwright (smoke/e2e on anvil fork).
Traceability to requirements: see [09-traceability.md](./09-traceability.md).

## 1. Smart-contract tests

### 1.1 Unit tests (per contract)

| Area | Cases |
|---|---|
| Supply | WBTC/WETH supply credits receipt; ETH `depositETH` wraps & credits; zero/unlisted/paused reverts; cap enforcement; reward index settles on supply |
| Borrow | Happy path ≤ borrow power & liquidity; HF<1 post-borrow reverts; borrow-only/supply-only flag enforcement; debt token minted scaled |
| Repay | Partial & full (`max` sentinel); overpay capped at debt; interest portion correct after time warp (`vm.warp`) |
| Withdraw | Partial/full; blocked when HF_after<1 with debt; allowed debt-free even paused (per D-6 semantics); `withdrawETH` unwraps |
| Interest | Index accrual over warped time matches formula (doc 03 §2); kink behaviour above/below optimal utilisation; reserve factor split; rates update on interactions |
| Oracle | Stale price reverts; zero/negative answer reverts; decimals normalisation (6/8/18dp assets); fallback on anvil |
| Liquidation | HF≥1 reverts; ≤50% close factor; bonus seizure maths; cap-at-collateral partial; self-liquidation reverts; liquidator can withdraw seized collateral |
| Rewards | Accrual = balance × index delta; zero-supply pause; emission rate change settles first; claim transfers SRENT once (double-claim = 0/empty); budget exhaustion reverts |
| Admin/pause | Non-admin config reverts; pause blocks supply/borrow(/withdraw per rule), never repay/liquidate/claim; freeze per-reserve |
| Tokens | Receipt/debt mint-burn gated to Pool; debt non-transferable; SRENT fixed supply (no mint path post-deploy) |
| USDT quirk | Mock USDT (no return value, approve-race) supply/borrow/repay legs pass via SafeERC20 |

### 1.2 Fuzz tests (`forge test --fuzz-runs 1000` local, 10k CI-nightly)

- Round-trip invariants: `supply(a) → withdraw(a) after dt` returns `≥ a` (no borrows) and `== a + interestShare` tolerance.
- `borrow(b) → repay(b + interest)` restores HF and zeroes debt.
- HF never ≥1-required transition violated: random action sequences (see invariant handlers) never produce HF<1 via borrow/withdraw.
- Reward solvency: `Σ claimed + Σ pending ≤ reward budget`.
- Index monotonicity: indices never decrease; scaled totals × index == underlying within rounding (± dust bound asserted).

### 1.3 Invariant tests (Foundry `invariant_*` with handler contract)

Handlers: random legitimate actors supply/borrow/repay/withdraw/liquidate/claim/warp.
Invariants (ghost variables tracked in handler):

1. Pool token balance ≥ total obligations (scaled supply × index) − dust, per asset.
2. No account has debt with HF < 1 except via price moves/time (price-manipulated handler excluded from creating HF<1 by actions).
3. Total debt (scaled × borrow index) is non-decreasing between repays absent new borrows.
4. SRENT distributor balance + total claimed == initial reward budget.
5. `availableLiquidity + totalDebtUnderlying == poolBalance − accruedReserve` (accounting identity, tolerance dust).

### 1.4 Fork tests (Sepolia, `forge test --fork-url $SEPOLIA_RPC_URL`, gated in CI with RPC secret)

- Read live Chainlink feeds via OracleAdapter (decimals/staleness paths).
- USDT/USDC real-token allowance quirks with deployed mocks vs live addresses where applicable.
- Deploy script dry-run against fork (`--fork-url` + `--broadcast` off) succeeds end-to-end.

### 1.5 Static/formatting gates

`forge fmt --check` · `forge build --sizes` (size guard, doc 03 §10) · `slither` (informational CI job) ·
`forge snapshot` diff reviewed on PRs touching core math.

## 2. Frontend tests

| Layer | Cases |
|---|---|
| Unit (Vitest) | `formatUnits`/USD/percent formatting; HF banding (danger/warn/ok/∞); amount validation (balance/borrow-power clamps); `max` sentinel handling helpers |
| Component | HealthFactorMeter thresholds; TxStepper states; wrong-network banner; disabled-action reasons |
| E2E (Playwright + anvil) | Connect (mock wallet) → supply mock WETH → borrow mock USDC → repay → withdraw → claim SRENT happy path; wrong-network block; insufficient-balance block |

## 3. Manual QA checklist (Sepolia)

1. Fresh wallet + faucet tokens → supply each of WBTC/WETH/ETH; balances & APY render.
2. Borrow USDC and USDT within power; HF updates; repay partially then fully.
3. Attempt withdraw into HF<1 → blocked with message; after repay → succeeds.
4. Wait/accrue → SRENT pending grows; claim → SRENT balance increases.
5. Force HF<1 on a second wallet (price move via admin fallback or small collateral + borrow max) → liquidate from third wallet.
6. Pause from admin → supply/borrow blocked, repay/liquidate/claim still work.
7. Every tx links to correct Sepolia Etherscan page.

## 4. Entry / exit criteria

**Entry:** contracts compile, unit suite green locally, deploy script runs on anvil.
**Exit (MVP release):** unit+fuzz+invariant green (CI), fork tests green, frontend lint/types/tests green,
Playwright happy-path green, manual Sepolia checklist passed, gas report reviewed, known-issues list (doc 07) acknowledged.
