"use client";

import { useState } from "react";
import {
  useAccount,
  useReadContract,
  useWriteContract,
  useWaitForTransactionReceipt,
} from "wagmi";
import { type Address, parseUnits, maxUint256 } from "viem";
import { routerAbi } from "@/lib/abis/router";
import { erc20Abi } from "@/lib/abis/erc20";
import { addresses } from "@/lib/contracts";
import { type Token } from "@/lib/tokens";
import { findPoolKey, getSwapDirection, type PoolKey } from "./useQuote";

type SwapStatus = "idle" | "approving" | "swapping" | "success" | "error";

interface UseSwapResult {
  status: SwapStatus;
  txHash: string | undefined;
  needsApproval: boolean;
  approve: () => void;
  swap: () => void;
  error: string | null;
}

export function useSwap(
  tokenIn: Token | null,
  tokenOut: Token | null,
  amountIn: string,
  minAmountOut: bigint,
  deadline: number // minutes
): UseSwapResult {
  const { address: userAddress } = useAccount();
  const [status, setStatus] = useState<SwapStatus>("idle");
  const [error, setError] = useState<string | null>(null);

  const parsedAmount =
    tokenIn && amountIn
      ? (() => {
          try {
            return parseUnits(amountIn, tokenIn.decimals);
          } catch {
            return 0n;
          }
        })()
      : 0n;

  // Check allowance
  const { data: allowance } = useReadContract({
    address: tokenIn?.address,
    abi: erc20Abi,
    functionName: "allowance",
    args: userAddress ? [userAddress, addresses.router] : undefined,
    query: { enabled: !!tokenIn && !!userAddress },
  });

  const needsApproval =
    parsedAmount > 0n &&
    allowance !== undefined &&
    (allowance as bigint) < parsedAmount;

  // Write contracts
  const { writeContract: writeApprove, data: approveTxHash } = useWriteContract();
  const { writeContract: writeSwap, data: swapTxHash } = useWriteContract();

  // Wait for approval
  useWaitForTransactionReceipt({
    hash: approveTxHash,
    query: {
      enabled: !!approveTxHash,
    },
  });

  // Wait for swap
  const { isSuccess: swapConfirmed } = useWaitForTransactionReceipt({
    hash: swapTxHash,
    query: {
      enabled: !!swapTxHash,
    },
  });

  if (swapConfirmed && status === "swapping") {
    setStatus("success");
  }

  function approve() {
    if (!tokenIn) return;
    setStatus("approving");
    setError(null);
    writeApprove(
      {
        address: tokenIn.address,
        abi: erc20Abi,
        functionName: "approve",
        args: [addresses.router, maxUint256],
      },
      {
        onSuccess: () => setStatus("idle"),
        onError: (err) => {
          setError(err.message);
          setStatus("error");
        },
      }
    );
  }

  function swap() {
    if (!tokenIn || !tokenOut || parsedAmount === 0n) return;
    const poolKey = findPoolKey(tokenIn, tokenOut);
    if (!poolKey) {
      setError("No pool found for this pair");
      return;
    }

    const swapForY = getSwapDirection(tokenIn, poolKey);
    const deadlineTs = BigInt(Math.floor(Date.now() / 1000) + deadline * 60);

    setStatus("swapping");
    setError(null);

    writeSwap(
      {
        address: addresses.router,
        abi: routerAbi,
        functionName: "swap",
        args: [
          {
            path: [
              {
                tokenX: poolKey.tokenX,
                tokenY: poolKey.tokenY,
                binStep: poolKey.binStep,
                hook: poolKey.hook,
              },
            ],
            swapForY: [swapForY],
            amountIn: parsedAmount,
            minAmountOut,
            deadline: deadlineTs,
            hookData: "0x" as `0x${string}`,
          },
        ],
      },
      {
        onError: (err) => {
          setError(err.message);
          setStatus("error");
        },
      }
    );
  }

  return {
    status,
    txHash: swapTxHash,
    needsApproval,
    approve,
    swap,
    error,
  };
}
