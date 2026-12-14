// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {
    IRouterClient,
    IAny2EVMMessageReceiver,
    EVM2AnyMessage,
    Any2EVMMessage,
    EVMTokenAmount
} from "./CcipInterfaces.sol";
import {CcipBridgeToken} from "./CcipBridgeToken.sol";

/// @title MockCcipRouter
/// @notice A local stand-in for Chainlink's CCIP router that lets the whole
///         bridge flow run inside one EVM in tests: it collects the fee,
///         pulls the tokens from the sender contract and burns them (the
///         source-chain half of burn-and-mint bridging), then immediately
///         delivers the message to a configured receiver contract, which
///         mints the destination-side tokens.
/// @dev On live networks Chainlink's router, token pools and off-chain
///      network do this work across two real chains, and delivery takes
///      minutes rather than happening inside the sending transaction. The
///      contracts under test cannot tell the difference: the sender speaks
///      `IRouterClient`, the receiver answers `ccipReceive`, and the
///      messageId returned here plays the same tracking role as a real one.
contract MockCcipRouter is IRouterClient {
    /// @notice Emitted when a message is accepted and delivered.
    event MessageDelivered(
        bytes32 indexed messageId, uint64 indexed destinationChainSelector, address indexed sender, uint256 fee
    );

    /// @notice Emitted when collected fees are withdrawn by the owner.
    event FeesWithdrawn(address indexed to, uint256 amount);

    /// @notice The attached native token does not cover the fee.
    error MockCcipRouter__InsufficientFee(uint256 required, uint256 provided);

    /// @notice No destination receiver has been configured for delivery.
    error MockCcipRouter__NoDestinationReceiver();

    /// @notice A transfer failed.
    error MockCcipRouter__TransferFailed();

    /// @notice The caller is not the router owner.
    error MockCcipRouter__NotOwner();

    /// @notice Administrator of this mock router.
    address public owner;

    /// @notice Flat fee charged per message, in native token.
    uint256 public fee;

    /// @notice Selector this mock reports as the source chain on delivery.
    /// @dev In tests this is a small stand-in value; on live networks the
    ///      real selector comes from the Chainlink CCIP documentation.
    uint64 public sourceChainSelector;

    /// @notice Receiver contract messages are delivered to. In a two-chain
    ///         deployment the message's encoded receiver address names this
    ///         contract on the destination chain; locally the mock is told
    ///         directly where to deliver.
    address public destinationReceiver;

    /// @notice Number of messages sent through this router; part of every
    ///         messageId so ids are unique and deterministic in tests.
    uint256 public messageNonce;

    /// @notice Deploys the mock router.
    /// @param initialFee Flat fee per message, in native token (wei).
    /// @param initialSourceChainSelector Selector reported as the source.
    constructor(uint256 initialFee, uint64 initialSourceChainSelector) {
        owner = msg.sender;
        fee = initialFee;
        sourceChainSelector = initialSourceChainSelector;
    }

    /// @notice Restricts a function to the owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert MockCcipRouter__NotOwner();
        _;
    }

    /// @notice Sets the flat per-message fee.
    /// @param newFee Fee in native token (wei).
    function setFee(uint256 newFee) external onlyOwner {
        fee = newFee;
    }

    /// @notice Sets the selector reported as the source chain on delivery.
    /// @param newSelector Selector value to report.
    function setSourceChainSelector(uint64 newSelector) external onlyOwner {
        sourceChainSelector = newSelector;
    }

    /// @notice Sets the receiver contract deliveries go to.
    /// @param receiver Address of the {CcipTokenReceiver}.
    function setDestinationReceiver(address receiver) external onlyOwner {
        destinationReceiver = receiver;
    }

    /// @notice Quotes the flat fee, whatever the message.
    /// @return The fee in native token.
    function getFee(uint64, EVM2AnyMessage memory) external view override returns (uint256) {
        return fee;
    }

    /// @notice Accepts a message, burns its tokens on this side, and delivers
    ///         it to the configured receiver, which mints on the other side.
    /// @param destinationChainSelector Destination selector chosen by the sender.
    /// @param message The message built by the sender contract.
    /// @return messageId Deterministic id: hash of chain, destination, sender
    ///         contract and a nonce, so every message is unique.
    function ccipSend(uint64 destinationChainSelector, EVM2AnyMessage calldata message)
        external
        payable
        override
        returns (bytes32 messageId)
    {
        if (msg.value < fee) revert MockCcipRouter__InsufficientFee(fee, msg.value);
        if (destinationReceiver == address(0)) revert MockCcipRouter__NoDestinationReceiver();

        messageNonce += 1;
        messageId = keccak256(abi.encode(block.chainid, destinationChainSelector, msg.sender, messageNonce));

        // Source side of burn-and-mint: pull the tokens from the sender
        // contract (it approved this router) and burn them. This router
        // must hold the token's burner role, as a token pool would.
        EVMTokenAmount[] memory destTokenAmounts = new EVMTokenAmount[](message.tokenAmounts.length);
        for (uint256 i = 0; i < message.tokenAmounts.length; i++) {
            CcipBridgeToken token = CcipBridgeToken(message.tokenAmounts[i].token);
            bool pulled = token.transferFrom(msg.sender, address(this), message.tokenAmounts[i].amount);
            if (!pulled) revert MockCcipRouter__TransferFailed();
            token.burn(address(this), message.tokenAmounts[i].amount);
            destTokenAmounts[i] = message.tokenAmounts[i];
        }

        // Destination side: deliver to the receiver contract exactly as the
        // destination chain's router would, with the sender contract and
        // source selector stamped on the message.
        Any2EVMMessage memory delivered = Any2EVMMessage({
            messageId: messageId,
            sourceChainSelector: sourceChainSelector,
            sender: abi.encode(msg.sender),
            data: message.data,
            destTokenAmounts: destTokenAmounts
        });
        IAny2EVMMessageReceiver(destinationReceiver).ccipReceive(delivered);

        emit MessageDelivered(messageId, destinationChainSelector, msg.sender, fee);
    }

    /// @notice Withdraws collected fees to the owner.
    /// @param to Account receiving the fees.
    function withdrawFees(address payable to) external onlyOwner {
        uint256 balance = address(this).balance;
        (bool success,) = to.call{value: balance}("");
        if (!success) revert MockCcipRouter__TransferFailed();
        emit FeesWithdrawn(to, balance);
    }

    /// @notice Accepts native token fee payments.
    receive() external payable {}
}
