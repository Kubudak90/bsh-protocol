"use client";

import { useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { ROUTER_ABI } from "@/lib/contracts";

export function useSwap(routerAddress: `0x${string}`) {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const executeSwap = (params: {
    path: { tokenX: `0x${string}`; tokenY: `0x${string}`; binStep: number; hook: `0x${string}` }[];
    swapForY: boolean[];
    amountIn: bigint;
    minAmountOut: bigint;
    deadline: bigint;
    value?: bigint;
  }) => {
    writeContract({
      address: routerAddress,
      abi: ROUTER_ABI,
      functionName: "swap",
      args: [
        {
          path: params.path,
          swapForY: params.swapForY,
          amountIn: params.amountIn,
          minAmountOut: params.minAmountOut,
          deadline: params.deadline,
          hookData: "0x",
        },
      ],
      value: params.value ?? 0n,
    });
  };

  return { executeSwap, hash, isPending: isPending || isConfirming, isSuccess, error };
}
