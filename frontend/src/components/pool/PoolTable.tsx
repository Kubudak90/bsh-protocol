"use client";

import Link from "next/link";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { POOLS, getToken } from "@/lib/tokens";
import { usePoolState } from "@/hooks/usePool";
import { binIdToPrice, formatPrice, computePoolId } from "@/lib/math";
import { type Address } from "viem";

const ZERO_HOOK = "0x0000000000000000000000000000000000000000" as Address;

function PoolRow({ pool }: { pool: (typeof POOLS)[number] }) {
  const { state, isLoading, poolId } = usePoolState(pool);
  const tokenX = getToken(pool.tokenX);
  const tokenY = getToken(pool.tokenY);

  if (isLoading) {
    return <Skeleton className="h-16 w-full" />;
  }

  const price = state
    ? binIdToPrice(state.activeBinId, pool.binStep)
    : 0;

  return (
    <Link href={`/pools/${poolId}`}>
      <Card
        variant="card"
        className="flex items-center justify-between hover:bg-bg-elevated transition-colors cursor-pointer"
      >
        <div className="flex items-center gap-3">
          <span className="font-heading text-sm uppercase tracking-wider">
            {pool.label}
          </span>
          <Badge variant="default">{pool.binStep} bps</Badge>
        </div>
        <div className="flex items-center gap-6 text-xs font-mono">
          <div className="text-right">
            <p className="text-text-muted">active_bin</p>
            <p className="text-text-primary">{state?.activeBinId ?? "—"}</p>
          </div>
          <div className="text-right">
            <p className="text-text-muted">price</p>
            <p className="text-text-primary">
              {price > 0 ? formatPrice(price) : "—"}
            </p>
          </div>
          <div className="text-right">
            <p className="text-text-muted">fee</p>
            <p className="text-text-primary">
              {state ? `${(state.baseFee / 100).toFixed(2)}%` : "—"}
            </p>
          </div>
          {state?.initialized ? (
            <Badge variant="success">live</Badge>
          ) : (
            <Badge variant="error">offline</Badge>
          )}
        </div>
      </Card>
    </Link>
  );
}

export function PoolTable() {
  return (
    <div className="space-y-2">
      {POOLS.map((pool) => (
        <PoolRow key={`${pool.tokenX}-${pool.tokenY}-${pool.binStep}`} pool={pool} />
      ))}
    </div>
  );
}
