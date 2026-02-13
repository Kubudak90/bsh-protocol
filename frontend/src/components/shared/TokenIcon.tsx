interface TokenIconProps {
  symbol: string;
  size?: number;
  className?: string;
}

const COLORS: Record<string, string> = {
  BSH: "#FF6B35",
  WETH: "#627EEA",
  USDC: "#2775CA",
};

export function TokenIcon({ symbol, size = 32, className = "" }: TokenIconProps) {
  const bg = COLORS[symbol] || "#3D3D3D";
  return (
    <div
      className={`flex items-center justify-center rounded-full font-heading text-xs font-bold text-white ${className}`}
      style={{ width: size, height: size, backgroundColor: bg }}
    >
      {symbol.slice(0, 2)}
    </div>
  );
}
