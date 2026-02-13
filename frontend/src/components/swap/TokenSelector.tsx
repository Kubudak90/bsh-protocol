"use client";

import { useState } from "react";
import { Modal } from "@/components/ui/modal";
import { TokenIcon } from "@/components/shared/TokenIcon";
import { TOKENS, type Token, formatTokenAmount } from "@/lib/tokens";
import { useAccount, useReadContracts } from "wagmi";
import { erc20Abi } from "@/lib/abis/erc20";

interface TokenSelectorProps {
  selected: Token | null;
  onSelect: (token: Token) => void;
  excludeToken?: Token | null;
}

export function TokenSelector({ selected, onSelect, excludeToken }: TokenSelectorProps) {
  const [open, setOpen] = useState(false);
  const { address } = useAccount();

  const balanceReads = TOKENS.map((t) => ({
    address: t.address,
    abi: erc20Abi,
    functionName: "balanceOf" as const,
    args: address ? [address] : undefined,
  }));

  const { data: balances } = useReadContracts({
    contracts: balanceReads,
    query: { enabled: !!address },
  });

  const filteredTokens = TOKENS.filter(
    (t) => t.address.toLowerCase() !== excludeToken?.address.toLowerCase()
  );

  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="flex items-center gap-2 bg-bg-elevated px-3 py-2 rounded-[16px] hover:bg-bg-card transition-colors min-w-[120px]"
      >
        {selected ? (
          <>
            <TokenIcon symbol={selected.symbol} size={24} />
            <span className="text-sm font-mono">{selected.symbol}</span>
          </>
        ) : (
          <span className="text-sm text-text-muted">select</span>
        )}
        <span className="text-text-muted ml-auto text-xs">▼</span>
      </button>

      <Modal open={open} onClose={() => setOpen(false)} title="select_token">
        <div className="flex flex-col gap-1">
          {filteredTokens.map((token, idx) => {
            const balance = balances?.[idx]?.result as bigint | undefined;
            return (
              <button
                key={token.address}
                onClick={() => {
                  onSelect(token);
                  setOpen(false);
                }}
                className="flex items-center gap-3 p-3 rounded-[16px] hover:bg-bg-card transition-colors"
              >
                <TokenIcon symbol={token.symbol} size={32} />
                <div className="flex flex-col items-start">
                  <span className="text-sm font-mono">{token.symbol}</span>
                  <span className="text-xs text-text-muted">{token.name}</span>
                </div>
                {balance !== undefined && (
                  <span className="ml-auto text-xs text-text-secondary font-mono">
                    {formatTokenAmount(balance, token.decimals, 2)}
                  </span>
                )}
              </button>
            );
          })}
        </div>
      </Modal>
    </>
  );
}
