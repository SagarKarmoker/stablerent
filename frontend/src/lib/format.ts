import { formatUnits, parseUnits } from 'viem';

/** Pure formatting / validation helpers — unit-tested in format.test.ts. */

export const RAY = 10n ** 27n;
export const WAD = 10n ** 18n;
/** USD scale of getAccountData fields: pool prices are wad (1e18 = $1) — verified vs StableRentPool._valueUSD. */
export const USD_WAD = 10n ** 18n;

export function truncateAddress(address: string): string {
  if (!address || address.length < 10) return address ?? '';
  return `${address.slice(0, 6)}…${address.slice(-4)}`;
}

export function formatTokenAmount(value: bigint | undefined | null, decimals: number, maxFractionDigits = 6): string {
  if (value === undefined || value === null) return '—';
  const raw = formatUnits(value, decimals);
  const [whole, frac] = raw.split('.');
  const wholeFmt = Number(whole).toLocaleString('en-US');
  if (!frac) return wholeFmt;
  const trimmed = frac.slice(0, maxFractionDigits).replace(/0+$/, '');
  return trimmed ? `${wholeFmt}.${trimmed}` : wholeFmt;
}

/** Parse a user amount string to base units; returns null on invalid input. */
export function parseAmount(input: string, decimals: number): bigint | null {
  const cleaned = input.trim().replace(/,/g, '');
  if (!cleaned || cleaned === '.' || cleaned === '-') return null;
  if (!/^\d*\.?\d*$/.test(cleaned)) return null;
  try {
    const v = parseUnits(cleaned, decimals);
    return v > 0n ? v : null;
  } catch {
    return null;
  }
}

export function formatUsdWad(value: bigint | undefined | null): string {
  if (value === undefined || value === null) return '—';
  const usd = Number(formatUnits(value, 18));
  return formatUsdNumber(usd);
}

export function formatUsdNumber(usd: number | null | undefined): string {
  if (usd === null || usd === undefined || Number.isNaN(usd)) return '—';
  return new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(usd);
}

/** Ray-scaled rate (1e27 = 100%) → percent string with 2dp. */
export function formatRatePercent(rateRay: bigint | undefined | null): string {
  if (rateRay === undefined || rateRay === null) return '—';
  const pct = (Number(rateRay) / 1e27) * 100;
  if (!Number.isFinite(pct)) return '—';
  return `${pct.toFixed(2)}%`;
}

/** Wad-scaled health factor (1e18 = 1.0) → number. */
export function healthFactorToNumber(hfWad: bigint | undefined | null): number | null {
  if (hfWad === undefined || hfWad === null) return null;
  return Number(hfWad) / 1e18;
}

export type HealthBand = 'none' | 'danger' | 'warning' | 'healthy' | 'unknown';

/** Band from a battery-friendly number (already divided by 1e18). No debt → 'none' (∞). */
export function healthBandFromNumber(hf: number | null | undefined, hasDebt: boolean): HealthBand {
  if (!hasDebt) return 'none';
  if (hf === null || hf === undefined || Number.isNaN(hf)) return 'unknown';
  if (hf < 1) return 'danger';
  if (hf <= 1.5) return 'warning';
  return 'healthy';
}

export function healthBand(hfWad: bigint | undefined | null, debtUsdWad: bigint | undefined | null): HealthBand {
  const hasDebt = debtUsdWad !== undefined && debtUsdWad !== null && debtUsdWad > 0n;
  if (!hasDebt) return 'none';
  return healthBandFromNumber(healthFactorToNumber(hfWad), hasDebt);
}

export function formatHealthFactor(hfWad: bigint | undefined | null, debtUsdWad: bigint | undefined | null): string {
  if (debtUsdWad === undefined || debtUsdWad === null) return '—';
  if (debtUsdWad === 0n) return '∞';
  const hf = healthFactorToNumber(hfWad);
  if (hf === null) return '—';
  return hf >= 10 ? '10+' : hf.toFixed(2);
}

/** Marker position (0–100%) on a 0–3 capped meter — ticks at HF 1.0 (33%) and 1.5 (50%)
 *  align with the gradient zones so the meter geometry matches its labels (audit P0-2). */
export function healthMeterPercent(hf: number | null | undefined, hasDebt: boolean): number {
  if (!hasDebt) return 100;
  if (hf === null || hf === undefined || Number.isNaN(hf)) return 0;
  return Math.max(0, Math.min(100, (hf / 3) * 100));
}

export type ActionKind = 'supply' | 'borrow' | 'repay' | 'withdraw';

