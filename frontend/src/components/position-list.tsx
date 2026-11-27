"use client";

import { useState } from "react";
import { useAccount } from "wagmi";
import { formatUnits, parseUnits } from "viem";
import { useUserPositions, usePositionDetails, useCreatePosition, useRebalancePosition, useClosePosition } from "@/hooks/use-positions";
import { usePoolDetails } from "@/hooks/use-pools";
import { useTokenInfo } from "@/hooks/use-tokens";
import { CONTRACTS } from "@/lib/contracts";

const STRATEGIES = ["Spot", "Uniform", "Curve", "BidAsk"];

export function PositionList() {
  const { isConnected, address, chainId } = useAccount();
  const contracts = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS] : undefined;
  const positionManagerAddress = contracts?.positionManager ?? "0x0";
  const poolManagerAddress = contracts?.poolManager ?? "0x0";

  const { positionIds, isLoading } = useUserPositions(
    positionManagerAddress as `0x${string}`,
    address
  );

  const [showCreate, setShowCreate] = useState(false);
  const [createPoolId, setCreatePoolId] = useState("");
  const [strategy, setStrategy] = useState(0);
  const [binCount, setBinCount] = useState("3");
  const [maxAmountX, setMaxAmountX] = useState("");
  const [maxAmountY, setMaxAmountY] = useState("");

  const { createPosition, isPending: isCreatePending, isSuccess: isCreateSuccess } = useCreatePosition(
    positionManagerAddress as `0x${string}`
  );

  const handleCreate = () => {
    if (!contracts || !createPoolId) return;
    // For simplicity, use test pool key directly
    const poolKey = {
      tokenX: contracts.tokenB,
      tokenY: contracts.tokenA,
      binStep: 60,
      hook: contracts.approvedHook,
    };
    createPosition({
      key: poolKey,
      strategy,
      binCount: BigInt(binCount),
      maxAmountX: maxAmountX ? parseUnits(maxAmountX, 18) : 0n,
      maxAmountY: maxAmountY ? parseUnits(maxAmountY, 18) : 0n,
      deadline: BigInt(Math.floor(Date.now() / 1000) + 300),
    });
  };

  if (!isConnected) {
    return (
      <div className="mx-auto max-w-4xl text-center text-surface-400">
        Connect your wallet to view positions
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-4xl space-y-6">
      <div className="flex items-center justify-between">
        <h2 className="text-xl font-semibold">Your Positions</h2>
        <button
          onClick={() => setShowCreate(!showCreate)}
          className="rounded-lg bg-primary-600 px-4 py-2 text-sm font-medium text-white hover:bg-primary-500"
        >
          {showCreate ? "Cancel" : "Create Position"}
        </button>
      </div>

      {showCreate && (
        <div className="rounded-xl border border-surface-800 bg-surface-900 p-6">
          <h3 className="mb-4 text-lg font-semibold">Create Position</h3>
          <div className="grid grid-cols-2 gap-4">
            <div>
              <label className="mb-1 block text-xs font-medium text-surface-400">Strategy</label>
              <select
                value={strategy}
                onChange={(e) => setStrategy(Number(e.target.value))}
                className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white"
              >
                {STRATEGIES.map((s, i) => (
                  <option key={s} value={i}>{s}</option>
                ))}
              </select>
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-surface-400">Bin Count</label>
              <input
                type="number"
                value={binCount}
                onChange={(e) => setBinCount(e.target.value)}
                min={1}
                className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-surface-400">Max Token X</label>
              <input
                type="text"
                value={maxAmountX}
                onChange={(e) => setMaxAmountX(e.target.value)}
                placeholder="0.0"
                className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs font-medium text-surface-400">Max Token Y</label>
              <input
                type="text"
                value={maxAmountY}
                onChange={(e) => setMaxAmountY(e.target.value)}
                placeholder="0.0"
                className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white"
              />
            </div>
          </div>
          <button
            onClick={handleCreate}
            disabled={isCreatePending}
            className="mt-4 w-full rounded-lg bg-primary-600 py-2.5 text-sm font-semibold text-white hover:bg-primary-500 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {isCreatePending ? "Creating..." : "Create Position"}
          </button>
          {isCreateSuccess && (
            <div className="mt-3 rounded-lg bg-green-900/30 p-3 text-xs text-green-400">
              Position created successfully!
            </div>
          )}
        </div>
      )}

      {isLoading ? (
        <div className="text-center text-surface-400">Loading positions...</div>
      ) : positionIds.length === 0 ? (
        <div className="rounded-xl border border-surface-800 bg-surface-900 p-8 text-center text-surface-400">
          No active positions
        </div>
      ) : (
        <div className="space-y-3">
          {positionIds.map((id) => (
            <PositionItem
              key={id.toString()}
              positionId={id}
              positionManagerAddress={positionManagerAddress as `0x${string}`}
              poolManagerAddress={poolManagerAddress as `0x${string}`}
            />
          ))}
        </div>
      )}
    </div>
  );
}

function PositionItem({
  positionId,
  positionManagerAddress,
  poolManagerAddress,
}: {
  positionId: bigint;
  positionManagerAddress: `0x${string}`;
  poolManagerAddress: `0x${string}`;
}) {
  const { position } = usePositionDetails(positionManagerAddress, positionId);
  const { tokenX, tokenY, activeBinId } = usePoolDetails(poolManagerAddress, position?.poolId);
  const { symbol: symbolX } = useTokenInfo(tokenX);
  const { symbol: symbolY } = useTokenInfo(tokenY);

  const { closePosition, isPending: isClosePending } = useClosePosition(positionManagerAddress);

  if (!position) return null;

  return (
    <div className="rounded-xl border border-surface-800 bg-surface-900 p-4">
      <div className="flex items-center justify-between">
        <div>
          <div className="text-sm font-medium">Position #{positionId.toString()}</div>
          <div className="mt-1 text-xs text-surface-400">
            {symbolX}/{symbolY} • {position.binIds.length} bins • Active Bin: {activeBinId ?? "-"}
          </div>
        </div>
        <button
          onClick={() => closePosition(positionId)}
          disabled={isClosePending}
          className="rounded-lg bg-red-600/20 px-3 py-1.5 text-xs font-medium text-red-400 hover:bg-red-600/30 disabled:opacity-50"
        >
          {isClosePending ? "Closing..." : "Close"}
        </button>
      </div>
      <div className="mt-2 flex flex-wrap gap-2">
        {position.binIds.map((binId, i) => (
          <span key={binId} className="rounded-md bg-surface-800 px-2 py-0.5 text-xs text-surface-400">
            Bin {binId}: {formatUnits(position.amounts[i] ?? 0n, 18)} LP
          </span>
        ))}
      </div>
    </div>
  );
}
