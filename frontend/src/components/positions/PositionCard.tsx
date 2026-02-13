"use client";

import Link from "next/link";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { type PoolConfig, getToken } from "@/lib/tokens";
import { binIdToPrice, formatPrice } from "@/lib/math";
import { formatUnits } from "viem";

interface PositionCardProps {
  pool: PoolConfig;
  activeBinId: number;
  bins: {
    binId: number;
    reserveX: bigint;
    reserveY: bigint;
    totalSupply: bigint;
  }[];
}

export function PositionCard({ pool, activeBinId, bins }: PositionCardProps) {
  const tokenX = getToken(pool.tokenX);
  const tokenY = getToken(pool.tokenY);

  const occupiedBins = bins.filter((b) => b.totalSupply > 0n);
  if (occupiedBins.length === 0) return null;

  const lowestBin = occupiedBins[0].binId;
  const highestBin = occupiedBins[occupiedBins.length - 1].binId;
  const inRange = activeBinId >= lowestBin && activeBinId <= highestBin;

  const totalReserveX = occupiedBins.reduce((sum, b) => sum + b.reserveX, 0n);
  const totalReserveY = occupiedBins.reduce((sum, b) => sum + b.reserveY, 0n);

  return (
    <Card variant="surface" className="p-4">
      <div className="flex items-center justify-between mb-3">
        <h3 className="font-heading text-base uppercase tracking-wider">
          {pool.label}
        </h3>
        <Badge variant={inRange ? "success" : "error"}>
          {inRange ? "in_range" : "out_of_range"}
        </Badge>
      </div>

      <div className="space-y-1 mb-3">
        <p className="text-xs text-text-muted font-mono">
          {"// bin_range: "}
          <span className="text-text-secondary">
            {lowestBin} — {highestBin}
          </span>
        </p>
        <p className="text-xs text-text-muted font-mono">
          {"// price_range: "}
          <span className="text-text-secondary">
            {formatPrice(binIdToPrice(lowestBin, pool.binStep))} —{" "}
            {formatPrice(binIdToPrice(highestBin, pool.binStep))}
          </span>
        </p>
        <p className="text-xs text-text-muted font-mono">
          {"// reserve_x: "}
          <span className="text-text-secondary">
            {formatUnits(totalReserveX, tokenX?.decimals ?? 18)} {tokenX?.symbol}
          </span>
        </p>
        <p className="text-xs text-text-muted font-mono">
          {"// reserve_y: "}
          <span className="text-text-secondary">
            {formatUnits(totalReserveY, tokenY?.decimals ?? 18)} {tokenY?.symbol}
          </span>
        </p>
        <p className="text-xs text-text-muted font-mono">
          {"// bins: "}
          <span className="text-text-secondary">{occupiedBins.length}</span>
        </p>
      </div>

      <Link href="/remove">
        <Button size="sm" variant="secondary" className="w-full">
          REMOVE
        </Button>
      </Link>
    </Card>
  );
}
