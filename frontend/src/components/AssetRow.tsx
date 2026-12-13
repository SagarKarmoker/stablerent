import { assetConfigured, isPoolConfigured, type AssetConfig } from '../lib/addresses';
import { formatRatePercent, formatTokenAmount } from '../lib/format';

export const TOKEN_COLORS: Record<string, string> = {
  WBTC: '#f7931a', WETH: '#627eea', ETH: '#8a9cff', USDC: '#2775ca', USDT: '#26a17b', SRENT: '#978eff',
};
export function TokenIcon({ symbol }: { symbol: string }) {
  return (
    <span className="token-icon" style={{ background: TOKEN_COLORS[symbol] ?? '#252228' }} aria-hidden="true">
      {symbol.slice(0, 4)}
    </span>
  );
}

interface Props {
  asset: AssetConfig;
  walletBalance?: bigint;
  poolLiquidity?: bigint;
  supplyRate?: bigint | null;
  borrowRate?: bigint | null;
  onAction: (tab: 'supply' | 'borrow') => void;
  connected: boolean;
}

export default function AssetRow({ asset, walletBalance, poolLiquidity, supplyRate, borrowRate, onAction, connected }: Props) {
  const configured = isPoolConfigured && assetConfigured(asset);
  const isSupply = asset.role === 'supply';
  const rate = isSupply ? supplyRate : borrowRate;
  const liquidityZero = !isSupply && poolLiquidity === 0n;

  return (
    <tr>
      <td data-label="Asset">
        <span className="asset-cell">
          <TokenIcon symbol={asset.symbol} />
          <span>
            <strong>{asset.symbol}</strong>
            <div className="sub">{asset.name}</div>
          </span>
        </span>
      </td>
      <td data-label={isSupply ? 'Supply APY' : 'Borrow APR'}>
        <span className="mono">{configured ? formatRatePercent(rate ?? undefined) : '—'}</span>
        <div className="sub">variable{configured && rate == null ? ' · rate read unavailable' : ''}</div>
      </td>
      <td data-label="Wallet balance" className="num">
        {connected ? <span className="mono">{formatTokenAmount(walletBalance, asset.decimals)}</span> : <span className="sub">Connect wallet</span>}
      </td>
      {!isSupply && (
        <td data-label="Available liquidity" className="num">
          <span className="mono">{formatTokenAmount(poolLiquidity, asset.decimals)}</span>
          {liquidityZero && <div className="sub">Borrow liquidity unavailable (testnet seeding)</div>}
        </td>
      )}
      <td data-label="Action" className="num">
        {!configured ? (
          <span className="sub" title="Contracts not deployed/configured yet">Not configured</span>
        ) : liquidityZero && !isSupply ? (
          <button type="button" className="btn btn-sm" disabled title="Borrow liquidity unavailable (testnet seeding)">Borrow</button>
        ) : (
          connected ? (
            <button type="button" className="btn btn-primary btn-sm" onClick={() => onAction(isSupply ? 'supply' : 'borrow')}>
              {isSupply ? 'Supply' : 'Borrow'}
            </button>
          ) : (
            <button type="button" className="btn btn-ghost btn-sm" disabled aria-disabled="true" title="Connect wallet to transact">
              {isSupply ? 'Supply' : 'Borrow'}
            </button>
          )
        )}
        <div className="sub">{connected ? '' : 'connect to transact'}</div>
      </td>
    </tr>
  );
}
