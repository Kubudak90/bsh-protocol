import { formatPrice } from "@/lib/math";

interface PriceDisplayProps {
  price: number;
  label?: string;
  symbol?: string;
  className?: string;
}

export function PriceDisplay({ price, label = "price", symbol, className = "" }: PriceDisplayProps) {
  return (
    <span className={`font-mono text-xs text-text-muted ${className}`}>
      {"// "}
      {label}: {formatPrice(price)}
      {symbol && ` ${symbol}`}
    </span>
  );
}
