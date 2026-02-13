"use client";

import { Suspense, useState } from "react";
import { useSearchParams } from "next/navigation";
import { useAccount } from "wagmi";
import { formatUnits } from "viem";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Badge } from "@/components/ui/badge";
import { RangeSelector } from "@/components/liquidity/RangeSelector";
import { TokenIcon } from "@/components/shared/TokenIcon";
import { ConnectWalletPrompt } from "@/components/shared/ConnectWalletPrompt";
import { POOLS, type PoolConfig, getToken } from "@/lib/tokens";
import { usePoolState, usePoolBins } from "@/hooks/usePool";
import { useAddLiquidity } from "@/hooks/useLiquidity";

export default function AddLiquidityPage() {
  return (
    <Suspense fallback={<div className="text-text-muted font-mono">{"// loading..."}</div>}>
      <AddLiquidityContent />
    </Suspense>
  );
}

function AddLiquidityContent() {
  const { isConnected } = useAccount();
  const searchParams = useSearchParams();

  // Find initial pool from URL params or default to first
  const urlTokenX = searchParams.get("tokenX");
  const initialPool = urlTokenX
    ? POOLS.find((p) => p.tokenX.toLowerCase() === urlTokenX.toLowerCase())
    : POOLS[0];

  const [selectedPool, setSelectedPool] = useState<PoolConfig>(initialPool || POOLS[0]);
  const [spread, setSpread] = useState(5);
  const [amountPerBin, setAmountPerBin] = useState("");

  const { state } = usePoolState(selectedPool);
  const activeBinId = state?.activeBinId ?? 8_388_608;

  // Fetch existing bin data for the chart (wider range than selection to show context)
  const chartRange = Math.max(spread + 5, 15);
  const { bins: chartBins } = usePoolBins(selectedPool, activeBinId, chartRange);

  const binIds = Array.from(
    { length: spread * 2 + 1 },
    (_, i) => activeBinId - spread + i
  );

  const tokenX = getToken(selectedPool.tokenX);
  const tokenY = getToken(selectedPool.tokenY);

  const {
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
  } = useAddLiquidity(selectedPool, binIds, amountPerBin, 5);

  if (!isConnected) return <ConnectWalletPrompt />;

  const hasAmount = amountPerBin && Number(amountPerBin) > 0;
  const canAdd = hasAmount && !needsApprovalX && !needsApprovalY && !insufficientX && !insufficientY;

  return (
    <div className="max-w-lg mx-auto">
      <h1 className="font-heading text-3xl uppercase tracking-wider mb-8">
        add_liquidity
      </h1>

      {/* Pool Selector */}
      <Card variant="surface" className="mb-4">
        <p className="text-xs text-text-muted uppercase tracking-wider mb-3">
          select_pool
        </p>
        <div className="flex gap-2">
          {POOLS.map((pool) => (
            <button
              key={pool.label}
              onClick={() => setSelectedPool(pool)}
              className={`px-3 py-2 text-xs rounded-[16px] transition-colors ${
                selectedPool.label === pool.label
                  ? "bg-accent text-bg-base"
                  : "bg-bg-card text-text-secondary hover:text-text-primary"
              }`}
            >
              {pool.label}
            </button>
          ))}
        </div>
      </Card>

      {/* Bin Range + Chart */}
      <Card variant="surface" className="mb-4">
        <p className="text-xs text-text-muted uppercase tracking-wider mb-3">
          bin_range
        </p>
        <RangeSelector
          activeBinId={activeBinId}
          binStep={selectedPool.binStep}
          spread={spread}
          onSpreadChange={setSpread}
          bins={chartBins}
          tokenXSymbol={tokenX?.symbol ?? "X"}
          tokenYSymbol={tokenY?.symbol ?? "Y"}
        />
      </Card>

      {/* Liquidity Amount Input */}
      <Card variant="surface" className="mb-4">
        <p className="text-xs text-text-muted uppercase tracking-wider mb-3">
          liquidity_per_bin
        </p>
        <Input
          type="text"
          inputMode="decimal"
          placeholder="0.0"
          value={amountPerBin}
          onChange={(e) => setAmountPerBin(e.target.value)}
          label="amount"
        />
        <p className="text-[10px] text-text-muted mt-2 font-mono">
          {"// distributed_across: "}{binIds.length} bins
        </p>
      </Card>

      {/* Token X Deposit */}
      <Card variant="surface" className="mb-3">
        <div className="flex items-center justify-between mb-3">
          <div className="flex items-center gap-2">
            <TokenIcon symbol={tokenX?.symbol ?? "X"} size={28} />
            <div>
              <p className="font-heading text-sm uppercase">{tokenX?.symbol}</p>
              <p className="text-[10px] text-text-muted">{tokenX?.name}</p>
            </div>
          </div>
          <div className="text-right">
            <p className="text-[10px] text-text-muted">balance</p>
            <p className="text-xs font-mono text-text-secondary">
              {formatUnits(balanceX, tokenX?.decimals ?? 18)}
            </p>
          </div>
        </div>

        {/* Required amount */}
        {hasAmount && (
          <div className="bg-bg-card rounded-[16px] px-3 py-2 mb-3">
            <div className="flex items-center justify-between">
              <p className="text-xs text-text-muted font-mono">required</p>
              <p className={`text-sm font-mono ${insufficientX ? "text-error" : "text-text-primary"}`}>
                {formatUnits(requiredX, tokenX?.decimals ?? 18)} {tokenX?.symbol}
              </p>
            </div>
            {insufficientX && (
              <p className="text-[10px] text-error font-mono mt-1">
                {"// insufficient_balance"}
              </p>
            )}
          </div>
        )}

        {/* Approve button */}
        {needsApprovalX && (
          <Button
            size="sm"
            className="w-full"
            variant="secondary"
            onClick={approveX}
            disabled={status === "approving_x"}
          >
            {status === "approving_x" ? "APPROVING..." : `APPROVE_${tokenX?.symbol}`}
          </Button>
        )}
        {!needsApprovalX && (
          <Badge variant="success" className="text-[10px]">approved</Badge>
        )}
      </Card>

      {/* Token Y Deposit */}
      <Card variant="surface" className="mb-4">
        <div className="flex items-center justify-between mb-3">
          <div className="flex items-center gap-2">
            <TokenIcon symbol={tokenY?.symbol ?? "Y"} size={28} />
            <div>
              <p className="font-heading text-sm uppercase">{tokenY?.symbol}</p>
              <p className="text-[10px] text-text-muted">{tokenY?.name}</p>
            </div>
          </div>
          <div className="text-right">
            <p className="text-[10px] text-text-muted">balance</p>
            <p className="text-xs font-mono text-text-secondary">
              {formatUnits(balanceY, tokenY?.decimals ?? 18)}
            </p>
          </div>
        </div>

        {/* Required amount */}
        {hasAmount && (
          <div className="bg-bg-card rounded-[16px] px-3 py-2 mb-3">
            <div className="flex items-center justify-between">
              <p className="text-xs text-text-muted font-mono">required</p>
              <p className={`text-sm font-mono ${insufficientY ? "text-error" : "text-text-primary"}`}>
                {formatUnits(requiredY, tokenY?.decimals ?? 18)} {tokenY?.symbol}
              </p>
            </div>
            {insufficientY && (
              <p className="text-[10px] text-error font-mono mt-1">
                {"// insufficient_balance"}
              </p>
            )}
          </div>
        )}

        {/* Approve button */}
        {needsApprovalY && (
          <Button
            size="sm"
            className="w-full"
            variant="secondary"
            onClick={approveY}
            disabled={status === "approving_y"}
          >
            {status === "approving_y" ? "APPROVING..." : `APPROVE_${tokenY?.symbol}`}
          </Button>
        )}
        {!needsApprovalY && (
          <Badge variant="success" className="text-[10px]">approved</Badge>
        )}
      </Card>

      {/* Add Liquidity Button */}
      <Button
        size="lg"
        className="w-full"
        onClick={addLiquidity}
        disabled={!canAdd || status === "adding"}
      >
        {status === "adding"
          ? "ADDING..."
          : insufficientX || insufficientY
            ? "INSUFFICIENT_BALANCE"
            : needsApprovalX || needsApprovalY
              ? "APPROVE_TOKENS_FIRST"
              : "ADD_LIQUIDITY"}
      </Button>

      {/* Status feedback */}
      {status === "success" && (
        <Badge variant="success" className="mt-4 w-full text-center">
          liquidity_added_successfully
        </Badge>
      )}
      {error && (
        <p className="mt-3 text-xs text-error font-mono break-all">
          {"// error: "}{error.slice(0, 150)}
        </p>
      )}
    </div>
  );
}
