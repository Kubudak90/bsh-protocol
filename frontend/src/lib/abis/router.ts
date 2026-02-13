export const routerAbi = [
  {
    type: "function",
    name: "swap",
    inputs: [
      {
        name: "params",
        type: "tuple",
        components: [
          {
            name: "path",
            type: "tuple[]",
            components: [
              { name: "tokenX", type: "address" },
              { name: "tokenY", type: "address" },
              { name: "binStep", type: "uint16" },
              { name: "hook", type: "address" },
            ],
          },
          { name: "swapForY", type: "bool[]" },
          { name: "amountIn", type: "uint128" },
          { name: "minAmountOut", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
      },
    ],
    outputs: [{ name: "amountOut", type: "uint128" }],
    stateMutability: "payable",
  },
  {
    type: "function",
    name: "addLiquidity",
    inputs: [
      {
        name: "params",
        type: "tuple",
        components: [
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
          { name: "maxAmountX", type: "uint128" },
          { name: "maxAmountY", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
      },
    ],
    outputs: [
      { name: "amountX", type: "uint128" },
      { name: "amountY", type: "uint128" },
    ],
    stateMutability: "nonpayable",
  },
  {
    type: "function",
    name: "removeLiquidity",
    inputs: [
      {
        name: "params",
        type: "tuple",
        components: [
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
          { name: "minAmountX", type: "uint128" },
          { name: "minAmountY", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
      },
    ],
    outputs: [
      { name: "amountX", type: "uint128" },
      { name: "amountY", type: "uint128" },
    ],
    stateMutability: "nonpayable",
  },
  {
    type: "function",
    name: "poolManager",
    inputs: [],
    outputs: [{ name: "", type: "address" }],
    stateMutability: "view",
  },
  {
    type: "event",
    name: "SwapExecuted",
    inputs: [
      { name: "sender", type: "address", indexed: true },
      { name: "amountIn", type: "uint128", indexed: false },
      { name: "amountOut", type: "uint128", indexed: false },
    ],
  },
  {
    type: "event",
    name: "LiquidityAdded",
    inputs: [
      { name: "sender", type: "address", indexed: true },
      { name: "poolId", type: "bytes32", indexed: true },
      { name: "amountX", type: "uint128", indexed: false },
      { name: "amountY", type: "uint128", indexed: false },
    ],
  },
  {
    type: "event",
    name: "LiquidityRemoved",
    inputs: [
      { name: "sender", type: "address", indexed: true },
      { name: "poolId", type: "bytes32", indexed: true },
      { name: "amountX", type: "uint128", indexed: false },
      { name: "amountY", type: "uint128", indexed: false },
    ],
  },
] as const;
