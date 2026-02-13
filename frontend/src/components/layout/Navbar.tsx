"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { ConnectButton } from "@rainbow-me/rainbowkit";

const NAV_ITEMS = [
  { href: "/swap", label: "swap" },
  { href: "/pools", label: "pools" },
  { href: "/positions", label: "positions" },
  { href: "/analytics", label: "analytics" },
  { href: "/portfolio", label: "portfolio" },
];

export function Navbar() {
  const pathname = usePathname();

  return (
    <nav className="flex items-center justify-between px-6 py-4 bg-bg-surface">
      <div className="flex items-center gap-8">
        <Link href="/" className="font-heading text-2xl uppercase tracking-wider text-accent">
          BSH
        </Link>
        <div className="flex items-center gap-1">
          {NAV_ITEMS.map((item) => {
            const isActive = pathname.startsWith(item.href);
            return (
              <Link
                key={item.href}
                href={item.href}
                className={`px-3 py-2 text-xs uppercase tracking-wide rounded-[16px] transition-colors ${
                  isActive
                    ? "bg-bg-card text-accent"
                    : "text-text-secondary hover:text-text-primary hover:bg-bg-card"
                }`}
              >
                {item.label}
              </Link>
            );
          })}
        </div>
      </div>
      <ConnectButton
        showBalance={false}
        chainStatus="icon"
        accountStatus="address"
      />
    </nav>
  );
}
