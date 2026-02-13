import { create } from "zustand";
import { type Token, TOKENS } from "@/lib/tokens";

interface SwapState {
  tokenIn: Token | null;
  tokenOut: Token | null;
  amountIn: string;
  amountOut: string;
  slippage: number;
  deadline: number; // minutes
  isExactIn: boolean;

  setTokenIn: (token: Token | null) => void;
  setTokenOut: (token: Token | null) => void;
  setAmountIn: (amount: string) => void;
  setAmountOut: (amount: string) => void;
  setSlippage: (slippage: number) => void;
  setDeadline: (deadline: number) => void;
  switchTokens: () => void;
  reset: () => void;
}

export const useSwapStore = create<SwapState>((set) => ({
  tokenIn: TOKENS[0], // BSH
  tokenOut: TOKENS[1], // WETH
  amountIn: "",
  amountOut: "",
  slippage: 0.5,
  deadline: 5,
  isExactIn: true,

  setTokenIn: (token) => set({ tokenIn: token }),
  setTokenOut: (token) => set({ tokenOut: token }),
  setAmountIn: (amount) => set({ amountIn: amount, isExactIn: true }),
  setAmountOut: (amount) => set({ amountOut: amount, isExactIn: false }),
  setSlippage: (slippage) => set({ slippage }),
  setDeadline: (deadline) => set({ deadline }),
  switchTokens: () =>
    set((state) => ({
      tokenIn: state.tokenOut,
      tokenOut: state.tokenIn,
      amountIn: state.amountOut,
      amountOut: state.amountIn,
    })),
  reset: () =>
    set({
      tokenIn: TOKENS[0],
      tokenOut: TOKENS[1],
      amountIn: "",
      amountOut: "",
    }),
}));
