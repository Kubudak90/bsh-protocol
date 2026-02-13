import { type Address } from "viem";
import { addresses } from "./contracts";

export interface Token {
  address: Address;
  symbol: string;
  name: string;
  decimals: number;
}

export const TOKENS: Token[] = [
  {
    address: addresses.bsh,
    symbol: "BSH",
    name: "BSH Token",
    decimals: 18,
  },
  {
    address: addresses.weth,
    symbol: "WETH",
    name: "Wrapped Ether",
    decimals: 18,
  },
  {
    address: addresses.usdc,
    symbol: "USDC",
    name: "USD Coin",
    decimals: 6,
  },
];

export function getToken(address: Address): Token | undefined {
  return TOKENS.find(
    (t) => t.address.toLowerCase() === address.toLowerCase()
  );
}

export function formatTokenAmount(
  amount: bigint,
  decimals: number,
  displayDecimals = 4
): string {
  const divisor = 10n ** BigInt(decimals);
  const whole = amount / divisor;
  const fractional = amount % divisor;

  if (fractional === 0n) return whole.toLocaleString();

  const fracStr = fractional.toString().padStart(decimals, "0");
  const trimmed = fracStr.slice(0, displayDecimals);
  return `${whole.toLocaleString()}.${trimmed}`;
}

export interface PoolConfig {
  tokenX: Address;
  tokenY: Address;
  binStep: number;
  label: string;
}

// Pools sorted by tokenX < tokenY (on-chain ordering)
// BSH (0x4610) < USDC (0xab79) < WETH (0xBEf8)
export const POOLS: PoolConfig[] = [
  {
    tokenX: addresses.usdc,
    tokenY: addresses.weth,
    binStep: 10,
    label: "WETH / USDC",
  },
  {
    tokenX: addresses.bsh,
    tokenY: addresses.weth,
    binStep: 20,
    label: "BSH / WETH",
  },
  {
    tokenX: addresses.bsh,
    tokenY: addresses.usdc,
    binStep: 15,
    label: "BSH / USDC",
  },
];
