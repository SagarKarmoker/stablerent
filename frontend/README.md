# StableRent Frontend

React + TypeScript + Vite dApp for the StableRent Sepolia testnet lending protocol
(supply WBTC/WETH/ETH → borrow USDC/USDT → repay → withdraw, earn SRENT).
Normative docs: `../design.md`, `../docs/04-frontend-spec.md`, `../docs/01-requirements.md`.

## Stack

- React 18 + TypeScript + Vite 5
- wagmi 2 + viem 2 (injected + optional WalletConnect, Sepolia + anvil chains)
- @tanstack/react-query 5
- react-router-dom 6
- **Plain CSS** (`src/styles.css`) with the `design.md` tokens as CSS variables —
  see "Deviations" below (the spec asked for Tailwind; plain CSS keeps the build robust).

## Run

```bash
cp .env.example .env   # fill VITE_* values after contracts deploy (see below)
npm install
npm run dev            # http://localhost:5173
```

## Build / test

```bash
npm run build          # tsc -b && vite build
npm run typecheck      # tsc -b --noEmit
npm test               # vitest unit tests (formatting, HF banding, validation)
```

## How addresses get wired after contracts deploy

1. Deploy StableRentPool, RewardDistributor and tokens to Sepolia (or anvil 31337)
   with the Foundry scripts in `../script/`, and note the deployed addresses.
2. Copy `.env.example` to `.env` and set:
   - `VITE_POOL_ADDRESS`, `VITE_REWARD_DISTRIBUTOR_ADDRESS`
   - `VITE_WBTC_ADDRESS`, `VITE_WETH_ADDRESS`, `VITE_USDC_ADDRESS`, `VITE_USDT_ADDRESS`, `VITE_SRENT_ADDRESS`
   - optionally `VITE_SEPOLIA_RPC_URL`, `VITE_ANVIL_RPC_URL`, `VITE_WALLETCONNECT_PROJECT_ID`
3. Restart `npm run dev` (or rebuild). Vite inlines `VITE_*` vars at build time —
   a rebuild is required after changing `.env` for production builds.

Until then every address defaults to the zero address ("not configured") and the UI
shows a clear **"Contracts not deployed/configured yet — deploy to Sepolia/anvil and
set VITE_* addresses"** banner instead of crashing. Nothing is hardcoded.

## Structure

```
src/
  main.tsx            providers (Wagmi, React Query, Router)
  App.tsx             routes: / · /app · /app/dashboard · /app/rewards · /faucet · /help
  styles.css          design.md tokens as CSS variables + component styles
  lib/
    addresses.ts      chain ids, env-driven addresses, asset config, explorer links
    abis.ts           StableRentPool / RewardDistributor / ERC20 ABIs (shared interface)
    format.ts         units/USD/rate/HF formatting, validation, error decoding (unit-tested)
    wagmi.ts          wagmi config (sepolia + anvil, injected + optional WalletConnect)
  hooks/
    usePoolData.ts    useAccountData, useBalances, usePoolLiquidity, useReserveData, usePendingRewards
    usePoolActions.ts supply/depositETH, borrow, repay, withdraw/withdrawETH, approve, claim/claimAll
  components/         TestnetBanner, Header, ConnectWalletButton, HealthFactorMeter,
                      ActionModal (approve→execute stepper), AssetRow, StatCard, NotConfigured
  pages/              Landing, Markets, Dashboard, Rewards, Faucet, Help
```

## Behaviour notes

- **Network guard:** connected wallets on a chain other than Sepolia (11155111) or
  local anvil (31337) see a "Switch to Sepolia" button and all tx CTAs are disabled.
- **Transactions:** ActionModal validates locally (amount > 0, wallet balance,
  borrow liquidity/borrow power when data is available), runs approve → execute with
  `writeContract` + `waitForTransactionReceipt`, shows an Etherscan (Sepolia) link,
  decodes revert/user-rejection errors, and invalidates queries on success.
  USDT gets the allowance reset-to-zero quirk handled. ETH supply uses payable
  `depositETH`; ETH withdraw offers an "unwrap" toggle via `withdrawETH`.
- **Amounts:** viem `parseUnits`/`formatUnits` per asset decimals
  (WBTC 8, WETH/ETH/SRENT 18, USDC/USDT 6).

## Deviations / open items

1. **CSS instead of Tailwind** (as instructed for robustness): design tokens from
   `design.md` are CSS variables in `src/styles.css`; no Tailwind toolchain.
2. **`getReserveData` typing is a placeholder.** The exact tuple is finalized by the
   Solidity workstream in parallel. `src/lib/abis.ts` declares a conventional
   `[liquidityIndex, currentLiquidityRate, currentVariableBorrowRate]` (ray) tuple and
   `extractReserveRates` in `lib/format.ts` decodes permissively — an unexpected shape
   renders "—" instead of crashing. Reconcile the ABI entry against the deployed ABI.
3. **`getAccountData` USD/HF scaling assumed:** USD fields at 8 decimals (Chainlink
   style), health factor in wad (1e18). Confirm against the deployed pool.
4. **No per-asset supplied/debt reads:** the shared interface exposes only aggregate
   `getAccountData`. Dashboard/Markets show aggregates + wallet balances; per-asset
   position rows will populate once aToken-style balance reads are exposed.
5. **No oracle price reads in the UI yet:** USD estimates and the borrow-power USD
   check are shown as unavailable/skipped rather than guessed.
6. **Build does not fail when addresses are unset** (spec §7 suggested failing
   non-local builds); instead the UI renders the not-configured state so the MVP is
   demoable before deployment.

## Unverified until contracts are deployed

End-to-end supply/borrow/repay/withdraw/claim flows, real APY/APR values from
`getReserveData`, HF/USD scaling, `depositETH`/`withdrawETH` semantics, and reward
accrual all require the deployed contracts on Sepolia/anvil. Unit tests cover the
formatting/validation helpers only.
