import { formatHealthFactor, healthBand, healthMeterPercent, healthFactorToNumber, type HealthBand } from '../lib/format';

interface Props {
  healthFactorWad?: bigint | null;
  debtUsdWad?: bigint | null;
  /** Optional numeric HF (when caller doesn't have wad). */
  healthFactorNumber?: number | null;
}

const BAND_LABEL: Record<HealthBand, string> = {
  none: 'No debt — ∞',
  danger: 'Danger — liquidation risk',
  warning: 'Warning — borrow cautiously',
  healthy: 'Healthy',
  unknown: 'Unknown',
};

export default function HealthFactorMeter({ healthFactorWad, debtUsdWad, healthFactorNumber }: Props) {
  const hasDebt = debtUsdWad !== undefined && debtUsdWad !== null ? debtUsdWad > 0n : undefined;
  const hfNum = healthFactorNumber ?? healthFactorToNumber(healthFactorWad ?? null);
  const band: HealthBand =
    hasDebt === false ? 'none' : healthBand(healthFactorWad ?? null, debtUsdWad ?? null);
  const effectiveBand: HealthBand = hasDebt === undefined && hfNum !== null ? (hfNum < 1 ? 'danger' : hfNum <= 1.5 ? 'warning' : 'healthy') : band;
  const display =
    debtUsdWad !== undefined && debtUsdWad !== null
      ? formatHealthFactor(healthFactorWad ?? null, debtUsdWad)
      : hfNum === null
        ? '—'
        : hfNum.toFixed(2);
  const pct = healthMeterPercent(hfNum, hasDebt ?? hfNum !== null);
  const color =
    effectiveBand === 'danger' ? 'var(--srent-danger)' : effectiveBand === 'warning' ? 'var(--srent-warning)' : effectiveBand === 'healthy' || effectiveBand === 'none' ? 'var(--srent-success)' : 'var(--srent-text-muted)';

  return (
    <div className="hf-meter" aria-label={`Health factor ${display}, ${BAND_LABEL[effectiveBand]}`}>
      <div className="row-between">
        <span className="stat-label">Health factor</span>
        <span className="mono hf-value" style={{ color }}>
          {display} <span className="hf-band">{BAND_LABEL[effectiveBand]}</span>
        </span>
      </div>
      <div className="hf-track" role="img" aria-hidden="true">
        <div className="hf-marker" style={{ left: `${pct}%` }} />
      </div>
      {/* ticks positioned at HF 1.0 (33%) and 1.5 (50%) — aligned with gradient zones (audit P0-2) */}
      <div className="hf-labels"><span>0</span><span style={{ left: '33.3%' }}>1.0 liquidatable</span><span style={{ left: '50%' }}>1.5</span><span style={{ left: '100%' }}>3+ healthy</span></div>
    </div>
  );
}
