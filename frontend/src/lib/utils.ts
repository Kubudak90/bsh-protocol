import { type ClassValue, clsx } from "clsx";
import { twMerge } from "tailwind-merge";

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}

export function formatAmount(value: bigint, decimals: number = 18): string {
  const str = value.toString().padStart(decimals + 1, "0");
  const intPart = str.slice(0, -decimals) || "0";
  const fracPart = str.slice(-decimals).replace(/0+$/, "");
  return fracPart ? `${intPart}.${fracPart.slice(0, 6)}` : intPart;
}

export function parseAmount(value: string, decimals: number = 18): bigint {
  const [intPart, fracPart = ""] = value.split(".");
  const padded = fracPart.padEnd(decimals, "0").slice(0, decimals);
  return BigInt(intPart + padded);
}
