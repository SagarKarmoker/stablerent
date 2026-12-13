import { Link } from 'react-router-dom';
import NotConfigured from '../components/NotConfigured';
import {
  ASSETS,
  CONFIG_STATUS,
  POOL_ADDRESS,
  REWARD_DISTRIBUTOR_ADDRESS,
  explorerAddressUrl,
} from '../lib/addresses';

const CONTRACT_ROWS = [
  { label: 'StableRentPool', envVar: 'VITE_POOL_ADDRESS', address: POOL_ADDRESS },
  { label: 'RewardDistributor', envVar: 'VITE_REWARD_DISTRIBUTOR_ADDRESS', address: REWARD_DISTRIBUTOR_ADDRESS },
  { label: 'WBTC', envVar: 'VITE_WBTC_ADDRESS', address: ASSETS.WBTC.address },
  { label: 'WETH', envVar: 'VITE_WETH_ADDRESS', address: ASSETS.WETH.address },
  { label: 'USDC', envVar: 'VITE_USDC_ADDRESS', address: ASSETS.USDC.address },
  { label: 'USDT', envVar: 'VITE_USDT_ADDRESS', address: ASSETS.USDT.address },
  { label: 'SRENT', envVar: 'VITE_SRENT_ADDRESS', address: ASSETS.SRENT.address },
];

export default function Help() {
  return (
    <main className="container fade-up">
      <h1 className="section-title page-title">Help &amp; risks</h1>
      <p className="muted">How StableRent works, what can go wrong, and where the contracts live.</p>
      <NotConfigured />

      <section className="card" aria-labelledby="liquidation">
        <h2 id="liquidation" style={{ marginTop: 0 }}>Liquidation explainer</h2>
        <p className="muted">
          Your <strong>health factor</strong> compares your collateral value (oracle-priced, weighted by each asset&apos;s
          liquidation threshold) against your outstanding debt. Above 1.5 is comfortable, 1.0–1.5 is a warning zone,
          and <strong>below 1.0 your position is liquidatable</strong>: any liquidator can repay up to 50% of your debt
          and seize the corresponding collateral at a bonus. Prices move, and interest accrues on your debt every
          second — a healthy position can become liquidatable without you acting. Keep a buffer: borrow well under
          your maximum, and repay or add collateral when your health factor approaches 1.5.
        </p>
        <ul className="muted">
          <li>Withdrawals that would leave HF &lt; 1.0 while debt is outstanding are blocked/reverted.</li>
          <li>Repaying is always allowed (including when paused) and directly raises your health factor.</li>
          <li>Liquidation itself is permissionless — monitoring bots are out of scope for the MVP.</li>
        </ul>
      </section>

      <section className="card" aria-labelledby="risks">
        <h2 id="risks" style={{ marginTop: 0 }}>Risks</h2>
        <ul className="muted">
          <li><strong>Smart-contract risk:</strong> unaudited MVP code may contain bugs. Testnet tokens are valueless, but treat every signature carefully anyway.</li>
          <li><strong>Oracle risk:</strong> Chainlink feeds could go stale or be wrong; the contracts revert borrow/liquidate paths on stale prices, but a manipulated price could still cause bad liquidations.</li>
          <li><strong>Variable-rate risk:</strong> borrow APR rises with utilisation; debt compounds continuously.</li>
          <li><strong>Liquidity risk:</strong> USDC/USDT borrow liquidity is treasury-seeded and finite; withdraw liquidity depends on pool balances.</li>
          <li><strong>Token quirks:</strong> USDT&apos;s non-standard <span className="mono">approve</span> behaviour is handled via SafeERC20 on-chain and an allowance reset in the UI.</li>
          <li><strong>Reward risk:</strong> SRENT emissions are configurable and finite; the reward budget can run out for a testnet deploy.</li>
        </ul>
      </section>

      <section className="card" aria-labelledby="glossary">
        <h2 id="glossary" style={{ marginTop: 0 }}>Glossary</h2>
        <dl className="muted">
          <dt><strong>Supply APY</strong></dt><dd>Variable annual yield earned on supplied assets, driven by borrower utilisation.</dd>
          <dt><strong>Borrow APR</strong></dt><dd>Variable annual rate on borrowed stablecoins; interest accrues continuously on your debt.</dd>
          <dt><strong>Borrow power / available borrows</strong></dt><dd>USD value you can still borrow given collateral × LTV.</dd>
          <dt><strong>Health factor (HF)</strong></dt><dd>Weighted collateral ÷ debt. &lt; 1.0 = liquidatable. No debt = ∞.</dd>
          <dt><strong>Close factor / liquidation bonus</strong></dt><dd>Max share of debt a liquidator can repay per call (50% in MVP), and the collateral discount they receive.</dd>
        </dl>
      </section>

      <section className="card flush" aria-labelledby="contracts">
        <div className="card-head">
          <h2 id="contracts" className="section-title" style={{ marginTop: 0 }}>Contracts</h2>
          <p className="muted">Addresses come from <code>VITE_*</code> env vars at build time. Zero address = not configured for this build.</p>
        </div>
        <table className="markets wide">
          <thead><tr><th>Contract / token</th><th>Env var</th><th>Address</th><th>Configured</th></tr></thead>
          <tbody>
            {CONTRACT_ROWS.map((r) => {
              const url = explorerAddressUrl(r.address);
              const configured = CONFIG_STATUS.find((c) => c.envVar === r.envVar)?.configured ?? false;
              return (
                <tr key={r.envVar}>
                  <td data-label="Contract"><strong>{r.label}</strong></td>
                  <td data-label="Env var"><code>{r.envVar}</code></td>
                  <td data-label="Address" className="mono">
                    {url && configured ? <a href={url} target="_blank" rel="noreferrer">{r.address}</a> : <span className="mono">{r.address}</span>}
                  </td>
                  <td data-label="Configured">{configured ? <span className="badge badge-supply">Configured</span> : <span className="badge badge-warn">Not set</span>}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
        <p className="hint" style={{ padding: '0 32px 32px' }}>Native ETH has no token contract: it is wrapped to WETH inside the pool (<span className="mono">depositETH</span>) and can be unwrapped on withdraw (<span className="mono">withdrawETH</span>).</p>
      </section>

      <section className="card" aria-labelledby="disclaimer">
        <h2 id="disclaimer" style={{ marginTop: 0 }}>Disclaimer</h2>
        <p className="muted">
          StableRent is a Sepolia <strong>testnet</strong> MVP built for learning. Tokens have no value; do not send real
          funds, do not use a wallet holding valuable assets, and do not treat anything here as financial advice.
          The protocol is unaudited. By using this interface you accept the risks above. Need test tokens? See the{' '}
          <Link to="/faucet">Faucet page</Link>.
        </p>
      </section>
    </main>
  );
}
