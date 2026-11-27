"use client";

import { useState, useEffect } from "react";
import { useAccount } from "wagmi";
import { parseUnits, formatUnits, keccak256, encodeAbiParameters } from "viem";
import { useAddLiquidity, useRemoveLiquidity, useLPTokenApproval } from "@/hooks/use-liquidity";
import { useQuoteMint } from "@/hooks/use-quote";
import { useTokenBalance, useTokenAllowance, useApproveToken, useTokenInfo } from "@/hooks/use-tokens";
import { usePoolDetails } from "@/hooks/use-pools";
import { CONTRACTS } from "@/lib/contracts";

export function LiquidityCard({ poolId }: { poolId?: string }) {
  const { isConnected, address, chainId } = useAccount();
  const contracts = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS] : undefined;
  const routerAddress = contracts?.router ?? "0x0";
  const quoterAddress = contracts?.quoter ?? "0x0";
  const lpTokenAddress = contracts?.bshlpToken ?? "0x0";
  const poolManagerAddress = contracts?.poolManager ?? "0x0";

  const [tab, setTab] = useState<"add" | "remove">("add");
  const [amount, setAmount] = useState("");
  const [binId, setBinId] = useState("0");

  const actualPoolId = poolId as `0x${string}` | undefined;

  const { tokenX, tokenY, activeBinId, baseFee, binStep, isLoading: isPoolLoading } = usePoolDetails(
    poolManagerAddress as `0x${string}`,
    actualPoolId
  );

  const { symbol: symbolX } = useTokenInfo(tokenX);
  const { symbol: symbolY } = useTokenInfo(tokenY);
  const { balance: balanceX, decimals: decimalsX } = useTokenBalance(tokenX, address);
  const { balance: balanceY, decimals: decimalsY } = useTokenBalance(tokenY, address);

  const poolKey = tokenX && tokenY
    ? { tokenX, tokenY, binStep: binStep ?? 60, hook: (contracts?.approvedHook ?? "0x0") as `0x${string}` }
    : undefined;

  const amountBigInt = amount ? parseUnits(amount, 18) : 0n;
  const binIds = [Number(binId)];
  const amounts = [amountBigInt];

  const { requiredX, requiredY, isLoading: isQuoting } = useQuoteMint(
    quoterAddress as `0x${string}`,
    poolKey,
    binIds,
    amounts
  );

  const { allowance: allowanceX } = useTokenAllowance(tokenX, address, routerAddress as `0x${string}`);
  const { allowance: allowanceY } = useTokenAllowance(tokenY, address, routerAddress as `0x${string}`);
  const { approve: approveToken, isPending: isApprovePending } = useApproveToken();
  const { addLiquidity, isPending: isAddPending, isSuccess: isAddSuccess, hash: addHash } = useAddLiquidity(
    routerAddress as `0x${string}`
  );
  const { removeLiquidity, isPending: isRemovePending, isSuccess: isRemoveSuccess, hash: removeHash } =
    useRemoveLiquidity(routerAddress as `0x${string}`);
  const { setApproval: setLPTokenApproval, isPending: isLpApprovePending } = useLPTokenApproval(
    lpTokenAddress as `0x${string}`
  );

  const needsXApproval = requiredX > 0n && allowanceX < requiredX;
  const needsYApproval = requiredY > 0n && allowanceY < requiredY;
  const needsApproval = needsXApproval || needsYApproval;

  const handleApprove = () => {
    if (needsXApproval && tokenX) {
      approveToken(tokenX, routerAddress as `0x${string}`, parseUnits("1000000", decimalsX));
    } else if (needsYApproval && tokenY) {
      approveToken(tokenY, routerAddress as `0x${string}`, parseUnits("1000000", decimalsY));
    }
  };

  const handleAdd = () => {
    if (!poolKey || !contracts) return;
    addLiquidity({
      key: poolKey,
      binIds,
      amounts,
      maxAmountX: requiredX,
      maxAmountY: requiredY,
      deadline: BigInt(Math.floor(Date.now() / 1000) + 300),
    });
  };

  const handleRemove = () => {
    if (!poolKey || !contracts) return;
    removeLiquidity({
      key: poolKey,
      binIds,
      amounts,
      minAmountX: 0n,
      minAmountY: 0n,
      deadline: BigInt(Math.floor(Date.now() / 1000) + 300),
    });
  };

  if (isPoolLoading) {
    return (
      <div className="mx-auto max-w-md rounded-2xl border border-surface-800 bg-surface-900 p-6 shadow-xl">
        <div className="text-center text-surface-400">Loading pool...</div>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-md rounded-2xl border border-surface-800 bg-surface-900 p-6 shadow-xl">
      <div className="mb-4 flex rounded-lg bg-surface-800 p-1">
        <button
          onClick={() => setTab("add")}
          className={`flex-1 rounded-md py-2 text-sm font-medium ${
            tab === "add" ? "bg-surface-700 text-white" : "text-surface-400"
          }`}
        >
          Add Liquidity
        </button>
        <button
          onClick={() => setTab("remove")}
          className={`flex-1 rounded-md py-2 text-sm font-medium ${
            tab === "remove" ? "bg-surface-700 text-white" : "text-surface-400"
          }`}
        >
          Remove
        </button>
      </div>

      {poolKey && (
        <div className="mb-4 rounded-lg bg-surface-800/50 p-3 text-xs text-surface-400">
          <div className="flex justify-between">
            <span>Pair</span>
            <span>{symbolX}/{symbolY}</span>
          </div>
          <div className="flex justify-between">
            <span>Fee</span>
            <span>{baseFee ? `${(baseFee / 100).toFixed(2)}%` : "-"}</span>
          </div>
          <div className="flex justify-between">
            <span>Active Bin</span>
            <span>{activeBinId ?? "-"}</span>
          </div>
        </div>
      )}

      {tab === "add" && (
        <>
          <div className="mb-3">
            <label className="mb-1 block text-xs font-medium text-surface-400">Bin ID</label>
            <input
              type="number"
              value={binId}
              onChange={(e) => setBinId(e.target.value)}
              className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white focus:border-primary-500 focus:outline-none"
            />
          </div>
          <div className="mb-3 rounded-xl bg-surface-800 p-4">
            <div className="flex justify-between text-sm text-surface-400">
              <span>LP Amount</span>
            </div>
            <input
              type="text"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              placeholder="0.0"
              className="mt-1 w-full bg-transparent text-xl font-medium outline-none"
            />
          </div>

          {isQuoting ? (
            <div className="mb-3 text-xs text-surface-400">Calculating requirements...</div>
          ) : requiredX > 0n || requiredY > 0n ? (
            <div className="mb-3 space-y-1 text-xs text-surface-400">
              <div className="flex justify-between">
                <span>Required {symbolX}</span>
                <span>{formatUnits(requiredX, decimalsX)}</span>
              </div>
              <div className="flex justify-between">
                <span>Required {symbolY}</span>
                <span>{formatUnits(requiredY, decimalsY)}</span>
              </div>
            </div>
          ) : null}

          {!isConnected ? (
            <button disabled className="w-full rounded-xl bg-surface-700 py-3 font-semibold text-surface-400 disabled:cursor-not-allowed">
              Connect Wallet
            </button>
          ) : needsApproval ? (
            <button
              onClick={handleApprove}
              disabled={isApprovePending}
              className="w-full rounded-xl bg-yellow-600 py-3 font-semibold text-white transition hover:bg-yellow-500 disabled:cursor-not-allowed disabled:opacity-50"
            >
              {isApprovePending ? "Approving..." : "Approve Tokens"}
            </button>
          ) : (
            <button
              onClick={handleAdd}
              disabled={isAddPending || amountBigInt === 0n}
              className="w-full rounded-xl bg-primary-600 py-3 font-semibold text-white transition hover:bg-primary-700 disabled:cursor-not-allowed disabled:opacity-50"
            >
              {isAddPending ? "Adding..." : "Add Liquidity"}
            </button>
          )}
        </>
      )}

      {tab === "remove" && (
        <>
          <div className="mb-3">
            <label className="mb-1 block text-xs font-medium text-surface-400">Bin ID</label>
            <input
              type="number"
              value={binId}
              onChange={(e) => setBinId(e.target.value)}
              className="w-full rounded-lg border border-surface-700 bg-surface-800 px-3 py-2 text-sm text-white focus:border-primary-500 focus:outline-none"
            />
          </div>
          <div className="mb-4 rounded-xl bg-surface-800 p-4">
            <div className="flex justify-between text-sm text-surface-400">
              <span>LP Amount to Remove</span>
            </div>
            <input
              type="text"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              placeholder="0.0"
              className="mt-1 w-full bg-transparent text-xl font-medium outline-none"
            />
          </div>
          <button
            onClick={handleRemove}
            disabled={isRemovePending || amountBigInt === 0n}
            className="w-full rounded-xl bg-red-600 py-3 font-semibold text-white transition hover:bg-red-700 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {isRemovePending ? "Removing..." : "Remove Liquidity"}
          </button>
        </>
      )}

      {isAddSuccess && addHash && (
        <div className="mt-3 rounded-lg bg-green-900/30 p-3 text-xs text-green-400">
          Liquidity added!{" "}
          <a href={`https://sepolia.basescan.org/tx/${addHash}`} target="_blank" rel="noopener noreferrer" className="underline">
            View tx
          </a>
        </div>
      )}
      {isRemoveSuccess && removeHash && (
        <div className="mt-3 rounded-lg bg-green-900/30 p-3 text-xs text-green-400">
          Liquidity removed!{" "}
          <a href={`https://sepolia.basescan.org/tx/${removeHash}`} target="_blank" rel="noopener noreferrer" className="underline">
            View tx
          </a>
        </div>
      )}
    </div>
  );
}
