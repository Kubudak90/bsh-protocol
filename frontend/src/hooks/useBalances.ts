"use client";

import { useAccount, useReadContracts } from "wagmi";
import { erc20Abi } from "@/lib/abis/erc20";
import { TOKENS } from "@/lib/tokens";

export function useBalances() {
  const { address } = useAccount();

  const contracts = TOKENS.map((token) => ({
    address: token.address,
    abi: erc20Abi,
    functionName: "balanceOf" as const,
    args: address ? [address] : undefined,
  }));

  const { data, isLoading } = useReadContracts({
    contracts,
    query: {
      enabled: !!address,
      refetchInterval: 15_000,
    },
  });

  const balances = TOKENS.map((token, i) => ({
    token,
    balance: (data?.[i]?.result as bigint | undefined) ?? 0n,
  }));

  return { balances, isLoading };
}
