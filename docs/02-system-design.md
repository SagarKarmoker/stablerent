# 02 — System Design (HLD + LLD)

## 1. Architecture overview

```mermaid
flowchart LR
  subgraph Browser["React dApp (Vite + TS)"]
    UI["Pages: Markets / Dashboard / Rewards / Faucet"]
    WAGMI["wagmi + viem<br/>wallet, reads, writes"]
    CACHE["TanStack Query<br/>(RPC read cache)"]
    UI --> WAGMI
    UI --> CACHE
  end
  Wallet["User wallet<br/>(MetaMask etc.)"]
  WAGMI -->|"sign tx"| Wallet
  WAGMI -->|"JSON-RPC reads/writes"| RPC["Sepolia RPC<br/>(Alchemy/Infura/public)"]
  RPC --> Pool
  subgraph Chain["Sepolia testnet (11155111)"]
    Pool["StableRentPool<br/>supply · borrow · repay · withdraw · liquidate"]
    AT["Receipt tokens<br/>(aWBTC / aWETH / aETH*)"]
    DT["Debt tokens<br/>(variable USDC/USDT)"]
    IRM["InterestRateModel<br/>(kinked utilisation)"]
    Oracle["OracleAdapter<br/>Chainlink feeds + fallback"]
    Rewards["RewardDistributor<br/>SRENT streaming"]
    SRENT["SRENT token (ERC-20, fixed supply)"]
    Pool --> AT
    Pool --> DT
    Pool --> IRM
    Pool --> Oracle
    Pool --> Rewards
    Rewards --> SRENT
  end
  CL["Chainlink Sepolia<br/>price aggregators"] --> Oracle
  Seeds["Admin-seeded borrow liquidity<br/>USDC / USDT (treasury)"] -->|"transfer at deploy / topUp"| Pool
  subgraph Offchain["Off-chain (MVP-lite)"]
    Events["Event indexer / Etherscan<br/>tx links + history"]
    Monitor["Monitoring & alerts<br/>(HF watch, pause)"]
  end
  Pool -->|"events"| Events
  Monitor -->|"reads"| RPC
```

\* ETH supplies settle into the WETH market (D-2); a single `aWETH` receipt serves
both WETH and native-ETH deposits.

## 2. Contract architecture (LLD summary — detail in doc 03)

| Contract | Responsibility | Key dependencies |
|---|---|---|
| `StableRentPool` | Core ledger: reserves, indices, supply/borrow/repay/withdraw, HF checks, liquidation, pause, caps | OracleAdapter, IRM, tokens, distributor |
| `ReceiptToken` (×3 assets) | aToken-style ERC-20 minted/burned by Pool; balance = supply × liquidity index | Pool only (`mint/burn` gated) |
| `DebtToken` (×2 assets) | Variable-debt ERC-20 (non-transferable, scaled balance) | Pool only |
| `InterestRateModel` | Given utilisation → borrow APR; supply APY = borrow APR × utilisation × (1−reserveFactor) | Params per asset |
| `OracleAdapter` | `getPrice(asset)` from Chainlink; staleness/decimals normalisation; mock fallback on anvil | Chainlink aggregators |
| `SrentToken` | Fixed-supply ERC-20 (`SRENT`, 18dp) | — |
| `RewardDistributor` | Per-asset emission rates (SRENT/sec), reward-per-token index, `claim()` | Pool (supply hooks), SRENT custody |
| `MockERC20` / `MockWETH` (test/fork only) | Local & fork test assets, faucet minting | — |

Trust boundaries: only `StableRentPool` can mint/burn receipt+debt tokens; only
`RewardDistributor` holds the SRENT reward allocation; `Admin` configures params
(and is the pause guardian). Users never custody keys anywhere but their wallet.

## 3. Core flows

### 3.1 Supply (WBTC / WETH / ETH)

