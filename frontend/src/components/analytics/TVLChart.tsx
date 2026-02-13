"use client";

interface TVLBarProps {
  label: string;
  reserveX: bigint;
  reserveY: bigint;
  tokenXSymbol: string;
  tokenYSymbol: string;
  maxTotal: bigint;
}

function TVLBar({ label, reserveX, reserveY, tokenXSymbol, tokenYSymbol, maxTotal }: TVLBarProps) {
  const total = reserveX + reserveY;
  const pct = maxTotal > 0n ? Number((total * 100n) / maxTotal) : 0;
  const xPct = total > 0n ? Number((reserveX * 100n) / total) : 50;

  return (
    <div className="space-y-1">
      <div className="flex items-center justify-between text-xs">
        <span className="font-heading uppercase tracking-wider">{label}</span>
        <span className="text-text-muted font-mono">{pct}%</span>
      </div>
      <div className="h-6 bg-bg-card rounded-[8px] overflow-hidden flex">
        <div
          className="h-full bg-accent/60 transition-all"
          style={{ width: `${(xPct * pct) / 100}%` }}
        />
        <div
          className="h-full bg-success/60 transition-all"
          style={{ width: `${((100 - xPct) * pct) / 100}%` }}
        />
      </div>
    </div>
  );
}

interface TVLChartProps {
  pools: {
    label: string;
    reserveX: bigint;
    reserveY: bigint;
    tokenXSymbol: string;
    tokenYSymbol: string;
  }[];
}

export function TVLChart({ pools }: TVLChartProps) {
  const maxTotal = pools.reduce(
    (max, p) => {
      const total = p.reserveX + p.reserveY;
      return total > max ? total : max;
    },
    1n
  );

  return (
    <div className="space-y-4">
      {pools.map((pool) => (
        <TVLBar key={pool.label} {...pool} maxTotal={maxTotal} />
      ))}
      <div className="flex gap-4 text-[10px] text-text-muted">
        <span className="flex items-center gap-1">
          <span className="w-2 h-2 rounded-full bg-accent/60" /> token_x
        </span>
        <span className="flex items-center gap-1">
          <span className="w-2 h-2 rounded-full bg-success/60" /> token_y
        </span>
      </div>
    </div>
  );
}
