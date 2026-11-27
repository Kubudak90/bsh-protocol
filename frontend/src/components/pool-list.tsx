"use client";

import Link from "next/link";
import { useAccount } from "wagmi";
import { usePools, usePoolDetails } from "@/hooks/use-pools";
import { useTokenInfo } from "@/hooks/use-tokens";
import { CONTRACTS } from "@/lib/contracts";

export function PoolList() {
  const { chainId } = useAccount();
  const contracts = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS] : undefined;
  const poolManagerAddress = contracts?.poolManager ?? "0x0";
  const { pools, isLoading } = usePools(poolManagerAddress as `0x${string}`);

  if (isLoading) {
    return <div className="text-center text-surface-400">Loading pools...</div>;
  }

  if (pools.length === 0) {
    return <div className="text-center text-surface-400">No pools found</div>;
  }

  return (
    <div className="mx-auto max-w-4xl">
      <h2 className="mb-4 text-xl font-semibold">All Pools ({pools.length})</h2>
      <div className="overflow-hidden rounded-xl border border-surface-800">
        <table className="w-full text-left text-sm">
          <thead className="bg-surface-800 text-surface-400">
            <tr>
              <th className="px-4 py-3">Pair</th>
              <th className="px-4 py-3">Fee</th>
              <th className="px-4 py-3">Active Bin</th>
              <th className="px-4 py-3">Pool ID</th>
              <th className="px-4 py-3">Actions</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-surface-800">
            {pools.map((poolId) => (
              <PoolRow
                key={poolId}
                poolId={poolId}
                poolManagerAddress={poolManagerAddress as `0x${string}`}
              />
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function PoolRow({
  poolId,
  poolManagerAddress,
}: {
  poolId: `0x${string}`;
  poolManagerAddress: `0x${string}`;
}) {
  const { tokenX, tokenY, activeBinId, baseFee, isLoading } = usePoolDetails(
    poolManagerAddress,
    poolId
  );
  const { symbol: symbolX } = useTokenInfo(tokenX);
  const { symbol: symbolY } = useTokenInfo(tokenY);

  if (isLoading) {
    return (
      <tr>
        <td className="px-4 py-3 text-surface-500" colSpan={5}>
          Loading...
        </td>
      </tr>
    );
  }

  return (
    <tr className="hover:bg-surface-800/50">
      <td className="px-4 py-3 font-medium">
        {symbolX && symbolY ? `${symbolX}/${symbolY}` : "-"}
      </td>
      <td className="px-4 py-3 text-surface-300">
        {baseFee ? `${(baseFee / 100).toFixed(2)}%` : "-"}
      </td>
      <td className="px-4 py-3 text-surface-300">{activeBinId ?? "-"}</td>
      <td className="px-4 py-3 font-mono text-xs text-surface-400">
        {poolId.slice(0, 10)}...{poolId.slice(-6)}
      </td>
      <td className="px-4 py-3">
        <Link
          href={`/pool/${poolId}`}
          className="text-primary-500 hover:text-primary-400"
        >
          Manage
        </Link>
      </td>
    </tr>
  );
}
