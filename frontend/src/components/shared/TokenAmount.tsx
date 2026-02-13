import { formatTokenAmount } from "@/lib/tokens";

interface TokenAmountProps {
  amount: bigint;
  decimals: number;
  symbol: string;
  displayDecimals?: number;
  className?: string;
}

export function TokenAmount({
  amount,
  decimals,
  symbol,
  displayDecimals = 4,
  className = "",
}: TokenAmountProps) {
  return (
    <span className={`font-mono text-text-primary ${className}`}>
      {formatTokenAmount(amount, decimals, displayDecimals)}{" "}
      <span className="text-text-muted">{symbol}</span>
    </span>
  );
}
