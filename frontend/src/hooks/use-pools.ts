"use client";

import { useReadContract, useReadContracts } from "wagmi";
import { POOL_MANAGER_ABI } from "@/lib/contracts";

export function usePools(poolManagerAddress: `0x${string}`) {
  const { data: poolIds, isLoading } = useReadContract({
    address: poolManagerAddress,
    abi: POOL_MANAGER_ABI,
    functionName: "getAllPools",
  });

  return { pools: (poolIds as `0x${string}`[] | undefined) ?? [], isLoading };
}

export function usePoolDetails(poolManagerAddress: `0x${string}`, poolId: `0x${string}` | undefined) {
  const { data, isLoading } = useReadContracts({
    contracts: poolId
      ? [
          {
            address: poolManagerAddress,
            abi: POOL_MANAGER_ABI,
            functionName: "getPool",
            args: [poolId],
          },
          {
            address: poolManagerAddress,
            abi: POOL_MANAGER_ABI,
            functionName: "getPoolKey",
            args: [poolId],
          },
        ]
      : [],
  });

  const poolData = data?.[0]?.result as
    | [number, number, number, boolean]
    | undefined;
  const keyData = data?.[1]?.result as
    | [`0x${string}`, `0x${string}`, number, `0x${string}`]
    | undefined;

  return {
    activeBinId: poolData?.[0],
    baseFee: poolData?.[1],
    protocolFee: poolData?.[2],
    initialized: poolData?.[3],
    tokenX: keyData?.[0],
    tokenY: keyData?.[1],
    binStep: keyData?.[2],
    hook: keyData?.[3],
    isLoading,
  };
}

export function useBinDetails(
  poolManagerAddress: `0x${string}`,
  poolId: `0x${string}` | undefined,
  binId: number | undefined
) {
  const { data, isLoading } = useReadContract({
    address: poolManagerAddress,
    abi: POOL_MANAGER_ABI,
    functionName: "getBin",
    args: poolId && binId !== undefined ? [poolId, binId] : undefined,
    query: { enabled: !!poolId && binId !== undefined },
  });

  const result = data as [bigint, bigint, bigint] | undefined;

  return {
    reserveX: result?.[0] ?? 0n,
    reserveY: result?.[1] ?? 0n,
    totalSupply: result?.[2] ?? 0n,
    isLoading,
  };
}
