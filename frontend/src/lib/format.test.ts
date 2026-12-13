import { describe, expect, it } from 'vitest';
import {
  extractReserveRates,
  formatHealthFactor,
  formatUsdWad,
  formatRatePercent,
  formatTokenAmount,
  healthBandFromNumber,
  parseAmount,
  truncateAddress,
  validateAmount,
  WAD,
} from './format';

describe('formatTokenAmount', () => {
  it('formats USDC-style 6dp', () => {
    expect(formatTokenAmount(1_500_000n, 6)).toBe('1.5');
  });
  it('formats WBTC 8dp with thousands separator', () => {
    expect(formatTokenAmount(12_345_000_000n, 8)).toBe('123.45');
  });
  it('returns dash for undefined', () => {
    expect(formatTokenAmount(undefined, 18)).toBe('—');
  });
});

describe('parseAmount', () => {
  it('parses per decimals', () => {
    expect(parseAmount('1.5', 6)).toBe(1_500_000n);
    expect(parseAmount('0.00000001', 8)).toBe(1n);
  });
  it('rejects zero, empty and garbage', () => {
    expect(parseAmount('0', 18)).toBeNull();
    expect(parseAmount('', 18)).toBeNull();
    expect(parseAmount('-3', 18)).toBeNull();
    expect(parseAmount('abc', 18)).toBeNull();
  });
});

describe('health banding', () => {
  it('no debt → none / ∞ regardless of raw HF', () => {
    expect(healthBandFromNumber(0, false)).toBe('none');
    expect(formatHealthFactor(WAD * 2n, 0n)).toBe('∞');
  });
  it('bands: <1 danger, 1–1.5 warning, >1.5 healthy', () => {
    expect(healthBandFromNumber(0.99, true)).toBe('danger');
    expect(healthBandFromNumber(1, true)).toBe('warning');
    expect(healthBandFromNumber(1.5, true)).toBe('warning');
    expect(healthBandFromNumber(1.51, true)).toBe('healthy');
  });
  it('formats HF with 2dp', () => {
    expect(formatHealthFactor((WAD * 123n) / 100n, 100_000_000n)).toBe('1.23');
  });
});

describe('validateAmount', () => {
  it('flags insufficient wallet balance on supply', () => {
    expect(validateAmount({ amount: 10n, action: 'supply', walletBalance: 5n })).toMatch(/Insufficient/);
  });
  it('flags zero borrow liquidity', () => {
    expect(validateAmount({ amount: 10n, action: 'borrow', poolLiquidity: 0n })).toMatch(/unavailable/);
  });
  it('flags exceeding borrow power when USD known', () => {
    expect(
      validateAmount({ amount: 10n, action: 'borrow', poolLiquidity: 1000n, amountUsdWad: 200n, availableBorrowsUsdWad: 100n }),
    ).toMatch(/borrow power/);
  });
  it('passes a valid borrow', () => {
    expect(validateAmount({ amount: 10n, action: 'borrow', poolLiquidity: 1000n })).toBeNull();
  });
});

describe('rates / reserve decoding', () => {
  it('ray rate → percent', () => {
    expect(formatRatePercent(5n * 10n ** 25n)).toBe('5.00%'); // 0.05 ray = 5%
  });
  it('decodes the real 18-field ReserveData tuple (indices 11/13/14)', () => {
    const tuple = new Array(18).fill(0n);
    tuple[11] = 11n; // liquidityIndex
    tuple[13] = 13n; // liquidityRate
    tuple[14] = 14n; // variableBorrowRate
    tuple[15] = 15n; // totalSupply
    tuple[16] = 16n; // totalDebt
    tuple[17] = 17n; // availableLiquidity
    const r = extractReserveRates(tuple);
    expect(r.liquidityIndex).toBe(11n);
    // chain rates are per-second ray → annualized ×31536000 (365 days) in the decoder
    expect(r.liquidityRate).toBe(13n * 31536000n);
    expect(r.variableBorrowRate).toBe(14n * 31536000n);
    expect(r.totalSupply).toBe(15n);
    expect(r.totalDebt).toBe(16n);
    expect(r.availableLiquidity).toBe(17n);
  });
  it('decodes named-object ReserveData (viem named outputs)', () => {
    const r = extractReserveRates({ liquidityIndex: 7n, liquidityRate: 8n, variableBorrowRate: 9n });
    expect(r.liquidityIndex).toBe(7n);
    expect(r.liquidityRate).toBe(8n * 31536000n);
    expect(r.variableBorrowRate).toBe(9n * 31536000n);
  });
  it('annualizes a live per-second borrow rate (6.34e17 ray/s ≈ 2.00% APR)', () => {
    const r = extractReserveRates({ liquidityRate: 0n, variableBorrowRate: 634195839675291730n });
    expect(formatRatePercent(r.variableBorrowRate ?? undefined)).toBe('2.00%');
  });
  it('unknown shape → nulls, no crash', () => {
    expect(extractReserveRates(undefined).liquidityRate).toBeNull();
    expect(extractReserveRates('nope' as unknown).variableBorrowRate).toBeNull();
  });
});

describe('formatUsdWad (pool USD fields are wad-scaled)', () => {
  it('1e18 = $1.00, 1.5e18 = $1.50', () => {
    expect(formatUsdWad(10n ** 18n)).toBe('$1.00');
    expect(formatUsdWad((3n * 10n ** 18n) / 2n)).toBe('$1.50');
  });
});

describe('truncateAddress', () => {
  it('truncates long addresses', () => {
    expect(truncateAddress('0x1234567890abcdef1234567890abcdef12345678')).toBe('0x1234…5678');
  });
});
