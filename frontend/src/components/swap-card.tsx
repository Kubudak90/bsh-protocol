"use client";

import { useState, useEffect, useCallback } from "react";
import { useAccount } from "wagmi";
import { parseUnits, formatUnits } from "viem";
import { useSwap } from "@/hooks/use-swap";
import { useQuoteSwap } from "@/hooks/use-quote";
import { useTokenBalance, useTokenAllowance, useApproveToken, useTokenInfo } from "@/hooks/use-tokens";
import { CONTRACTS } from "@/lib/contracts";

export function SwapCard() {
  const { isConnected, address, chainId } = useAccount();
  const contracts = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS] : undefined;
  const routerAddress = contracts?.router ?? "0x0";
  const quoterAddress = contracts?.quoter ?? "0x0";

  const [amountIn, setAmountIn] = useState("");
  const [tokenIn, setTokenIn] = useState(contracts?.tokenA ?? "");
  const [tokenOut, setTokenOut] = useState(contracts?.tokenB ?? "");
  const [swapForY, setSwapForY] = useState(true);

  const { symbol: symbolIn } = useTokenInfo(tokenIn as `0x${string}`);
  const { symbol: symbolOut } = useTokenInfo(tokenOut as `0x${string}`);
  const { balance: balanceIn, decimals: decimalsIn } = useTokenBalance(
    tokenIn as `0x${string}`,
    address
  );
  const { balance: balanceOut, decimals: decimalsOut } = useTokenBalance(
    tokenOut as `0x${string}`,
    address
  );
  const { allowance } = useTokenAllowance(
    tokenIn as `0x${string}`,
    address,
    routerAddress as `0x${string}`
  );
  const { approve, isPending: isApprovePending, isSuccess: isApproveSuccess } = useApproveToken();
  const { executeSwap, isPending: isSwapPending, isSuccess: isSwapSuccess, hash: swapHash } = useSwap(
    routerAddress as `0x${string}`
  );

  // Determine pool key (sorted)
  const tokenX = tokenIn.toLowerCase() < tokenOut.toLowerCase() ? tokenIn : tokenOut;
  const tokenY = tokenIn.toLowerCase() < tokenOut.toLowerCase() ? tokenOut : tokenIn;
  const poolKey = contracts
    ? {
        tokenX: tokenX as `0x${string}`,
        tokenY: tokenY as `0x${string}`,
        binStep: 60,
        hook: contracts.approvedHook,
      }
    : undefined;

  // Compute swapForY based on token ordering
  const actualSwapForY = tokenIn.toLowerCase() === tokenX.toLowerCase();

  const amountInBigInt = amountIn ? parseUnits(amountIn, decimalsIn) : 0n;

  const { amountOut: quotedAmountOut, isLoading: isQuoting } = useQuoteSwap(
    quoterAddress as `0x${string}`,
    poolKey,
    actualSwapForY,
    amountInBigInt
  );

  const needsApproval = amountInBigInt > 0n && allowance < amountInBigInt;

  const handleSwap = () => {
    if (!contracts || !poolKey) return;
    executeSwap({
      path: [poolKey],
      swapForY: [actualSwapForY],
      amountIn: amountInBigInt,
      minAmountOut: (quotedAmountOut * 98n) / 100n, // 2% slippage
      deadline: BigInt(Math.floor(Date.now() / 1000) + 300),
    });
  };

  const handleApprove = () => {
    if (!tokenIn || !routerAddress) return;
    approve(tokenIn as `0x${string}`, routerAddress as `0x${string}`, parseUnits("1000000", decimalsIn));
  };

  const switchTokens = () => {
    const t = tokenIn;
    setTokenIn(tokenOut);
    setTokenOut(t);
    setAmountIn("");
  };

  useEffect(() => {
    if (contracts) {
      setTokenIn(contracts.tokenA);
      setTokenOut(contracts.tokenB);
    }
  }, [contracts]);

  return (
    <div className="mx-auto max-w-md rounded-2xl border border-surface-800 bg-surface-900 p-6 shadow-xl">
      <h2 className="mb-4 text-lg font-semibold">Swap</h2>

      {/* Input Token */}
      <div className="rounded-xl bg-surface-800 p-4">
        <div className="flex justify-between text-sm text-surface-400">
          <span>You pay</span>
          <span>
            Balance: {balanceIn > 0n ? formatUnits(balanceIn, decimalsIn) : "0"} {symbolIn}
          </span>
        </div>
        <div className="mt-2 flex items-center gap-3">
          <input
            type="text"
            value={amountIn}
            onChange={(e) => setAmountIn(e.target.value)}
            placeholder="0.0"
            className="w-full bg-transparent text-2xl font-medium outline-none"
          />
          <span className="rounded-lg bg-surface-700 px-3 py-1 text-sm font-medium">
            {symbolIn || "?"}
          </span>
        </div>
      </div>

      {/* Arrow */}
      <div className="my-2 flex justify-center">
        <button
          onClick={switchTokens}
          className="rounded-full bg-surface-800 p-2 hover:bg-surface-700"
        >
          <svg className="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
            <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M19 14l-7 7m0 0l-7-7m7 7V3" />
          </svg>
        </button>
      </div>

      {/* Output Token */}
      <div className="rounded-xl bg-surface-800 p-4">
        <div className="flex justify-between text-sm text-surface-400">
          <span>You receive</span>
          <span>
            Balance: {balanceOut > 0n ? formatUnits(balanceOut, decimalsOut) : "0"} {symbolOut}
          </span>
        </div>
        <div className="mt-2 flex items-center gap-3">
          <div className="w-full text-2xl font-medium text-surface-300">
            {isQuoting ? "..." : quotedAmountOut > 0n ? formatUnits(quotedAmountOut, decimalsOut) : "0.0"}
          </div>
          <span className="rounded-lg bg-surface-700 px-3 py-1 text-sm font-medium">
            {symbolOut || "?"}
          </span>
        </div>
      </div>

      {/* Info */}
      {quotedAmountOut > 0n && (
        <div className="mt-3 space-y-1 text-xs text-surface-400">
          <div className="flex justify-between">
            <span>Rate</span>
            <span>
              1 {symbolIn} ≈{" "}
              {formatUnits((quotedAmountOut * parseUnits("1", decimalsIn)) / amountInBigInt, decimalsOut)}{" "}
              {symbolOut}
            </span>
          </div>
        </div>
      )}

      {/* Action Button */}
      {!isConnected ? (
        <button
          disabled
          className="mt-4 w-full rounded-xl bg-surface-700 py-3 font-semibold text-surface-400 disabled:cursor-not-allowed"
        >
          Connect Wallet
        </button>
      ) : needsApproval ? (
        <button
          onClick={handleApprove}
          disabled={isApprovePending}
          className="mt-4 w-full rounded-xl bg-yellow-600 py-3 font-semibold text-white transition hover:bg-yellow-500 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {isApprovePending ? "Approving..." : `Approve ${symbolIn}`}
        </button>
      ) : (
        <button
          onClick={handleSwap}
          disabled={isSwapPending || amountInBigInt === 0n || amountInBigInt > balanceIn}
          className="mt-4 w-full rounded-xl bg-primary-600 py-3 font-semibold text-white transition hover:bg-primary-700 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {isSwapPending
            ? "Swapping..."
            : amountInBigInt > balanceIn
            ? "Insufficient Balance"
            : "Swap"}
        </button>
      )}

      {isSwapSuccess && swapHash && (
        <div className="mt-3 rounded-lg bg-green-900/30 p-3 text-xs text-green-400">
          Swap successful!{" "}
          <a
            href={`https://sepolia.basescan.org/tx/${swapHash}`}
            target="_blank"
            rel="noopener noreferrer"
            className="underline"
          >
            View tx
          </a>
        </div>
      )}
    </div>
  );
}
