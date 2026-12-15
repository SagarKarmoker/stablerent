# StableRent Smart Contracts

Developer guide to how the StableRent protocol is built. For product requirements,
risk analysis and deployment runbooks see [`../docs/03-smart-contract-spec.md`](../docs/03-smart-contract-spec.md),
[`../docs/06-deployment-ops.md`](../docs/06-deployment-ops.md) and
[`../docs/07-security-risk.md`](../docs/07-security-risk.md).

> **Sepolia testnet only.** The deployment script refuses any chain other than
> Sepolia (`11155111`) or local anvil (`31337`). There is no mainnet deployment.

---

## 1. At a glance

| | |
|---|---|
| Language | Solidity `0.8.26` |
| Build | Foundry (`via_ir = true`, optimizer 200 runs) |
| Dependencies | OpenZeppelin Contracts `v5.7.0` (`Ownable`, `ReentrancyGuard`, `Pausable`, `ERC20`, `SafeERC20`, `Math`) |
| Fixed-point | Wad `1e18` for USD/ratios, Ray `1e27` for indices and interest rates |
| Tests | 69 Foundry tests (`test/StableRentPool.t.sol`, `test/OracleAndRewards.t.sol`) |

The protocol lets users supply WBTC, WETH or native ETH as collateral and borrow
seeded USDC/USDT liquidity. Supplying WBTC/WETH also streams a fixed-supply reward
token (SRENT). Nothing is upgradable: every contract is immutable, and every
admin-only parameter has explicit bounds.

### Contract map

```
contracts/
├── StableRentPool.sol        # Core lending pool: reserves, accounting, borrow/repay/withdraw, liquidation, admin, emergency
├── InterestRateModel.sol     # Per-asset kinked utilisation curve -> per-second ray rates
├── OracleAdapter.sol         # Chainlink aggregator adapter with staleness/validity checks + expiring fallback
├── RewardDistributor.sol     # Indexed SRENT emission stream per supplied asset, claims
├── libraries/
│   └── WadRayMath.sol        # Wad/Ray helpers over OZ Math.mulDiv; linear index accrual
├── tokens/
│   ├── ScaledTokenBase.sol   # Abstract index-scaled, non-transferable ERC20 ledger (OZ ERC20 + Ownable)
│   ├── ReceiptToken.sol      # aToken-style supply claim, index = pool liquidity index
│   ├── DebtToken.sol         # Variable-debt claim, index = pool variable borrow index
│   ├── SrentToken.sol        # Fixed-supply OZ ERC20 reward token
│   └── mocks/MockERC20.sol   # Faucet ERC20 for tests / anvil
└── mocks/
    ├── MockWETH.sol          # Minimal WETH9 (deposit/withdraw)
    ├── MockPriceFeed.sol     # Settable Chainlink aggregator
    └── MockNoReturnERC20.sol # USDT-style token with no boolean return
```

### System architecture

```mermaid
flowchart TB
    accTitle: StableRent Protocol Architecture
    accDescr: The pool coordinates user actions, asset custody, oracle pricing, interest rates and reward distribution across per-reserve scaled tokens.

    user["User wallet"] -->|supply, borrow, repay, withdraw, liquidate| pool["StableRentPool"]
    pool -->|getPrice| oracle["OracleAdapter<br/>Chainlink + expiring fallback"]
    pool -->|getRates| irm["InterestRateModel<br/>kinked utilisation"]
    pool -->|settle / claimFor| dist["RewardDistributor"]
    dist -->|SRENT payouts| srent["SrentToken<br/>fixed supply"]
    pool -->|mint / burn / transferScaled| rt["ReceiptToken<br/>liquidity index"]
    pool -->|mint / burn| dt["DebtToken<br/>variable borrow index"]
    rt -.->|reads index| pool
    dt -.->|reads index| pool
    pool -->|holds / transfers| assets["WBTC, WETH, USDC, USDT"]
```

Unless noted, contracts are `Ownable(msg.sender)`. The deployer (or `OWNER_ADDRESS`)
is the only privileged address.

---

## 2. Core design

### 2.1 Reserves and scaled tokens

Every listed asset has one `Reserve` in the pool plus two companion tokens:

