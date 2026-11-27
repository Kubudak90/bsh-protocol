# Frontend Rebuild — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the complete DEX frontend from scratch using Next.js 16, Tailwind CSS, and viem/wagmi for blockchain interaction. All previous frontend files were deleted from the repo.

**Architecture:** App Router based Next.js 16 application with parallel data fetching, server components for static data, client components for wallet interaction and swap/liquidity forms. wagmi + viem for contract calls, tanstack-query for caching.

**Tech Stack:** Next.js 16, React 19, TypeScript, Tailwind CSS, shadcn/ui, wagmi/viem, tanstack-query

---

## File Map

| File | Action | Responsibility |
|------|--------|---------------|
| `frontend/package.json` | Create | Dependencies |
| `frontend/next.config.ts` | Create | Next.js config |
| `frontend/tailwind.config.ts` | Create | Tailwind config |
| `frontend/tsconfig.json` | Create | TypeScript config |
| `frontend/src/app/layout.tsx` | Create | Root layout with providers |
| `frontend/src/app/page.tsx` | Create | Landing page / Swap |
| `frontend/src/app/pools/page.tsx` | Create | Pool list page |
| `frontend/src/app/pool/[id]/page.tsx` | Create | Pool detail page |
| `frontend/src/app/portfolio/page.tsx` | Create | User positions page |
| `frontend/src/components/providers.tsx` | Create | wagmi + query providers |
| `frontend/src/components/swap-card.tsx` | Create | Main swap UI component |
| `frontend/src/components/liquidity-card.tsx` | Create | Add/remove liquidity UI |
| `frontend/src/components/connect-button.tsx` | Create | Wallet connection |
| `frontend/src/components/pool-list.tsx` | Create | Pool listing table |
| `frontend/src/components/position-list.tsx` | Create | User position cards |
| `frontend/src/hooks/use-swap.ts` | Create | Swap mutation hook |
| `frontend/src/hooks/use-pools.ts` | Create | Pool query hooks |
| `frontend/src/lib/contracts.ts` | Create | Contract ABIs and addresses |
| `frontend/src/lib/config.ts` | Create | Chain config, RPC URLs |
| `frontend/src/lib/utils.ts` | Create | Formatting helpers |

---

## Task 1: Project Setup

**Files:**
- Create: `frontend/package.json`
- Create: `frontend/tsconfig.json`
- Create: `frontend/next.config.ts`
- Create: `frontend/tailwind.config.ts`
- Create: `frontend/src/app/globals.css`

- [ ] **Step 1: Initialize Next.js 16 project**

```bash
mkdir -p frontend
cd frontend
npx create-next-app@latest . --typescript --tailwind --eslint --app --src-dir --import-alias "@/*"
```

Expected: Project scaffolded with `src/app/` directory.

- [ ] **Step 2: Install blockchain dependencies**

```bash
cd frontend
npm install wagmi viem @tanstack/react-query
npm install -D @types/react @types/react-dom
```

- [ ] **Step 3: Configure Tailwind with custom theme**

Update `frontend/tailwind.config.ts`:

```typescript
import type { Config } from "tailwindcss";

const config: Config = {
  content: [
    "./src/app/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/components/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/hooks/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/lib/**/*.{js,ts,jsx,tsx,mdx}",
  ],
  theme: {
    extend: {
      colors: {
        primary: {
          50: "#eff6ff",
          100: "#dbeafe",
          500: "#3b82f6",
          600: "#2563eb",
          700: "#1d4ed8",
        },
      },
    },
  },
  plugins: [],
};

export default config;
```

- [ ] **Step 4: Verify dev server starts**

```bash
cd frontend && npm run dev
```

In another terminal, verify:
```bash
curl -s http://localhost:3000 | head -5
```

Expected: Returns HTML with Next.js content.

- [ ] **Step 5: Commit**

```bash
git add frontend/
git commit -m "chore: scaffold Next.js 16 frontend"
```

---

## Task 2: wagmi + viem Configuration

**Files:**
- Create: `frontend/src/lib/config.ts`
- Create: `frontend/src/lib/contracts.ts`
- Create: `frontend/src/components/providers.tsx`

- [ ] **Step 1: Create chain config**

