"use client";

import { useAccount, useConnect, useDisconnect } from "wagmi";

export function ConnectButton() {
  const { connect, connectors } = useConnect();
  const { disconnect } = useDisconnect();
  const { isConnected } = useAccount();

  if (isConnected) {
    return (
      <button
        onClick={() => disconnect()}
        className="rounded-lg bg-red-600 px-4 py-2 text-sm font-medium text-white hover:bg-red-700"
      >
        Disconnect
      </button>
    );
  }

  const connector = connectors[0];
  if (!connector) return null;

  return (
    <button
      onClick={() => connect({ connector })}
      className="rounded-lg bg-primary-600 px-4 py-2 text-sm font-medium text-white hover:bg-primary-700"
    >
      Connect Wallet
    </button>
  );
}
