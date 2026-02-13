import { BIN_OFFSET } from "./contracts";

/**
 * Convert a bin ID + binStep to a human-readable price.
 * price = (1 + binStep / 10000) ^ (binId - OFFSET)
 */
export function binIdToPrice(binId: number, binStep: number): number {
  const base = 1 + binStep / 10000;
  return Math.pow(base, binId - BIN_OFFSET);
}

/**
 * Convert a price to the nearest bin ID.
 * binId = OFFSET + log(price) / log(1 + binStep / 10000)
 */
export function priceToBinId(price: number, binStep: number): number {
  if (price <= 0) return BIN_OFFSET;
  const base = 1 + binStep / 10000;
  return Math.round(BIN_OFFSET + Math.log(price) / Math.log(base));
}

/**
 * Format a price with appropriate decimal places.
 */
export function formatPrice(price: number, decimals = 6): string {
  if (price >= 1000) return price.toLocaleString(undefined, { maximumFractionDigits: 2 });
  if (price >= 1) return price.toFixed(Math.min(decimals, 4));
  // For very small prices, use more decimals
  return price.toPrecision(4);
}

/**
 * Compute pool ID from PoolKey (keccak256 of abi.encode(tokenX, tokenY, binStep, hook)).
 * Uses viem's keccak256 + encodeAbiParameters.
 */
export function computePoolId(
  tokenX: `0x${string}`,
  tokenY: `0x${string}`,
  binStep: number,
  hook: `0x${string}`
): `0x${string}` {
  // Lazy import to avoid SSR issues
  const { keccak256, encodeAbiParameters } = require("viem") as typeof import("viem");
  return keccak256(
    encodeAbiParameters(
      [
        { type: "address" },
        { type: "address" },
        { type: "uint16" },
        { type: "address" },
      ],
      [tokenX, tokenY, binStep, hook]
    )
  );
}

/**
 * Format a BigInt with commas and decimal places.
 */
export function formatBigInt(value: bigint, decimals: number, displayDecimals = 2): string {
  const divisor = 10n ** BigInt(decimals);
  const whole = value / divisor;
  const frac = value % divisor;
  const fracStr = frac.toString().padStart(decimals, "0").slice(0, displayDecimals);
  return `${whole.toLocaleString()}.${fracStr}`;
}