export interface ValidateParams {
  amount: bigint | null;
  action: ActionKind;
  /** Wallet token balance in base units (supply/repay). Undefined = unknown, check skipped. */
  walletBalance?: bigint | null;
  /** Pool token balance in base units — available borrow liquidity (borrow). */
  poolLiquidity?: bigint | null;
  /** USD value of amount (borrow check vs availableBorrowsUSD), when price known. */
  amountUsdWad?: bigint | null;
  availableBorrowsUsdWad?: bigint | null;
}

export function validateAmount(p: ValidateParams): string | null {
  if (p.amount === null) return 'Enter an amount greater than 0.';
  if ((p.action === 'supply' || p.action === 'repay') && p.walletBalance != null && p.amount > p.walletBalance) {
    return 'Insufficient wallet balance.';
  }
  if (p.action === 'borrow') {
    if (p.poolLiquidity != null && p.poolLiquidity === 0n) {
      return 'Borrow liquidity unavailable (testnet seeding).';
    }
    if (p.poolLiquidity != null && p.amount > p.poolLiquidity) {
      return 'Exceeds available borrow liquidity.';
    }
    if (p.amountUsdWad != null && p.availableBorrowsUsdWad != null && p.amountUsdWad > p.availableBorrowsUsdWad) {
      return 'Exceeds borrow power.';
    }
  }
  return null;
}

/**
 * getReserveData decoding vs StableRentPool.ReserveData (18 fields, in order):
 * [0]underlying [1]receiptToken [2]debtToken [3]ltv [4]liquidationThreshold
 * [5]liquidationBonus [6]supplyCap [7]borrowCap [8]supplyEnabled [9]borrowEnabled
 * [10]frozen [11]liquidityIndex [12]variableBorrowIndex [13]liquidityRate
 * [14]variableBorrowRate [15]totalSupply [16]totalDebt [17]availableLiquidity
 * viem returns an array with named props when ABI outputs are named; both are handled.
 * Returns nulls for anything unrecognized so the UI shows "—".
 */
export interface ReserveDataFields {
  liquidityRate: bigint | null;
  variableBorrowRate: bigint | null;
  liquidityIndex: bigint | null;
  totalSupply: bigint | null;
  totalDebt: bigint | null;
  availableLiquidity: bigint | null;
}

/** Chain rates are PER-SECOND ray (InterestRateModel.perSecondRate, 365-day year —
 *  verified live: USDC variableBorrowRate 6.34e17 ray/s ≈ 2.00% APR). Annualize here
 *  so formatRatePercent (annual ray) renders correctly. */
export const SECONDS_PER_YEAR = 31536000n;

export function extractReserveRates(data: unknown): ReserveDataFields {
  const empty: ReserveDataFields = { liquidityRate: null, variableBorrowRate: null, liquidityIndex: null, totalSupply: null, totalDebt: null, availableLiquidity: null };
  if (!data) return empty;
  const toBig = (v: unknown): bigint | null => (typeof v === 'bigint' ? v : null);
  const annualize = (v: bigint | null): bigint | null => (v === null ? null : v * SECONDS_PER_YEAR);
  if (typeof data === 'object') {
    const o = data as Record<string, unknown>;
    const fromObject: ReserveDataFields = {
      liquidityIndex: toBig(o.liquidityIndex),
      liquidityRate: annualize(toBig(o.liquidityRate)),
      variableBorrowRate: annualize(toBig(o.variableBorrowRate)),
      totalSupply: toBig(o.totalSupply),
      totalDebt: toBig(o.totalDebt),
      availableLiquidity: toBig(o.availableLiquidity),
    };
    if (fromObject.liquidityIndex !== null || fromObject.liquidityRate !== null) return fromObject;
  }
  if (Array.isArray(data)) {
    return {
      liquidityIndex: toBig(data[11]),
      liquidityRate: annualize(toBig(data[13])),
      variableBorrowRate: annualize(toBig(data[14])),
      totalSupply: toBig(data[15]),
      totalDebt: toBig(data[16]),
      availableLiquidity: toBig(data[17]),
    };
  }
  return empty;
}

/** Human-readable message from a viem/wagmi error (custom errors, reverts, user rejection). */
export function decodeErrorMessage(err: unknown): string {
  if (!err) return 'Unknown error.';
  const e = err as { shortMessage?: string; message?: string; name?: string };
  if (e.name === 'UserRejectedRequestError') return 'Transaction rejected in wallet.';
  if (e.shortMessage) return e.shortMessage;
  const msg = e.message ?? String(err);
  // viem messages are multi-line; first meaningful line is usually the reason.
  const firstLine = msg.split('\n').find((l) => l.trim().length > 0)?.trim() ?? msg;
  return firstLine.length > 240 ? `${firstLine.slice(0, 240)}…` : firstLine;
}
