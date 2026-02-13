"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";

export function ConnectWalletPrompt() {
  return (
    <div className="flex flex-col items-center justify-center py-20 gap-6">
      <p className="font-heading text-xl uppercase tracking-wider text-text-secondary">
        connect_wallet
      </p>
      <p className="text-sm text-text-muted">
        {"// connect your wallet to interact with BSH Protocol"}
      </p>
      <ConnectButton />
    </div>
  );
}
