// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice One token movement inside a CCIP message: which token, how much.
/// @dev Mirrors Chainlink's `Client.EVMTokenAmount`. On the sending side the
///      token is the source-chain token the router pulls from the sender
///      contract; on the receiving side it is the destination-chain token
///      the token pool has minted or released for the receiver contract.
struct EVMTokenAmount {
    address token;
    uint256 amount;
}

/// @notice The message a sender contract hands to the CCIP router.
/// @dev Mirrors Chainlink's `Client.EVM2AnyMessage`:
///      - `receiver`: the destination contract, ABI-encoded as bytes because
///        CCIP also delivers to non-EVM chains where addresses differ.
///      - `data`: arbitrary payload for the receiver contract. This
///        assignment encodes the final recipient address in it.
///      - `tokenAmounts`: tokens travelling with the message.
///      - `feeToken`: token used to pay the CCIP fee; the zero address means
///        "pay in the chain's native token" (ETH on Ethereum testnets).
///      - `extraArgs`: delivery options such as the gas limit for the
///        receiver call, encoded with Chainlink's extra-args format.
///        Empty bytes ask the router for its defaults.
struct EVM2AnyMessage {
    bytes receiver;
    bytes data;
    EVMTokenAmount[] tokenAmounts;
    address feeToken;
    bytes extraArgs;
}

/// @notice The message the CCIP router delivers to a receiver contract on
///         the destination chain.
/// @dev Mirrors Chainlink's `Client.Any2EVMMessage`. `sender` is the
///      source-chain sender contract ABI-encoded as bytes, and
///      `destTokenAmounts` describes the tokens that arrived with the
///      message, already minted or released to the receiver contract by the
///      token pool before `ccipReceive` is called.
struct Any2EVMMessage {
    bytes32 messageId;
    uint64 sourceChainSelector;
    bytes sender;
    bytes data;
    EVMTokenAmount[] destTokenAmounts;
}

/// @title IRouterClient
/// @notice The slice of Chainlink's CCIP router interface this assignment
///         uses: quote a fee, then send.
/// @dev On a real network this is Chainlink's deployed router contract for
///      the source chain; its address and every chain selector come from the
///      Chainlink CCIP documentation ("Supported Networks" / CCIP
///      Directory). In the tests, {MockCcipRouter} plays the router's role
///      so the complete flow runs locally in one EVM.
interface IRouterClient {
    /// @notice Quotes the fee for delivering `message` to a destination chain.
    /// @param destinationChainSelector CCIP selector of the destination chain
    ///        (a Chainlink-assigned uint64, not the EVM chain id).
    /// @param message The message to price.
    /// @return fee Fee in the message's fee token, or native token when the
    ///         fee token is the zero address.
    function getFee(uint64 destinationChainSelector, EVM2AnyMessage memory message) external view returns (uint256 fee);

    /// @notice Sends a message (and its tokens) to another chain.
    /// @dev The router pulls the tokens from the caller with `transferFrom`,
    ///      so the caller must approve it first, and it collects the fee
    ///      from `msg.value` when paying in the native token.
    /// @param destinationChainSelector CCIP selector of the destination chain.
    /// @param message The message to deliver.
    /// @return messageId Unique id of the CCIP message, used to track the
    ///         transfer on the CCIP explorer until it lands.
    function ccipSend(uint64 destinationChainSelector, EVM2AnyMessage calldata message)
        external
        payable
        returns (bytes32 messageId);
}

/// @title IAny2EVMMessageReceiver
/// @notice Interface a destination contract implements to receive CCIP
///         messages. The destination chain's router calls `ccipReceive`.
interface IAny2EVMMessageReceiver {
    /// @notice Handles an incoming CCIP message.
    /// @dev Implementations must check that `msg.sender` really is the CCIP
    ///      router, and that the source chain and sender are expected,
    ///      before trusting anything inside `message`.
    /// @param message The delivered message, tokens included.
    function ccipReceive(Any2EVMMessage calldata message) external;
}
