"use client";

import { useReadContract, useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { POSITION_MANAGER_ABI } from "@/lib/contracts";

export function useUserPositions(positionManagerAddress: `0x${string}`, user: `0x${string}` | undefined) {
  const { data, isLoading, refetch } = useReadContract({
    address: positionManagerAddress,
    abi: POSITION_MANAGER_ABI,
    functionName: "getUserPositions",
    args: user ? [user] : undefined,
    query: { enabled: !!user },
  });

  return { positionIds: (data as bigint[] | undefined) ?? [], isLoading, refetch };
}

export function usePositionDetails(positionManagerAddress: `0x${string}`, positionId: bigint | undefined) {
  const { data, isLoading } = useReadContract({
    address: positionManagerAddress,
    abi: POSITION_MANAGER_ABI,
    functionName: "getPosition",
    args: positionId !== undefined ? [positionId] : undefined,
    query: { enabled: positionId !== undefined },
  });

  const result = data as
    | { poolId: `0x${string}`; binIds: number[]; amounts: bigint[]; createdAt: bigint }
    | undefined;

  return {
    position: result,
    isLoading,
  };
}

export function useCreatePosition(positionManagerAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const createPosition = (params: {
    key: { tokenX: `0x${string}`; tokenY: `0x${string}`; binStep: number; hook: `0x${string}` };
    strategy: number;
    binCount: bigint;
    maxAmountX: bigint;
    maxAmountY: bigint;
    deadline: bigint;
    value?: bigint;
  }) => {
    writeContract({
      address: positionManagerAddress,
      abi: POSITION_MANAGER_ABI,
      functionName: "createPosition",
      args: [params.key, params.strategy, params.binCount, params.maxAmountX, params.maxAmountY, params.deadline],
      value: params.value ?? 0n,
    });
  };

  return { createPosition, hash, isPending: isPending || isConfirming, isSuccess, error };
}

export function useRebalancePosition(positionManagerAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const rebalance = (params: {
    positionId: bigint;
    newStrategy: number;
    newBinCount: bigint;
    maxAmountX: bigint;
    maxAmountY: bigint;
  }) => {
    writeContract({
      address: positionManagerAddress,
      abi: POSITION_MANAGER_ABI,
      functionName: "rebalance",
      args: [params.positionId, params.newStrategy, params.newBinCount, params.maxAmountX, params.maxAmountY],
    });
  };

  return { rebalance, hash, isPending: isPending || isConfirming, isSuccess, error };
}

export function useClosePosition(positionManagerAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const closePosition = (positionId: bigint) => {
    writeContract({
      address: positionManagerAddress,
      abi: POSITION_MANAGER_ABI,
      functionName: "closePosition",
      args: [positionId],
    });
  };

  return { closePosition, hash, isPending: isPending || isConfirming, isSuccess, error };
}
