import { http, createConfig } from "wagmi";
import { baseSepolia, hardhat } from "wagmi/chains";

export const chains = [baseSepolia, hardhat] as const;

export const config = createConfig({
  chains,
  transports: {
    [baseSepolia.id]: http("https://sepolia.base.org"),
    [hardhat.id]: http("http://127.0.0.1:8545"),
  },
});
