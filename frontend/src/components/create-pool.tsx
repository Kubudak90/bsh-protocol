"use client";

import { useState } from "react";
import { useAccount, useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { CONTRACTS, POOL_MANAGER_ABI, ERC20_ABI } from "@/lib/contracts";

export function CreatePool() {
  const { chainId, address } = useAccount();
  const contracts = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS] : undefined;

  const [tokenX, setTokenX] = useState(contracts?.tokenB ?? "");
  const [tokenY, setTokenY] = useState(contracts?.tokenA ?? "");
  const [binStep, setBinStep] = useState("60");
  const [hook, setHook] = useState(contracts?.approvedHook ?? "");
  const [activeBinId, setActiveBinId] = useState("0");
  const [baseFee, setBaseFee] = useState("3000");

  const {
    writeContract: initialize,
    data: hash,
    isPending: isInitPending,
    error: initError,
  } = useWriteContract();

  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({
    hash,
  });

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!contracts) return;

    // Ensure tokenX < tokenY
    const tx = tokenX.toLowerCase() < tokenY.toLowerCase() ? tokenX : tokenY;
    const ty = tokenX.toLowerCase() < tokenY.toLowerCase() ? tokenY : tokenX;

    initialize({
      address: contracts.poolManager,
      abi: POOL_MANAGER_ABI,
      functionName: "initialize",
      args: [
        {
          tokenX: tx as `0x${string}`,
          tokenY: ty as `0x${string}`,
          binStep: Number(binStep),
          hook: (hook || "0x0000000000000000000000000000000000000000") as `0x${string}`,
        },
        Number(activeBinId),
        Number(baseFee),
      ],
    });
  };

  const fillTestTokens = () => {
    if (!contracts) return;
    setTokenX(contracts.tokenB);
    setTokenY(contracts.tokenA);
    setHook(contracts.approvedHook);
    setBinStep("60");
    setActiveBinId("0");
    setBaseFee("3000");
  };

  return (
    <div className="mx-auto max-w-xl">
      <div className="rounded-xl border border-surface-800 bg-surface-900 p-6">
        <div className="mb-4 flex items-center justify-between">
          <h3 className="text-lg font-semibold">Initialize Pool</h3>
          {contracts?.tokenA && (
            <button
              type="button"
              onClick={fillTestTokens}
              className="rounded-lg bg-primary-600 px-3 py-1.5 text-xs font-medium text-white hover:bg-primary-500"
            >
              Fill Test Tokens
            </button>
          )}
        </div>

        <form onSubmit={handleSubmit} className="space-y-4">
          <div>
            <label className="mb-1 block text-xs font-medium text-surface-400">
              Token X (smaller address)
            </label>
            <input
              type="text"
              value={tokenX}
              onChange={(e) => setTokenX(e.target.value)}
              placeholder="0x..."
              className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white placeholder-surface-500 focus:border-primary-500 focus:outline-none"
            />
          </div>

          <div>
            <label className="mb-1 block text-xs font-medium text-surface-400">
              Token Y (larger address)
            </label>
            <input
              type="text"
              value={tokenY}
              onChange={(e) => setTokenY(e.target.value)}
              placeholder="0x..."
              className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white placeholder-surface-500 focus:border-primary-500 focus:outline-none"
            />
          </div>

          <div className="grid grid-cols-2 gap-4">
            <div>
              <label className="mb-1 block text-xs font-medium text-surface-400">
                Bin Step
              </label>
              <input
                type="number"
                value={binStep}
                onChange={(e) => setBinStep(e.target.value)}
                min={1}
                max={200}
                className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white focus:border-primary-500 focus:outline-none"
              />
            </div>

            <div>
              <label className="mb-1 block text-xs font-medium text-surface-400">
                Base Fee (bps)
              </label>
              <input
                type="number"
                value={baseFee}
                onChange={(e) => setBaseFee(e.target.value)}
                min={1}
                max={10000}
                className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white focus:border-primary-500 focus:outline-none"
              />
            </div>
          </div>

          <div>
            <label className="mb-1 block text-xs font-medium text-surface-400">
              Hook Address (optional)
            </label>
            <input
              type="text"
              value={hook}
              onChange={(e) => setHook(e.target.value)}
              placeholder="0x0000000000000000000000000000000000000000"
              className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white placeholder-surface-500 focus:border-primary-500 focus:outline-none"
            />
          </div>

          <div>
            <label className="mb-1 block text-xs font-medium text-surface-400">
              Active Bin ID
            </label>
            <input
              type="number"
              value={activeBinId}
              onChange={(e) => setActiveBinId(e.target.value)}
              className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white focus:border-primary-500 focus:outline-none"
            />
          </div>

          <button
            type="submit"
            disabled={!address || isInitPending || isConfirming}
            className="w-full rounded-lg bg-primary-600 py-2.5 text-sm font-semibold text-white hover:bg-primary-500 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {isInitPending
              ? "Submitting..."
              : isConfirming
              ? "Confirming..."
              : "Initialize Pool"}
          </button>
        </form>

        {initError && (
          <div className="mt-3 rounded-lg bg-red-900/30 p-3 text-xs text-red-400">
            Error: {initError.message}
          </div>
        )}

        {isSuccess && hash && (
          <div className="mt-3 rounded-lg bg-green-900/30 p-3 text-xs text-green-400">
            Pool initialized! Tx:{" "}
            <a
              href={`https://sepolia.basescan.org/tx/${hash}`}
              target="_blank"
              rel="noopener noreferrer"
              className="underline"
            >
              {hash.slice(0, 20)}...
            </a>
          </div>
        )}
      </div>
    </div>
  );
}
