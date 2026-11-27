export const CONTRACTS = {
  [84532]: {
    poolManager: "0xfB52c94A0d06D0273317acAD712382bE1D1C9a27" as `0x${string}`,
    router: "0x077D6e13222BfE0d948F2a996731620e39197A88" as `0x${string}`,
    quoter: "0xC9ED4e38Ae187BA58253Cda59b530305c11dA170" as `0x${string}`,
    bshlpToken: "0x29EfE795Edc54ba23D0aaBFc99963666F0a1dF15" as `0x${string}`,
    positionManager: "0xf47D25109dc564414a7D4211136358Fd9fA6Ebd8" as `0x${string}`,
    hookRegistry: "0x8D56Cdc12e0E60694639e15E4d6721672b5C0222" as `0x${string}`,
    tokenA: "0x9DbDdFd9693656b12f190f71cDccd3a94fFEA482" as `0x${string}`,
    tokenB: "0x86599eeDBB2C33C3D452Ab1Bf0552593C30e3004" as `0x${string}`,
    approvedHook: "0x591d48F76C7c8ff081aC105Ae8A2b612b396F50E" as `0x${string}`,
  },
  [31337]: {
    poolManager: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    router: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    quoter: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    bshlpToken: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    positionManager: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    hookRegistry: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    tokenA: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    tokenB: "0x0000000000000000000000000000000000000000" as `0x${string}`,
    approvedHook: "0x0000000000000000000000000000000000000000" as `0x${string}`,
  },
} as const;

export const POOL_KEY_TYPE = {
  components: [
    { name: "tokenX", type: "address" },
    { name: "tokenY", type: "address" },
    { name: "binStep", type: "uint16" },
    { name: "hook", type: "address" },
  ],
  name: "key",
  type: "tuple",
} as const;

export const POOL_MANAGER_ABI = [
  {
    inputs: [],
    name: "getAllPools",
    outputs: [{ type: "bytes32[]" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ type: "bytes32" }],
    name: "getPool",
    outputs: [
      { name: "activeBinId", type: "uint24" },
      { name: "baseFee", type: "uint24" },
      { name: "protocolFee", type: "uint24" },
      { name: "initialized", type: "bool" },
    ],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ type: "bytes32" }, { type: "uint24" }],
    name: "getBin",
    outputs: [
      { name: "reserveX", type: "uint128" },
      { name: "reserveY", type: "uint128" },
      { name: "totalSupply", type: "uint256" },
    ],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ type: "bytes32" }],
    name: "getPoolKey",
    outputs: [
      { name: "tokenX", type: "address" },
      { name: "tokenY", type: "address" },
      { name: "binStep", type: "uint16" },
      { name: "hook", type: "address" },
    ],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [
      POOL_KEY_TYPE,
      { name: "activeBinId", type: "uint24" },
      { name: "baseFee", type: "uint24" },
    ],
    name: "initialize",
    outputs: [{ name: "poolId", type: "bytes32" }],
    stateMutability: "nonpayable",
    type: "function",
  },
] as const;

