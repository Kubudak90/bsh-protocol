import { type HTMLAttributes, forwardRef } from "react";

interface CardProps extends HTMLAttributes<HTMLDivElement> {
  variant?: "surface" | "card" | "elevated";
}

const bgMap = {
  surface: "bg-bg-surface",
  card: "bg-bg-card",
  elevated: "bg-bg-elevated",
};

export const Card = forwardRef<HTMLDivElement, CardProps>(
  ({ variant = "surface", className = "", children, ...props }, ref) => {
    return (
      <div
        ref={ref}
        className={`rounded-[16px] p-5 ${bgMap[variant]} ${className}`}
        {...props}
      >
        {children}
      </div>
    );
  }
);
Card.displayName = "Card";
