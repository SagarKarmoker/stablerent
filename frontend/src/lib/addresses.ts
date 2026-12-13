import { isAddress, zeroAddress, type Address } from 'viem';

/** Sepolia is the only production target (docs/01). Anvil (31337) is accepted for local dev. */
export const SEPOLIA_CHAIN_ID = 11155111;
export const ANVIL_CHAIN_ID = 31337;

function envAddress(value: string | undefined): Address {
  if (!value) return zeroAddress;
  const trimmed = value.trim();
  return isAddress(trimmed) ? trimmed : zeroAddress;
}

export const POOL_ADDRESS: Address = envAddress(import.meta.env.VITE_POOL_ADDRESS);
export const REWARD_DISTRIBUTOR_ADDRESS: Address = envAddress(
  import.meta.env.VITE_REWARD_DISTRIBUTOR_ADDRESS,
);

export type AssetSymbol = 'WBTC' | 'WETH' | 'ETH' | 'USDC' | 'USDT' | 'SRENT';
export type AssetRole = 'supply' | 'borrow' | 'reward';

export interface AssetConfig {
  symbol: AssetSymbol;
  name: string;
  /** ERC-20 address; for native ETH this is the WETH address (pool wraps/unwraps). */
  address: Address;
  decimals: number;
  role: AssetRole;
  isNativeEth?: boolean;
}

export const ASSETS: Record<AssetSymbol, AssetConfig> = {
  WBTC: { symbol: 'WBTC', name: 'Wrapped BTC', address: envAddress(import.meta.env.VITE_WBTC_ADDRESS), decimals: 8, role: 'supply' },
  WETH: { symbol: 'WETH', name: 'Wrapped Ether', address: envAddress(import.meta.env.VITE_WETH_ADDRESS), decimals: 18, role: 'supply' },
  ETH: { symbol: 'ETH', name: 'Ether', address: envAddress(import.meta.env.VITE_WETH_ADDRESS), decimals: 18, role: 'supply', isNativeEth: true },
  USDC: { symbol: 'USDC', name: 'USD Coin', address: envAddress(import.meta.env.VITE_USDC_ADDRESS), decimals: 6, role: 'borrow' },
  USDT: { symbol: 'USDT', name: 'Tether USD', address: envAddress(import.meta.env.VITE_USDT_ADDRESS), decimals: 6, role: 'borrow' },
  SRENT: { symbol: 'SRENT', name: 'StableRent Token', address: envAddress(import.meta.env.VITE_SRENT_ADDRESS), decimals: 18, role: 'reward' },
};

export const SUPPLY_ASSETS: AssetConfig[] = [ASSETS.WBTC, ASSETS.WETH, ASSETS.ETH];
export const BORROW_ASSETS: AssetConfig[] = [ASSETS.USDC, ASSETS.USDT];
export const ALL_MARKET_ASSETS: AssetConfig[] = [...SUPPLY_ASSETS, ...BORROW_ASSETS];

/** Assets whose address can be passed to pendingRewards (ETH position lives in WETH market). */
export const REWARD_ASSETS: AssetConfig[] = [ASSETS.WBTC, ASSETS.WETH];

export function isConfiguredAddress(a: Address | string | undefined): boolean {
  return !!a && a !== zeroAddress && isAddress(a);
}

/** Pool is the minimum viable config; token addresses default to zero = "not configured". */
export const isPoolConfigured = isConfiguredAddress(POOL_ADDRESS);
export const isDistributorConfigured = isConfiguredAddress(REWARD_DISTRIBUTOR_ADDRESS);

export function assetConfigured(asset: AssetConfig): boolean {
  if (asset.isNativeEth) return isPoolConfigured; // native ETH needs no token address to supply
  return isConfiguredAddress(asset.address);
}

export interface MissingConfigEntry { envVar: string; label: string; configured: boolean }

export const CONFIG_STATUS: MissingConfigEntry[] = [
  { envVar: 'VITE_POOL_ADDRESS', label: 'StableRentPool', configured: isPoolConfigured },
  { envVar: 'VITE_REWARD_DISTRIBUTOR_ADDRESS', label: 'RewardDistributor', configured: isDistributorConfigured },
  { envVar: 'VITE_WBTC_ADDRESS', label: 'WBTC', configured: isConfiguredAddress(ASSETS.WBTC.address) },
  { envVar: 'VITE_WETH_ADDRESS', label: 'WETH', configured: isConfiguredAddress(ASSETS.WETH.address) },
  { envVar: 'VITE_USDC_ADDRESS', label: 'USDC', configured: isConfiguredAddress(ASSETS.USDC.address) },
  { envVar: 'VITE_USDT_ADDRESS', label: 'USDT', configured: isConfiguredAddress(ASSETS.USDT.address) },
  { envVar: 'VITE_SRENT_ADDRESS', label: 'SRENT', configured: isConfiguredAddress(ASSETS.SRENT.address) },
];

export function explorerTxUrl(hash: string, chainId?: number): string | null {
  if (chainId === ANVIL_CHAIN_ID) return null;
  return `https://sepolia.etherscan.io/tx/${hash}`;
}

export function explorerAddressUrl(address: string, chainId?: number): string | null {
  if (chainId === ANVIL_CHAIN_ID) return null;
  return `https://sepolia.etherscan.io/address/${address}`;
}
