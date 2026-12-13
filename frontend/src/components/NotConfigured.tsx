import { CONFIG_STATUS, POOL_ADDRESS } from '../lib/addresses';

export default function NotConfigured() {
  const missing = CONFIG_STATUS.filter((c) => !c.configured);
  if (missing.length === 0) return null;
  return (
    <section className="banner-config" role="status" aria-label="Contracts not configured">
      <h2>Contracts not deployed/configured yet</h2>
      <p className="muted" style={{ marginTop: 0 }}>
        Deploy to Sepolia/anvil and set the <code>VITE_*</code> addresses in <code>frontend/.env</code> (see{' '}
        <code>.env.example</code>), then restart the dev server / rebuild. The UI stays browsable in the meantime;
        on-chain reads and transactions are disabled.
      </p>
      <ul style={{ marginBottom: 8 }}>
        {CONFIG_STATUS.map((c) => (
          <li key={c.envVar}>
            <code>{c.envVar}</code> — {c.label}: {c.configured ? '✅ configured' : '⬜ not set (zero address)'}
          </li>
        ))}
      </ul>
      <p className="hint" style={{ marginBottom: 0 }}>Pool address currently: <span className="mono">{POOL_ADDRESS}</span></p>
    </section>
  );
}
