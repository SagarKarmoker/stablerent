<h1 align="center">StableRent</h1>
<p align="center"><strong>Overcollateralised lending on Ethereum Sepolia testnet</strong></p>
<p align="center">
  Supply WBTC · WETH · ETH &nbsp;→&nbsp; Borrow USDC · USDT &nbsp;→&nbsp; Earn SRENT rewards
</p>
<p align="center">
  <img alt="Network: Sepolia testnet only" src="https://img.shields.io/badge/Network-Sepolia%20(11155111)-978EFF?style=flat-square" />
  <img alt="Solidity" src="https://img.shields.io/badge/Solidity-0.8.26-363636?style=flat-square&logo=solidity&logoColor=white" />
  <img alt="Foundry" src="https://img.shields.io/badge/Foundry-forge%20%2B%20cast-orange?style=flat-square" />
  <img alt="React" src="https://img.shields.io/badge/React-18%20%2B%20TypeScript-61DAFB?style=flat-square&logo=react&logoColor=black" />
  <img alt="License MIT" src="https://img.shields.io/badge/License-MIT-success?style=flat-square" />
</p>

> ⚠️ **Testnet only — no mainnet deployment exists or is planned in this codebase.**
> Sepolia tokens have no value. The contracts and UI structurally refuse mainnet chain IDs.
> This is an unaudited educational MVP, not financial advice.

---

## Screenshots

| Landing | Markets |
|---|---|
| ![Landing page with animated 3D hero](docs/screenshots/landing-hero.png) | ![Markets page with supply and borrow tables](docs/screenshots/markets.png) |

| Live markets, how-it-works and SRENT sections |
|---|
| ![Landing sections: live markets table and feature cards](docs/screenshots/landing-sections.png) |

## Features

- **Supply** WBTC (8dp), WETH (18dp) and native ETH (wrapped internally, unwrapped on withdraw) and earn variable interest driven by borrower utilisation
- **Borrow** USDC / USDT against collateral, capped by borrow power (collateral × LTV) with a hard health-factor ≥ 1.0 check
- **Repay** partial or full (including a `type(uint256).max` "full" sentinel); repay is never pausable
- **Withdraw** principal + accrued interest once debt is repaid; withdrawals that would breach HF < 1.0 are blocked
- **SRENT rewards** — fixed-supply platform token streamed per-second to WBTC/WETH/ETH suppliers, claimable anytime without touching the position
- **Liquidation** — permissionless, 50% close factor, bonus seizure capped at the borrower's collateral
- **Chainlink oracle adapter** with staleness/round checks (borrow paths revert on stale prices; repay/claim keep working)
- **Admin controls** — per-reserve risk parameters, supply/borrow caps, kinked-utilisation interest model, global pause + per-reserve freeze
- **React dApp** — wallet + Sepolia network guard, approve→execute transaction stepper, health-factor meter, live on-chain market data, Etherscan links

### Assets

| Asset | Supply | Borrow | Decimals |
|---|:---:|:---:|:---:|
| WBTC | ✅ | | 8 |
| WETH | ✅ | | 18 |
| ETH (native) | ✅ | | 18 |
| USDC | | ✅ | 6 |
| USDT | | ✅ | 6 |
| SRENT | reward token | | 18 |

> Borrow liquidity (USDC/USDT) is seeded by the treasury on testnet — stablecoins are borrow-only in the MVP — and recycles through borrows, repays and interest.

## Tech stack

| Layer | Choice |
|---|---|
| Smart contracts | Solidity 0.8.26, Foundry (`forge` / `cast` / `anvil`), OpenZeppelin Contracts v5.7.0 (latest) (ERC20, Ownable, Pausable, ReentrancyGuard, SafeERC20, Math) |
| Frontend | React + TypeScript + Vite, wagmi + viem, TanStack Query, React Router, plain CSS design tokens |
| Network | Ethereum **Sepolia (11155111)**; local anvil (31337) for development |
| Prices | Chainlink Sepolia aggregators (mock feeds on anvil) |
| UI | Light Aave-inspired design system (measured tokens) + interactive 3D hero canvas |

## Architecture

