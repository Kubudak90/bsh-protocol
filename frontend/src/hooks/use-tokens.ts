"use client";

import { useReadContracts, useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { ERC20_ABI } from "@/lib/contracts";

export function useTokenInfo(tokenAddress: `0x${string}` | undefined) {
  const { data, isLoading } = useReadContracts({
    contracts: tokenAddress
      ? [
          { address: tokenAddress, abi: ERC20_ABI, functionName: "symbol" },
          { address: tokenAddress, abi: ERC20_ABI, functionName: "decimals" },
          { address: tokenAddress, abi: ERC20_ABI, functionName: "name" },
        ]
      : [],
  });

  return {
    symbol: data?.[0]?.result as string | undefined,
    decimals: (data?.[1]?.result as number | undefined) ?? 18,
    name: data?.[2]?.result as string | undefined,
    isLoading,
  };
}

export function useTokenBalance(tokenAddress: `0x${string}` | undefined, account: `0x${string}` | undefined) {
  const { data, isLoading, refetch } = useReadContracts({
    contracts: tokenAddress && account
      ? [
          { address: tokenAddress, abi: ERC20_ABI, functionName: "balanceOf", args: [account] },
          { address: tokenAddress, abi: ERC20_ABI, functionName: "decimals" },
        ]
      : [],
  });

  return {
    balance: (data?.[0]?.result as bigint | undefined) ?? 0n,
    decimals: (data?.[1]?.result as number | undefined) ?? 18,
    isLoading,
    refetch,
  };
}

export function useTokenAllowance(
  tokenAddress: `0x${string}` | undefined,
  owner: `0x${string}` | undefined,
  spender: `0x${string}` | undefined
) {
  const { data, isLoading, refetch } = useReadContracts({
    contracts: tokenAddress && owner && spender
      ? [{ address: tokenAddress, abi: ERC20_ABI, functionName: "allowance", args: [owner, spender] }]
      : [],
  });

  return {
    allowance: (data?.[0]?.result as bigint | undefined) ?? 0n,
    isLoading,
    refetch,
  };
}

export function useApproveToken() {
  const { writeContract, data: hash, isPending, error } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const approve = (token: `0x${string}`, spender: `0x${string}`, amount: bigint) => {
    writeContract({
      address: token,
      abi: ERC20_ABI,
      functionName: "approve",
      args: [spender, amount],
    });
  };

  return { approve, hash, isPending, isConfirming, isSuccess, error };
}
