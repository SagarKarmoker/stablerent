import { useState } from 'react';
import { Link, NavLink } from 'react-router-dom';
import { useAccount } from 'wagmi';
import ConnectWalletButton, { useIsWrongNetwork } from './ConnectWalletButton';
import { SEPOLIA_CHAIN_ID } from '../lib/addresses';

export default function Header() {
  const { isConnected, chain } = useAccount();
  const chainId = (chain as { id?: number } | undefined)?.id;
  const chainName = (chain as { name?: string } | undefined)?.name;
  const wrongNetwork = useIsWrongNetwork();
  const [menuOpen, setMenuOpen] = useState(false);
  const close = () => setMenuOpen(false);

  return (
    <header className="header">
      <Link to="/" className="wordmark" onClick={close}>Stable<span>Rent</span></Link>
      {/* measured nav pattern: toggle present at mobile/tablet breakpoints */}
      <button type="button" className="btn btn-ghost btn-sm nav-toggle" aria-expanded={menuOpen} aria-label="Toggle navigation" onClick={() => setMenuOpen((o) => !o)}>
        {menuOpen ? '✕' : '☰'}
      </button>
      <nav className={menuOpen ? 'nav nav-open' : 'nav'} aria-label="Main">
        <NavLink to="/app" end onClick={close}>Markets</NavLink>
        <NavLink to="/app/dashboard" onClick={close}>Dashboard</NavLink>
        <NavLink to="/app/rewards" onClick={close}>Rewards</NavLink>
        <NavLink to="/faucet" onClick={close}>Faucet</NavLink>
        <NavLink to="/help" onClick={close}>Help</NavLink>
      </nav>
      <div className="header-right">
        {isConnected ? (
          <span className={wrongNetwork ? 'pill pill-chain pill-wrong' : 'pill pill-chain pill-ok'} title={wrongNetwork ? 'Wrong network — switch to Sepolia' : 'Connected network'}>
            {wrongNetwork ? `Wrong network (${chainName ?? chainId ?? '?'})` : `${chainName ?? `Chain ${chainId}`}${chainId !== SEPOLIA_CHAIN_ID ? ' (local dev)' : ''}`}
          </span>
        ) : (
          <span className="pill pill-chain">Sepolia · 11155111</span>
        )}
        <ConnectWalletButton />
      </div>
    </header>
  );
}