- **ReceiptToken** (`aWBTC`, `aWETH`, …): represents a supply claim. Its `balanceOf`
  grows with the reserve's **liquidity index**.
- **DebtToken** (`dUSDC`, `dUSDT`, …): represents variable debt. Its `balanceOf`
  grows with the reserve's **variable borrow index**.

Both inherit `ScaledTokenBase`, which stores **scaled balances** (principal at
index = 1 RAY) instead of nominal balances:

```
balanceOf(user) = scaledBalanceOf[user] * index / RAY
totalSupply()   = totalScaledSupply        * index / RAY
```

When the pool mints a claim for `amount`, it stores `amount * RAY / index`; as
the index rises, the same scaled balance is worth more underlying. Interest is
therefore never pushed per-user — only two indices and two per-second rates are
updated per reserve.

```mermaid
flowchart LR
    accTitle: Scaled Balance and Index Model
    accDescr: User actions store a scaled amount divided by the current index; interest grows the index and the reported balance grows with it, while the scaled ledger stays constant.

    action["User action<br/>supply, borrow, repay, withdraw"] --> scaled["Convert with current index<br/>scaled = amount × RAY / index"]
    scaled --> ledger[("Scaled ledger<br/>constant between actions")]
    time["Time passes"] --> index["Pool index grows<br/>linearIndex(index, ratePerSec, dt)"]
    index --> value["Reported balance<br/>scaledBalanceOf × index / RAY"]
    ledger --> value
    value --> redeem["Withdraw / repay / liquidate<br/>convert back with current index"]
```

`ScaledTokenBase` is the one deliberately hand-written ledger in the repo.
OpenZeppelin's `ERC20` keeps nominal balances, which cannot represent
`balanceOf = scaled × index` directly, so:

- `_update` is overridden to revert `LedgerTransferDisabled`.
- `mintScaled` / `burnScaled` / `transferScaled` are `onlyPool`, update the scaled
  ledger and emit standard `Transfer` events using the current index.
- `approve` reverts and `allowance` returns `0`: scaled tokens are non-transferable
  between users, and moving a position must go through the pool (liquidation
  transfer) so reward and health-factor accounting stay consistent.
- `setPool` is one-time; the pool address cannot be repointed.

### 2.2 Indices and interest accrual

Interest accrues linearly per second on cached ray rates (`WadRayMath`):

```
linearIndex(index, ratePerSec, dt) = index * (RAY + ratePerSec * dt) / RAY
```

Every reserve stores `liquidityIndex`, `variableBorrowIndex`,
`liquidityRate`, `variableBorrowRate` and `lastUpdateTimestamp`.

- View functions (`getLiquidityIndex`, `getVariableBorrowIndex`, `getReserveData`,
  user balances) project the index from `lastUpdateTimestamp` to `block.timestamp`
  without writing state.
- Mutating entry points call `_updateReserve(asset)`, which materialises both
  indices at the current timestamp and then recomputes rates via the IRM.
- Because projection and materialisation use the same linear formula, a view and a
  state poke at the same block agree exactly. More frequent materialisation
  slightly compounds (`r²·dt₁·dt₂` cross terms); this Aave-style behaviour is
  accepted and bounded by interaction frequency.

All arithmetic goes through OpenZeppelin `Math.mulDiv` (512-bit intermediate), so
products such as `amount * price * RAY` cannot silently overflow.

### 2.3 Interest rate model

`InterestRateModel` is shared across assets, parameterised per asset in ray APRs:

```
U = totalDebt / (availableLiquidity + totalDebt)            // ray, 0 if no debt
borrowAPR = base + slope1 * U                                  U <= kink
          = base + slope1 * kink + slope2 * (U - kink)         U >  kink
supplyAPR = borrowAPR * U * (1 - reserveFactor)
```

Borrow APR is capped at `MAX_BORROW_APR = 10 * RAY` (1000%). Rates are converted
to per-second ray rates by dividing by `365 days`. Parameters are validated on
write: `reserveFactor ≤ RAY`, `optimalUtilisation ≤ RAY`, each rate ≤ cap, and
`isConfigured(asset)` lets the pool refuse to list a borrowable asset before the
IRM has parameters (otherwise it would divide by zero on the curve).

