import { useMemo } from 'react';
import { useReadContract, useReadContracts, useAccount, useBalance } from 'wagmi';
import {
  ASSETS,
  POOL_ADDRESS,
  REWARD_ASSETS,
  REWARD_DISTRIBUTOR_ADDRESS,
  SUPPLY_ASSETS,
  assetConfigured,
  isDistributorConfigured,
  isPoolConfigured,
  type AssetConfig,
} from '../lib/addresses';
import { erc20Abi, rewardDistributorAbi, stableRentPoolAbi } from '../lib/abis';
import { extractReserveRates, healthFactorToNumber } from '../lib/format';

/**
 * Read hooks (consolidated): useAccountData, useBalances, useReserveData,
 * usePendingRewards. Write actions live in usePoolActions.ts.
 * All reads are disabled (not erroring) when contracts are not configured
 * or the wallet is disconnected, so pages render the not-configured state.
 */

export interface AccountData {
  collateralUsdWad: bigint;
  debtUsdWad: bigint;
  availableBorrowsUsdWad: bigint;
  healthFactorWad: bigint;
  healthFactor: number | null;
  hasDebt: boolean;
}

export function useAccountData() {
  const { address } = useAccount();
  const query = useReadContract({
    address: POOL_ADDRESS,
    abi: stableRentPoolAbi,
    functionName: 'getAccountData',
    args: address ? [address] : undefined,
    query: { enabled: !!address && isPoolConfigured, refetchInterval: 12_000 },
  });

  const data: AccountData | undefined = useMemo(() => {
    if (!query.data) return undefined;
    const [collateralUsdWad, debtUsdWad, availableBorrowsUsdWad, healthFactorWad] = query.data as unknown as [
      bigint, bigint, bigint, bigint,
    ];
    return {
      collateralUsdWad,
      debtUsdWad,
      availableBorrowsUsdWad,
      healthFactorWad,
      healthFactor: healthFactorToNumber(healthFactorWad),
      hasDebt: debtUsdWad > 0n,
    };
  }, [query.data]);

  return { ...query, accountData: data };
}

/** Wallet ERC-20 balances for every configured token + native ETH balance. */
export function useBalances() {
  const { address } = useAccount();
  const tokens = [ASSETS.WBTC, ASSETS.WETH, ASSETS.USDC, ASSETS.USDT, ASSETS.SRENT].filter(assetConfigured);

  const contracts = tokens.map((t) => ({
    address: t.address,
    abi: erc20Abi,
    functionName: 'balanceOf' as const,
    args: address ? [address] : undefined,
  }));

  const query = useReadContracts({
    contracts,
    query: { enabled: !!address && contracts.length > 0 },
  });

  const ethBalance = useBalance({
    address,
    query: { enabled: !!address },
  });

  const balances = useMemo(() => {
    const map = new Map<string, bigint>();
    if (address) map.set('ETH', ethBalance.data?.value ?? 0n);
    query.data?.forEach((res, i) => {
      if (res.status === 'success' && typeof res.result === 'bigint') {
        map.set(tokens[i].symbol, res.result);
      }
    });
    return map;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [query.data, ethBalance.data, address]);

  return { balances, isLoading: query.isLoading || ethBalance.isLoading, ethBalance: ethBalance.data, query };
}

/** Pool-held token balance — borrow liquidity for USDC/USDT (seeded by treasury). */
export function usePoolLiquidity(asset: AssetConfig) {
  return useReadContract({
    address: asset.address,
    abi: erc20Abi,
    functionName: 'balanceOf',
    args: [POOL_ADDRESS],
    query: { enabled: isPoolConfigured && assetConfigured(asset) && !asset.isNativeEth, refetchInterval: 12_000 },
  });
}

export interface ReserveRates {
  liquidityRate: bigint | null;
  variableBorrowRate: bigint | null;
  liquidityIndex: bigint | null;
  totalSupply: bigint | null;
  totalDebt: bigint | null;
  availableLiquidity: bigint | null;
}

export function useReserveData(asset: AssetConfig) {
  const query = useReadContract({
    address: POOL_ADDRESS,
    abi: stableRentPoolAbi,
    functionName: 'getReserveData',
    args: [asset.isNativeEth ? ASSETS.WETH.address : asset.address],
    query: {
      enabled: isPoolConfigured && assetConfigured(asset),
      refetchInterval: 12_000,
      // Tuple shape is finalized in parallel — a decode mismatch must not spam errors.
      retry: false,
    },
  });

  const rates: ReserveRates = useMemo(() => extractReserveRates(query.data), [query.data]);
  return { ...query, rates };
}

/** Pending SRENT per supplied asset (WBTC/WETH markets; ETH position is in WETH). */
export function usePendingRewards() {
  const { address } = useAccount();
  const contracts = REWARD_ASSETS.filter(assetConfigured).map((a) => ({
    address: REWARD_DISTRIBUTOR_ADDRESS,
    abi: rewardDistributorAbi,
    functionName: 'pendingRewards' as const,
    args: address ? [address, a.address] : undefined,
  }));

  const query = useReadContracts({ contracts, query: { enabled: !!address && isDistributorConfigured && contracts.length > 0 } });

  const { bySymbol, total } = useMemo(() => {
    const map = new Map<string, bigint>();
    let sum = 0n;
    query.data?.forEach((res, i) => {
      if (res.status === 'success' && typeof res.result === 'bigint') {
        map.set(REWARD_ASSETS.filter(assetConfigured)[i].symbol, res.result);
        sum += res.result;
      }
    });
    return { bySymbol: map, total: sum };
  }, [query.data]);

  return { pendingBySymbol: bySymbol, pendingTotal: total, query, isConfigured: isDistributorConfigured };
}

export { SUPPLY_ASSETS };