```mermaid
flowchart LR
  subgraph Browser["React dApp"]
    UI["Markets · Dashboard · Rewards"]
    WAGMI["wagmi + viem"]
    UI --> WAGMI
  end
  WAGMI -->|sign tx| Wallet["User wallet"]
  WAGMI -->|JSON-RPC| RPC["Sepolia / anvil RPC"]
  RPC --> Pool["StableRentPool<br/>supply · borrow · repay<br/>withdraw · liquidate"]
  Pool --> IRM["InterestRateModel<br/>kinked utilisation"]
  Pool --> Oracle["OracleAdapter<br/>Chainlink + staleness"]
  Pool --> Dist["RewardDistributor<br/>SRENT streaming"]
  Dist --> SRENT["SRENT (fixed supply)"]
  Pool --> Receipt["Receipt tokens (scaled)"]
  Pool --> Debt["Debt tokens (scaled)"]
  CL["Chainlink feeds"] --> Oracle
```

## Quickstart

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation) (`forge`, `cast`, `anvil`)
- Node.js ≥ 20 and npm
- A browser wallet (MetaMask recommended) with a throwaway testnet account

### 1 · Smart contracts

```bash
forge build
forge test                      # 60 tests (unit + fuzz)

anvil --port 8547 &             # local chain (chainId 31337)
forge script script/Deploy.s.sol:Deploy \
  --rpc-url http://127.0.0.1:8547 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
  --broadcast                   # default anvil account #0 — local dev only!
```

The deploy script asserts the chain is anvil (31337) or Sepolia (11155111), deploys
mock tokens/feeds on anvil (env-provided addresses on Sepolia), wires all contracts,
configures reserves, funds the reward distributor and seeds borrow liquidity.

### 2 · Frontend

```bash
cd frontend
npm install
cp .env.example .env            # set VITE_* contract addresses (see table below)
npm run dev                     # http://localhost:5173
```

> A pre-wired `frontend/.env` for the deterministic anvil deployment above is included
> for local development (git-ignored). For Sepolia, deploy first (below), then paste the
> printed addresses into `frontend/.env` and restart the dev server.

### 3 · Try the full lifecycle (anvil)

```bash
# account #1 supplies 1 ETH, borrows 1,000 USDC, warps a day, claims SRENT, repays, withdraws
POOL=0x4A679253410272dd5232B3Ff7cF5dbB88f295319
USDC=0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0
cast send $POOL "depositETH(uint256,address)" 1000000000000000000 \
  0x70997970C51812dc3A010C7d01b50e0d17dc79C8 --value 1ether \
  --rpc-url http://127.0.0.1:8547 \
  --private-key 0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d
cast send $POOL "borrow(address,uint256,address)" $USDC 1000000000 \
  0x70997970C51812dc3A010C7d01b50e0d17dc79C8 \
  --rpc-url http://127.0.0.1:8547 \
  --private-key 0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d
```

### Sepolia deployment

```bash
export SEPOLIA_RPC_URL="https://<your-provider>/v1/<key>"
export PRIVATE_KEY="0x<throwaway-testnet-key>"   # never a funded key
forge script script/Deploy.s.sol:Deploy \
  --rpc-url $SEPOLIA_RPC_URL --broadcast --verify
```

Then copy the printed addresses into `frontend/.env` (see guide in
[`docs/06-deployment-ops.md`](docs/06-deployment-ops.md)).

## Configuration

### Frontend (`frontend/.env`)

| Variable | Description |
|---|---|
| `VITE_POOL_ADDRESS` | `StableRentPool` address |
| `VITE_REWARD_DISTRIBUTOR_ADDRESS` | `RewardDistributor` address |
| `VITE_WBTC_ADDRESS` / `VITE_WETH_ADDRESS` | Supply token addresses |
| `VITE_USDC_ADDRESS` / `VITE_USDT_ADDRESS` | Borrow token addresses |
| `VITE_SRENT_ADDRESS` | SRENT token address |
| `VITE_SEPOLIA_RPC_URL` | Optional Sepolia RPC override |
| `VITE_ANVIL_RPC_URL` | Anvil RPC (default `http://127.0.0.1:8547` in the shipped local env) |
| `VITE_WALLETCONNECT_PROJECT_ID` | Optional WalletConnect project ID |

Zero address / unset = "not configured" — the UI shows an explicit onboarding state instead of failing.

### Deploy script (`script/Deploy.s.sol`)

| Variable | Default | Description |
|---|---|---|
| `WBTC_ADDRESS` / `WETH_ADDRESS` / `USDC_ADDRESS` / `USDT_ADDRESS` | mocks on anvil | Token addresses (Sepolia) |
| `WBTC_FEED` / `ETH_FEED` / `USDC_FEED` / `USDT_FEED` | mock feeds on anvil | Chainlink aggregators (Sepolia) |
| `SEED_USDC` / `SEED_USDT` | `1_000_000e6` | Borrow liquidity seeded to the pool |
| `TREASURY_ADDRESS` | deployer | Recipient of non-reward SRENT allocation |