### 2.4 Oracle

`OracleAdapter.getPrice(asset)` returns a wad (1e18) USD price.

- If a Chainlink feed is configured, the adapter reads `latestRoundData()` and
  rejects: `answer <= 0`; `roundId == 0` or `answeredInRound < roundId`;
  `updatedAt == 0`, `updatedAt > block.timestamp`, or older than the asset
  heartbeat (`default = 24h`, per-asset override). It also rejects feeds with
  `decimals > 18` and normalises `decimals < 18` up to 18 using `Math.mulDiv`.
- `setFeed` rejects the zero address, so a feed cannot be cleared to silently
  activate a fallback price. `setHeartbeat`/`setDefaultHeartbeat` cap at 7 days.
- If no feed is configured, a static fallback price may be used, but it is only
  valid for `FALLBACK_MAX_AGE = 7 days` after `setFallbackPrice` and must be set
  within a sane range (`0 < price ≤ 1_000_000e18`). Fallbacks are intended for
  local/test use; the Sepolia deploy script requires real feeds.

A stale price makes every price-dependent action revert: borrow, withdraw
(health-factor checks), liquidation and views. Repay works without an oracle read,
so users can always close debt.

---

## 3. StableRentPool

`StableRentPool is Ownable, ReentrancyGuard, Pausable`. It holds all underlying
tokens, owns the indices, and coordinates the oracle, IRM and reward distributor.

### 3.1 State layout

- `IOracleAdapter public immutable oracle`, `IInterestRateModel public immutable interestRateModel`
- `address public distributor`, `address public weth`
- `address[] public reserveList` (capped at 20) and `mapping(address => Reserve) _reserves`
- Each `Reserve` stores: `underlying`, `receiptToken`, `debtToken`, risk params,
  caps, `supplyEnabled`, `borrowEnabled`, `frozen`, `listed`, indices, cached
  per-second rates and `lastUpdateTimestamp`.

`getReserveData(asset)` exposes a view-only snapshot including projected indices,
`totalSupply`, `totalDebt` and `availableLiquidity`.

### 3.2 User accounting

For each reserve `i`, with `collateralValue = balance * price / 10^decimals`:

```
borrowPowerUSD    = Σ supplyBalance_i * price_i * ltv_i
HF numerator      = Σ supplyBalance_i * price_i * liquidationThreshold_i
totalDebtUSD      = Σ debtBalance_i * price_i        (rounded UP)
availableBorrows  = max(borrowPowerUSD - totalDebtUSD, 0)
healthFactor      = max           if the user has no scaled debt
                  = HF numerator / max(totalDebtUSD, 1)   otherwise
```

The pool tracks `hasScaledDebt` rather than checking `totalDebtUSD > 0`, so a
dust debt whose USD value rounds to zero still yields a finite health factor
instead of infinite. Debt USD is rounded up; collateral USD is rounded down.

### 3.3 Lifecycle

```mermaid
stateDiagram-v2
    accTitle: User Position Lifecycle
    accDescr: A user supplies collateral, optionally borrows against it, can add or repay debt, withdraw, and may be partially liquidated when the health factor drops below one.

    [*] --> Supplied: supply / depositETH
    Supplied --> Supplied: supply more / withdraw (HF >= 1)
    Supplied --> Indebted: borrow (HF >= 1)
    Indebted --> Indebted: borrow more / repay partial / withdraw (HF >= 1)
    Indebted --> Supplied: repay in full
    Supplied --> [*]: withdraw all
    Indebted --> PartiallyLiquidated: HF < 1
    PartiallyLiquidated --> Indebted: debt remains
    PartiallyLiquidated --> Supplied: debt fully covered
```

**Supply** (`supply`, `depositETH`)

1. `_listed(asset)`, non-zero amount/recipient, not paused, not frozen, supply enabled.
2. `_updateReserve(asset)` accrues indices; enforce `supplyCap` on `totalSupply + amount`.
3. Settle the recipient's rewards on the asset.
4. Mint `amount / liquidityIndex` scaled receipts (`DustAmount` if that rounds to 0).
5. Pull tokens with `SafeERC20.safeTransferFrom` (or wrap `msg.value` via
   `IWETH.deposit` for ETH), then `_recomputeRates(asset)`.

