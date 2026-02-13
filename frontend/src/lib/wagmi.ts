import { http, createConfig } from "wagmi";
import { baseSepolia } from "wagmi/chains";
import { getDefaultConfig } from "@rainbow-me/rainbowkit";

export const config = getDefaultConfig({
  appName: "BSH Protocol",
  projectId: process.env.NEXT_PUBLIC_WALLETCONNECT_ID || "bsh-protocol-dev",
  chains: [baseSepolia],
  transports: {
    [baseSepolia.id]: http(
      process.env.NEXT_PUBLIC_RPC_URL ||
        "https://base-sepolia.infura.io/v3/c6f3cb043d5443379a100854997c050a"
    ),
  },
  ssr: true,
});

declare module "wagmi" {
  interface Register {
    config: typeof config;
  }
}
