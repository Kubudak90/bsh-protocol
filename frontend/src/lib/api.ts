const ROUTER_API_BASE = process.env.NEXT_PUBLIC_ROUTER_API_URL || "http://localhost:3001";

export interface RouteHop {
  pool_id: string;
  token_in: string;
  token_out: string;
  amount_in: string;
  amount_out: string;
}

export interface QuoteRoute {
  hops: RouteHop[];
  amount_out: string;
  gas_estimate: string;
  price_impact: number;
}

export interface QuoteResponse {
  routes: QuoteRoute[];
  best_amount_out: string;
  total_gas: string;
}

export async function fetchQuote(
  tokenIn: string,
  tokenOut: string,
  amountIn: string,
  slippage = 0.5
): Promise<QuoteResponse | null> {
  try {
    const params = new URLSearchParams({
      token_in: tokenIn,
      token_out: tokenOut,
      amount_in: amountIn,
      slippage: slippage.toString(),
    });
    const res = await fetch(`${ROUTER_API_BASE}/v1/quote?${params}`);
    if (!res.ok) return null;
    return res.json();
  } catch {
    return null;
  }
}

export async function checkRouterHealth(): Promise<boolean> {
  try {
    const res = await fetch(`${ROUTER_API_BASE}/health`);
    return res.ok;
  } catch {
    return false;
  }
}
