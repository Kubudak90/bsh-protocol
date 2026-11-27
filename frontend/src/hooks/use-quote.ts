"use client";

import { useReadContract } from "wagmi";
import { QUOTER_ABI } from "@/lib/contracts";

export function useQuoteSwap(
  quoterAddress: `0x${string}`,
  key: { tokenX: `0x${string}`; tokenY: `0x${string}`; binStep: number; hook: `0x${string}` } | undefined,
  swapForY: boolean,
  amountIn: bigint
) {
  const { data, isLoading, error } = useReadContract({
    address: quoterAddress,
    abi: QUOTER_ABI,
    functionName: "quoteSwap",
    args: key && amountIn > 0n ? [key, swapForY, amountIn] : undefined,
    query: { enabled: !!key && amountIn > 0n },
  });

  return {
    amountOut: (data?.[0] as bigint | undefined) ?? 0n,
    binsCrossed: (data?.[1] as number | undefined) ?? 0,
    totalFee: (data?.[2] as bigint | undefined) ?? 0n,
    isLoading,
    error,
  };
}

export function useQuoteMint(
  quoterAddress: `0x${string}`,
  key: { tokenX: `0x${string}`; tokenY: `0x${string}`; binStep: number; hook: `0x${string}` } | undefined,
  binIds: number[],
  amounts: bigint[]
) {
  const { data, isLoading, error } = useReadContract({
    address: quoterAddress,
    abi: QUOTER_ABI,
    functionName: "quoteMint",
    args: key && binIds.length > 0 ? [key, binIds, amounts] : undefined,
    query: { enabled: !!key && binIds.length > 0 },
  });

  return {
    requiredX: (data?.[0] as bigint | undefined) ?? 0n,
    requiredY: (data?.[1] as bigint | undefined) ?? 0n,
    isLoading,
    error,
  };
}
