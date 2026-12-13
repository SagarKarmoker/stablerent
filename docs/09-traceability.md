# 09 — Traceability Matrix

Requirement (doc 01) → design (docs 02–04) → test (doc 05). ✓ = covered.

| Req | Design | Contract tests | Frontend tests | Manual (Sepolia) |
|---|---|---|---|---|
| US-1 / wallet+network | 04 §3 | — | Component: wrong-network banner ✓ | Checklist #1 ✓ |
| US-2 / FR-1 supply WBTC/WETH/ETH | 02 §3.1, 03 §1 | Supply incl. `depositETH`, cap, paused ✓ | E2E supply ✓ | #1 ✓ |
| US-3 / FR-2 borrow USDC/USDT | 02 §3.2, 03 §2–3 | Borrow power/HF/liquidity ✓ | E2E borrow ✓ | #2 ✓ |
| FR-3 variable interest | 03 §2 | Kink, warp accrual, reserve factor ✓ fuzz ✓ | Rate display unit ✓ | #2 ✓ |
| US-4 / FR-4 repay | 02 §3.3, 03 §1 | Partial/full/`max` ✓ | E2E repay ✓ | #2 ✓ |
| US-5 / FR-5 withdraw after repay | 03 §1,§3 | HF-gated withdraw, unwrap ✓ | E2E withdraw ✓ | #3 ✓ |
| US-6 / FR-6 SRENT rewards | 03 §7 | Accrual, settle-on-change, budget invariant ✓ | Rewards page unit/E2E claim ✓ | #4 ✓ |
| US-7 / FR-7 liquidation | 03 §4 | HF≥1 revert, 50% close, bonus maths ✓ | HF<1 UI state ✓ | #5 ✓ |
| US-8 / FR-8 admin+pause | 03 §8, 06 §5–6 | Access control, pause semantics, freeze ✓ | Paused-badge states ✓ | #6 ✓ |
| FR-9 events | 03 §9 | Assert emitted topics in unit tests ✓ | Etherscan links ✓ | #7 ✓ |
| FR-10 faucet | 04 §2 | Mock mint (local) ✓ | Faucet page ✓ | #1 ✓ |
| FR-11 caps | 03 §5 | Cap-exceed reverts ✓ | Clamp hints ✓ | — |
| FR-12 reserve factor | 03 §2 | Split maths ✓ | — (displayed in APY tooltip) ✓ | — |
| NFR-1 security | 07 | Slither, SafeERC20/USDT mock, nonReentrant review ✓ | — | — |
| NFR-3 oracle safety | 03 §6 | Stale/invalid/decimals ✓ fork ✓ | Stale-price banner ✓ | #5/#6 partially |
| NFR-7 reproducibility | 06 §4 | CI contracts job ✓ | CI frontend job ✓ | — |

## Decision trace

| Decision (doc 01 §7) | Implemented in | Verified by |
|---|---|---|
| D-1 Sepolia only | Deploy script chain assert (06 §1), UI guard (04 §3) | Fork tests, wrong-network E2E |
| D-2 ETH wrap/unwrap | `depositETH`/`withdrawETH` (03 §1) | Unit + E2E ETH path |
| D-3 Seeded borrow liquidity | Deploy seeding step (06 §2.6), `LiquiditySeeded` event | Deploy dry-run; UI empty-liquidity state (04 §6) |
| D-4 Single variable rate, kinked curve | IRM (03 §2) | Kink unit/fuzz tests |
| D-5 Fixed-supply SRENT | `SrentToken` (03 §7) | No-mint-path test; budget invariant |
| D-6 Pause never blocks repay/liquidate/claim | Pool guards (03 §8) | Pause-semantics unit tests |
| D-7 Ray/wad maths | WadRayMath (03 §2–3) | Math unit/fuzz tests |
