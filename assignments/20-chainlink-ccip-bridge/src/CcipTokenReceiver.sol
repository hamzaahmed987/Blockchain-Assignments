// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IAny2EVMMessageReceiver, Any2EVMMessage} from "./CcipInterfaces.sol";
import {CcipBridgeToken} from "./CcipBridgeToken.sol";

/// @title CcipTokenReceiver
/// @notice Destination-chain half of the Assignment 20 CCIP bridge. The CCIP
///         router calls {ccipReceive} when a message arrives; the contract
///         verifies the delivery, decodes the final recipient from the
///         message data, and mints the arrived amount of the destination
///         {CcipBridgeToken} to that recipient.
/// @dev Three checks guard every delivery, in order:
///      1. `msg.sender` must be this chain's CCIP router. Nobody else may
///         claim a message arrived.
///      2. The source chain selector must be allowlisted.
///      3. The source sender contract must be allowlisted, so only our own
///         {CcipTokenSender} on that chain can trigger mints here.
///      A fourth guard records every processed messageId, so even a genuine
///      message can never be delivered twice. Together these are what make
///      "mint on arrival" safe: tokens appear here only for tokens that
///      really left the source chain.
contract CcipTokenReceiver is IAny2EVMMessageReceiver {
    /// @notice Emitted when bridged tokens are minted to their recipient.
    event TokensReceived(
        bytes32 indexed messageId, uint64 indexed sourceChainSelector, address indexed recipient, uint256 amount
    );

    /// @notice Emitted when a source chain is allowlisted or removed.
    event SourceChainAllowlisted(uint64 indexed chainSelector, bool allowed);

    /// @notice Emitted when a source sender is allowlisted or removed.
    event SenderAllowlisted(address indexed sender, bool allowed);

    /// @notice `ccipReceive` was called by someone other than the router.
    error CcipTokenReceiver__OnlyRouter();

    /// @notice The message came from a source chain that is not allowlisted.
    error CcipTokenReceiver__SourceChainNotAllowlisted(uint64 chainSelector);

    /// @notice The message came from a sender contract that is not allowlisted.
    error CcipTokenReceiver__SenderNotAllowlisted(address sender);

    /// @notice This messageId was already processed; delivery is once-only.
    error CcipTokenReceiver__MessageAlreadyProcessed(bytes32 messageId);

    /// @notice The caller is not the contract owner.
    error CcipTokenReceiver__NotOwner();

    /// @notice The CCIP router on this (destination) chain: the only caller
    ///         allowed to deliver messages.
    address public immutable router;

    /// @notice The destination-chain token minted on arrival. This contract
    ///         must hold its minter role.
    CcipBridgeToken public immutable token;

    /// @notice Administrator who manages the allowlists.
    address public owner;

    /// @notice Source chain selectors this receiver accepts messages from.
    mapping(uint64 chainSelector => bool allowed) public allowlistedSourceChains;

    /// @notice Source-chain sender contracts accepted per the allowlist.
    mapping(address sender => bool allowed) public allowlistedSenders;

    /// @notice Message ids already processed, for replay protection.
    mapping(bytes32 messageId => bool processed) public processedMessages;

    /// @notice Message id of the most recent delivery, handy for explorers
    ///         and for matching a source transaction to its arrival.
    bytes32 public lastMessageId;

    /// @notice Source chain selector of the most recent delivery.
    uint64 public lastSourceChainSelector;

    /// @notice Recipient of the most recent delivery.
    address public lastRecipient;

    /// @notice Amount of the most recent delivery.
    uint256 public lastAmount;

    /// @notice Deploys the receiver wired to a router and token.
    /// @param routerAddress CCIP router on the destination chain (from the
    ///        Chainlink CCIP documentation for that network).
    /// @param tokenAddress The {CcipBridgeToken} on the destination chain.
    constructor(address routerAddress, address tokenAddress) {
        router = routerAddress;
        token = CcipBridgeToken(tokenAddress);
        owner = msg.sender;
    }

    /// @notice Restricts a function to the owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert CcipTokenReceiver__NotOwner();
        _;
    }

    /// @notice Allows or disallows messages from a source chain.
    /// @param chainSelector CCIP selector of the source chain.
    /// @param allowed True to allowlist, false to remove.
    function setAllowlistedSourceChain(uint64 chainSelector, bool allowed) external onlyOwner {
        allowlistedSourceChains[chainSelector] = allowed;
        emit SourceChainAllowlisted(chainSelector, allowed);
    }

    /// @notice Allows or disallows a source-chain sender contract.
    /// @param sender Address of the sender contract on the source chain.
    /// @param allowed True to allowlist, false to remove.
    function setAllowlistedSender(address sender, bool allowed) external onlyOwner {
        allowlistedSenders[sender] = allowed;
        emit SenderAllowlisted(sender, allowed);
    }

    /// @notice Handles a CCIP delivery from the router: verifies it, then
    ///         mints the arrived amount to the recipient encoded in `data`.
    /// @param message The delivered CCIP message.
    function ccipReceive(Any2EVMMessage calldata message) external override {
        // 1. Only the router may deliver. This single check is what stops
        //    anyone from forging an arrival and minting free tokens.
        if (msg.sender != router) revert CcipTokenReceiver__OnlyRouter();
        // 2. The source chain must be one we configured.
        if (!allowlistedSourceChains[message.sourceChainSelector]) {
            revert CcipTokenReceiver__SourceChainNotAllowlisted(message.sourceChainSelector);
        }
        // 3. The sender contract on that chain must be our own sender.
        address sender = abi.decode(message.sender, (address));
        if (!allowlistedSenders[sender]) {
            revert CcipTokenReceiver__SenderNotAllowlisted(sender);
        }
        // 4. Each message is processed exactly once.
        if (processedMessages[message.messageId]) {
            revert CcipTokenReceiver__MessageAlreadyProcessed(message.messageId);
        }
        processedMessages[message.messageId] = true;

        address recipient = abi.decode(message.data, (address));
        uint256 amount = message.destTokenAmounts[0].amount;

        lastMessageId = message.messageId;
        lastSourceChainSelector = message.sourceChainSelector;
        lastRecipient = recipient;
        lastAmount = amount;

        // Mint the destination-side tokens: the source side burned the same
        // amount when the message was sent, so supply is conserved.
        token.mint(recipient, amount);

        emit TokensReceived(message.messageId, message.sourceChainSelector, recipient, amount);
    }
}
