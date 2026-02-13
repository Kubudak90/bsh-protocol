"use client";

import { useState } from "react";
import { useAccount } from "wagmi";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Slider } from "@/components/ui/slider";
import { Badge } from "@/components/ui/badge";
import { ConnectWalletPrompt } from "@/components/shared/ConnectWalletPrompt";
import { POOLS, type PoolConfig, getToken } from "@/lib/tokens";
import { usePoolState, usePoolBins } from "@/hooks/usePool";
import { useRemoveLiquidity } from "@/hooks/useLiquidity";
import { BIN_OFFSET } from "@/lib/contracts";

export default function RemoveLiquidityPage() {
  const { isConnected } = useAccount();
  const [selectedPool, setSelectedPool] = useState<PoolConfig>(POOLS[0]);
  const [percentage, setPercentage] = useState(100);

  const { state } = usePoolState(selectedPool);
  const activeBinId = state?.activeBinId ?? BIN_OFFSET;
  const { bins } = usePoolBins(selectedPool, activeBinId, 5);

  // Find bins with liquidity
  const occupiedBins = bins.filter(
    (b) => b.totalSupply > 0n
  );

  const binIds = occupiedBins.map((b) => b.binId);
  const amounts = occupiedBins.map((b) =>
    (b.totalSupply * BigInt(percentage)) / 100n
  );

  const { status, error, removeLiquidity } = useRemoveLiquidity(
    selectedPool,
    binIds,
    amounts,
    5
  );

  const tokenX = getToken(selectedPool.tokenX);
  const tokenY = getToken(selectedPool.tokenY);

  if (!isConnected) return <ConnectWalletPrompt />;

  return (
    <div className="max-w-lg mx-auto">
      <h1 className="font-heading text-3xl uppercase tracking-wider mb-8">
        remove_liquidity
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

      {/* Percentage Selector */}
      <Card variant="surface" className="mb-4">
        <p className="text-xs text-text-muted uppercase tracking-wider mb-3">
          removal_percentage
        </p>
        <Slider
          value={percentage}
          onChange={setPercentage}
          min={1}
          max={100}
          label="percentage"
        />
        <div className="flex gap-2 mt-3">
          {[25, 50, 75, 100].map((pct) => (
            <button
              key={pct}
              onClick={() => setPercentage(pct)}
              className={`px-3 py-1.5 text-xs rounded-[16px] transition-colors ${
                percentage === pct
                  ? "bg-accent text-bg-base"
                  : "bg-bg-card text-text-secondary"
              }`}
            >
              {pct}%
            </button>
          ))}
        </div>
      </Card>

      {/* Preview */}
      <Card variant="surface" className="mb-4">
        <p className="text-xs text-text-muted uppercase tracking-wider mb-3">
          preview
        </p>
        <div className="space-y-1">
          <p className="text-xs text-text-muted font-mono">
            {"// bins_to_remove: "}
            <span className="text-text-secondary">{binIds.length}</span>
          </p>
          <p className="text-xs text-text-muted font-mono">
            {"// percentage: "}
            <span className="text-text-secondary">{percentage}%</span>
          </p>
        </div>
      </Card>

      <Button
        size="lg"
        className="w-full"
        onClick={removeLiquidity}
        disabled={binIds.length === 0 || status === "removing"}
      >
        {status === "removing" ? "REMOVING..." : "REMOVE_LIQUIDITY"}
      </Button>

      {status === "success" && (
        <Badge variant="success" className="mt-4">
          liquidity_removed
        </Badge>
      )}
      {error && (
        <p className="mt-3 text-xs text-error font-mono break-all">
          {"// error: "}{error.slice(0, 100)}
        </p>
      )}
    </div>
  );
}