export const ROUTER_ABI = [
  {
    inputs: [
      {
        components: [
          { name: "path", type: "tuple[]", components: POOL_KEY_TYPE.components },
          { name: "swapForY", type: "bool[]" },
          { name: "amountIn", type: "uint128" },
          { name: "minAmountOut", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
        name: "params",
        type: "tuple",
      },
    ],
    name: "swap",
    outputs: [{ name: "amountOut", type: "uint128" }],
    stateMutability: "payable",
    type: "function",
  },
  {
    inputs: [
      {
        components: [
          POOL_KEY_TYPE,
          { name: "binIds", type: "uint24[]" },
          { name: "amounts", type: "uint256[]" },
          { name: "maxAmountX", type: "uint128" },
          { name: "maxAmountY", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
        name: "params",
        type: "tuple",
      },
    ],
    name: "addLiquidity",
    outputs: [
      { name: "amountX", type: "uint128" },
      { name: "amountY", type: "uint128" },
    ],
    stateMutability: "payable",
    type: "function",
  },
  {
    inputs: [
      {
        components: [
          POOL_KEY_TYPE,
          { name: "binIds", type: "uint24[]" },
          { name: "amounts", type: "uint256[]" },
          { name: "minAmountX", type: "uint128" },
          { name: "minAmountY", type: "uint128" },
          { name: "deadline", type: "uint256" },
          { name: "hookData", type: "bytes" },
        ],
        name: "params",
        type: "tuple",
      },
    ],
    name: "removeLiquidity",
    outputs: [
      { name: "amountX", type: "uint128" },
      { name: "amountY", type: "uint128" },
    ],
    stateMutability: "nonpayable",
    type: "function",
  },
] as const;

export const QUOTER_ABI = [
  {
    inputs: [POOL_KEY_TYPE, { name: "swapForY", type: "bool" }, { name: "amountIn", type: "uint128" }],
    name: "quoteSwap",
    outputs: [
      { name: "amountOut", type: "uint128" },
      { name: "binsCrossed", type: "uint24" },
      { name: "totalFee", type: "uint128" },
    ],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [POOL_KEY_TYPE, { name: "binIds", type: "uint24[]" }, { name: "amounts", type: "uint256[]" }],
    name: "quoteMint",
    outputs: [
      { name: "requiredX", type: "uint128" },
      { name: "requiredY", type: "uint128" },
    ],
    stateMutability: "view",
    type: "function",
  },
] as const;

export const BSHLP_TOKEN_ABI = [
  {
    inputs: [
      { name: "account", type: "address" },
      { name: "id", type: "uint256" },
    ],
    name: "balanceOf",
    outputs: [{ type: "uint256" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ name: "id", type: "uint256" }],
    name: "totalSupply",
    outputs: [{ type: "uint256" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [
      { name: "account", type: "address" },
      { name: "operator", type: "address" },
    ],
    name: "isApprovedForAll",
    outputs: [{ type: "bool" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [
      { name: "operator", type: "address" },
      { name: "approved", type: "bool" },
    ],
    name: "setApprovalForAll",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [
      { name: "from", type: "address" },
      { name: "to", type: "address" },
      { name: "id", type: "uint256" },
      { name: "amount", type: "uint256" },
      { name: "data", type: "bytes" },
    ],
    name: "safeTransferFrom",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [
      { name: "poolId", type: "bytes32" },
      { name: "binId", type: "uint24" },
    ],
    name: "getTokenId",
    outputs: [{ type: "uint256" }],
    stateMutability: "pure",
    type: "function",
  },
] as const;

export const POSITION_MANAGER_ABI = [
  {
    inputs: [
      POOL_KEY_TYPE,
      { name: "strategy", type: "uint8" },
      { name: "binCount", type: "uint256" },
      { name: "maxAmountX", type: "uint128" },
      { name: "maxAmountY", type: "uint128" },
      { name: "deadline", type: "uint256" },
    ],
    name: "createPosition",
    outputs: [{ name: "positionId", type: "uint256" }],
    stateMutability: "payable",
    type: "function",
  },
  {
    inputs: [
      { name: "positionId", type: "uint256" },
      { name: "newStrategy", type: "uint8" },
      { name: "newBinCount", type: "uint256" },
      { name: "maxAmountX", type: "uint128" },
      { name: "maxAmountY", type: "uint128" },
    ],
    name: "rebalance",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [{ name: "positionId", type: "uint256" }],
    name: "closePosition",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [{ name: "positionId", type: "uint256" }],
    name: "getPosition",
    outputs: [
      {
        components: [
          { name: "poolId", type: "bytes32" },
          { name: "binIds", type: "uint24[]" },
          { name: "amounts", type: "uint256[]" },
          { name: "createdAt", type: "uint256" },
        ],
        name: "position",
        type: "tuple",
      },
    ],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ name: "user", type: "address" }],
    name: "getUserPositions",
    outputs: [{ type: "uint256[]" }],
    stateMutability: "view",
    type: "function",
  },
] as const;

export const HOOK_REGISTRY_ABI = [
  {
    inputs: [
      { name: "hook", type: "address" },
      { name: "tier", type: "uint8" },
    ],
    name: "registerHook",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [{ name: "hook", type: "address" }],
    name: "approveHook",
    outputs: [],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [{ name: "hook", type: "address" }],
    name: "isApproved",
    outputs: [{ type: "bool" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [{ name: "hook", type: "address" }],
    name: "getHookTier",
    outputs: [{ type: "uint8" }],
    stateMutability: "view",
    type: "function",
  },
] as const;

export const ERC20_ABI = [
  {
    inputs: [
      { name: "owner", type: "address" },
      { name: "spender", type: "address" },
    ],
    name: "allowance",
    outputs: [{ type: "uint256" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [
      { name: "spender", type: "address" },
      { name: "amount", type: "uint256" },
    ],
    name: "approve",
    outputs: [{ type: "bool" }],
    stateMutability: "nonpayable",
    type: "function",
  },
  {
    inputs: [{ name: "account", type: "address" }],
    name: "balanceOf",
    outputs: [{ type: "uint256" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [],
    name: "decimals",
    outputs: [{ type: "uint8" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [],
    name: "symbol",
    outputs: [{ type: "string" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [],
    name: "name",
    outputs: [{ type: "string" }],
    stateMutability: "view",
    type: "function",
  },
  {
    inputs: [],
    name: "totalSupply",
    outputs: [{ type: "uint256" }],
    stateMutability: "view",
    type: "function",
  },
] as const;
