"use client";

import { useAccount } from "wagmi";
import { parseUnits, formatUnits } from "viem";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { TokenSelector } from "./TokenSelector";
import { SwapSettings } from "./SwapSettings";
import { TransactionStatus } from "@/components/shared/TransactionStatus";
import { ConnectWalletPrompt } from "@/components/shared/ConnectWalletPrompt";
import { useSwapStore } from "@/stores/swapStore";
import { useQuote } from "@/hooks/useQuote";
import { useSwap } from "@/hooks/useSwap";

export function SwapWidget() {
  const { isConnected } = useAccount();
  const {
    tokenIn,
    tokenOut,
    amountIn,
    slippage,
    deadline,
    setTokenIn,
    setTokenOut,
    setAmountIn,
    switchTokens,
  } = useSwapStore();

  const quote = useQuote(tokenIn, tokenOut, amountIn);

  // Calculate minAmountOut with slippage
  const minAmountOut =
    quote.amountOut > 0n
      ? (quote.amountOut * BigInt(Math.floor((100 - slippage) * 100))) / 10000n
      : 0n;

  const { status, txHash, needsApproval, approve, swap, error } = useSwap(
    tokenIn,
    tokenOut,
    amountIn,
    minAmountOut,
    deadline
  );

  const amountOutDisplay =
    quote.amountOut > 0n && tokenOut
      ? formatUnits(quote.amountOut, tokenOut.decimals)
      : "";

  if (!isConnected) {
    return <ConnectWalletPrompt />;
  }

  return (
    <Card variant="surface" className="w-full max-w-md mx-auto">
      {/* Header */}
      <div className="flex items-center justify-between mb-4">
        <h2 className="font-heading text-lg uppercase tracking-wider">swap</h2>
        <SwapSettings />
      </div>

      {/* Token In */}
      <div className="bg-bg-card rounded-[16px] p-4 mb-1">
        <div className="flex items-center justify-between mb-2">
          <span className="text-xs text-text-muted">sell</span>
        </div>
        <div className="flex items-center gap-3">
          <TokenSelector
            selected={tokenIn}
            onSelect={setTokenIn}
            excludeToken={tokenOut}
          />
          <input
            type="text"
            inputMode="decimal"
            placeholder="0.0"
            value={amountIn}
            onChange={(e) => setAmountIn(e.target.value)}
            className="flex-1 bg-transparent text-right text-xl font-mono text-text-primary focus:outline-none placeholder:text-text-muted"
          />
        </div>
      </div>

      {/* Direction Toggle */}
      <div className="flex justify-center -my-2 relative z-10">
        <button
          onClick={switchTokens}
          className="w-8 h-8 bg-bg-elevated rounded-full flex items-center justify-center text-text-muted hover:text-accent transition-colors"
        >
          ↕
        </button>
      </div>

      {/* Token Out */}
      <div className="bg-bg-card rounded-[16px] p-4 mt-1 mb-4">
        <div className="flex items-center justify-between mb-2">
          <span className="text-xs text-text-muted">buy</span>
        </div>
        <div className="flex items-center gap-3">
          <TokenSelector
            selected={tokenOut}
            onSelect={setTokenOut}
            excludeToken={tokenIn}
          />
          <div className="flex-1 text-right text-xl font-mono text-text-secondary">
            {quote.isLoading ? (
              <span className="text-text-muted animate-pulse">...</span>
            ) : amountOutDisplay ? (
              amountOutDisplay
            ) : (
              <span className="text-text-muted">0.0</span>
            )}
          </div>
        </div>
      </div>

      {/* Quote Info */}
      {quote.amountOut > 0n && (
        <div className="mb-4 space-y-1">
          {quote.priceImpact > 0 && (
            <p className="text-xs text-text-muted font-mono">
              {"// price_impact: "}
              <span
                className={
                  quote.priceImpact > 5
                    ? "text-error"
                    : quote.priceImpact > 1
                    ? "text-warning"
                    : "text-text-secondary"
                }
              >
                {quote.priceImpact.toFixed(2)}%
              </span>
            </p>
          )}
          {quote.binsCrossed > 0 && (
            <p className="text-xs text-text-muted font-mono">
              {"// bins_crossed: "}
              <span className="text-text-secondary">{quote.binsCrossed}</span>
            </p>
          )}
          {quote.source && (
            <p className="text-xs text-text-muted font-mono">
              {"// source: "}
              <span className="text-text-secondary">{quote.source}</span>
            </p>
          )}
        </div>
      )}

      {/* Action Button */}
      {needsApproval ? (
        <Button
          size="lg"
          className="w-full"
          onClick={approve}
          disabled={status === "approving"}
        >
          {status === "approving" ? "APPROVING..." : `APPROVE ${tokenIn?.symbol}`}
        </Button>
      ) : (
        <Button
          size="lg"
          className="w-full"
          onClick={swap}
          disabled={
            !amountIn ||
            quote.amountOut === 0n ||
            status === "swapping"
          }
        >
          {status === "swapping" ? "SWAPPING..." : "SWAP"}
        </Button>
      )}

      {/* Status */}
      {error && (
        <p className="mt-3 text-xs text-error font-mono break-all">
          {"// error: "}{error.slice(0, 100)}
        </p>
      )}
      {txHash && (
        <div className="mt-3">
          <TransactionStatus
            status={status === "success" ? "success" : "pending"}
            hash={txHash}
          />
        </div>
      )}
    </Card>
  );
}
