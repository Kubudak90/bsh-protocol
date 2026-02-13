type BadgeVariant = "default" | "success" | "error" | "warning" | "accent";

interface BadgeProps {
  variant?: BadgeVariant;
  children: React.ReactNode;
  className?: string;
}

const variantStyles: Record<BadgeVariant, string> = {
  default: "bg-bg-elevated text-text-secondary",
  success: "bg-success/20 text-success",
  error: "bg-error/20 text-error",
  warning: "bg-warning/20 text-warning",
  accent: "bg-accent/20 text-accent",
};

export function Badge({ variant = "default", children, className = "" }: BadgeProps) {
  return (
    <span
      className={`
        inline-flex items-center px-2.5 py-0.5
        text-xs font-mono uppercase tracking-wider
        rounded-[16px]
        ${variantStyles[variant]}
        ${className}
      `}
    >
      {children}
    </span>
  );
}
