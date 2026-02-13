"use client";

import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { TVLChart } from "@/components/analytics/TVLChart";
import { POOLS, getToken } from "@/lib/tokens";
import { usePoolMetrics } from "@/hooks/useAnalytics";
import { formatBigInt } from "@/lib/math";

function PoolMetricsRow({ pool }: { pool: (typeof POOLS)[number] }) {
  const { metrics, isLoading } = usePoolMetrics(pool);
  const tokenX = getToken(pool.tokenX);
  const tokenY = getToken(pool.tokenY);

  if (isLoading) return <Skeleton className="h-16 w-full" />;
  if (!metrics) return null;

  return (
    <Card variant="card" className="flex items-center justify-between">
      <span className="font-heading text-sm uppercase tracking-wider">
        {pool.label}
      </span>
      <div className="flex items-center gap-6 text-xs font-mono">
        <div className="text-right">
          <p className="text-text-muted">reserve_x</p>
          <p>{formatBigInt(metrics.totalReserveX, tokenX?.decimals ?? 18)} {tokenX?.symbol}</p>
        </div>
        <div className="text-right">
          <p className="text-text-muted">reserve_y</p>
          <p>{formatBigInt(metrics.totalReserveY, tokenY?.decimals ?? 18)} {tokenY?.symbol}</p>
        </div>
        <div className="text-right">
          <p className="text-text-muted">active_bins</p>
          <p>{metrics.occupiedBins}</p>
        </div>
        <Badge variant="success">live</Badge>
      </div>
    </Card>
  );
}

function AnalyticsContent() {
  const poolMetrics = POOLS.map((pool) => {
    const { metrics, isLoading } = usePoolMetrics(pool);
    const tokenX = getToken(pool.tokenX);
    const tokenY = getToken(pool.tokenY);
    return { pool, metrics, isLoading, tokenX, tokenY };
  });

  const allLoaded = poolMetrics.every((p) => !p.isLoading && p.metrics);

  const tvlData = poolMetrics
    .filter((p) => p.metrics)
    .map((p) => ({
      label: p.pool.label,
      reserveX: p.metrics!.totalReserveX,
      reserveY: p.metrics!.totalReserveY,
      tokenXSymbol: p.tokenX?.symbol ?? "X",
      tokenYSymbol: p.tokenY?.symbol ?? "Y",
    }));

  return (
    <>
      {/* Overview Stats */}
      <div className="grid grid-cols-2 md:grid-cols-3 gap-3 mb-8">
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">total_pools</p>
          <p className="text-2xl font-mono text-accent">{POOLS.length}</p>
        </Card>
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">network</p>
          <p className="text-lg font-mono">Base Sepolia</p>
        </Card>
        <Card variant="card" className="text-center">
          <p className="text-xs text-text-muted mb-1">status</p>
          <Badge variant="success" className="text-sm">operational</Badge>
        </Card>
      </div>

      {/* TVL Chart */}
      <Card variant="surface" className="mb-8">
        <h2 className="font-heading text-lg uppercase tracking-wider mb-4">
          tvl_distribution
        </h2>
        {allLoaded ? (
          <TVLChart pools={tvlData} />
        ) : (
          <Skeleton className="h-32 w-full" />
        )}
      </Card>

      {/* Pool Metrics Table */}
      <h2 className="font-heading text-lg uppercase tracking-wider mb-4">
        pool_metrics
      </h2>
      <div className="space-y-2">
        {POOLS.map((pool) => (
          <PoolMetricsRow key={pool.label} pool={pool} />
        ))}
      </div>
    </>
  );
}

export default function AnalyticsPage() {
  return (
    <div>
      <h1 className="font-heading text-3xl uppercase tracking-wider mb-8">
        analytics
      </h1>
      <AnalyticsContent />
    </div>
  );
}
