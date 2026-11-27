"use client";

import { useParams } from "next/navigation";
import { useAccount } from "wagmi";
import { formatUnits } from "viem";
import { Navbar } from "@/components/navbar";
import { LiquidityCard } from "@/components/liquidity-card";
import { usePoolDetails, useBinDetails } from "@/hooks/use-pools";
import { useTokenInfo, useTokenBalance } from "@/hooks/use-tokens";
import { CONTRACTS } from "@/lib/contracts";

export default function PoolPage() {
  const params = useParams();
  const { chainId, address } = useAccount();
  const contracts = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS] : undefined;
  const poolManagerAddress = contracts?.poolManager ?? "0x0";

  const poolId = params.id as `0x${string}` | undefined;

  const {
    tokenX,
    tokenY,
    activeBinId,
    baseFee,
    protocolFee,
    binStep,
    hook,
    initialized,
    isLoading,
  } = usePoolDetails(poolManagerAddress as `0x${string}`, poolId);

  const { symbol: symbolX, decimals: decimalsX } = useTokenInfo(tokenX);
  const { symbol: symbolY, decimals: decimalsY } = useTokenInfo(tokenY);
  const { balance: balanceX } = useTokenBalance(tokenX, address);
  const { balance: balanceY } = useTokenBalance(tokenY, address);

  const { reserveX, reserveY } = useBinDetails(
    poolManagerAddress as `0x${string}`,
    poolId,
    activeBinId
  );

  if (isLoading) {
    return (
      <main className="min-h-screen bg-surface-900">
        <Navbar />
        <div className="px-4 py-12 text-center text-surface-400">Loading pool...</div>
      </main>
    );
  }

  if (!initialized) {
    return (
      <main className="min-h-screen bg-surface-900">
        <Navbar />
        <div className="px-4 py-12 text-center text-surface-400">Pool not found</div>
      </main>
    );
  }

  return (
    <main className="min-h-screen bg-surface-900">
      <Navbar />
      <div className="px-4 py-12">
        <div className="mx-auto max-w-4xl space-y-6">
          {/* Pool Header */}
          <div className="rounded-xl border border-surface-800 bg-surface-900 p-6">
            <div className="flex items-center justify-between">
              <div>
                <h1 className="text-2xl font-bold">
                  {symbolX && symbolY ? `${symbolX}/${symbolY}` : "Pool"}
                </h1>
                <div className="mt-1 flex items-center gap-2 text-sm text-surface-400">
                  <span className="rounded-full bg-green-900/50 px-2 py-0.5 text-xs text-green-400">
                    Active
                  </span>
                  <span>Fee: {baseFee ? `${(baseFee / 100).toFixed(2)}%` : "-"}</span>
                  <span>Protocol Fee: {protocolFee ? `${(protocolFee / 100).toFixed(2)}%` : "-"}</span>
                </div>
              </div>
            </div>

            <div className="mt-4 grid grid-cols-2 gap-4 md:grid-cols-4">
              <div className="rounded-lg bg-surface-800 p-3">
                <div className="text-xs text-surface-400">Active Bin</div>
                <div className="mt-1 text-lg font-semibold">{activeBinId ?? "-"}</div>
              </div>
              <div className="rounded-lg bg-surface-800 p-3">
                <div className="text-xs text-surface-400">Bin Step</div>
                <div className="mt-1 text-lg font-semibold">{binStep ?? "-"}</div>
              </div>
              <div className="rounded-lg bg-surface-800 p-3">
                <div className="text-xs text-surface-400">{symbolX} Reserve</div>
                <div className="mt-1 text-lg font-semibold">
                  {reserveX > 0n ? formatUnits(reserveX, decimalsX ?? 18) : "0"}
                </div>
              </div>
              <div className="rounded-lg bg-surface-800 p-3">
                <div className="text-xs text-surface-400">{symbolY} Reserve</div>
                <div className="mt-1 text-lg font-semibold">
                  {reserveY > 0n ? formatUnits(reserveY, decimalsY ?? 18) : "0"}
                </div>
              </div>
            </div>

            <div className="mt-4 grid grid-cols-2 gap-4">
              <div className="rounded-lg bg-surface-800/50 p-3">
                <div className="text-xs text-surface-400">Your {symbolX} Balance</div>
                <div className="mt-1 font-medium">
                  {balanceX > 0n ? formatUnits(balanceX, decimalsX ?? 18) : "0"}
                </div>
              </div>
              <div className="rounded-lg bg-surface-800/50 p-3">
                <div className="text-xs text-surface-400">Your {symbolY} Balance</div>
                <div className="mt-1 font-medium">
                  {balanceY > 0n ? formatUnits(balanceY, decimalsY ?? 18) : "0"}
                </div>
              </div>
            </div>

            <div className="mt-4">
              <div className="text-xs text-surface-400">Pool ID</div>
              <div className="mt-1 font-mono text-xs text-surface-300 break-all">{poolId}</div>
            </div>

            {hook && hook !== "0x0000000000000000000000000000000000000000" && (
              <div className="mt-2">
                <div className="text-xs text-surface-400">Hook</div>
                <div className="mt-1 font-mono text-xs text-surface-300">{hook}</div>
              </div>
            )}
          </div>

          <LiquidityCard poolId={poolId} />
        </div>
      </div>
    </main>
  );
}