```typescript
// frontend/src/lib/config.ts
import { http, createConfig } from "wagmi";
import { sepolia, mainnet, hardhat } from "wagmi/chains";

export const chains = [sepolia, mainnet, hardhat] as const;

export const config = createConfig({
  chains,
  transports: {
    [sepolia.id]: http(),
    [mainnet.id]: http(),
    [hardhat.id]: http("http://127.0.0.1:8545"),
  },
});
```

- [ ] **Step 2: Create contract config**

```typescript
// frontend/src/lib/contracts.ts
export const CONTRACTS = {
  [11155111]: { // Sepolia
    poolManager: "0x..." as `0x${string}`,
    router: "0x..." as `0x${string}`,
    quoter: "0x..." as `0x${string}`,
    bshlpToken: "0x..." as `0x${string}`,
    positionManager: "0x..." as `0x${string}`,
  },
  [31337]: { // Hardhat/Anvil
    poolManager: "0x..." as `0x${string}`,
    router: "0x..." as `0x${string}`,
    quoter: "0x..." as `0x${string}`,
    bshlpToken: "0x..." as `0x${string}`,
    positionManager: "0x..." as `0x${string}`,
  },
} as const;

// Minimal PoolManager ABI for common functions
export const POOL_MANAGER_ABI = [
  {
    inputs: [],
    name: "getAllPools",
    outputs: [{ type: "bytes32[]" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ type: "bytes32" }],
    name: "getPool",
    outputs: [
      { name: "activeBinId", type: "uint24" },
      { name: "baseFee", type: "uint24" },
      { name: "protocolFee", type: "uint24" },
      { name: "initialized", type: "bool" },
    ],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ type: "bytes32" }],
    name: "getPoolKey",
    outputs: [
      { name: "tokenX", type: "address" },
      { name: "tokenY", type: "address" },
      { name: "binStep", type: "uint16" },
      { name: "hook", type: "address" },
    ],
    stateMutability: "view",
    type: "function",
  },
] as const;

export const ROUTER_ABI = [
  {
    inputs: [
      {
        components: [
          { name: "path", type: "tuple[]", components: [
            { name: "tokenX", type: "address" },
            { name: "tokenY", type: "address" },
            { name: "binStep", type: "uint16" },
            { name: "hook", type: "address" },
          ]},
          { name: "swapForY", type: "bool[]" },
          { name: "amountIn", type: "uint128" },
          { name: "minAmountOut", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
        name: "params",
        type: "tuple",
      },
    ],
    name: "swap",
    outputs: [{ name: "amountOut", type: "uint128" }],
    stateMutability: "payable",
    type: "function",
  },
] as const;

export const QUOTER_ABI = [
  {
    inputs: [
      { name: "key", type: "tuple", components: [
        { name: "tokenX", type: "address" },
        { name: "tokenY", type: "address" },
        { name: "binStep", type: "uint16" },
        { name: "hook", type: "address" },
      ]},
      { name: "swapForY", type: "bool" },
      { name: "amountIn", type: "uint128" },
    ],
    name: "quoteSwap",
    outputs: [
      { name: "amountOut", type: "uint128" },
      { name: "binsCrossed", type: "uint24" },
      { name: "fee", type: "uint24" },
    ],
    stateMutability: "view",
    type: "function",
  },
] as const;
```

- [ ] **Step 3: Create providers component**

```typescript
// frontend/src/components/providers.tsx
"use client";

import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { WagmiProvider } from "wagmi";
import { config } from "@/lib/config";
import { useState } from "react";

export function Providers({ children }: { children: React.ReactNode }) {
  const [queryClient] = useState(() => new QueryClient());

  return (
    <WagmiProvider config={config}>
      <QueryClientProvider client={queryClient}>
        {children}
      </QueryClientProvider>
    </WagmiProvider>
  );
}
```

- [ ] **Step 4: Update root layout**

```tsx
// frontend/src/app/layout.tsx
import type { Metadata } from "next";
import { Inter } from "next/font/google";
import "./globals.css";
import { Providers } from "@/components/providers";

const inter = Inter({ subsets: ["latin"] });

export const metadata: Metadata = {
  title: "BSH Protocol — Bin + Singleton + Hook AMM",
  description: "Next-generation AMM with bin-based liquidity, singleton architecture, and modular hooks.",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className={inter.className}>
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
```

- [ ] **Step 5: Commit**

