# 04 — Frontend Specification (React)

## 1. Stack & project layout

React 18+ · TypeScript · Vite · wagmi + viem · TanStack Query · Tailwind CSS (tokens from
[`design.md`](../design.md)) · React Router. No backend in MVP.

```
src/
  app/        routes, providers (WagmiProvider, QueryClientProvider)
  pages/      Landing, Markets, Dashboard, Rewards, Faucet, Help
  components/ AssetRow, HealthFactorMeter, TxModal, AmountInput, StatCard, ConnectButton, TestnetBanner
  hooks/      useAccountData, useReserveData, useSupply, useBorrow, useRepay, useWithdraw, useClaim
  lib/        addresses.ts (per-chain, Sepolia only), format.ts (units/USD), abis/
  styles/     tailwind theme = design.md tokens
```

## 2. Routes & screens

| Route | Screen | Data | Primary action |
|---|---|---|---|
| `/` | Landing: hero, live market stats, how-it-works, risk/testnet notice | Reserve snapshots (read-only) | Launch App → `/app` |
| `/app` | Markets: summary cards (supplied/borrowed), `Your supplies`/`Your borrows` tables, `Assets to supply` (WBTC/WETH/ETH rows, supply APY, wallet balance), `Assets to borrow` (USDC/USDT rows, borrow APR, liquidity) | `getReserveData` ×5, `balanceOf`, `getAccountData` | Supply / Borrow per row |
| `/app/dashboard` | Net APY, Health Factor meter, position tables, unclaimed SRENT | account + reward reads | Claim / Repay / Withdraw |
| `/app/rewards` | SRENT earned vs claimed, per-asset emission, pending amounts | distributor reads | Claim (per asset / all) |
| `/faucet` | Sepolia faucet guidance + links (ETH, USDC, USDT, WBTC test tokens), local note | static | External links |
| `/help` | Risks, liquidation, glossary, contracts table (Etherscan links), disclaimers | static | — |

Asset action opens a modal/drawer (tabs: Supply · Borrow · Withdraw · Repay as applicable)
— never a separate page per action in MVP.

## 3. Wallet & network behaviour

- Connect via injected wallet (MetaMask) and WalletConnect (`wagmi` connectors).
- Chain guard: if `chainId ≠ 11155111`, banner + button become **"Switch to Sepolia"**
  (calls `wallet_switchEthereumChain`, adds network 11155111 if unknown); all tx CTAs disabled.
- Disconnected: markets are browsable read-only; action buttons prompt connect.
- Address display: `0x1234…5678` with copy-on-click; full address tooltip.
- All writes via viem `writeContract`; simulate (`estimateGas`/simulateContract) before send
  where supported — revert reason decoded and shown human-readably (custom errors from doc 03).

## 4. Transaction flow (approve → execute → confirm)

```
1. Validate locally: amount > 0, ≤ balance, ≤ borrow power / liquidity, HF preview ok
2. If ERC-20 & allowance < amount → approve tx (stepper step 1), wait receipt
3. Execute action tx (step 2), wait receipt
4. On success: invalidate queries [accountData, reserves, balances, rewards], toast + Etherscan link
5. On revert/user-reject: stepper shows decoded reason, state unchanged (query refetch anyway)
```

ETH supply uses payable `depositETH`; ETH withdraw offers "receive ETH (unwrap)" toggle →
`withdrawETH`. `USDT` approve quirk: if existing non-zero allowance, reset to 0 first or
use `approve(amount)` per SafeERC20-tested flow (mirror contract test behaviour).

## 5. Data & formatting rules

- Raw chain values are `bigint`; format with viem `formatUnits` per token decimals (from contract reads, default table in doc 01).
- USD values: `amount × oraclePrice`, displayed `$#,##0.00` (`Intl.NumberFormat`, en-US).
- APY/APR: percent with 2dp; rates are variable — label `variable` everywhere, tooltip explains utilisation curve.
- Health factor: numeric + meter; `<1.0` danger, `1.0–1.5` warning, `>1.5` success; no debt → `—` (∞).
- Loading: skeleton rows; error: inline retry + RPC hint; stale data: subtle "updating…" after tx.
- Query keys include `chainId + contractAddress + userAddress`; `refetchInterval` ~12s for rates/HF on dashboard.

## 6. Edge cases the UI must handle

| Case | Behaviour |
|---|---|
| Insufficient wallet balance | Inline error, CTA disabled, "Get test tokens" link → `/faucet` |
| Exceeds borrow power / liquidity | Show max allowed computed from `getAccountData`; clamp hint |
| Withdraw would make HF < 1 | Block with explanation + link to Repay tab |
| Zero/unseeded borrow liquidity (USDC/USDT pool empty) | Borrow CTA disabled: "Borrow liquidity unavailable (testnet seeding)" |
| Paused/frozen reserve | Row badge; actions disabled with reason |
| Reward budget exhausted | Claim disabled: "SRENT rewards ended for this testnet deploy" |
| Stale oracle price (read reverts) | Banner on markets/dashboard: prices unavailable, borrows paused by contract |
| Tx pending | Stepper modal locks duplicate submits |
| Wallet on wrong network | See §3 |

## 7. Config

`.env` (see doc 06): `VITE_SEPOLIA_RPC_URL` (optional override), `VITE_WALLETCONNECT_PROJECT_ID`,
contract addresses injected at build from deploy output (`src/lib/addresses.ts`, chain-keyed,
Sepolia + anvil entries). Build fails if Sepolia addresses are unset for non-local builds.

## 8. Quality gates

`npm run lint` · `tsc --noEmit` · `vitest` unit tests (formatting, HF display, validation logic) ·
Playwright smoke (landing renders, wrong-network banner, connect-button states) against anvil fork.