Supply is permissionless: `onBehalfOf` may differ from `msg.sender` (gifting a position).

**Borrow** (`borrow`)

1. Require `msg.sender == onBehalfOf` — no third party can create debt for a user.
2. Not paused/frozen, borrowing enabled; `_updateReserve`; check available
   liquidity and `borrowCap`.
3. Check `amount` value in USD ≤ `availableBorrowsUSD`.
4. Mint `amount / variableBorrowIndex` scaled debt.
5. Transfer underlying to `onBehalfOf`, then re-check `HF ≥ 1` (defence in depth)
   and recompute rates.

```mermaid
sequenceDiagram
    accTitle: Borrow Transaction Sequence
    accDescr: The pool validates consent and risk limits, accrues the reserve, mints scaled debt, transfers the asset, then rechecks the health factor before caching new rates.

    participant U as User
    participant P as StableRentPool
    participant O as OracleAdapter
    participant D as DebtToken
    participant T as Underlying token

    U->>P: borrow(asset, amount, onBehalfOf = msg.sender)
    P->>P: require consent, not paused, not frozen, borrow enabled
    P->>P: _updateReserve(asset)
    Note over P: Accrues indices and calls InterestRateModel for rates
    P->>P: Check available liquidity and borrow cap
    P->>O: getPrice(asset)
    O-->>P: priceWadUSD (reverts if stale or invalid)
    P->>P: getAccountData(onBehalfOf)
    P->>P: require requiredUSD <= availableBorrowsUSD
    P->>D: mintScaled(onBehalfOf, amount / variableBorrowIndex)
    P->>T: safeTransfer(onBehalfOf, amount)
    P->>P: Re-check health factor >= 1
    P->>P: _recomputeRates(asset)
    P-->>U: emit Borrow
```

**Repay** (`repay`)