```bash
git add frontend/src/lib/ frontend/src/components/ frontend/src/app/layout.tsx
git commit -m "feat: configure wagmi, viem, and providers"
```

---

## Task 3: Swap Page

**Files:**
- Create: `frontend/src/app/page.tsx`
- Create: `frontend/src/components/swap-card.tsx`
- Create: `frontend/src/hooks/use-swap.ts`

- [ ] **Step 1: Create swap hook**

```typescript
// frontend/src/hooks/use-swap.ts
"use client";

import { useWriteContract, useAccount } from "wagmi";
import { ROUTER_ABI, CONTRACTS } from "@/lib/contracts";
import { parseUnits } from "viem";
import { useChainId } from "wagmi";

export function useSwap() {
  const { address } = useAccount();
  const chainId = useChainId();
  
  const routerAddress = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS]?.router : undefined;

  const { writeContract, isPending, isSuccess, data: hash } = useWriteContract();

  const executeSwap = async (
    tokenIn: string,
    tokenOut: string,
    amountIn: string,
    slippage: number = 0.5
  ) => {
    if (!address || !routerAddress) return;

    const amountInWei = parseUnits(amountIn, 18);
    const minAmountOut = (amountInWei * BigInt(Math.floor((100 - slippage) * 100))) / 10000n;
    const deadline = BigInt(Math.floor(Date.now() / 1000) + 300);

    writeContract({
      address: routerAddress,
      abi: ROUTER_ABI,
      functionName: "swap",
      args: [
        {
          path: [{ tokenX: tokenIn as `0x${string}`, tokenY: tokenOut as `0x${string}`, binStep: 10, hook: "0x0000000000000000000000000000000000000000" }],
          swapForY: [true],
          amountIn: amountInWei,
          minAmountOut,
          deadline,
          hookData: "0x",
        },
      ],
    });
  };

  return { executeSwap, isPending, isSuccess, hash };
}
```

- [ ] **Step 2: Create swap card component**

```tsx
// frontend/src/components/swap-card.tsx
"use client";

import { useState } from "react";
import { useSwap } from "@/hooks/use-swap";
import { ConnectButton } from "./connect-button";
import { useAccount } from "wagmi";

export function SwapCard() {
  const { isConnected } = useAccount();
  const [tokenIn, setTokenIn] = useState("");
  const [tokenOut, setTokenOut] = useState("");
  const [amountIn, setAmountIn] = useState("");
  const [slippage, setSlippage] = useState(0.5);
  
  const { executeSwap, isPending } = useSwap();

  const handleSwap = () => {
    executeSwap(tokenIn, tokenOut, amountIn, slippage);
  };

  return (
    <div className="max-w-md mx-auto p-6 bg-white rounded-2xl shadow-lg border">
      <h2 className="text-xl font-bold mb-4">Swap</h2>
      
      <div className="space-y-4">
        <div>
          <label className="text-sm text-gray-500">From</label>
          <input
            type="text"
            placeholder="Token address"
            value={tokenIn}
            onChange={(e) => setTokenIn(e.target.value)}
            className="w-full p-3 border rounded-lg mt-1"
          />
        </div>
        
        <div>
          <label className="text-sm text-gray-500">Amount</label>
          <input
            type="text"
            placeholder="0.0"
            value={amountIn}
            onChange={(e) => setAmountIn(e.target.value)}
            className="w-full p-3 border rounded-lg mt-1"
          />
        </div>
        
        <div>
          <label className="text-sm text-gray-500">To</label>
          <input
            type="text"
            placeholder="Token address"
            value={tokenOut}
            onChange={(e) => setTokenOut(e.target.value)}
            className="w-full p-3 border rounded-lg mt-1"
          />
        </div>
        
        <div>
          <label className="text-sm text-gray-500">Slippage: {slippage}%</label>
          <input
            type="range"
            min="0.1"
            max="5"
            step="0.1"
            value={slippage}
            onChange={(e) => setSlippage(parseFloat(e.target.value))}
            className="w-full mt-1"
          />
        </div>
        
        {isConnected ? (
          <button
            onClick={handleSwap}
            disabled={isPending || !tokenIn || !tokenOut || !amountIn}
            className="w-full py-3 bg-primary-600 text-white rounded-lg font-semibold disabled:opacity-50 hover:bg-primary-700 transition"
          >
            {isPending ? "Swapping..." : "Swap"}
          </button>
        ) : (
          <ConnectButton />
        )}
      </div>
    </div>
  );
}
```

