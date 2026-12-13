import { useEffect, useMemo, useRef, useState } from 'react';
import { useAccount } from 'wagmi';
import { formatUnits } from 'viem';
import { Link } from 'react-router-dom';
import { assetConfigured, explorerTxUrl, isPoolConfigured, type AssetConfig } from '../lib/addresses';
import {
  decodeErrorMessage,
  formatTokenAmount,
  parseAmount,
  validateAmount,
  type ActionKind,
} from '../lib/format';
import { useAccountData, useBalances, usePoolLiquidity } from '../hooks/usePoolData';
import { usePoolActions } from '../hooks/usePoolActions';
import { useIsWrongNetwork } from './ConnectWalletButton';
import HealthFactorMeter from './HealthFactorMeter';
import { ArrowRight } from './ArrowIcon';

const ALL_TABS: ActionKind[] = ['supply', 'borrow', 'repay', 'withdraw'];
const TAB_LABEL: Record<ActionKind, string> = { supply: 'Supply', borrow: 'Borrow', repay: 'Repay', withdraw: 'Withdraw' };

type Phase = 'idle' | 'approving' | 'executing' | 'done' | 'error';

interface Props {
  asset: AssetConfig;
  initialTab: ActionKind;
  onClose: () => void;
}

export default function ActionModal({ asset, initialTab, onClose }: Props) {
  const { isConnected, address, chainId } = useAccount();
  const wrongNetwork = useIsWrongNetwork();
  const actions = usePoolActions();
  const { balances } = useBalances();
  const { accountData } = useAccountData();
  const poolLiquidity = usePoolLiquidity(asset);

  const applicable = (t: ActionKind) =>
    asset.role === 'supply' ? t === 'supply' || t === 'withdraw' : t === 'borrow' || t === 'repay';

  const [tab, setTab] = useState<ActionKind>(applicable(initialTab) ? initialTab : asset.role === 'supply' ? 'supply' : 'borrow');
  const [amountStr, setAmountStr] = useState('');
  const [unwrapToEth, setUnwrapToEth] = useState(asset.isNativeEth);
  const [phase, setPhase] = useState<Phase>('idle');
  const [approveHash, setApproveHash] = useState<string | null>(null);
  const [approveSkipped, setApproveSkipped] = useState(false);
  const [execHash, setExecHash] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const decimals = asset.decimals;
  const amount = useMemo(() => parseAmount(amountStr, decimals), [amountStr, decimals]);

  const walletBalance = balances.get(asset.symbol);
  const validationError = useMemo(() => {
    if (!amountStr.trim()) return null;
    return validateAmount({
      amount,
      action: tab,
      walletBalance: tab === 'supply' || tab === 'repay' ? walletBalance : undefined,
      poolLiquidity: tab === 'borrow' ? (poolLiquidity.data ?? undefined) : undefined,
      // USD borrow-power check needs an oracle price for the asset; not wired in MVP, skipped when price unknown.
      amountUsdWad: undefined,
      availableBorrowsUsdWad: undefined,
    });
  }, [amountStr, amount, tab, walletBalance, poolLiquidity.data]);

  const busy = phase === 'approving' || phase === 'executing';
  const configured = isPoolConfigured && assetConfigured(asset);
  const canExecute =
    isConnected && !wrongNetwork && configured && amount !== null && !validationError && !busy && phase !== 'done';

  function setMax() {
    if (tab === 'withdraw') return; // supplied position balance is not exposed by the shared interface yet
    const source =
      tab === 'borrow'
        ? poolLiquidity.data
        : tab === 'supply' && asset.isNativeEth
          ? balances.get('ETH')
          : walletBalance;
    if (source !== undefined && source !== null) setAmountStr(formatUnits(source, decimals));
  }

  async function execute() {
    if (!amount || !address) return;
    setError(null);
    setApproveHash(null);
    setExecHash(null);
    setApproveSkipped(false);
    try {
      // Step 1 — approve (ERC-20 supply/repay only)
      if ((tab === 'supply' || tab === 'repay') && !asset.isNativeEth) {
        setPhase('approving');
        const hash = await actions.approveIfNeeded(asset, amount);
        if (hash) setApproveHash(hash);
        else setApproveSkipped(true);
      } else {
        setApproveSkipped(true);
      }
      // Step 2 — execute
      setPhase('executing');
      let hash: string;
      if (tab === 'supply') hash = await actions.supply(asset, amount);
      else if (tab === 'borrow') hash = await actions.borrow(asset, amount);
      else if (tab === 'repay') hash = await actions.repay(asset, amount);
      else hash = await actions.withdraw(asset, amount, { unwrapToEth: unwrapToEth || asset.isNativeEth });
      setExecHash(hash);
      setPhase('done');
    } catch (err) {
      setError(decodeErrorMessage(err));
      setPhase('error');
    }
  }

  const stepState = (step: number) => {
    if (phase === 'done') return 'done';
    if (phase === 'approving') return step === 1 ? 'current' : '';
    if (phase === 'executing') return step === 1 ? 'done' : 'current';
    if (phase === 'error') return step === 1 ? (approveHash ? 'done' : '') : 'error';
    return '';
  };

  // close on Escape / backdrop click (never while a tx is in flight)
  const backdropRef = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape' && !busy) onClose(); };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [busy, onClose]);

  const txLink = (h: string | null) => (h ? explorerTxUrl(h, chainId) : null);

  return (
    <div className="modal-backdrop" ref={backdropRef} role="dialog" aria-modal="true" aria-label={`${TAB_LABEL[tab]} ${asset.symbol}`} onMouseDown={(e) => { if (e.target === backdropRef.current && !busy) onClose(); }}>
      <div className="modal fade-up">
        <div className="row-between">
          <h2 style={{ margin: 0 }}>{asset.symbol} <span className={`badge ${asset.role === 'supply' ? 'badge-supply' : 'badge-borrow'}`}>{asset.role}</span></h2>
          <button type="button" className="btn btn-ghost btn-icon" onClick={onClose} disabled={busy} aria-label="Close">✕</button>
        </div>
        <p className="hint" style={{ marginTop: 4 }}>{asset.name} · variable rate · Sepolia testnet</p>

        <div className="tabs" role="tablist" aria-label="Action">
          {ALL_TABS.filter(applicable).map((t) => (
            <button
              key={t}
              type="button"
              role="tab"
              aria-selected={tab === t}
              className={tab === t ? 'tab active' : 'tab'}
              onClick={() => { setTab(t); setPhase('idle'); setError(null); }}
            >
              {TAB_LABEL[t]}
            </button>
          ))}
        </div>

        {!isConnected && (
          <div className="notice notice-info" role="status">
            <p>Connect your wallet to {TAB_LABEL[tab].toLowerCase()} {asset.symbol}.</p>
          </div>
        )}
        {isConnected && wrongNetwork && (
          <div className="notice notice-danger" role="alert">
            <p>Wrong network — switch to Sepolia to transact. All actions are disabled.</p>
          </div>
        )}
        {!configured && (
          <div className="notice notice-warning" role="status">
            <p>Contracts not deployed/configured yet for {asset.symbol} — deploy to Sepolia/anvil and set <code>VITE_*</code> addresses. See <Link to="/help">Help</Link>.</p>
          </div>
        )}

        <div className="field">
          <label className="field-label" htmlFor="amount-input">Amount ({asset.symbol})</label>
          <div className="amount-row">
            <input
              id="amount-input"
              className="input"
              inputMode="decimal"
              placeholder="0.0"
              value={amountStr}
              onChange={(e) => setAmountStr(e.target.value)}
              disabled={busy}
              aria-describedby="amount-hint"
            />
            <button type="button" className="btn btn-sm" onClick={setMax} disabled={tab === 'withdraw'} title={tab === 'withdraw' ? 'Supplied balance read is not in the shared interface yet' : 'Use maximum available'}>
              MAX
            </button>
          </div>
          {isConnected && (
            <div id="amount-hint" className="hint">
              {tab === 'borrow'
                ? poolLiquidity.data !== undefined
                  ? `Available liquidity: ${formatTokenAmount(poolLiquidity.data, decimals)} ${asset.symbol}${poolLiquidity.data === 0n ? ' — borrow liquidity unavailable (testnet seeding)' : ''}`
                  : 'Available liquidity: —'
                : `Wallet balance: ${formatTokenAmount(walletBalance, decimals)} ${asset.symbol}`}
            </div>
          )}
          {validationError && amountStr.trim() && <div className="error-text" role="alert">{validationError}</div>}
          {validationError && tab === 'supply' && <Link to="/faucet">Get test tokens<ArrowRight /></Link>}
        </div>

        {tab === 'withdraw' && (asset.symbol === 'WETH' || asset.symbol === 'ETH') && (
          <div className="field">
            <label className="checkbox-row">
              <input type="checkbox" checked={unwrapToEth} onChange={(e) => setUnwrapToEth(e.target.checked)} disabled={busy} />
              Receive native ETH (unwrap via withdrawETH)
            </label>
          </div>
        )}

        {accountData && (
          <div className="field">
            <HealthFactorMeter healthFactorWad={accountData.healthFactorWad} debtUsdWad={accountData.debtUsdWad} />
            <p className="hint">Check your health factor before {tab === 'borrow' || tab === 'withdraw' ? 'continuing' : 'signing'} — borrowing/withdrawing that leaves HF &lt; 1.0 will revert or be liquidatable.</p>
          </div>
        )}

        {(phase !== 'idle' || approveHash || execHash) && (
          <ol className="stepper" aria-live="polite">
            <li className={stepState(1)}>
              <span className="step-dot">{phase === 'done' || approveHash ? '✓' : '1'}</span>
              <span>Approve{approveSkipped ? ' — not needed for this action' : ''}{approveHash && txLink(approveHash) ? <> · <a href={txLink(approveHash)!} target="_blank" rel="noreferrer">tx</a></> : null}</span>
            </li>
            <li className={stepState(2)}>
              <span className="step-dot">{stepState(2) === 'error' ? '✕' : phase === 'done' ? '✓' : '2'}</span>
              <span>{TAB_LABEL[tab]} — confirm in wallet{execHash && txLink(execHash) ? <> · <a href={txLink(execHash)!} target="_blank" rel="noreferrer">Etherscan</a></> : null}</span>
            </li>
          </ol>
        )}

        {error && <div className="notice notice-danger" role="alert" aria-live="assertive" style={{ marginBottom: 0 }}>{error}</div>}
        {phase === 'done' && (
          <div className="notice notice-success" role="status" aria-live="polite" style={{ marginBottom: 0 }}>
            {TAB_LABEL[tab]} confirmed.{' '}
            {txLink(execHash) && <a href={txLink(execHash)!} target="_blank" rel="noreferrer">View on Sepolia Etherscan</a>}
          </div>
        )}

        <div className="row-between" style={{ marginTop: 16 }}>
          <button type="button" className="btn btn-ghost" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="button" className="btn btn-primary" onClick={phase === 'done' ? onClose : execute} disabled={phase === 'done' ? false : !canExecute} aria-busy={busy}>
            {phase === 'approving' ? 'Approving…' : phase === 'executing' ? 'Confirming…' : phase === 'done' ? 'Done' : `${TAB_LABEL[tab]} ${asset.symbol}`}
          </button>
        </div>
      </div>
    </div>
  );
}
