"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { useAccount, useDisconnect } from "wagmi";
import { ConnectButton } from "@/components/connect-button";

export function Navbar() {
  const { address, isConnected } = useAccount();
  const { disconnect } = useDisconnect();
  const [mounted, setMounted] = useState(false);

  useEffect(() => {
    setMounted(true);
  }, []);

  return (
    <nav className="border-b border-surface-800 bg-surface-900/80 backdrop-blur">
      <div className="mx-auto flex max-w-7xl items-center justify-between px-4 py-3">
        <Link href="/" className="text-xl font-bold text-primary-500">
          BSH Protocol
        </Link>
        <div className="flex items-center gap-6">
          <Link href="/" className="text-sm text-surface-200 hover:text-white">
            Swap
          </Link>
          <Link href="/pools" className="text-sm text-surface-200 hover:text-white">
            Pools
          </Link>
          <Link href="/portfolio" className="text-sm text-surface-200 hover:text-white">
            Portfolio
          </Link>
          {mounted && isConnected && address ? (
            <div className="flex items-center gap-2">
              <span className="rounded-full bg-surface-800 px-3 py-1 text-xs font-mono text-surface-200">
                {address.slice(0, 6)}...{address.slice(-4)}
              </span>
              <button
                onClick={() => disconnect()}
                className="text-xs text-red-400 hover:text-red-300"
              >
                Disconnect
              </button>
            </div>
          ) : (
            <ConnectButton />
          )}
        </div>
      </div>
    </nav>
  );
}
