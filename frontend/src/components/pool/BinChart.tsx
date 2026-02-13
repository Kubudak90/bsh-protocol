"use client";

import { binIdToPrice, formatPrice } from "@/lib/math";

interface BinData {
  binId: number;
  reserveX: bigint;
  reserveY: bigint;
}

interface BinChartProps {
  bins: BinData[];
  activeBinId: number;
  binStep: number;
  tokenXSymbol: string;
  tokenYSymbol: string;
}

export function BinChart({ bins, activeBinId, binStep, tokenXSymbol, tokenYSymbol }: BinChartProps) {
  const maxReserve = bins.reduce((max, b) => {
    const total = Number(b.reserveX) + Number(b.reserveY);
    return total > max ? total : max;
  }, 1);

  return (
    <div>
      {/* Vertical bars container */}
      <div className="flex items-end gap-[2px] h-48 mb-2">
        {bins.map((bin) => {
          const xPct = (Number(bin.reserveX) / maxReserve) * 100;
          const yPct = (Number(bin.reserveY) / maxReserve) * 100;
          const isActive = bin.binId === activeBinId;
          const isEmpty = bin.reserveX === 0n && bin.reserveY === 0n;

          return (
            <div
              key={bin.binId}
              className="flex-1 flex flex-col justify-end h-full relative group"
            >
              {/* Tooltip on hover */}
              <div className="absolute bottom-full left-1/2 -translate-x-1/2 mb-1 hidden group-hover:block z-10">
                <div className="bg-bg-elevated text-[9px] font-mono rounded-[8px] px-2 py-1 whitespace-nowrap">
                  <p className="text-accent">{tokenXSymbol}: {xPct.toFixed(1)}%</p>
                  <p className="text-success">{tokenYSymbol}: {yPct.toFixed(1)}%</p>
                </div>
              </div>
              {/* Stacked bars (Y on bottom, X on top) */}
              {!isEmpty && (
                <>
                  <div
                    className={`w-full rounded-t-[3px] transition-all ${
                      isActive ? "bg-accent" : "bg-accent/60"
                    }`}
                    style={{ height: `${xPct}%` }}
                  />
                  <div
                    className={`w-full transition-all ${
                      isActive ? "bg-success" : "bg-success/60"
                    }`}
                    style={{ height: `${yPct}%` }}
                  />
                </>
              )}
              {/* Active bin indicator */}
              {isActive && (
                <div className="absolute -bottom-1 left-1/2 -translate-x-1/2 w-0 h-0 border-l-[4px] border-r-[4px] border-b-[5px] border-l-transparent border-r-transparent border-b-accent" />
              )}
            </div>
          );
        })}
      </div>

      {/* Price labels (X axis) */}
      <div className="flex gap-[2px]">
        {bins.map((bin, i) => {
          const price = binIdToPrice(bin.binId, binStep);
          const isActive = bin.binId === activeBinId;
          // Show label for first, last, active, and every few bins to avoid clutter
          const showLabel = i === 0 || i === bins.length - 1 || isActive || bins.length <= 7;

          return (
            <div key={bin.binId} className="flex-1 text-center">
              {showLabel && (
                <p
                  className={`text-[9px] font-mono truncate ${
                    isActive ? "text-accent font-bold" : "text-text-muted"
                  }`}
                >
                  ${formatPrice(price)}
                </p>
              )}
            </div>
          );
        })}
      </div>

      {/* Legend */}
      <div className="flex gap-4 mt-3 text-[10px] text-text-muted">
        <span className="flex items-center gap-1">
          <span className="w-2 h-2 rounded-full bg-accent/70" /> {tokenXSymbol}
        </span>
        <span className="flex items-center gap-1">
          <span className="w-2 h-2 rounded-full bg-success/70" /> {tokenYSymbol}
        </span>
      </div>
    </div>
  );
}
