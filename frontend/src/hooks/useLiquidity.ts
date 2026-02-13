"use client";

import { useState } from "react";
import {
  useAccount,
  useReadContract,
  useWriteContract,
} from "wagmi";
import { type Address, parseUnits, maxUint256, maxUint128 } from "viem";
import { routerAbi } from "@/lib/abis/router";
import { erc20Abi } from "@/lib/abis/erc20";
import { quoterAbi } from "@/lib/abis/quoter";
import { addresses } from "@/lib/contracts";
import { type PoolConfig, getToken } from "@/lib/tokens";

type LiqStatus = "idle" | "approving_x" | "approving_y" | "adding" | "removing" | "success" | "error";

const ZERO_HOOK = "0x0000000000000000000000000000000000000000" as Address;

export function useAddLiquidity(
  pool: PoolConfig | null,
  binIds: number[],
  amountPerBin: string,
  deadline: number
) {
  const { address: userAddress } = useAccount();
  const [status, setStatus] = useState<LiqStatus>("idle");
  const [error, setError] = useState<string | null>(null);

  const tokenX = pool ? getToken(pool.tokenX) : null;
  const tokenY = pool ? getToken(pool.tokenY) : null;

  // Check allowances for both tokens
  const { data: allowanceX } = useReadContract({
    address: pool?.tokenX,
    abi: erc20Abi,
    functionName: "allowance",
    args: userAddress ? [userAddress, addresses.router] : undefined,
    query: { enabled: !!pool && !!userAddress },
  });

  const { data: allowanceY } = useReadContract({
    address: pool?.tokenY,
    abi: erc20Abi,
    functionName: "allowance",
    args: userAddress ? [userAddress, addresses.router] : undefined,
    query: { enabled: !!pool && !!userAddress },
  });

  // Read token balances
  const { data: balanceXData } = useReadContract({
    address: pool?.tokenX,
    abi: erc20Abi,
    functionName: "balanceOf",
    args: userAddress ? [userAddress] : undefined,
    query: { enabled: !!pool && !!userAddress, refetchInterval: 15_000 },
  });

  const { data: balanceYData } = useReadContract({
    address: pool?.tokenY,
    abi: erc20Abi,
    functionName: "balanceOf",
    args: userAddress ? [userAddress] : undefined,
    query: { enabled: !!pool && !!userAddress, refetchInterval: 15_000 },
  });

  const balanceX = (balanceXData as bigint | undefined) ?? 0n;
  const balanceY = (balanceYData as bigint | undefined) ?? 0n;

  const needsApprovalX = allowanceX !== undefined && (allowanceX as bigint) < maxUint128;
  const needsApprovalY = allowanceY !== undefined && (allowanceY as bigint) < maxUint128;

  // Quote: preview how much tokenX and tokenY will be needed
  const amounts = binIds.map(() => {
    try {
      return parseUnits(amountPerBin || "0", 18);
    } catch {
      return 0n;
    }
  });

  const { data: quoteData } = useReadContract({
    address: addresses.quoter,
    abi: quoterAbi,
    functionName: "quoteMint",
    args: pool && binIds.length > 0 && amounts[0] > 0n
      ? [
          {
            tokenX: pool.tokenX,
            tokenY: pool.tokenY,
            binStep: pool.binStep,
            hook: ZERO_HOOK,
          },
          binIds,
          amounts,
        ]
      : undefined,
    query: {
      enabled: !!pool && binIds.length > 0 && amounts.length > 0 && amounts[0] > 0n,
    },
  });

  const requiredX = quoteData ? (quoteData as [bigint, bigint])[0] : 0n;
  const requiredY = quoteData ? (quoteData as [bigint, bigint])[1] : 0n;

  const insufficientX = requiredX > 0n && balanceX < requiredX;
  const insufficientY = requiredY > 0n && balanceY < requiredY;

  const { writeContract } = useWriteContract();

  function approveX() {
    if (!pool) return;
    setStatus("approving_x");
    writeContract(
      {
        address: pool.tokenX,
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

  function approveY() {
    if (!pool) return;
    setStatus("approving_y");
    writeContract(
      {
        address: pool.tokenY,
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

  function addLiquidity() {
    if (!pool || binIds.length === 0 || amounts[0] === 0n) return;
    const deadlineTs = BigInt(Math.floor(Date.now() / 1000) + deadline * 60);

    setStatus("adding");
    setError(null);

    writeContract(
      {
        address: addresses.router,
        abi: routerAbi,
        functionName: "addLiquidity",
        args: [
          {
            key: {
              tokenX: pool.tokenX,
              tokenY: pool.tokenY,
              binStep: pool.binStep,
              hook: ZERO_HOOK,
            },
            binIds,
            amounts,
            maxAmountX: maxUint128,
            maxAmountY: maxUint128,
            deadline: deadlineTs,
            hookData: "0x" as `0x${string}`,
          },
        ],
      },
      {
        onSuccess: () => setStatus("success"),
        onError: (err) => {
          setError(err.message);
          setStatus("error");
        },
      }
    );
  }

  return {
    status,
    error,
    requiredX,
    requiredY,
    balanceX,
    balanceY,
    insufficientX,
    insufficientY,
    needsApprovalX,
    needsApprovalY,
    approveX,
    approveY,
    addLiquidity,
  };
}

export function useRemoveLiquidity(
  pool: PoolConfig | null,
  binIds: number[],
  amounts: bigint[],
  deadline: number
) {
  const [status, setStatus] = useState<LiqStatus>("idle");
  const [error, setError] = useState<string | null>(null);
  const { writeContract } = useWriteContract();

  function removeLiquidity() {
    if (!pool || binIds.length === 0) return;
    const deadlineTs = BigInt(Math.floor(Date.now() / 1000) + deadline * 60);

    setStatus("removing");
    setError(null);

    writeContract(
      {
        address: addresses.router,
        abi: routerAbi,
        functionName: "removeLiquidity",
        args: [
          {
            key: {
              tokenX: pool.tokenX,
              tokenY: pool.tokenY,
              binStep: pool.binStep,
              hook: ZERO_HOOK,
            },
            binIds,
            amounts,
            minAmountX: 0n,
            minAmountY: 0n,
            deadline: deadlineTs,
            hookData: "0x" as `0x${string}`,
          },
        ],
      },
      {
        onSuccess: () => setStatus("success"),
        onError: (err) => {
          setError(err.message);
          setStatus("error");
        },
      }
    );
  }

  return { status, error, removeLiquidity };
}