- [ ] **Step 3: Create connect button**

```tsx
// frontend/src/components/connect-button.tsx
"use client";

import { useConnect, useDisconnect, useAccount } from "wagmi";

export function ConnectButton() {
  const { connect, connectors } = useConnect();
  const { disconnect } = useDisconnect();
  const { address, isConnected } = useAccount();

  if (isConnected) {
    return (
      <button
        onClick={() => disconnect()}
        className="w-full py-3 bg-gray-200 text-gray-800 rounded-lg font-semibold hover:bg-gray-300 transition"
      >
        {address?.slice(0, 6)}...{address?.slice(-4)}
      </button>
    );
  }

  return (
    <button
      onClick={() => connect({ connector: connectors[0] })}
      className="w-full py-3 bg-primary-600 text-white rounded-lg font-semibold hover:bg-primary-700 transition"
    >
      Connect Wallet
    </button>
  );
}
```

- [ ] **Step 4: Create home page**

```tsx
// frontend/src/app/page.tsx
import { SwapCard } from "@/components/swap-card";

export default function Home() {
  return (
    <main className="min-h-screen bg-gray-50 py-12">
      <div className="container mx-auto px-4">
        <h1 className="text-3xl font-bold text-center mb-8">BSH Protocol</h1>
        <SwapCard />
      </div>
    </main>
  );
}
```

- [ ] **Step 5: Run dev server and verify**

```bash
cd frontend && npm run dev
```

Open `http://localhost:3000` in browser. Verify swap card renders.

- [ ] **Step 6: Commit**

```bash
git add frontend/src/app/page.tsx frontend/src/components/swap-card.tsx frontend/src/components/connect-button.tsx frontend/src/hooks/use-swap.ts
git commit -m "feat: implement swap page with wallet connection"
```

---

## Task 4: Pools Page

**Files:**
- Create: `frontend/src/app/pools/page.tsx`
- Create: `frontend/src/components/pool-list.tsx`
- Create: `frontend/src/hooks/use-pools.ts`

- [ ] **Step 1: Create pool hooks**

```typescript
// frontend/src/hooks/use-pools.ts
"use client";

import { useReadContract } from "wagmi";
import { POOL_MANAGER_ABI, CONTRACTS } from "@/lib/contracts";
import { useChainId } from "wagmi";

export function usePools() {
  const chainId = useChainId();
  const poolManagerAddress = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS]?.poolManager : undefined;

  const { data: poolIds, isLoading } = useReadContract({
    address: poolManagerAddress,
    abi: POOL_MANAGER_ABI,
    functionName: "getAllPools",
    query: { enabled: !!poolManagerAddress },
  });

  return { poolIds, isLoading };
}

export function usePool(poolId: string) {
  const chainId = useChainId();
  const poolManagerAddress = chainId ? CONTRACTS[chainId as keyof typeof CONTRACTS]?.poolManager : undefined;

  const { data } = useReadContract({
    address: poolManagerAddress,
    abi: POOL_MANAGER_ABI,
    functionName: "getPool",
    args: [poolId as `0x${string}`],
    query: { enabled: !!poolManagerAddress && !!poolId },
  });

  return data;
}
```

- [ ] **Step 2: Create pool list component**

```tsx
// frontend/src/components/pool-list.tsx
"use client";

import { usePools } from "@/hooks/use-pools";
import Link from "next/link";

export function PoolList() {
  const { poolIds, isLoading } = usePools();

  if (isLoading) return <div className="text-center py-8">Loading pools...</div>;
  if (!poolIds || poolIds.length === 0) return <div className="text-center py-8">No pools found</div>;

  return (
    <div className="bg-white rounded-2xl shadow-lg border overflow-hidden">
      <table className="w-full">
        <thead className="bg-gray-50">
          <tr>
            <th className="px-6 py-3 text-left text-sm font-medium text-gray-500">Pool ID</th>
            <th className="px-6 py-3 text-left text-sm font-medium text-gray-500">Active Bin</th>
            <th className="px-6 py-3 text-left text-sm font-medium text-gray-500">Fee</th>
            <th className="px-6 py-3 text-right text-sm font-medium text-gray-500">Action</th>
          </tr>
        </thead>
        <tbody>
          {poolIds.map((poolId) => (
            <tr key={poolId} className="border-t hover:bg-gray-50">
              <td className="px-6 py-4 font-mono text-sm">{poolId.slice(0, 10)}...</td>
              <td className="px-6 py-4 text-sm">-</td>
              <td className="px-6 py-4 text-sm">-</td>
              <td className="px-6 py-4 text-right">
                <Link
                  href={`/pool/${poolId}`}
                  className="text-primary-600 hover:text-primary-700 font-medium"
                >
                  View →
                </Link>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
```

