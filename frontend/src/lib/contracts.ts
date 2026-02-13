import { type Address } from "viem";

export const CHAIN_ID = 84532; // Base Sepolia

export const addresses = {
  poolManager: "0x11A42EE340c0fE05B3aaD1BA9f72e3c184900724" as Address,
  router: "0x9470C9a0D5ee2F4e8c79465e512eCdA07607621c" as Address,
  quoter: "0xD0e331DE4391f170D875b61DA6d9B3cd540e4167" as Address,
  weth: "0xBEf8AFa7f7812C00DA455462F8b8b2ECaD217063" as Address,
  usdc: "0xab79Daf1cBe100BA5431D057d3fBDaE774f80Cf0" as Address,
  bsh: "0x4610fbC350357aF132aC92Ce3718Ea3bD58f0385" as Address,
} as const;

export const BLOCK_EXPLORER = "https://sepolia.basescan.org";

export const BIN_OFFSET = 8_388_608; // 2^23 — price = 1.0 at this bin
