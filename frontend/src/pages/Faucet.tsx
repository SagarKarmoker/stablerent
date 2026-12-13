import { Link } from 'react-router-dom';
import NotConfigured from '../components/NotConfigured';
import { ArrowExternal } from '../components/ArrowIcon';

const FAUCETS = [
  {
    asset: 'Sepolia ETH',
    purpose: 'Gas for every transaction, plus ETH you can supply directly.',
    url: 'https://sepoliafaucet.com/',
    label: 'sepoliafaucet.com',
  },
  {
    asset: 'Sepolia ETH (alt)',
    purpose: 'Alternative Sepolia ETH faucet.',
    url: 'https://faucet.quicknode.com/ethereum/sepolia',
    label: 'QuickNode faucet',
  },
  {
    asset: 'Circle USDC (testnet)',
    purpose: 'Test USDC for Sepolia — note StableRent borrows (not supplies) USDC, and borrow liquidity is seeded by the treasury.',
    url: 'https://faucet.circle.com/',
    label: 'Circle faucet',
  },
];

export default function Faucet() {
  return (
    <main className="container fade-up">
      <h1 className="section-title page-title">Faucet</h1>
      <p className="muted">Get free Sepolia test tokens. These have no value — never enter a mainnet seed phrase or send real funds.</p>
      <NotConfigured />

      <section className="card" aria-labelledby="steps">
        <h2 id="steps" style={{ marginTop: 0 }}>How to get test tokens</h2>
        <ol className="muted">
          <li>Create/switch to a <strong>throwaway</strong> wallet account you use only for testnet.</li>
          <li>Switch the network to <strong>Sepolia (11155111)</strong> in your wallet.</li>
          <li>Request Sepolia ETH from a faucet below (gas + supplyable ETH).</li>
          <li>For WBTC/WETH/USDC/USDT test tokens: use the token faucets / mint functions linked from the deployed contracts on the <Link to="/help">Help page</Link>, or the Circle faucet for USDC. On a local anvil fork, the deploy scripts / mock tokens can mint test balances directly.</li>
          <li>Back in StableRent: supply WBTC/WETH/ETH, then borrow USDC/USDT against it.</li>
        </ol>
      </section>

      <div className="grid-steps" style={{ marginTop: 16 }}>
        {FAUCETS.map((f) => (
          <div key={f.label} className="card feature-card">
            <div className="stat-label">{f.asset}</div>
            <p className="muted">{f.purpose}</p>
            <a className="btn btn-sm" href={f.url} target="_blank" rel="noreferrer noopener">Open {f.label}<ArrowExternal /></a>
          </div>
        ))}
        <div className="card feature-card">
          <div className="stat-label">WBTC / WETH / USDT (test)</div>
          <p className="muted">
            Sepolia deployments of these tokens vary — use the address configured in this app, and check its contract
            page on Sepolia Etherscan for a mint/faucet, or use a local anvil fork with mock tokens minted by the deploy script.
          </p>
          <Link to="/help" className="btn btn-ghost btn-sm">View contracts<ArrowExternal /></Link>
        </div>
      </div>

      <section className="card" aria-labelledby="notes">
        <h2 id="notes" style={{ marginTop: 0 }}>Notes</h2>
        <ul className="muted">
          <li>Faucets rate-limit per address/IP. If one is dry, try another or wait and retry.</li>
          <li>Wrapped-version note: supplying native ETH is wrapped to WETH by the pool (<span className="mono">depositETH</span>); withdrawing can unwrap back to ETH from the action modal.</li>
          <li>Borrow liquidity (USDC/USDT in the pool) is seeded by the protocol treasury on Sepolia — if the Markets page shows zero available liquidity, the testnet seeding has not happened yet for this deploy.</li>
        </ul>
      </section>
    </main>
  );
}
