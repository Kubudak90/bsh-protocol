"use client";

import { useEffect, useState, useRef } from "react";
import { useReadContract } from "wagmi";
import { type Address, parseUnits } from "viem";
import { quoterAbi } from "@/lib/abis/quoter";
import { addresses } from "@/lib/contracts";
import { POOLS, type Token } from "@/lib/tokens";
import { fetchQuote, type QuoteResponse } from "@/lib/api";

interface PoolKey {
  tokenX: Address;
  tokenY: Address;
  binStep: number;
  hook: Address;
}

interface QuoteResult {
  amountOut: bigint;
  binsCrossed: number;
  totalFee: bigint;
  priceImpact: number;
  source: "quoter" | "router" | null;
  isLoading: boolean;
}

function findPoolKey(tokenIn: Token, tokenOut: Token): PoolKey | null {
  const pool = POOLS.find((p) => {
    const addrs = [tokenIn.address.toLowerCase(), tokenOut.address.toLowerCase()];
    return (
      addrs.includes(p.tokenX.toLowerCase()) &&
      addrs.includes(p.tokenY.toLowerCase())
    );
  });
  if (!pool) return null;
  return {
    tokenX: pool.tokenX,
    tokenY: pool.tokenY,
    binStep: pool.binStep,
    hook: "0x0000000000000000000000000000000000000000" as Address,
  };
}

function getSwapDirection(tokenIn: Token, poolKey: PoolKey): boolean {
  // swapForY = true means selling tokenX for tokenY
  return tokenIn.address.toLowerCase() === poolKey.tokenX.toLowerCase();
}

export function useQuote(
  tokenIn: Token | null,
  tokenOut: Token | null,
  amountIn: string
): QuoteResult {
  const [rustQuote, setRustQuote] = useState<QuoteResponse | null>(null);
  const [rustLoading, setRustLoading] = useState(false);
  const debounceRef = useRef<NodeJS.Timeout>(null);

  const poolKey = tokenIn && tokenOut ? findPoolKey(tokenIn, tokenOut) : null;
  const swapForY = tokenIn && poolKey ? getSwapDirection(tokenIn, poolKey) : true;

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

  // On-chain Quoter
  const { data: quoterData, isLoading: quoterLoading } = useReadContract({
    address: addresses.quoter,
    abi: quoterAbi,
    functionName: "quoteSwap",
    args: poolKey && parsedAmount > 0n
      ? [
          {
            tokenX: poolKey.tokenX,
            tokenY: poolKey.tokenY,
            binStep: poolKey.binStep,
            hook: poolKey.hook,
          },
          swapForY,
          parsedAmount,
        ]
      : undefined,
    query: {
      enabled: !!poolKey && parsedAmount > 0n,
      refetchInterval: 15_000,
    },
  });

  // Rust Router quote (debounced)
  useEffect(() => {
    if (!tokenIn || !tokenOut || !amountIn || parsedAmount === 0n) {
      setRustQuote(null);
      return;
    }
    if (debounceRef.current) clearTimeout(debounceRef.current);
    debounceRef.current = setTimeout(async () => {
      setRustLoading(true);
      const q = await fetchQuote(
        tokenIn.address,
        tokenOut.address,
        parsedAmount.toString()
      );
      setRustQuote(q);
      setRustLoading(false);
    }, 300);
    return () => {
      if (debounceRef.current) clearTimeout(debounceRef.current);
    };
  }, [tokenIn, tokenOut, amountIn, parsedAmount]);

  // Determine best result
  const quoterAmountOut = quoterData ? (quoterData as [bigint, number, bigint])[0] : 0n;
  const quoterBinsCrossed = quoterData ? Number((quoterData as [bigint, number, bigint])[1]) : 0;
  const quoterFee = quoterData ? (quoterData as [bigint, number, bigint])[2] : 0n;

  const rustAmountOut = rustQuote ? BigInt(rustQuote.best_amount_out || "0") : 0n;

  // Prefer on-chain Quoter (more accurate for single-pool), fallback to Rust
  const useRust = !quoterData && rustQuote && rustAmountOut > 0n;
  const amountOut = useRust ? rustAmountOut : quoterAmountOut;
  const source = useRust ? "router" as const : quoterData ? "quoter" as const : null;

  // Simple price impact: (amountIn - amountOut) / amountIn for same-decimal tokens
  const priceImpact =
    parsedAmount > 0n && amountOut > 0n
      ? Math.abs(1 - Number(amountOut) / Number(parsedAmount)) * 100
      : 0;

  return {
    amountOut,
    binsCrossed: useRust ? 0 : quoterBinsCrossed,
    totalFee: useRust ? 0n : quoterFee,
    priceImpact,
    source,
    isLoading: quoterLoading || rustLoading,
  };
}

export { findPoolKey, getSwapDirection };
export type { PoolKey };
