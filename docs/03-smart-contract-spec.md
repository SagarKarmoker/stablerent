# 03 — Smart Contract Specification

Solidity `^0.8.26`-style (pin exact compiler in `foundry.toml`), OpenZeppelin ERC-20/
Ownable/ReentrancyGuard/SafeERC20 utils. Foundry project layout:

```
contracts/
  StableRentPool.sol        # core: reserves, indices, supply/borrow/repay/withdraw/liquidate
  tokens/
    ReceiptToken.sol        # aToken-style, scaled balances (aWBTC, aWETH)
    DebtToken.sol           # variable debt, non-transferable scaled balance
    SrentToken.sol          # SRENT, fixed supply, minted to distributor+treasury at deploy
    mocks/MockERC20.sol     # test/fork tokens (incl. USDT-style approve quirk variant)
  libraries/
    WadRayMath.sol          # ray/wad mul/div (or OZ Math extension)
  InterestRateModel.sol
  OracleAdapter.sol
  RewardDistributor.sol
script/
  Deploy.s.sol              # anvil/Sepolia deploy + reserve config + liquidity seeding
  Configure.s.sol           # param/emission updates
test/                       # unit, invariant, fork — see doc 05
```

## 1. StableRentPool — interface (normative shapes)

```solidity
function supply(address asset, uint256 amount, address onBehalfOf) external;
function depositETH(uint256 amount, address onBehalfOf) external payable; // wraps to WETH (D-2)
function borrow(address asset, uint256 amount, address onBehalfOf) external;
function repay(address asset, uint256 amount, address onBehalfOf) external returns (uint256 paid);
function withdraw(address asset, uint256 amount, address onBehalfOf) external returns (uint256 sent);
function withdrawETH(uint256 amount, address onBehalfOf) external returns (uint256 sent); // unwrap
function liquidateCall(address collateralAsset, address debtAsset,
                       uint256 debtToCover, address borrower) external;
function claimRewards(address asset) external;              // via RewardDistributor hook
function getAccountData(address user) external view returns (
    uint256 totalCollateralUSD, uint256 totalDebtUSD,
    uint256 availableBorrowsUSD, uint256 healthFactor /* wad, type(uint).max if no debt */);
function getReserveData(address asset) external view returns (...); // indices, rates, caps, flags
```

Rules:

- `supply`/`withdraw`/`borrow`/`repay` for an unlisted asset revert `AssetNotListed`.
- Zero-amount calls revert `ZeroAmount` (except `repay`/`withdraw` with `type(uint256).max`
  sentinel meaning "full"): `max` = full debt / full supply balance.
- ETH path: `supply(WETH, …)` and `depositETH{value: amount}` are equivalent post-wrap;
  `withdraw(WETH,…)` sends ERC-20, `withdrawETH(…)` unwraps and sends native ETH.
- All externally-moving functions: `nonReentrant`, effects before transfers where feasible,
  SafeERC20 for every ERC-20 leg (USDT may return no bool), ETH legs via low-level call
  with success check (no `transfer`).

## 2. Interest model (kinked utilisation, per asset)

```
utilisation U = totalDebt / (availableLiquidity + totalDebt)          [ray]
borrowRateAPR = U ≤ U_kink ? baseRate + slope1 × U
                           : baseRate + slope1 × U_kink + slope2 × (U − U_kink)
supplyRateAPR = borrowRateAPR × U × (1 − reserveFactor)
perSecondRate = APR / SECONDS_PER_YEAR                                [ray]
```

Indices accrue linearly per second between updates:

```
liquidityIndex'        = liquidityIndex × (1 + liquidityRate × dt)
variableBorrowIndex'   = variableBorrowIndex × (1 + variableBorrowRate × dt)
scaledBalance(user)    = receiptBalance(user) / index        (mint/burn in scaled units)
actualBalance(user)    = scaledBalance(user) × index
```

Defaults (admin-tunable, stored per reserve): `baseRate`, `slope1`, `slope2`,
`optimalUtilisation (kink)`, `reserveFactor`. Rates recomputed on every index update
and cached in reserve data. `max` borrow rate cap protects against overflow/divergence
(e.g. 1000% APR sanity bound) — exceeding caps utilisation-driven growth and flags reserve.

## 3. Collateral, borrow power & health factor

Prices from OracleAdapter, normalised to 18dp USD.

```
collateralUSD(user) = Σ  supplyBalance(asset) × price(asset)              (all supplied assets = collateral)
debtUSD(user)       = Σ  debtBalance(asset)   × price(asset)
borrowPowerUSD      = Σ  supplyBalance(asset) × price(asset) × LTV(asset)
HF(user)            = debt == 0 ? ∞
                    : Σ supply×price×liquidationThreshold / debtUSD       [wad]
```

- `borrow` requires `HF_after ≥ 1e18` and `amount ≤ availableLiquidity` and ≤ borrow power.
- `withdraw` requires `HF_after ≥ 1e18` **or** `debt(user) == 0`.
- `LTV` governs new borrows; `liquidationThreshold ≥ LTV` governs HF/liquidation.

## 4. Liquidation