- Permissionless (`msg.sender` may repay any `onBehalfOf`), never paused.
- `paid = min(amount, currentDebt)`; `type(uint256).max` repays in full.
- Burns rounded-up scaled debt (clamped to the user's scaled debt), pulls `paid`
  from the payer, recomputes rates. Returns `paid` so callers can handle the cap.

**Withdraw** (`withdraw`, `withdrawETH`)

1. Require `msg.sender == onBehalfOf`.
2. Paused blocks withdrawals only when the account has any scaled debt.
3. `_withdraw` accrues, settles rewards, converts amount to scaled receipts (or
   burns all for `type(uint256).max`), and if the user has debt requires
   `HF ≥ 1` after the burn.
4. Transfer tokens (or unwrap WETH and send ETH), **then** recompute rates so the
   curve reflects liquidity that has actually left.

**Liquidation** (`liquidateCall`)

- Permissionless, never paused. Rejects same-asset liquidation and self-liquidation.
- Accrues both collateral and debt reserves; requires `HF < 1`.
- Close factor is 50% of the borrower's debt balance (`CLOSE_FACTOR_WAD = 0.5e18`);
  `debtToCover = type(uint256).max` uses the max close.
- Seized collateral values the repaid debt in USD, adds `liquidationBonus`
  (capped at 20% at config time), and converts to collateral units.
- If seizure exceeds the borrower's collateral balance, collateral is capped and
  `debtCovered` is recomputed from that collateral value; if that exceeds the
  close factor, `debtCovered` clamps to max close and seizure is recomputed so
  payment and seizure always match.
- The liquidator pays `debtCovered` of the debt asset, receives the borrower's
  scaled receipt collateral via `transferScaled`, borrower's scaled debt is burned,
  rewards for borrower and liquidator are settled, and rates recomputed.

```mermaid
flowchart TD
    accTitle: Liquidation Calculation Flow
    accDescr: Shows how the pool caps repayment at the close factor, computes collateral seizure with bonus, clamps to the borrower collateral balance, and keeps payment matched to seizure.

    start["liquidateCall(collateralAsset, debtAsset, debtToCover, borrower)"] --> checks["Reject same asset / self / healthy HF<br/>Accrue collateral and debt reserves"]
    checks --> maxClose["maxClose = 50% of borrower debt balance"]
    maxClose --> requested{"debtToCover == max?"}
    requested -->|yes| cover["debtCovered = maxClose"]
    requested -->|no| cover2["debtCovered = debtToCover<br/>reject if > maxClose"]
    cover --> seized["seized = debtCovered value × (1 + bonus)<br/>converted to collateral units"]
    cover2 --> seized
    seized --> cap{"seized > borrower collateral?"}
    cap -->|no| settle["Burn scaled debt, settle rewards,<br/>move scaled collateral to liquidator,<br/>pull debtAsset from liquidator"]
    cap -->|yes| capColl["seized = full collateral balance<br/>debtCovered = collateral value / (1 + bonus)"]
    capColl --> clamp{"debtCovered > maxClose?"}
    clamp -->|yes| clamp2["debtCovered = maxClose<br/>recompute seized for debtCovered"]
    clamp -->|no| settle
    clamp2 --> settle
    settle --> rates["Recompute both rates<br/>emit LiquidationCall"]
```

### 3.4 Rewards

`claimRewards(asset)` routes through the pool to `RewardDistributor.claimFor`, so
claims are never pause-blocked. The pool also calls `distributor.settle(user, asset)`
before any change to a user's scaled supply balance (supply, withdraw, liquidation).

### 3.5 Admin and emergency controls

| Function | Effect / bounds |
|---|---|
| `addReserve(asset, receipt, debt, params)` | One-time listing. Tokens must be non-zero, distinct and report `underlying() == asset`; max 20 reserves; `borrowEnabled` requires IRM configured. Starts indices at `RAY`. |
| `configureReserve(asset, params)` | Bounds: `ltv ≤ liquidationThreshold ≤ 1e18`, `liquidationBonus ≤ 0.2e18`, plus caps/enable flags. |
| `setPaused(bool)` | `Pausable`. Blocks supply/borrow; withdraw only for debt-free users; repay, liquidate and reward claims stay open. |
| `freezeReserve(asset, bool)` | Blocks new supply and borrow for one reserve; repay/withdraw/liquidate remain available. |
| `setDistributor(addr)` | Rejects zero and requires `IDistributor(addr).pool() == address(this)`. |
| `setWeth(addr)` | Rejects zero. |
| `seedLiquidity(asset, amount)` | Admin transfers in borrow-only liquidity; accrues, pulls tokens via `safeTransferFrom`, recomputes rates. |
| `skimSurplus(asset, to)` | Transfers only `balance − max(totalSupply − totalDebt, 0)`: donated tokens and accumulated reserve-factor spread. Net user claims are mathematically unreachable by the skim. |
| `rescueETH(to)` | Recovers ETH forced in via `selfdestruct` or direct sends. |
| `receive()` | Accepts ETH only from the configured WETH contract (unwrap callback); direct sends revert `DirectEthNotAccepted`. |

### 3.6 Reentrancy

State-changing user entry points (`supply`, `depositETH`, `borrow`, `repay`,
`withdraw`, `withdrawETH`, `liquidateCall`, `claimRewards`) and admin movements
(`seedLiquidity`, `skimSurplus`, `rescueETH`) are `nonReentrant`. External token
calls use `SafeERC20`, which also handles USDT-style tokens that return no bool.
All state that determines health factor and rewards is updated before external
transfers.

---

## 4. RewardDistributor

Streams SRENT to suppliers of registered assets, indexed by **scaled** supply
balance (which is constant between index accruals and therefore avoids per-user
loops).

State per asset: `receiptTokens[asset]`, `emissionRate[asset]` (SRENT wad per
second), `rewardIndex[asset]` (ray per scaled unit), `lastRewardUpdate[asset]`,
and per user `userRewardIndex` / `accruedRewards`.

```
rewardIndexNow = index + emissionRate * dt * RAY / totalScaledSupply
user delta     = scaledBalance * (indexNow - userIndex) / RAY
```

- `setPool` and `setRewardToken` are **one-time** wiring setters, preventing a
  later repoint that would desynchronise pool settlement or swap the reward asset.
- `registerAsset(asset, receipt)` checks `receipt.underlying() == asset`; if an
  asset already has a receipt, it settles accrual on the old token before replacing it.
- `setEmissionRate` settles the index at the old rate first and bounds the rate at
  `1_000_000e18` SRENT/sec.
- `settle(user, asset)` is pool-only and `nonReentrant`: bumps the index, accrues
  `delta` into `accruedRewards`, and snapshots `userRewardIndex`. Emits `Settled`
  with the amount settled in that call (not cumulative).
- `claim(asset)` / `claimFor(user, asset)` / `claimAll()` pay accrued SRENT.
  Payment is **partial if the budget is short**: it pays `min(amount, balance)`
  and leaves the residual accrued, so late claimers are never permanently locked
  out. It reverts `RewardsExhausted` only when the distributor balance is zero.
  `claimAll` skips assets with nothing accrued and is not atomic across assets
  (a zero-balance asset simply yields nothing extra).

`SrentToken` mints the entire fixed supply once in its constructor (80M to the
distributor as reward budget, 20M to treasury) and has no mint function.

---

## 5. Security invariants

These are the properties the implementation and regression tests aim to preserve:

1. **Only the pool moves scaled positions.** `mintScaled`, `burnScaled` and
   `transferScaled` are `onlyPool`; `approve`/`allowance` cannot create spendable
   allowances; `setPool` is one-time.
2. **No third-party debt or withdrawal.** `borrow`, `withdraw` and `withdrawETH`
   require `msg.sender == onBehalfOf`.
3. **Debt can always be repaid.** `repay` and `liquidateCall` are not pause-gated
   and `repay` does not read the oracle or check caps.
4. **Health factor is conservative.** Debt USD rounds up, collateral USD rounds
   down, dust debt still has finite HF, and every borrow/withdraw with debt
   revalidates `HF ≥ 1`.
5. **Liquidation pays what it seizes.** Close factor and collateral-balance clamps
   are followed by recomputation of the paired seized/debt amount.
6. **Reward accounting follows scaled balances.** Settlement occurs before every
   pool-driven mint/burn/transfer of receipt tokens; `RewardDistributor` trusts
   only the pool.
7. **Price safety.** Oracle answers must be positive, complete and fresh;
   fallbacks expire; feeds cannot be cleared; heartbeat is bounded.
8. **No silent value loss.** Surplus can be skimmed without touching net claims;
   forced ETH is rescuable; direct ETH sends revert.
9. **No trapdoor configuration.** IRM parameters, risk parameters, caps and
   emission rates have bounds; reserve count is capped; listings validate token
   underlying and uniqueness.

Accepted limitations for this testnet build (documented in `docs/07`):
single-step `Ownable` (hand ownership to a multisig via `OWNER_ADDRESS`),
standard ERC20 assumption (no fee-on-transfer/rebasing listings), and the linear
index compounding noted in §2.2.

---

## 6. Deployment wiring

`script/Deploy.s.sol` deploys and wires everything in dependency order:

1. Validate chain (`31337` anvil or `11155111` Sepolia only).
2. Resolve tokens/feeds/treasury from env. On Sepolia, `WBTC_ADDRESS`,
   `WETH_ADDRESS`, `USDC_ADDRESS`, `USDT_ADDRESS`, all four `*_FEED` variables
   and `TREASURY_ADDRESS` are mandatory. On anvil, missing tokens/feeds are
   deployed as mocks with a loud `MOCK MODE` log.
3. Deploy `OracleAdapter` and wire feeds/heartbeats; deploy `InterestRateModel`
   and set per-asset params.
4. Deploy `RewardDistributor` with zero pool/token, deploy `SrentToken` to it and
   the treasury, then `setRewardToken` once.
5. Deploy `StableRentPool(oracle, irm, distributor, weth)` and
   `distributor.setPool(pool)`.
6. For each asset: deploy `ReceiptToken`/`DebtToken`, call their one-time
   `setPool(pool)`, list the reserve, and register WBTC/WETH with the distributor.
7. Set emission rates, seed USDC/USDT via `SafeERC20.forceApprove` + `seedLiquidity`.
8. If `OWNER_ADDRESS` is set, transfer ownership of all contracts there.

```mermaid
flowchart TD
    accTitle: Deployment Wiring Order
    accDescr: The deploy script validates the chain and environment, deploys core modules, wires one-time dependencies, lists reserves, seeds borrow liquidity, and optionally transfers ownership.

    chain["Validate chainId<br/>31337 anvil or 11155111 Sepolia"] --> env{"Sepolia?"}
    env -->|yes| req["Require real token, feed, and treasury env vars"]
    env -->|no| mock["Deploy MockERC20, MockWETH, MockPriceFeed<br/>for missing env values"]
    req --> oracle["OracleAdapter<br/>setFeed + setHeartbeat"]
    mock --> oracle
    oracle --> irm["InterestRateModel<br/>setParams per asset"]
    irm --> dist["RewardDistributor(0, 0)<br/>SrentToken(distributor, treasury)<br/>setRewardToken"]
    dist --> pool["StableRentPool(oracle, irm, distributor, weth)<br/>distributor.setPool(pool)"]
    pool --> reserves["Per asset: ReceiptToken and DebtToken<br/>setPool(pool), addReserve, registerAsset"]
    reserves --> seed["setEmissionRate<br/>seedLiquidity(USDC, USDT)"]
    seed --> owner["If OWNER_ADDRESS set:<br/>transfer ownership of all contracts"]
```

Optional env: `SEED_USDC`, `SEED_USDT` (default `1_000_000e6`), `OWNER_ADDRESS`.

```bash
# local anvil (mock tokens/feeds)
anvil --port 8547
forge script script/Deploy.s.sol:Deploy \
  --rpc-url http://127.0.0.1:8547 \
  --private-key <anvil-key> --broadcast

# Sepolia
forge script script/Deploy.s.sol:Deploy \
  --rpc-url "$SEPOLIA_RPC_URL" \
  --private-key "$DEPLOYER_PRIVATE_KEY" --broadcast --verify
```

Reserve defaults deployed: WBTC (ltv 70%, LT 75%, bonus 5%), WETH (ltv 75%,
LT 80%, bonus 5%) are supply/collateral only; USDC/USDT are borrow-only with
ltv/LT/bonus 0 and borrow caps equal to the seeded amount. IRM: WBTC/WETH
0/10%/100% at 80% kink; USDC/USDT 2%/8%/100% at 90% kink; reserve factor 10%.

---

## 7. Building and testing

```bash
forge fmt --check
forge build
forge test            # 69 tests across 3 suites
forge test -vvv --match-test <name>
forge coverage
```

Test layout:

- `test/StableRentTestBase.sol` — deploys the full stack with mock tokens/feeds,
  adds four reserves, seeds USDC/USDT, and provides helpers (`_supplyWETH`,
  `_supplyWBTC`, `_mintUsdc`, `_unhealthyAlice`, …).
- `test/StableRentPool.t.sol` — supply/borrow/repay/withdraw/liquidation flows,
  caps, pause/freeze semantics, access control, fuzz tests, and regression tests
  for each security-audit fix (consent checks, parameter bounds, skim/rescue,
  scaled-token approval, …).
- `test/OracleAndRewards.t.sol` — price staleness/validity, IRM curve maths,
  reward accrual/settlement, partial payout on budget exhaustion, emission bounds.

---

## 8. Extending the protocol

- **New reserve:** deploy `ReceiptToken` and `DebtToken` with the asset's decimals,
  call `setPool(pool)` on both, ensure IRM params exist if it will be borrowable,
  then `pool.addReserve(...)` and optionally `distributor.registerAsset(...)`.
- **New reward asset / budget:** SRENT is fixed-supply and wired once into the
  distributor; a different token requires a new distributor and pool
  `setDistributor` (subject to the `pool()` back-reference check).
- **Interface consumers:** the frontend reads `getReserveData`, `getAccountData`,
  `getLiquidityIndex`/`getVariableBorrowIndex` and `RewardDistributor.pendingRewards`.
  Rates returned on-chain are per-second ray; the UI annualises by multiplying by
  `31,536,000` seconds. USD values from `getAccountData` are wad `1e18`.
