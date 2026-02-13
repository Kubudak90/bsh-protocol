export const poolManagerAbi = [
  {
    type: "function",
    name: "getPool",
    inputs: [{ name: "poolId", type: "bytes32" }],
    outputs: [
      { name: "activeBinId", type: "uint24" },
      { name: "baseFee", type: "uint24" },
      { name: "protocolFee", type: "uint24" },
      { name: "initialized", type: "bool" },
    ],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "getBin",
    inputs: [
      { name: "poolId", type: "bytes32" },
      { name: "binId", type: "uint24" },
    ],
    outputs: [
      { name: "reserveX", type: "uint128" },
      { name: "reserveY", type: "uint128" },
      { name: "totalSupply", type: "uint256" },
    ],
    stateMutability: "view",
  },
  {
    type: "event",
    name: "PoolInitialized",
    inputs: [
      { name: "poolId", type: "bytes32", indexed: true },
      { name: "tokenX", type: "address", indexed: true },
      { name: "tokenY", type: "address", indexed: true },
      { name: "binStep", type: "uint16", indexed: false },
      { name: "activeBinId", type: "uint24", indexed: false },
      { name: "baseFee", type: "uint24", indexed: false },
      { name: "hook", type: "address", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Swap",
    inputs: [
      { name: "poolId", type: "bytes32", indexed: true },
      { name: "sender", type: "address", indexed: true },
      { name: "swapForY", type: "bool", indexed: false },
      { name: "amountIn", type: "uint128", indexed: false },
      { name: "amountOut", type: "uint128", indexed: false },
      { name: "activeBinId", type: "uint24", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Mint",
    inputs: [
      { name: "poolId", type: "bytes32", indexed: true },
      { name: "sender", type: "address", indexed: true },
      { name: "binIds", type: "uint24[]", indexed: false },
      { name: "amounts", type: "uint256[]", indexed: false },
      { name: "totalX", type: "uint128", indexed: false },
      { name: "totalY", type: "uint128", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Burn",
    inputs: [
      { name: "poolId", type: "bytes32", indexed: true },
      { name: "sender", type: "address", indexed: true },
      { name: "binIds", type: "uint24[]", indexed: false },
      { name: "amounts", type: "uint256[]", indexed: false },
      { name: "totalX", type: "uint128", indexed: false },
      { name: "totalY", type: "uint128", indexed: false },
    ],
  },
] as const;
