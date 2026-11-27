// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Shared custom errors for all BSH Protocol contracts.
/// @dev Replacing string-based require() with these reduces gas and improves debugging.
error NotLocked();
error AlreadyLocked();
error ContractPaused();
error NotGovernance();
error ZeroAddress();
error InvalidBaseFee();
error PoolAlreadyInitialized();
error PoolNotInitialized();
error PoolNotFound();
error ZeroAmount();
error ZeroOutput();
error InvalidHookReturn();
error SwapRejectedByHook();
error MintRejectedByHook();
error BurnRejectedByHook();
error DeltaOverrideNotAllowed();
error DeltaOverrideExceeded();
error HookDepthExceeded();
error NothingToSettle();
error NothingToTake();
error TakeExceedsDelta();
error ZeroRecipient();
error TransferFailed();
error ProtocolFeeTooHigh();
error AlreadyPaused();
error NotPaused();
error NoFeesToCollect();
error InvalidArrays();
error Expired();
error EmptyPath();
error PathMismatch();
error InsufficientOutput();
error ExcessiveX();
error ExcessiveY();
error InsufficientX();
error InsufficientY();
error InvalidOp();
error TransferFromFailed();
error HookNotApproved();
error Tier0NoDynamicFee();
error Tier0NoBeforeSwap();
error Tier0NoBeforeMint();
error Tier0NoBeforeBurn();
error Tier0NoReturnDelta();
error Tier1NoBeforeSwap();
error Tier1NoBeforeMint();
error Tier1NoBeforeBurn();
error Tier1NoReturnDelta();
error Tier2NoReturnDelta();
error OrdersPerCrossExceeded();
error EmptyBins();
error EmptyCallbackResult();

// HookRegistry
error ZeroHookAddress();
error InvalidTier();
error HookAlreadyRegistered();
error HookNotRegistered();
error HookAlreadyApproved();
error TimelockNotElapsed();

// BaseHook
error NotPoolManager();

// LimitOrderHook
error LimitOrderZeroAmount();
error TargetBelowPrice();
error TargetAbovePrice();
error NotOrderOwner();
error OrderNotFilled();
error OrderAlreadyClaimed();
error OrderAlreadyFilled();

// OracleHook
error ZeroSeconds();
error NoObservations();

// AutoRebalanceHook
error InvalidRange();
error ZeroThreshold();
error RebalanceNotRegistered();

// Quoter
error QuoterZeroAmount();
error QuoterPoolNotInitialized();

// BinEngine
error BelowMinimumLiquidity();
error ZeroMintAmount();
error LengthMismatch();
error InsufficientLiquidity();
error ZeroAmountIn();

// BinMath
error InvalidBinStep();
error ZeroPrice();
error DivByZero();

// FeeCalculator
error FeeTooHigh();

// PoolKeyLib
error TokensNotSorted();

// FlashAccounting
error DeltaNotZero();

// BinBitmap
error BinNotFound();
