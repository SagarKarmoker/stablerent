import type { ReactNode } from 'react';

export default function StatCard({ label, value, sub, loading }: { label: string; value: string; sub?: ReactNode; loading?: boolean }) {
  return (
    <div className="card" style={{ marginTop: 0 }}>
      <div className="stat-label">{label}</div>
      {loading ? (
        <div className="stat-value" style={{ textAlign: 'left' }} aria-busy="true"><span className="skeleton-bar" /></div>
      ) : (
        <div className="stat-value num" style={{ textAlign: 'left' }}>{value}</div>
      )}
      {sub && <div className="stat-sub">{sub}</div>}
    </div>
  );
}