## Project structure

```
.
├── contracts/                  # Solidity sources
│   ├── StableRentPool.sol      # core ledger: supply/borrow/repay/withdraw/liquidate
│   ├── InterestRateModel.sol   # kinked utilisation curves
│   ├── OracleAdapter.sol       # Chainlink adapter + staleness checks
│   ├── RewardDistributor.sol   # SRENT streaming rewards
│   ├── tokens/                 # SRENT, scaled receipt/debt tokens, mocks
│   ├── libraries/ + utils/     # WadRayMath, SafeTransfer, Ownable, ReentrancyGuard
│   └── mocks/                  # MockPriceFeed, MockWETH, no-return ERC20
├── script/Deploy.s.sol         # anvil/Sepolia deployment (+ reserve config + seeding)
├── test/                       # 60 Foundry tests (unit + fuzz)
├── frontend/
│   ├── src/pages/              # Landing, Markets, Dashboard, Rewards, Faucet, Help
│   ├── src/components/         # Header, ActionModal, HealthFactorMeter, Hero3D, …
│   ├── src/hooks/              # usePoolData (reads), usePoolActions (writes)
│   └── src/lib/                # ABIs, addresses, formatting/health logic
├── docs/                       # Full SDLC documentation (see below)
├── design.md                   # UI design system (measured-token mapping)
└── desc.md                     # Original product brief
```

## Testing

```bash
forge test                      # contracts: 60 passed (incl. 2 fuzz suites ×256 runs)
cd frontend && npm run build    # type-check + production build
cd frontend && npm run test     # frontend units: 19 passed
```

Coverage includes supply (ERC-20 + native ETH), borrow-power/HF guards, repay/withdraw
gating, interest-index accrual over time warps, kink behaviour, liquidation (happy path,
healthy-revert, close-factor, collateral-capped partial), rewards accrual/claim/budget,
pause semantics, stale/invalid oracle handling, and USDT-style no-return token flows.
The full lifecycle was also verified end-to-end on a local anvil deployment.

## Documentation (SDLC)

| Doc | Contents |
|---|---|
| [`design.md`](design.md) | UI design system based on measured Aave tokens |
| [`docs/01-requirements.md`](docs/01-requirements.md) | SRS, user stories, FR/NFR, decisions |
| [`docs/02-system-design.md`](docs/02-system-design.md) | Architecture, diagrams, flows |
| [`docs/03-smart-contract-spec.md`](docs/03-smart-contract-spec.md) | Contract specs, maths, risk parameters |
| [`docs/04-frontend-spec.md`](docs/04-frontend-spec.md) | React app specification |
| [`docs/05-test-plan.md`](docs/05-test-plan.md) | Test strategy and exit criteria |
| [`docs/06-deployment-ops.md`](docs/06-deployment-ops.md) | Deploy runbook, CI/CD, incident response |
| [`docs/07-security-risk.md`](docs/07-security-risk.md) | Threat model and risk register |
| [`docs/08-project-plan.md`](docs/08-project-plan.md) | Phases, backlog, definition of done |
| [`docs/09-traceability.md`](docs/09-traceability.md) | Requirement ↔ design ↔ test matrix |

## Security

- Runs **only** on Sepolia/anvil — `Deploy.s.sol` asserts the chain ID and the UI blocks wrong networks
- Chainlink staleness checks; SafeERC20 handling for USDT-style tokens; reentrancy guards on all value flows
- Repay, liquidation and reward claims remain available even when the pool is paused
- **Unaudited MVP.** Do not use with real funds under any circumstances. See
  [`docs/07-security-risk.md`](docs/07-security-risk.md) for the threat model and the
  pre-mainnet gate. Found a bug? Please open an issue — testnet keys/tokens only.

## Roadmap

- [x] Core protocol (supply/borrow/repay/withdraw/liquidate) + SRENT rewards
- [x] React dApp with live market data and transaction stepper
- [x] Local anvil end-to-end verification
- [ ] Sepolia deployment + verified contracts
- [ ] Invariant + fork test suites, Slither in CI
- [ ] Stablecoin deposits (removes treasury seeding), multisig admin
- [ ] Mainnet — separate programme, gated on audits (see security doc)

## License

Released under the [MIT License](LICENSE). Testnet tokens issued by this software have no monetary value and confer no redemption rights.
