"use client";

import { use } from "react";
import Link from "next/link";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { BinChart } from "@/components/pool/BinChart";
import { PriceDisplay } from "@/components/shared/PriceDisplay";
import { POOLS, getToken } from "@/lib/tokens";
import { usePoolState, usePoolBins } from "@/hooks/usePool";
import { binIdToPrice, computePoolId } from "@/lib/math";
import { type Address } from "viem";

const ZERO_HOOK = "0x0000000000000000000000000000000000000000" as Address;

export default function PoolDetailPage({
  params,
}: {
  params: Promise<{ poolId: string }>;
}) {
  const { poolId } = use(params);

  // Find matching pool config
  const pool = POOLS.find(
    (p) =>
      computePoolId(p.tokenX, p.tokenY, p.binStep, ZERO_HOOK) === poolId
  );

  if (!pool) {
    return (
      <div className="py-20 text-center">
        <p className="text-text-muted font-mono">{"// pool_not_found"}</p>
        <Link href="/pools" className="text-accent text-sm mt-4 inline-block">
          {"← back_to_pools"}
        </Link>
      </div>
    );
  }

  return <PoolDetail pool={pool} />;
}

function PoolDetail({ pool }: { pool: (typeof POOLS)[number] }) {
  const { state, isLoading } = usePoolState(pool);
  const { bins, isLoading: binsLoading } = usePoolBins(
    pool,
    state?.activeBinId ?? null,
    5
  );

  const tokenX = getToken(pool.tokenX);
  const tokenY = getToken(pool.tokenY);
  const price = state ? binIdToPrice(state.activeBinId, pool.binStep) : 0;

  if (isLoading) {
    return (
      <div className="space-y-4">
        <Skeleton className="h-12 w-64" />
        <Skeleton className="h-64 w-full" />
      </div>
    );
  }

  return (
    <div>
      <Link
        href="/pools"
        className="text-xs text-text-muted hover:text-accent transition-colors mb-4 inline-block"
      >
        {"← pools"}
      </Link>

      {/* Pool Header */}
      <div className="flex items-center justify-between mb-6">
        <div className="flex items-center gap-4">
          <h1 className="font-heading text-2xl uppercase tracking-wider">
            {pool.label}
          </h1>
          <Badge variant="default">{pool.binStep} bps</Badge>
          {state?.initialized && <Badge variant="success">live</Badge>}
        </div>
        <div className="flex gap-2">
          <Link href={`/add?tokenX=${pool.tokenX}&tokenY=${pool.tokenY}&binStep=${pool.binStep}`}>
            <Button size="sm">ADD_LIQUIDITY</Button>
          </Link>
          <Link href="/swap">
            <Button size="sm" variant="secondary">SWAP</Button>
          </Link>
        </div>
      </div>

      {/* Stats Grid */}
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3 mb-6">
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">active_bin</p>
          <p className="text-lg font-mono text-accent">{state?.activeBinId}</p>
        </Card>
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">price</p>
          <p className="text-lg font-mono">{price.toFixed(6)}</p>
        </Card>
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">base_fee</p>
          <p className="text-lg font-mono">
            {state ? `${(state.baseFee / 100).toFixed(2)}%` : "—"}
          </p>
        </Card>
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">bin_step</p>
          <p className="text-lg font-mono">{pool.binStep}</p>
        </Card>
      </div>

      {/* Bin Distribution */}
      <Card variant="surface">
        <h2 className="font-heading text-lg uppercase tracking-wider mb-4">
          bin_distribution
        </h2>
        {binsLoading ? (
          <Skeleton className="h-48 w-full" />
        ) : (
          <BinChart
            bins={bins}
            activeBinId={state?.activeBinId ?? 0}
            binStep={pool.binStep}
            tokenXSymbol={tokenX?.symbol ?? "X"}
            tokenYSymbol={tokenY?.symbol ?? "Y"}
          />
        )}
      </Card>
    </div>
  );
}