```mermaid
sequenceDiagram
  actor U as User
  participant FE as React UI
  participant P as StableRentPool
  participant R as RewardDistributor
  U->>FE: amount + asset
  FE->>FE: balance & cap checks, USD estimate
  alt ERC-20 asset
    FE->>P: approve(asset, amount) [if allowance insufficient]
  end
  FE->>P: supply(asset, amount) / depositETH{value}
  P->>P: updateIndices(asset) · updateRewardIndex(asset)
  P->>P: transferFrom / wrap ETH→WETH
  P->>P: mint scaled receipt balance
  P-->>FE: Supply(user, asset, amount)
  FE-->>U: success + new balance / HF
```

### 3.2 Borrow USDC/USDT

```mermaid
sequenceDiagram
  actor U as User
  participant FE as React UI
  participant P as StableRentPool
  U->>FE: amount (≤ borrow power, ≤ liquidity)
  FE->>P: getAccountData(user) → HF preview
  U->>FE: confirm (HF after ≥ 1.0 shown)
  FE->>P: borrow(asset, amount)
  P->>P: updateIndices · check HF after · liquidity check
  P->>P: mint scaled debt, transfer asset to user
  P-->>FE: Borrow(user, asset, amount)
  FE-->>U: success, link to Sepolia Etherscan
```

### 3.3 Repay → Withdraw

```
repay(asset, amount)  → burn debt (principal+interest), return funds to pool
withdraw(asset, amt)  → allowed iff HF_after ≥ 1.0 (or debt == 0); burns receipt, sends asset
depositETH withdrawal → unwrap option returns native ETH to user
```

### 3.4 Liquidation

```
HF(user) < 1.0
liquidator.liquidateCall(debtAsset, collateralAsset, debtToCover, borrower)
  → requires HF < 1, cover ≤ 50% of debt (close factor)
  → repay debtAsset from liquidator, seize collateral × (1 + liquidationBonus)
  → emits LiquidationCall(...)
```

### 3.5 Rewards

```
Supply/withdraw/claim hooks → RewardDistributor accrues userPending = balance × (indexDelta)
UI reads pendingRewards(user, asset) → Claim button → distributor.claim() → SRENT transfer
Emissions are per-asset SRENT/sec, admin-tunable; pool of SRENT pre-funded at deploy (D-5)
```

## 4. Data model (on-chain state, per reserve)

| Field | Meaning |
|---|---|
| `liquidityIndex` (ray) | Cumulative supply growth index |
| `variableBorrowIndex` (ray) | Cumulative borrow growth index |
| `liquidityRate` / `variableBorrowRate` (ray) | Current per-second rates (annualised ÷ seconds/year) |
| `totalScaledSupply` / `totalScaledDebt` | Index-scaled totals (× index = underlying) |
| `availableLiquidity` | `poolBalance − scaledDebtDebtPortion` tracked explicitly per reserve |
| `lastUpdateTimestamp` | Index accrual checkpoint |
| `config.LTV / liquidationThreshold / liquidationBonus / reserveFactor / caps / flags` | Risk params (doc 03 §5) |
| `paused / frozen` | Per-reserve + global pause |

User position = scaled balances in receipt/debt tokens + reward index snapshot per asset.

## 5. Frontend architecture (detail in doc 04)

React + Vite + TypeScript. `wagmi` (wallet + contract reads/writes via viem ABIs),
TanStack Query for read caching keyed by `(chainId, address, block)`. No backend in MVP:
all reads are direct RPC; history comes from Etherscan links + event reads where cheap.
Production build is static — any static host (Vercel/Netlify/IPFS) works.

## 6. Environments

| Env | Chain | Contracts | Use |
|---|---|---|---|
| Local | anvil (31337) | Fresh deploy via `forge script`, mock tokens + mock oracle | Unit/invariant tests, dev |
| Fork | Sepolia fork (anvil `--fork-url`) | Real Sepolia addresses | Fork tests of oracle/token quirks |
| Sepolia | 11155111 | Scripted deploy, verified on Etherscan | Demo / manual QA / invite testing |
| Mainnet | — | **Never deployed** (scripts assert chainId) | — |

## 7. Cross-cutting

- **Events everywhere** (indexable history, monitoring): see doc 03 §7.
- **Read-your-writes:** after a tx, invalidate relevant Query keys and refetch at new block.
- **Failure posture:** stale oracle → borrow/liquidation revert; repay & claim still work.
