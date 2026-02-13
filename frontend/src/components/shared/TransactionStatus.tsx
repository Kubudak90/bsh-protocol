import { BLOCK_EXPLORER } from "@/lib/contracts";
import { Badge } from "@/components/ui/badge";

type Status = "pending" | "success" | "error";

interface TransactionStatusProps {
  status: Status;
  hash?: string;
  className?: string;
}

const statusConfig: Record<Status, { label: string; variant: "warning" | "success" | "error" }> = {
  pending: { label: "pending", variant: "warning" },
  success: { label: "confirmed", variant: "success" },
  error: { label: "failed", variant: "error" },
};

export function TransactionStatus({ status, hash, className = "" }: TransactionStatusProps) {
  const { label, variant } = statusConfig[status];

  return (
    <div className={`flex items-center gap-2 ${className}`}>
      <Badge variant={variant}>{label}</Badge>
      {hash && (
        <a
          href={`${BLOCK_EXPLORER}/tx/${hash}`}
          target="_blank"
          rel="noopener noreferrer"
          className="text-xs text-text-muted hover:text-accent transition-colors"
        >
          {hash.slice(0, 6)}...{hash.slice(-4)}
        </a>
      )}
    </div>
  );
}
