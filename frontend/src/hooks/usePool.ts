"use client";

import { useReadContract, useReadContracts } from "wagmi";
import { poolManagerAbi } from "@/lib/abis/poolManager";
import { addresses, BIN_OFFSET } from "@/lib/contracts";
import { computePoolId } from "@/lib/math";
import { type PoolConfig } from "@/lib/tokens";
import { type Address } from "viem";

const ZERO_HOOK = "0x0000000000000000000000000000000000000000" as Address;

interface PoolState {
  activeBinId: number;
  baseFee: number;
  protocolFee: number;
  initialized: boolean;
}

interface BinData {
  binId: number;
  reserveX: bigint;
  reserveY: bigint;
  totalSupply: bigint;
}

export function usePoolState(pool: PoolConfig) {
  const poolId = computePoolId(pool.tokenX, pool.tokenY, pool.binStep, ZERO_HOOK);

  const { data, isLoading } = useReadContract({
    address: addresses.poolManager,
    abi: poolManagerAbi,
    functionName: "getPool",
    args: [poolId],
    query: { refetchInterval: 15_000 },
  });

  const state: PoolState | null = data
    ? {
        activeBinId: Number((data as [number, number, number, boolean])[0]),
        baseFee: Number((data as [number, number, number, boolean])[1]),
        protocolFee: Number((data as [number, number, number, boolean])[2]),
        initialized: (data as [number, number, number, boolean])[3],
      }
    : null;

  return { state, isLoading, poolId };
}

export function usePoolBins(pool: PoolConfig, activeBinId: number | null, range = 5) {
  const poolId = computePoolId(pool.tokenX, pool.tokenY, pool.binStep, ZERO_HOOK);
  const centerBin = activeBinId ?? BIN_OFFSET;

  const binIds = Array.from({ length: range * 2 + 1 }, (_, i) => centerBin - range + i);

  const contracts = binIds.map((binId) => ({
    address: addresses.poolManager as Address,
    abi: poolManagerAbi,
    functionName: "getBin" as const,
    args: [poolId, binId] as const,
  }));

  const { data, isLoading } = useReadContracts({
    contracts,
    query: {
      enabled: activeBinId !== null,
      refetchInterval: 15_000,
    },
  });

  const bins: BinData[] = data
    ? data.map((result, i) => {
        const r = result.result as [bigint, bigint, bigint] | undefined;
        return {
          binId: binIds[i],
          reserveX: r?.[0] ?? 0n,
          reserveY: r?.[1] ?? 0n,
          totalSupply: r?.[2] ?? 0n,
        };
      })
    : [];

  return { bins, isLoading };
}