- Precondition: `HF(borrower) < 1e18`, else revert `HealthFactorHealthy`.
- `debtToCover ≤ debt(borrower) × CLOSE_FACTOR (50%)`; `type(uint).max` = close factor amount.
- Seizure: `collateralSeized = debtToCover × price(debtAsset) / price(collateralAsset)
  × (1 + liquidationBonus)` in collateral decimals; capped at borrower's collateral balance
  (if capped, only proportional debt is covered — partial-liquidation semantics).
- Liquidator approves/transfers debt asset → pool; pool burns borrower debt (scaled),
  transfers/burns borrower receipt balance and credits inverted amount to liquidator
  (OZ-style flash-free direct settle; receipt to liquidator so they can immediately withdraw).
- Cannot liquidate self. Emits `LiquidationCall`.

## 5. Risk parameters per reserve (initial Sepolia config)

| Asset | LTV | Liq. threshold | Liq. bonus | Reserve factor | Supply cap | Borrow cap |
|---|---|---|---|---|---|---|
| WBTC | 70% | 75% | 5% | 10% | admin-set (testnet: generous) | — (supply-only) |
| WETH/ETH | 75% | 80% | 5% | 10% | admin-set | — (supply-only) |
| USDC | — (borrow-only) | — | — | 10% | — (not supplied in MVP) | = seeded liquidity |
| USDT | — (borrow-only) | — | — | 10% | — | = seeded liquidity |

Params are `uint256` wad/ray-aligned, settable only by Admin via
`configureReserve(asset, …)` emitting `ReserveConfigured`. Caps `0` = unlimited sentinel
documented per field. Borrow-only assets: `supplyEnabled=false`; supply-only: `borrowEnabled=false`.

## 6. OracleAdapter

```solidity
function getPrice(address asset) external view returns (uint256 priceWadUSD);
function setFeed(address asset, address aggregator) external onlyAdmin;
function setFallbackPrice(address asset, uint256 priceWad) external onlyAdmin; // local/dev only
```

- Chainlink `latestRoundData`: revert `StalePrice` if `block.timestamp − updatedAt > heartbeat`
  (per-feed heartbeat; default 24h testnet-typical, configurable; 1h recommended for BTC/ETH).
- Revert `InvalidPrice` on `answer ≤ 0` or incomplete round (`answeredInRound < roundId`).
- Decimals normalised via feed `decimals()` → wad USD. On anvil, fallback/mock feed used.
- Borrow-only assets still need prices (debt valuation/HF for USDC+USDT).

## 7. Rewards — RewardDistributor & SRENT

`SrentToken`: ERC-20 `name="StableRent Token"`, `symbol="SRENT"`, 18dp, **fixed supply**
minted once at construction to the distributor (reward budget) + treasury (future use);
no further mint function (`Ownable` transfers admin only, mint disabled post-deploy).

Distributor (index/streamed, Synthetix-style):

```
rewardIndex(asset) += emissionRate(asset) [SRENT/sec] × dt / totalSupply(asset)   (ray, guarded div0)
pending(user, asset) = receiptBalance(user) × (rewardIndex − userIndex[user][asset])
on supply/withdraw/borrow?/claim → settle pending first, then snapshot userIndex
claim(asset) / claimAll()         → transfer SRENT, emit RewardClaimed
```

- Emitted only for WBTC/WETH/ETH supplies (FR-6). Admin `setEmissionRate(asset, rate)`
  emits `EmissionRateUpdated`; rate changes settle index before applying.
- If `totalSupply == 0`, emissions pause (no retroactive credit).
- Claim works while paused (D-6). Reward budget exhaustion: claims revert `RewardsExhausted`
  (surfaced in UI as "rewards ended") — never silently zero.

## 8. Admin, pause & upgradeability

- `Ownable` Admin (transferable; multisig-compatible address accepted — **no proxy in MVP**;
  redeploy-and-migrate is the testnet upgrade path, documented in doc 06). Rationale:
  proxy/upgrade complexity risk outweighs benefit pre-mainnet.
- Global `setPaused(bool)` + per-reserve `freeze` (blocks new supply/borrow, withdrawals allowed).
- **Never-pausable:** `repay`, `liquidation`, `claim`. Withdraw under global pause: blocked
  except debt-free users? — Decision: global pause blocks withdraw *only* when HF check would
  be needed; simpler & safer documented rule used in tests: pause blocks supply/borrow/withdraw,
  but if user debt == 0 their withdraw remains allowed. (Pin one semantics in code+tests.)

## 9. Events (indexable)

`Supply, Withdraw, Borrow, Repay, LiquidationCall, RewardClaimed, ReserveConfigured,
EmissionRateUpdated, Paused, Unpaused, ReserveFrozen, LiquiditySeeded, Oracle/price setters`.

## 10. Foundry tooling baseline

`foundry.toml`: `solc` pinned, `optimizer` on (`runs=200`), `via_ir` if needed for size,
[fuzz] runs ≥ 256 default (10k in CI release runs), fork tests gated by env `SEPOLIA_RPC_URL`.
`forge snapshot` gas tracked in CI artifacts. Contract-size guard: Pool < 24,576 bytes or split libraries.
