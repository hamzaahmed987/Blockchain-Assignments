// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IRouterClient, EVM2AnyMessage, EVMTokenAmount} from "./CcipInterfaces.sol";
import {CcipBridgeToken} from "./CcipBridgeToken.sol";

/// @title CcipTokenSender
/// @notice Source-chain half of the Assignment 20 CCIP bridge. A user
///         approves this contract for some {CcipBridgeToken}, calls
///         {sendTokens} with the destination chain selector, the receiver
///         contract on that chain and the amount, and attaches enough native
///         token to cover the CCIP fee. The contract builds the CCIP
///         message, approves the router to pull the tokens, pays the fee,
///         and emits the messageId that tracks the transfer.
/// @dev The final recipient on the destination chain is the caller: their
///      address travels inside the message `data`, and the receiver contract
///      mints the arrived tokens to it. Destination chains are allowlisted
///      by the owner so tokens can never be sent somewhere the receiver side
///      has not been deployed and configured.
contract CcipTokenSender {
    /// @notice Emitted when tokens enter the bridge. `messageId` is the id
    ///         to paste into the CCIP explorer to follow the transfer.
    event TokensSent(
        bytes32 indexed messageId,
        uint64 indexed destinationChainSelector,
        address receiver,
        address recipient,
        uint256 amount,
        uint256 fee
    );

    /// @notice Emitted when a destination chain is allowlisted or removed.
    event DestinationChainAllowlisted(uint64 indexed chainSelector, bool allowed);

    /// @notice Emitted when stuck native token is withdrawn by the owner.
    event NativeWithdrawn(address indexed to, uint256 amount);

    /// @notice The destination chain is not allowlisted.
    error CcipTokenSender__DestinationChainNotAllowlisted(uint64 chainSelector);

    /// @notice The attached native token does not cover the CCIP fee.
    error CcipTokenSender__InsufficientFee(uint256 required, uint256 provided);

    /// @notice A zero amount was passed.
    error CcipTokenSender__ZeroAmount();

    /// @notice A zero receiver address was passed.
    error CcipTokenSender__ZeroReceiver();

    /// @notice A token or native transfer failed.
    error CcipTokenSender__TransferFailed();

    /// @notice The caller is not the contract owner.
    error CcipTokenSender__NotOwner();

    /// @notice The CCIP router on this (source) chain.
    IRouterClient public immutable router;

    /// @notice The token being bridged.
    CcipBridgeToken public immutable token;

    /// @notice Administrator who manages the destination allowlist.
    address public owner;

    /// @notice Destination chain selectors this sender may send to.
    mapping(uint64 chainSelector => bool allowed) public allowlistedDestinationChains;

    /// @notice Deploys the sender wired to a router and token.
    /// @param routerAddress CCIP router on the source chain (from the
    ///        Chainlink CCIP documentation for that network).
    /// @param tokenAddress The {CcipBridgeToken} on the source chain.
    constructor(address routerAddress, address tokenAddress) {
        router = IRouterClient(routerAddress);
        token = CcipBridgeToken(tokenAddress);
        owner = msg.sender;
    }

    /// @notice Restricts a function to the owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert CcipTokenSender__NotOwner();
        _;
    }

    /// @notice Allows or disallows sending to a destination chain.
    /// @param chainSelector CCIP selector of the destination chain.
    /// @param allowed True to allowlist, false to remove.
    function setAllowlistedDestinationChain(uint64 chainSelector, bool allowed) external onlyOwner {
        allowlistedDestinationChains[chainSelector] = allowed;
        emit DestinationChainAllowlisted(chainSelector, allowed);
    }

    /// @notice Quotes the CCIP fee for a transfer, so callers know how much
    ///         native token to attach to {sendTokens}.
    /// @param destinationChainSelector CCIP selector of the destination chain.
    /// @param receiver Receiver contract on the destination chain.
    /// @param amount Tokens to bridge, in 18-decimal base units.
    /// @return fee Fee in native token.
    function getFee(uint64 destinationChainSelector, address receiver, uint256 amount)
        external
        view
        returns (uint256 fee)
    {
        EVM2AnyMessage memory message = _buildMessage(receiver, msg.sender, amount);
        return router.getFee(destinationChainSelector, message);
    }

    /// @notice Bridges `amount` tokens to the caller on the destination chain.
    /// @dev Steps: check the destination is allowlisted, pull the tokens
    ///      from the caller, build the message with the caller encoded as
    ///      the destination recipient, quote the fee, approve the router to
    ///      pull the tokens out of this contract, then call `ccipSend`
    ///      paying exactly the fee and refunding any excess native token.
    /// @param destinationChainSelector CCIP selector of the destination chain.
    /// @param receiver Receiver contract on the destination chain.
    /// @param amount Tokens to bridge, in 18-decimal base units.
    /// @return messageId The CCIP message id tracking this transfer.
    function sendTokens(uint64 destinationChainSelector, address receiver, uint256 amount)
        external
        payable
        returns (bytes32 messageId)
    {
        if (!allowlistedDestinationChains[destinationChainSelector]) {
            revert CcipTokenSender__DestinationChainNotAllowlisted(destinationChainSelector);
        }
        if (amount == 0) revert CcipTokenSender__ZeroAmount();
        if (receiver == address(0)) revert CcipTokenSender__ZeroReceiver();

        // Pull the tokens in first: the router will pull them from here.
        bool pulled = token.transferFrom(msg.sender, address(this), amount);
        if (!pulled) revert CcipTokenSender__TransferFailed();

        EVM2AnyMessage memory message = _buildMessage(receiver, msg.sender, amount);
        uint256 fee = router.getFee(destinationChainSelector, message);
        if (msg.value < fee) revert CcipTokenSender__InsufficientFee(fee, msg.value);

        bool approved = token.approve(address(router), amount);
        if (!approved) revert CcipTokenSender__TransferFailed();

        messageId = router.ccipSend{value: fee}(destinationChainSelector, message);

        // Refund whatever native token the caller attached above the fee.
        uint256 excess = msg.value - fee;
        if (excess > 0) {
            (bool refunded,) = payable(msg.sender).call{value: excess}("");
            if (!refunded) revert CcipTokenSender__TransferFailed();
        }

        emit TokensSent(messageId, destinationChainSelector, receiver, msg.sender, amount, fee);
    }

    /// @notice Withdraws native token stuck in this contract (for example
    ///         fees someone sent here directly) to the owner.
    /// @param to Account receiving the withdrawn native token.
    function withdrawNative(address payable to) external onlyOwner {
        uint256 balance = address(this).balance;
        (bool success,) = to.call{value: balance}("");
        if (!success) revert CcipTokenSender__TransferFailed();
        emit NativeWithdrawn(to, balance);
    }

    /// @notice Accepts native token, e.g. fee refunds from the router.
    receive() external payable {}

    /// @dev Builds the CCIP message: receiver contract encoded as bytes, the
    ///      final recipient encoded in `data`, one token amount, fee paid in
    ///      the native token (zero fee-token address), default extra args.
    function _buildMessage(address receiver, address recipient, uint256 amount)
        internal
        view
        returns (EVM2AnyMessage memory)
    {
        EVMTokenAmount[] memory tokenAmounts = new EVMTokenAmount[](1);
        tokenAmounts[0] = EVMTokenAmount({token: address(token), amount: amount});
        return EVM2AnyMessage({
            receiver: abi.encode(receiver),
            data: abi.encode(recipient),
            tokenAmounts: tokenAmounts,
            feeToken: address(0),
            extraArgs: ""
        });
    }
}
