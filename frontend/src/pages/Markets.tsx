import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useAccount } from 'wagmi';
import NotConfigured from '../components/NotConfigured';
import AssetRow from '../components/AssetRow';
import ActionModal from '../components/ActionModal';
import StatCard from '../components/StatCard';
import { useIsWrongNetwork } from '../components/ConnectWalletButton';
import { BORROW_ASSETS, SUPPLY_ASSETS, type AssetConfig } from '../lib/addresses';
import { useAccountData, useBalances, usePoolLiquidity, useReserveData } from '../hooks/usePoolData';
import { formatUsdWad } from '../lib/format';
import type { ActionKind } from '../lib/format';

function MarketRow({ asset, walletBalance, connected, onAction }: {
  asset: AssetConfig;
  walletBalance?: bigint;
  connected: boolean;
  onAction: (asset: AssetConfig, tab: ActionKind) => void;
}) {
  const { rates } = useReserveData(asset);
  const liquidity = usePoolLiquidity(asset);
  return (
    <AssetRow
      asset={asset}
      walletBalance={walletBalance}
      poolLiquidity={asset.role === 'borrow' ? liquidity.data : undefined}
      supplyRate={rates.liquidityRate}
      borrowRate={rates.variableBorrowRate}
      connected={connected}
      onAction={(tab) => onAction(asset, tab)}
    />
  );
}

export default function Markets() {
  const { isConnected, address } = useAccount();
  const wrongNetwork = useIsWrongNetwork();
  const { accountData, isLoading: accountLoading } = useAccountData();
  const { balances } = useBalances();
  const [modal, setModal] = useState<{ asset: AssetConfig; tab: ActionKind } | null>(null);

  const open = (asset: AssetConfig, tab: ActionKind) => setModal({ asset, tab });

  return (
    <main className="container fade-up">
      <h1 className="section-title page-title">Markets</h1>
      <p className="muted">Supply collateral to earn variable APY + SRENT; borrow stablecoins against it. Rates are variable.</p>
      <NotConfigured />

      {wrongNetwork && (
        <div className="notice notice-danger" role="alert">
          <strong>Wrong network.</strong> Switch to Sepolia (11155111) to transact — use the “Switch to Sepolia” button in the header.
        </div>
      )}

      <div className="grid-stats" aria-label="Your summary">
        <StatCard loading={isConnected && accountLoading} label="Total collateral" value={isConnected ? formatUsdWad(accountData?.collateralUsdWad) : '—'} sub={accountLoading ? 'loading…' : 'USD value of supplies'} />
        <StatCard loading={isConnected && accountLoading} label="Total borrowed" value={isConnected ? formatUsdWad(accountData?.debtUsdWad) : '—'} sub="outstanding debt incl. interest" />
        <StatCard loading={isConnected && accountLoading} label="Available to borrow" value={isConnected ? formatUsdWad(accountData?.availableBorrowsUsdWad) : '—'} sub="borrow power remaining" />
      </div>

      {!isConnected ? (
        <div className="card empty-state">
          <p>Connect your wallet (top right) to see balances and transact. Markets are browsable read-only while disconnected.</p>
        </div>
      ) : null}
      {isConnected && address && !accountData && (
        <p className="hint">Position data: connect to Sepolia and configure the pool address to load <span className="mono">getAccountData</span>.</p>
      )}

      <section aria-labelledby="to-supply">
        <h2 id="to-supply" className="section-title">Assets to supply</h2>
        <p className="muted">WBTC · WETH · ETH (native ETH is wrapped to WETH by the pool)</p>
        <div className="card flush">
          <table className="markets">
            <thead><tr><th>Asset</th><th>Supply APY</th><th className="num">Wallet balance</th><th className="num">Action</th></tr></thead>
            <tbody>
              {SUPPLY_ASSETS.map((a) => (
                <MarketRow key={a.symbol} asset={a} walletBalance={balances.get(a.symbol)} connected={isConnected} onAction={open} />
              ))}
            </tbody>
          </table>
        </div>
      </section>

      <section aria-labelledby="to-borrow">
        <h2 id="to-borrow" className="section-title">Assets to borrow</h2>
        <p className="muted">USDC · USDT — borrow liquidity is seeded on Sepolia by the treasury. Need a position first? <Link to="/faucet">Get test tokens</Link>.</p>
        <div className="card flush">
          <table className="markets">
            <thead><tr><th>Asset</th><th>Borrow APR</th><th className="num">Wallet balance</th><th className="num">Available liquidity</th><th className="num">Action</th></tr></thead>
            <tbody>
              {BORROW_ASSETS.map((a) => (
                <MarketRow key={a.symbol} asset={a} walletBalance={balances.get(a.symbol)} connected={isConnected} onAction={open} />
              ))}
            </tbody>
          </table>
        </div>
      </section>

      {modal && (
        <ActionModal asset={modal.asset} initialTab={modal.tab} onClose={() => setModal(null)} />
      )}
    </main>
  );
}
