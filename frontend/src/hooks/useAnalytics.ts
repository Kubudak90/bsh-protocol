"use client";

import { POOLS, getToken } from "@/lib/tokens";
import { usePoolState, usePoolBins } from "@/hooks/usePool";

interface PoolMetrics {
  label: string;
  activeBinId: number;
  baseFee: number;
  totalReserveX: bigint;
  totalReserveY: bigint;
  occupiedBins: number;
}

export function usePoolMetrics(pool: (typeof POOLS)[number]) {
  const { state, isLoading: stateLoading } = usePoolState(pool);
  const { bins, isLoading: binsLoading } = usePoolBins(
    pool,
    state?.activeBinId ?? null,
    5
  );

  const occupiedBins = bins.filter((b) => b.reserveX > 0n || b.reserveY > 0n);
  const totalReserveX = bins.reduce((sum, b) => sum + b.reserveX, 0n);
  const totalReserveY = bins.reduce((sum, b) => sum + b.reserveY, 0n);

  const metrics: PoolMetrics | null = state
    ? {
        label: pool.label,
        activeBinId: state.activeBinId,
        baseFee: state.baseFee,
        totalReserveX,
        totalReserveY,
        occupiedBins: occupiedBins.length,
      }
    : null;

  return { metrics, isLoading: stateLoading || binsLoading };
}
