"use client";

import { useAccount } from "wagmi";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { TokenIcon } from "@/components/shared/TokenIcon";
import { ConnectWalletPrompt } from "@/components/shared/ConnectWalletPrompt";
import { useBalances } from "@/hooks/useBalances";
import { formatTokenAmount } from "@/lib/tokens";
import { BLOCK_EXPLORER } from "@/lib/contracts";

export default function PortfolioPage() {
  const { isConnected, address } = useAccount();
  const { balances, isLoading } = useBalances();

  if (!isConnected) return <ConnectWalletPrompt />;

  return (
    <div>
      <h1 className="font-heading text-3xl uppercase tracking-wider mb-8">
        portfolio
      </h1>

      {/* Wallet Address */}
      <Card variant="surface" className="mb-6">
        <p className="text-xs text-text-muted mb-1">wallet_address</p>
        <a
          href={`${BLOCK_EXPLORER}/address/${address}`}
          target="_blank"
          rel="noopener noreferrer"
          className="text-sm font-mono text-accent hover:text-accent-hover transition-colors"
        >
          {address}
        </a>
      </Card>

      {/* Token Balances */}
      <h2 className="font-heading text-lg uppercase tracking-wider mb-4">
        balances
      </h2>
      <div className="grid gap-3 md:grid-cols-3">
        {balances.map(({ token, balance }) => (
          <Card key={token.address} variant="card">
            <div className="flex items-center gap-3 mb-3">
              <TokenIcon symbol={token.symbol} size={36} />
              <div>
                <p className="font-heading text-sm uppercase">{token.symbol}</p>
                <p className="text-xs text-text-muted">{token.name}</p>
              </div>
            </div>
            <p className="text-lg font-mono text-text-primary">
              {isLoading ? (
                <span className="animate-pulse text-text-muted">...</span>
              ) : (
                formatTokenAmount(balance, token.decimals, 4)
              )}
            </p>
            <Badge
              variant={balance > 0n ? "success" : "default"}
              className="mt-2"
            >
              {balance > 0n ? "funded" : "empty"}
            </Badge>
          </Card>
        ))}
      </div>
    </div>
  );
}