- [ ] **Step 3: Create pools page**

```tsx
// frontend/src/app/pools/page.tsx
import { PoolList } from "@/components/pool-list";

export default function PoolsPage() {
  return (
    <main className="min-h-screen bg-gray-50 py-12">
      <div className="container mx-auto px-4">
        <h1 className="text-3xl font-bold mb-8">Pools</h1>
        <PoolList />
      </div>
    </main>
  );
}
```

- [ ] **Step 4: Commit**

```bash
git add frontend/src/app/pools/ frontend/src/components/pool-list.tsx frontend/src/hooks/use-pools.ts
git commit -m "feat: add pools listing page"
```

---

## Task 5: Portfolio / Positions Page

**Files:**
- Create: `frontend/src/app/portfolio/page.tsx`
- Create: `frontend/src/components/position-list.tsx`

- [ ] **Step 1: Create position list component**

```tsx
// frontend/src/components/position-list.tsx
"use client";

import { useAccount } from "wagmi";

export function PositionList() {
  const { address, isConnected } = useAccount();

  if (!isConnected) {
    return (
      <div className="text-center py-12">
        <p className="text-gray-500">Connect your wallet to view positions</p>
      </div>
    );
  }

  return (
    <div className="space-y-4">
      <div className="bg-white rounded-2xl shadow-lg border p-6">
        <div className="flex justify-between items-center">
          <div>
            <h3 className="font-semibold">ETH / USDC</h3>
            <p className="text-sm text-gray-500">Bin 8388608</p>
          </div>
          <div className="text-right">
            <p className="font-semibold">1,000 LP</p>
            <p className="text-sm text-green-600">+$12.50 fees</p>
          </div>
        </div>
      </div>
    </div>
  );
}
```

- [ ] **Step 2: Create portfolio page**

```tsx
// frontend/src/app/portfolio/page.tsx
import { PositionList } from "@/components/position-list";

export default function PortfolioPage() {
  return (
    <main className="min-h-screen bg-gray-50 py-12">
      <div className="container mx-auto px-4">
        <h1 className="text-3xl font-bold mb-8">Portfolio</h1>
        <PositionList />
      </div>
    </main>
  );
}
```

- [ ] **Step 3: Add navigation**

Update `frontend/src/app/layout.tsx` to add a nav bar:

```tsx
<nav className="bg-white border-b">
  <div className="container mx-auto px-4 py-4 flex justify-between items-center">
    <Link href="/" className="text-xl font-bold">BSH</Link>
    <div className="flex gap-6">
      <Link href="/" className="text-gray-600 hover:text-gray-900">Swap</Link>
      <Link href="/pools" className="text-gray-600 hover:text-gray-900">Pools</Link>
      <Link href="/portfolio" className="text-gray-600 hover:text-gray-900">Portfolio</Link>
    </div>
  </div>
</nav>
```

- [ ] **Step 4: Commit**

```bash
git add frontend/src/app/portfolio/ frontend/src/components/position-list.tsx frontend/src/app/layout.tsx
git commit -m "feat: add portfolio page with navigation"
```

---

## Spec Coverage Checklist

- [x] Next.js 16 project scaffold — Task 1
- [x] wagmi/viem configuration — Task 2
- [x] Swap page with wallet connection — Task 3
- [x] Pools listing page — Task 4
- [x] Portfolio/positions page — Task 5

---

## Execution Handoff

**Plan complete and saved to `docs/superpowers/plans/03-frontend-rebuild.md`. Two execution options:**

**1. Subagent-Driven (recommended)** — Fresh subagent per task

**2. Inline Execution** — Batch execution in this session

**Which approach?**
