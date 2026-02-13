"use client";

import { useAccount } from "wagmi";
import { ConnectWalletPrompt } from "@/components/shared/ConnectWalletPrompt";
import { PositionCard } from "@/components/positions/PositionCard";
import { Skeleton } from "@/components/ui/skeleton";
import { POOLS } from "@/lib/tokens";
import { usePoolState, usePoolBins } from "@/hooks/usePool";

function PoolPosition({ pool }: { pool: (typeof POOLS)[number] }) {
  const { state, isLoading: stateLoading } = usePoolState(pool);
  const { bins, isLoading: binsLoading } = usePoolBins(
    pool,
    state?.activeBinId ?? null,
    5
  );

  if (stateLoading || binsLoading) return <Skeleton className="h-40 w-full" />;
  if (!state) return null;

  return (
    <PositionCard pool={pool} activeBinId={state.activeBinId} bins={bins} />
  );
}

export default function PositionsPage() {
  const { isConnected } = useAccount();

  if (!isConnected) return <ConnectWalletPrompt />;

  return (
    <div>
      <h1 className="font-heading text-3xl uppercase tracking-wider mb-8">
        positions
      </h1>
      <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
        {POOLS.map((pool) => (
          <PoolPosition
            key={pool.label}
            pool={pool}
          />
        ))}
      </div>
    </div>
  );
}
