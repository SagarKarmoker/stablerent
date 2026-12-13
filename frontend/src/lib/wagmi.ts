import { createConfig, http } from 'wagmi';
import { sepolia, anvil } from 'wagmi/chains';
import { injected, walletConnect } from 'wagmi/connectors';

const sepoliaRpc = import.meta.env.VITE_SEPOLIA_RPC_URL?.trim() || undefined;
const anvilRpc = import.meta.env.VITE_ANVIL_RPC_URL?.trim() || 'http://127.0.0.1:8545';
const walletConnectProjectId = import.meta.env.VITE_WALLETCONNECT_PROJECT_ID?.trim() || undefined;

export const wagmiConfig = createConfig({
  chains: [sepolia, anvil],
  connectors: [
    injected(),
    ...(walletConnectProjectId ? [walletConnect({ projectId: walletConnectProjectId })] : []),
  ],
  transports: {
    [sepolia.id]: http(sepoliaRpc),
    [anvil.id]: http(anvilRpc),
  },
  ssr: false,
});

declare module 'wagmi' {
  interface Register {
    config: typeof wagmiConfig;
  }
}
