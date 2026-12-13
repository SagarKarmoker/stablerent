import { useEffect, useRef, useState } from 'react';
import { useAccount, useConnect, useDisconnect, useSwitchChain } from 'wagmi';
import { ANVIL_CHAIN_ID, SEPOLIA_CHAIN_ID } from '../lib/addresses';
import { truncateAddress } from '../lib/format';

export function useIsWrongNetwork(): boolean {
  const { chainId, isConnected } = useAccount();
  if (!isConnected || chainId === undefined) return false;
  return chainId !== SEPOLIA_CHAIN_ID && chainId !== ANVIL_CHAIN_ID;
}

export default function ConnectWalletButton() {
  const { address, isConnected, chain } = useAccount();
  const chainName = (chain as { name?: string } | undefined)?.name;
  const chainIdLabel = (chain as { id?: number } | undefined)?.id;
  const { connectors, connect, isPending, error } = useConnect();
  const { disconnect } = useDisconnect();
  const { switchChain, isPending: switching } = useSwitchChain();
  const [menuOpen, setMenuOpen] = useState(false);
  const [copied, setCopied] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);
  const wrongNetwork = useIsWrongNetwork();

  // close dropdown on outside click / Escape (audit H5)
  useEffect(() => {
    if (!menuOpen) return;
    const onDown = (e: PointerEvent) => {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) setMenuOpen(false);
    };
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setMenuOpen(false); };
    document.addEventListener('pointerdown', onDown);
    document.addEventListener('keydown', onKey);
    return () => { document.removeEventListener('pointerdown', onDown); document.removeEventListener('keydown', onKey); };
  }, [menuOpen]);

  if (isConnected && address) {
    if (wrongNetwork) {
      return (
        <button
          type="button"
          className="btn btn-danger btn-sm"
          disabled={switching}
          onClick={() => switchChain({ chainId: SEPOLIA_CHAIN_ID })}
        >
          {switching ? 'Switching…' : 'Switch to Sepolia'}
        </button>
      );
    }
    return (
      <div style={{ position: 'relative' }} ref={menuRef}>
        <button type="button" className="btn btn-sm" onClick={() => setMenuOpen((o) => !o)} title={address} aria-haspopup="true" aria-expanded={menuOpen}>
          <span className="mono">{truncateAddress(address)}</span>
          <span aria-hidden="true">▾</span>
        </button>
        {menuOpen && (
          <div className="card dropdown-card">
            <div className="sub" style={{ marginBottom: 8 }}>{chainName ?? `Chain ${chainIdLabel}`}</div>
            <button
              type="button" className="btn btn-ghost btn-sm" style={{ width: '100%', marginBottom: 8 }}
              onClick={() => { void navigator.clipboard?.writeText(address).then(() => { setCopied(true); window.setTimeout(() => setCopied(false), 1500); }).catch(() => {}); }}
              title="Copy full address"
            >
              <span className="mono">{truncateAddress(address)}</span> {copied ? '✓ copied' : '⧉ copy'}
            </button>
            <button type="button" className="btn btn-ghost btn-sm" style={{ width: '100%' }} onClick={() => { disconnect(); setMenuOpen(false); }}>
              Disconnect
            </button>
          </div>
        )}
      </div>
    );
  }

  const injected = connectors.find((c) => c.type === 'injected') ?? connectors[0];
  return (
    <div>
      <button
        type="button"
        className="btn btn-primary btn-sm"
        disabled={isPending || !injected}
        onClick={() => injected && connect({ connector: injected })}
      >
        {isPending ? 'Connecting…' : 'Connect Wallet'}
      </button>
      {error && <div className="error-text" role="alert" style={{ maxWidth: 260 }}>{error.message.split('\n')[0]}</div>}
    </div>
  );
}
