import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useAccount } from 'wagmi';
import NotConfigured from '../components/NotConfigured';
import { ArrowRight } from '../components/ArrowIcon';
import HealthFactorMeter from '../components/HealthFactorMeter';
import StatCard from '../components/StatCard';
import ActionModal from '../components/ActionModal';
import ConnectWalletButton from '../components/ConnectWalletButton';
import { ASSETS, SUPPLY_ASSETS, BORROW_ASSETS, type AssetConfig } from '../lib/addresses';
import { useAccountData, useBalances, usePendingRewards } from '../hooks/usePoolData';
import { formatTokenAmount, formatUsdWad, type ActionKind } from '../lib/format';

export default function Dashboard() {
  const { isConnected } = useAccount();
  const { accountData, isLoading } = useAccountData();
  const { balances } = useBalances();
  const { pendingTotal } = usePendingRewards();
  const [modal, setModal] = useState<{ asset: AssetConfig; tab: ActionKind } | null>(null);

  return (
    <main className="container fade-up">
      <h1 className="section-title page-title">Dashboard</h1>
      <p className="muted">Your positions, health factor and unclaimed rewards.</p>
      <NotConfigured />

      {!isConnected ? (
        <div className="card empty-state">
          <p>Connect your wallet to see your positions, health factor and rewards.</p>
          <div style={{ display: 'flex', gap: 12, justifyContent: 'center', flexWrap: 'wrap' }}>
            <ConnectWalletButton />
            <Link to="/app" className="btn btn-ghost">Browse markets</Link>
            <Link to="/faucet" className="btn btn-ghost">Get test tokens</Link>
          </div>
        </div>
      ) : (
        <>
          <div className="grid-stats">
            <div className="card" style={{ marginTop: 0 }}>
              <HealthFactorMeter healthFactorWad={accountData?.healthFactorWad} debtUsdWad={accountData?.debtUsdWad} />
              {isLoading && <p className="hint">updating…</p>}
            </div>
            <StatCard loading={isLoading} label="Net collateral" value={formatUsdWad(accountData?.collateralUsdWad)} sub="total supplied (USD)" />
            <StatCard loading={isLoading} label="Total debt" value={formatUsdWad(accountData?.debtUsdWad)} sub="borrowed incl. interest (USD)" />
            <StatCard loading={isLoading} label="Available borrows" value={formatUsdWad(accountData?.availableBorrowsUsdWad)} sub="remaining borrow power (USD)" />
            <StatCard loading={isLoading} label="Unclaimed SRENT" value={formatTokenAmount(pendingTotal, 18)} sub={<Link to="/app/rewards">Claim rewards<ArrowRight /></Link>} />
          </div>

          <section className="card flush" aria-labelledby="supplies">
            <div className="card-head">
              <h2 id="supplies" className="section-title" style={{ marginTop: 0 }}>Your supplies</h2>
              <p className="hint">Your total collateral (USD) is shown above. Withdraw to remove supplied assets once your debt allows.</p>
            </div>
            <table className="markets">
              <thead><tr><th>Asset</th><th className="num">Wallet balance</th><th className="num">Action</th></tr></thead>
              <tbody>
                {SUPPLY_ASSETS.map((a) => (
                  <tr key={a.symbol}>
                    <td data-label="Asset"><strong>{a.symbol}</strong> <span className="sub">{a.name}</span></td>
                    <td data-label="Wallet balance" className="num mono">{formatTokenAmount(balances.get(a.symbol), a.decimals)}</td>
                    <td data-label="Action" className="num">
                      <span className="btn-row">
                        <button type="button" className="btn btn-sm" onClick={() => setModal({ asset: a, tab: 'withdraw' })}>Withdraw</button>
                        <button type="button" className="btn btn-primary btn-sm" onClick={() => setModal({ asset: a, tab: 'supply' })}>Supply</button>
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </section>

          <section className="card flush" aria-labelledby="borrows">
            <div className="card-head"><h2 id="borrows" className="section-title" style={{ marginTop: 0 }}>Your borrows</h2></div>
            <table className="markets">
              <thead><tr><th>Asset</th><th className="num">Wallet balance</th><th className="num">Action</th></tr></thead>
              <tbody>
                {BORROW_ASSETS.map((a) => (
                  <tr key={a.symbol}>
                    <td data-label="Asset"><strong>{a.symbol}</strong> <span className="sub">{a.name}</span></td>
                    <td data-label="Wallet balance" className="num mono">{formatTokenAmount(balances.get(a.symbol), a.decimals)}</td>
                    <td data-label="Action" className="num">
                      <span className="btn-row">
                        <button type="button" className="btn btn-sm" onClick={() => setModal({ asset: a, tab: 'repay' })}>Repay</button>
                        <button type="button" className="btn btn-primary btn-sm" onClick={() => setModal({ asset: a, tab: 'borrow' })}>Borrow</button>
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            <p className="hint" style={{ padding: '0 32px 32px' }}>Your total debt (USD) is shown above. Repaying more than you owe only takes what you actually owe.</p>
          </section>

          <p className="hint">SRENT balance: <span className="mono">{formatTokenAmount(balances.get('SRENT'), ASSETS.SRENT.decimals)} SRENT</span> (wallet)</p>
        </>
      )}

      {modal && <ActionModal asset={modal.asset} initialTab={modal.tab} onClose={() => setModal(null)} />}
    </main>
  );
}
