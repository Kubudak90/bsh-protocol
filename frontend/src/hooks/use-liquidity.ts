"use client";

import { useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { ROUTER_ABI, BSHLP_TOKEN_ABI } from "@/lib/contracts";

export function useAddLiquidity(routerAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const addLiquidity = (params: {
    key: { tokenX: `0x${string}`; tokenY: `0x${string}`; binStep: number; hook: `0x${string}` };
    binIds: number[];
    amounts: bigint[];
    maxAmountX: bigint;
    maxAmountY: bigint;
    deadline: bigint;
    value?: bigint;
  }) => {
    writeContract({
      address: routerAddress,
      abi: ROUTER_ABI,
      functionName: "addLiquidity",
      args: [
        {
          key: params.key,
          binIds: params.binIds,
          amounts: params.amounts,
          maxAmountX: params.maxAmountX,
          maxAmountY: params.maxAmountY,
          deadline: params.deadline,
          hookData: "0x",
        },
      ],
      value: params.value ?? 0n,
    });
  };

  return { addLiquidity, hash, isPending: isPending || isConfirming, isSuccess, error };
}

export function useRemoveLiquidity(routerAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const removeLiquidity = (params: {
    key: { tokenX: `0x${string}`; tokenY: `0x${string}`; binStep: number; hook: `0x${string}` };
    binIds: number[];
    amounts: bigint[];
    minAmountX: bigint;
    minAmountY: bigint;
    deadline: bigint;
  }) => {
    writeContract({
      address: routerAddress,
      abi: ROUTER_ABI,
      functionName: "removeLiquidity",
      args: [
        {
          key: params.key,
          binIds: params.binIds,
          amounts: params.amounts,
          minAmountX: params.minAmountX,
          minAmountY: params.minAmountY,
          deadline: params.deadline,
          hookData: "0x",
        },
      ],
    });
  };

  return { removeLiquidity, hash, isPending: isPending || isConfirming, isSuccess, error };
}

export function useLPTokenApproval(lpTokenAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const setApproval = (operator: `0x${string}`, approved: boolean) => {
    writeContract({
      address: lpTokenAddress,
      abi: BSHLP_TOKEN_ABI,
      functionName: "setApprovalForAll",
      args: [operator, approved],
    });
  };

  return { setApproval, hash, isPending: isPending || isConfirming, isSuccess, error };
}
