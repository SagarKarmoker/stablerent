import { useCallback } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useAccount, useConfig } from 'wagmi';
import { readContract, waitForTransactionReceipt, writeContract, type WriteContractReturnType } from 'wagmi/actions';
import type { Address } from 'viem';
import { POOL_ADDRESS, REWARD_DISTRIBUTOR_ADDRESS, type AssetConfig } from '../lib/addresses';
import { erc20Abi, rewardDistributorAbi, stableRentPoolAbi } from '../lib/abis';

/**
 * Write actions (consolidated hook): supply/depositETH, borrow, repay,
 * withdraw/withdrawETH, approve, claim/claimAll.
 *
 * Each action writes then waits for the receipt, then invalidates all
 * queries so balances/HF/rewards refresh. Approve is exposed separately so
 * ActionModal can run the approve→execute stepper (doc 04 §4).
 * USDT quirk: if a non-zero allowance exists below the needed amount we
 * reset to 0 first (some USDT deployments reject non-zero→non-zero).
 */

async function wait(config: ReturnType<typeof useConfig>, hash: WriteContractReturnType) {
  return waitForTransactionReceipt(config, { hash });
}

export function usePoolActions() {
  const config = useConfig();
  const { address } = useAccount();
  const queryClient = useQueryClient();

  const invalidate = useCallback(async () => {
    await queryClient.invalidateQueries();
  }, [queryClient]);

  const getAllowance = useCallback(
    async (asset: AssetConfig) => {
      if (!address || asset.isNativeEth) return 0n;
      return readContract(config, {
        address: asset.address,
        abi: erc20Abi,
        functionName: 'allowance',
        args: [address, POOL_ADDRESS],
      }) as Promise<bigint>;
    },
    [config, address],
  );

  /** Approve pool to spend `amount` of `asset`. Caller checks `needsApproval` first. */
  const approve = useCallback(
    async (asset: AssetConfig, amount: bigint): Promise<WriteContractReturnType> => {
      const hash = await writeContract(config, {
        address: asset.address,
        abi: erc20Abi,
        functionName: 'approve',
        args: [POOL_ADDRESS, amount],
      });
      await wait(config, hash);
      return hash;
    },
    [config],
  );

  const needsApproval = useCallback(
    async (asset: AssetConfig, amount: bigint): Promise<boolean> => {
      if (asset.isNativeEth) return false;
      const allowance = await getAllowance(asset);
      return allowance < amount;
    },
    [getAllowance],
  );

  /** Full approve flow incl. USDT reset-to-zero when a stale non-zero allowance exists. */
  const approveIfNeeded = useCallback(
    async (asset: AssetConfig, amount: bigint): Promise<WriteContractReturnType | null> => {
      if (asset.isNativeEth || !address) return null;
      const allowance = await getAllowance(asset);
      if (allowance >= amount) return null;
      if (asset.symbol === 'USDT' && allowance > 0n) {
        await approve(asset, 0n);
      }
      return approve(asset, amount);
    },
    [address, getAllowance, approve],
  );

  const requireAddress = (): Address => {
    if (!address) throw new Error('Connect your wallet first.');
    return address;
  };

  const supply = useCallback(
    async (asset: AssetConfig, amount: bigint) => {
      const user = requireAddress();
      await approveIfNeeded(asset, amount);
      const hash =
        asset.isNativeEth
          ? await writeContract(config, {
              address: POOL_ADDRESS,
              abi: stableRentPoolAbi,
              functionName: 'depositETH',
              args: [amount, user],
              value: amount,
            })
          : await writeContract(config, {
              address: POOL_ADDRESS,
              abi: stableRentPoolAbi,
              functionName: 'supply',
              args: [asset.address, amount, user],
            });
      await wait(config, hash);
      await invalidate();
      return hash;
    },
    [config, approveIfNeeded, invalidate],
  );

  const borrow = useCallback(
    async (asset: AssetConfig, amount: bigint) => {
      const user = requireAddress();
      const hash = await writeContract(config, {
        address: POOL_ADDRESS,
        abi: stableRentPoolAbi,
        functionName: 'borrow',
        args: [asset.address, amount, user],
      });
      await wait(config, hash);
      await invalidate();
      return hash;
    },
    [config, invalidate],
  );

  const repay = useCallback(
    async (asset: AssetConfig, amount: bigint) => {
      const user = requireAddress();
      await approveIfNeeded(asset, amount);
      const hash = await writeContract(config, {
        address: POOL_ADDRESS,
        abi: stableRentPoolAbi,
        functionName: 'repay',
        args: [asset.address, amount, user],
      });
      await wait(config, hash);
      await invalidate();
      return hash;
    },
    [config, approveIfNeeded, invalidate],
  );

  const withdraw = useCallback(
    async (asset: AssetConfig, amount: bigint, opts?: { unwrapToEth?: boolean }) => {
      const user = requireAddress();
      const hash =
        opts?.unwrapToEth || asset.isNativeEth
          ? await writeContract(config, {
              address: POOL_ADDRESS,
              abi: stableRentPoolAbi,
              functionName: 'withdrawETH',
              args: [amount, user],
            })
          : await writeContract(config, {
              address: POOL_ADDRESS,
              abi: stableRentPoolAbi,
              functionName: 'withdraw',
              args: [asset.address, amount, user],
            });
      await wait(config, hash);
      await invalidate();
      return hash;
    },
    [config, invalidate],
  );

  const claim = useCallback(
    async (asset: AssetConfig) => {
      const hash = await writeContract(config, {
        address: REWARD_DISTRIBUTOR_ADDRESS,
        abi: rewardDistributorAbi,
        functionName: 'claim',
        args: [asset.isNativeEth ? (asset.address as Address) : asset.address],
      });
      await wait(config, hash);
      await invalidate();
      return hash;
    },
    [config, invalidate],
  );

  const claimAll = useCallback(async () => {
    const hash = await writeContract(config, {
      address: REWARD_DISTRIBUTOR_ADDRESS,
      abi: rewardDistributorAbi,
      functionName: 'claimAll',
      args: [],
    });
    await wait(config, hash);
    await invalidate();
    return hash;
  }, [config, invalidate]);

  return { supply, borrow, repay, withdraw, claim, claimAll, approve, approveIfNeeded, needsApproval, getAllowance };
}
