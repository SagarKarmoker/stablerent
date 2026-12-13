import { Link, Navigate, Route, Routes } from 'react-router-dom';
import TestnetBanner from './components/TestnetBanner';
import Header from './components/Header';
import Landing from './pages/Landing';
import Markets from './pages/Markets';
import Dashboard from './pages/Dashboard';
import Rewards from './pages/Rewards';
import Faucet from './pages/Faucet';
import Help from './pages/Help';
import { ASSETS, POOL_ADDRESS, REWARD_DISTRIBUTOR_ADDRESS, explorerAddressUrl } from './lib/addresses';
import { truncateAddress } from './lib/format';
import { ArrowExternal } from './components/ArrowIcon';

const CONTRACTS = [
  { label: 'StableRentPool', address: POOL_ADDRESS },
  { label: 'RewardDistributor', address: REWARD_DISTRIBUTOR_ADDRESS },
  { label: 'SRENT token', address: ASSETS.SRENT.address },
];

function Footer() {
  return (
    <footer className="footer">
      <div className="footer-inner">
        <div className="footer-grid">
          <div>
            <Link to="/" className="wordmark">Stable<span>Rent</span></Link>
            <p className="footer-blurb">
              Non-custodial lending on Sepolia testnet. Supply WBTC/WETH/ETH, borrow USDC/USDT,
              and earn SRENT for supplying.
            </p>
            <span className="pill footer-pill">Sepolia testnet · 11155111</span>
          </div>

          <nav aria-label="Product">
            <div className="footer-title">Product</div>
            <Link to="/app">Markets</Link>
            <Link to="/app/dashboard">Dashboard</Link>
            <Link to="/app/rewards">Rewards</Link>
            <Link to="/faucet">Faucet</Link>
          </nav>

          <nav aria-label="Resources">
            <div className="footer-title">Resources</div>
            <Link to="/help">Help &amp; risks</Link>
            <a href="https://sepolia.etherscan.io" target="_blank" rel="noreferrer">Sepolia Etherscan<ArrowExternal /></a>
            <a href="https://sepoliafaucet.com/" target="_blank" rel="noreferrer">Sepolia ETH faucet<ArrowExternal /></a>
            <a href="https://docs.chain.link/data-feeds" target="_blank" rel="noreferrer">Chainlink feeds<ArrowExternal /></a>
          </nav>

          <div>
            <div className="footer-title">Contracts</div>
            {CONTRACTS.map((c) => {
              const url = explorerAddressUrl(c.address);
              return (
                <div key={c.label} className="footer-contract">
                  <span>{c.label}</span>
                  {url ? (
                    <a className="mono" href={url} target="_blank" rel="noreferrer">{truncateAddress(c.address)}</a>
                  ) : (
                    <span className="mono">not configured</span>
                  )}
                </div>
              );
            })}
          </div>
        </div>

        <div className="footer-bottom">
          <span>© {new Date().getFullYear()} StableRent — Sepolia testnet MVP. Tokens have no value.</span>
          <span>Unaudited · Not financial advice</span>
        </div>
      </div>
    </footer>
  );
}

export default function App() {
  return (
    <>
      <TestnetBanner />
      <Header />
      <Routes>
        <Route path="/" element={<Landing />} />
        <Route path="/app" element={<Markets />} />
        <Route path="/app/dashboard" element={<Dashboard />} />
        <Route path="/app/rewards" element={<Rewards />} />
        <Route path="/faucet" element={<Faucet />} />
        <Route path="/help" element={<Help />} />
        <Route path="/markets" element={<Navigate to="/app" replace />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
      <Footer />
    </>
  );
}
