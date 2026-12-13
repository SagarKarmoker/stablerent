import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useAccount } from 'wagmi';
import NotConfigured from '../components/NotConfigured';
import { ArrowRight } from '../components/ArrowIcon';
import StatCard from '../components/StatCard';
import ConnectWalletButton, { useIsWrongNetwork } from '../components/ConnectWalletButton';
import { ASSETS, REWARD_ASSETS, isDistributorConfigured, explorerTxUrl, type AssetConfig } from '../lib/addresses';
import { useBalances, usePendingRewards } from '../hooks/usePoolData';
import { usePoolActions } from '../hooks/usePoolActions';
import { decodeErrorMessage, formatTokenAmount } from '../lib/format';

export default function Rewards() {
  const { isConnected, chainId } = useAccount();
  const wrongNetwork = useIsWrongNetwork();
  const { pendingBySymbol, pendingTotal, query } = usePendingRewards();
  const { balances } = useBalances();
  const actions = usePoolActions();
  const [claiming, setClaiming] = useState<string | null>(null);
  const [lastTx, setLastTx] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function claim(asset: AssetConfig | null) {
    setError(null);
    setLastTx(null);
    setClaiming(asset ? asset.symbol : 'ALL');
    try {
      const hash = asset ? await actions.claim(asset) : await actions.claimAll();
      setLastTx(hash);
    } catch (err) {
      setError(decodeErrorMessage(err));
    } finally {
      setClaiming(null);
    }
  }

  const srentBalance = balances.get('SRENT');
  const ended = isDistributorConfigured && isConnected && !query.isLoading && pendingTotal === 0n;

  return (
    <main className="container fade-up">
      <h1 className="section-title page-title">Rewards</h1>
      <p className="muted">SRENT streams to WBTC/WETH/ETH suppliers while you supply. Claiming never affects your position.</p>
      <NotConfigured />

      {!isConnected ? (
        <div className="card empty-state">
          <p>Connect your wallet to see pending SRENT rewards.</p>
          <ConnectWalletButton />
        </div>
      ) : (
        <>
          <div className="grid-stats">
            <StatCard loading={query.isLoading} label="Pending SRENT" value={formatTokenAmount(pendingTotal, 18)} sub="claimable now" />
            <StatCard loading={query.isLoading} label="SRENT wallet balance" value={formatTokenAmount(srentBalance, ASSETS.SRENT.decimals)} sub="already claimed" />
          </div>

          {wrongNetwork && <div className="notice notice-danger" role="alert">Wrong network — switch to Sepolia to claim.</div>}
          {ended && (
            <div className="notice notice-info" role="status">
              <p>No pending rewards. If emissions have ended for this testnet deploy, claiming stays disabled — supply WBTC/WETH/ETH to start accruing SRENT. <Link to="/app">Go to Markets<ArrowRight /></Link></p>
            </div>
          )}
          {error && <div className="notice notice-danger" role="alert" aria-live="assertive">{error}</div>}
          {lastTx && (
            <div className="notice notice-success" role="status">
              Claim confirmed.{' '}
              {explorerTxUrl(lastTx, chainId) && <a href={explorerTxUrl(lastTx, chainId)!} target="_blank" rel="noreferrer">View on Sepolia Etherscan</a>}
            </div>
          )}

          <section className="card flush" aria-labelledby="pending">
            <div className="card-head row-between" style={{ paddingBottom: 16 }}>
              <h2 id="pending" style={{ margin: 0 }}>Pending by asset</h2>
              <button type="button" className="btn btn-primary" disabled={!isDistributorConfigured || wrongNetwork || pendingTotal === 0n || claiming !== null} onClick={() => claim(null)}>
                {claiming === 'ALL' ? 'Claiming…' : 'Claim all'}
              </button>
            </div>
            <table className="markets">
              <thead><tr><th>Supply asset</th><th className="num">Pending SRENT</th><th className="num">Action</th></tr></thead>
              <tbody>
                {REWARD_ASSETS.map((a) => {
                  const pending = pendingBySymbol.get(a.symbol) ?? 0n;
                  return (
                    <tr key={a.symbol}>
                      <td data-label="Asset"><strong>{a.symbol}</strong> <span className="sub">{a.name}{a.symbol === 'WETH' ? ' (incl. ETH supplies)' : ''}</span></td>
                      <td data-label="Pending" className="num mono">{formatTokenAmount(pending, 18)} SRENT</td>
                      <td data-label="Action" className="num">
                        {pending === 0n ? (
                          <span className="badge badge-warn">Nothing pending</span>
                        ) : (
                          <button
                            type="button"
                            className="btn btn-primary btn-sm"
                            disabled={!isDistributorConfigured || wrongNetwork || claiming !== null}
                            onClick={() => claim(a)}
                          >
                            {claiming === a.symbol ? 'Claiming…' : 'Claim'}
                          </button>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
            <p className="hint" style={{ padding: '16px 32px 32px' }}>Pending amounts update as rewards stream to your supplied balance. Emission rates are set per asset on-chain.</p>
          </section>
        </>
      )}
    </main>
  );
}
