"use client";

import { Slider } from "@/components/ui/slider";
import { binIdToPrice, formatPrice } from "@/lib/math";

interface BinData {
  binId: number;
  reserveX: bigint;
  reserveY: bigint;
}

interface RangeSelectorProps {
  activeBinId: number;
  binStep: number;
  spread: number;
  onSpreadChange: (spread: number) => void;
  bins: BinData[];
  tokenXSymbol: string;
  tokenYSymbol: string;
}

const PRESETS = [
  { label: "narrow", value: 2 },
  { label: "medium", value: 5 },
  { label: "wide", value: 10 },
];

export function RangeSelector({
  activeBinId,
  binStep,
  spread,
  onSpreadChange,
  bins,
  tokenXSymbol,
  tokenYSymbol,
}: RangeSelectorProps) {
  const lowerBin = activeBinId - spread;
  const upperBin = activeBinId + spread;
  const activePrice = binIdToPrice(activeBinId, binStep);
  const lowerPrice = binIdToPrice(lowerBin, binStep);
  const upperPrice = binIdToPrice(upperBin, binStep);
  const totalBins = spread * 2 + 1;

  // Compute max reserve for scaling
  const maxReserve = bins.reduce((max, b) => {
    const total = Number(b.reserveX) + Number(b.reserveY);
    return total > max ? total : max;
  }, 1);

  return (
    <div className="space-y-4">
      {/* Presets */}
      <div className="flex gap-2">
        {PRESETS.map((p) => (
          <button
            key={p.value}
            onClick={() => onSpreadChange(p.value)}
            className={`px-3 py-1.5 text-xs rounded-[16px] uppercase tracking-wider transition-colors ${
              spread === p.value
                ? "bg-accent text-bg-base"
                : "bg-bg-card text-text-secondary hover:text-text-primary"
            }`}
          >
            {p.label}
          </button>
        ))}
      </div>

      <Slider
        value={spread}
        onChange={onSpreadChange}
        min={1}
        max={20}
        label="spread"
        showValue={false}
      />

      {/* Bin Chart — vertical bars showing existing liquidity + selected range */}
      {bins.length > 0 && (
        <div className="bg-bg-card rounded-[16px] p-3">
          {/* Legend */}
          <div className="flex items-center justify-between mb-2">
            <div className="flex gap-3 text-[10px] text-text-muted">
              <span className="flex items-center gap-1">
                <span className="w-2 h-2 rounded-full bg-accent/70" /> {tokenXSymbol}
              </span>
              <span className="flex items-center gap-1">
                <span className="w-2 h-2 rounded-full bg-success/70" /> {tokenYSymbol}
              </span>
            </div>
            <span className="text-[10px] text-text-muted">
              {totalBins} bins selected
            </span>
          </div>

          {/* Vertical bars */}
          <div className="flex items-end gap-[2px] h-32">
            {bins.map((bin) => {
              const xPct = (Number(bin.reserveX) / maxReserve) * 100;
              const yPct = (Number(bin.reserveY) / maxReserve) * 100;
              const isActive = bin.binId === activeBinId;
              const isInRange = bin.binId >= lowerBin && bin.binId <= upperBin;
              const isEmpty = bin.reserveX === 0n && bin.reserveY === 0n;

              return (
                <div
                  key={bin.binId}
                  className="flex-1 flex flex-col justify-end h-full relative group"
                >
                  {/* Hover tooltip */}
                  <div className="absolute bottom-full left-1/2 -translate-x-1/2 mb-1 hidden group-hover:block z-10">
                    <div className="bg-bg-elevated text-[9px] font-mono rounded-[8px] px-2 py-1 whitespace-nowrap">
                      <p className="text-text-secondary">${formatPrice(binIdToPrice(bin.binId, binStep))}</p>
                      <p className="text-accent">{tokenXSymbol}: {xPct.toFixed(1)}%</p>
                      <p className="text-success">{tokenYSymbol}: {yPct.toFixed(1)}%</p>
                    </div>
                  </div>

                  {/* Stacked bars */}
                  {!isEmpty ? (
                    <>
                      <div
                        className={`w-full rounded-t-[2px] transition-all ${
                          isInRange
                            ? isActive ? "bg-accent" : "bg-accent/70"
                            : "bg-accent/25"
                        }`}
                        style={{ height: `${xPct}%` }}
                      />
                      <div
                        className={`w-full transition-all ${
                          isInRange
                            ? isActive ? "bg-success" : "bg-success/70"
                            : "bg-success/25"
                        }`}
                        style={{ height: `${yPct}%` }}
                      />
                    </>
                  ) : (
                    /* Show a thin bar for empty bins in range to indicate selection */
                    isInRange && (
                      <div className="w-full h-[2px] bg-accent/30 rounded-full" />
                    )
                  )}

                  {/* Active bin marker */}
                  {isActive && (
                    <div className="absolute -bottom-1 left-1/2 -translate-x-1/2 w-0 h-0 border-l-[3px] border-r-[3px] border-b-[4px] border-l-transparent border-r-transparent border-b-accent" />
                  )}
                </div>
              );
            })}
          </div>

          {/* Price axis */}
          <div className="flex gap-[2px] mt-1">
            {bins.map((bin, i) => {
              const price = binIdToPrice(bin.binId, binStep);
              const isActive = bin.binId === activeBinId;
              const showLabel = i === 0 || i === bins.length - 1 || isActive;

              return (
                <div key={bin.binId} className="flex-1 text-center">
                  {showLabel && (
                    <p
                      className={`text-[8px] font-mono truncate ${
                        isActive ? "text-accent" : "text-text-muted"
                      }`}
                    >
                      ${formatPrice(price)}
                    </p>
                  )}
                </div>
              );
            })}
          </div>
        </div>
      )}

      {/* Price range summary */}
      <div className="grid grid-cols-3 gap-2 text-xs font-mono">
        <div className="bg-bg-card rounded-[16px] p-3">
          <p className="text-text-muted mb-1">lower_price</p>
          <p className="text-text-primary text-sm">${formatPrice(lowerPrice)}</p>
        </div>
        <div className="bg-bg-card rounded-[16px] p-3 text-center">
          <p className="text-text-muted mb-1">current_price</p>
          <p className="text-accent text-sm">${formatPrice(activePrice)}</p>
          <p className="text-text-muted mt-1">{totalBins} bins</p>
        </div>
        <div className="bg-bg-card rounded-[16px] p-3 text-right">
          <p className="text-text-muted mb-1">upper_price</p>
          <p className="text-text-primary text-sm">${formatPrice(upperPrice)}</p>
        </div>
      </div>
    </div>
  );
}
