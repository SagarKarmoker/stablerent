/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_SEPOLIA_RPC_URL?: string;
  readonly VITE_ANVIL_RPC_URL?: string;
  readonly VITE_WALLETCONNECT_PROJECT_ID?: string;
  readonly VITE_POOL_ADDRESS?: string;
  readonly VITE_REWARD_DISTRIBUTOR_ADDRESS?: string;
  readonly VITE_WBTC_ADDRESS?: string;
  readonly VITE_WETH_ADDRESS?: string;
  readonly VITE_USDC_ADDRESS?: string;
  readonly VITE_USDT_ADDRESS?: string;
  readonly VITE_SRENT_ADDRESS?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
