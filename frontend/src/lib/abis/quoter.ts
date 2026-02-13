export const quoterAbi = [
  {
    type: "function",
    name: "quoteSwap",
    inputs: [
      {
        name: "key",
        type: "tuple",
        components: [
          { name: "tokenX", type: "address" },
          { name: "tokenY", type: "address" },
          { name: "binStep", type: "uint16" },
          { name: "hook", type: "address" },
        ],
      },
      { name: "swapForY", type: "bool" },
      { name: "amountIn", type: "uint128" },
    ],
    outputs: [
      { name: "amountOut", type: "uint128" },
      { name: "binsCrossed", type: "uint24" },
      { name: "totalFee", type: "uint128" },
    ],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "quoteMint",
    inputs: [
      {
        name: "key",
        type: "tuple",
        components: [
          { name: "tokenX", type: "address" },
          { name: "tokenY", type: "address" },
          { name: "binStep", type: "uint16" },
          { name: "hook", type: "address" },
        ],
      },
      { name: "binIds", type: "uint24[]" },
      { name: "amounts", type: "uint256[]" },
    ],
    outputs: [
      { name: "requiredX", type: "uint128" },
      { name: "requiredY", type: "uint128" },
    ],
    stateMutability: "view",
  },
  {
    type: "function",
    name: "poolManager",
    inputs: [],
    outputs: [{ name: "", type: "address" }],
    stateMutability: "view",
  },
] as const;
