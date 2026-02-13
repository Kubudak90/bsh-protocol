import { type InputHTMLAttributes, forwardRef } from "react";

interface InputProps extends InputHTMLAttributes<HTMLInputElement> {
  label?: string;
}

export const Input = forwardRef<HTMLInputElement, InputProps>(
  ({ label, className = "", ...props }, ref) => {
    return (
      <div className="flex flex-col gap-1">
        {label && (
          <label className="text-xs text-text-muted uppercase tracking-wider">
            {label}
          </label>
        )}
        <input
          ref={ref}
          className={`
            w-full bg-bg-card text-text-primary font-mono text-right
            px-4 py-3 rounded-[16px]
            border-b-2 border-transparent
            focus:border-b-accent focus:outline-none
            placeholder:text-text-muted
            transition-colors
            ${className}
          `}
          {...props}
        />
      </div>
    );
  }
);
Input.displayName = "Input";
