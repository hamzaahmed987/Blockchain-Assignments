// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CustomBridgeToken} from "./CustomBridgeToken.sol";

/// @title SourceBridge
/// @notice Source-chain half of the Assignment 21 custom bridge. A user
///         calls {bridgeTokens}; their tokens are burned, a unique
///         transferId is derived, the transfer is recorded, and an event is
///         emitted carrying everything the off-chain relayer needs to
///         complete the transfer on the destination chain.
/// @dev The transferId is a hash of every fact that defines the transfer:
///
///          keccak256(abi.encode(sourceChainId, destinationChainId,
///                               sender, recipient, amount, nonce))
///
///      The nonce increments on every transfer, so even two identical
///      transfers by the same user for the same amount get different ids.
///      That uniqueness is what lets the destination side enforce
///      exactly-once processing: each id can be minted against one time,
///      ever. Burning (rather than locking) keeps the accounting simple:
///      source supply drops by the amount, destination supply later rises
///      by the same amount, and the total never changes.
contract SourceBridge {
    /// @notice The event the relayer watches. It carries every field needed
    ///         to process the transfer on the destination chain, so the
    ///         relayer never has to guess or look anything else up.
    event BridgeTransferInitiated(
        bytes32 indexed transferId,
        uint256 indexed sourceChainId,
        uint256 indexed destinationChainId,
        address sender,
        address recipient,
        uint256 amount,
        uint256 nonce
    );

    /// @notice A zero amount was passed.
    error SourceBridge__ZeroAmount();

    /// @notice A zero recipient address was passed.
    error SourceBridge__ZeroRecipient();

    /// @notice The destination chain id equals this chain's id.
    error SourceBridge__SameChain();

    /// @notice One recorded outbound transfer.
    struct TransferRecord {
        address sender;
        address recipient;
        uint256 amount;
        uint256 destinationChainId;
        uint256 nonce;
        bool exists;
    }

    /// @notice The token burned as transfers leave this chain.
    CustomBridgeToken public immutable token;

    /// @notice EVM chain id of this (source) chain, baked into every
    ///         transferId so ids from different source chains cannot clash.
    uint256 public immutable sourceChainId;

    /// @notice Count of transfers initiated; also the nonce of the latest
    ///         one. Starts at 0, so the first transfer gets nonce 1.
    uint256 public nonce;

    /// @notice Every transfer ever initiated, by transferId.
    mapping(bytes32 transferId => TransferRecord record) public transfers;

    /// @notice Deploys the source bridge.
    /// @param tokenAddress The {CustomBridgeToken} on this chain. The token
    ///        owner must call `setBridge` with this contract's address.
    /// @param sourceChainId_ EVM chain id of this chain (for example
    ///        11155111 for Ethereum Sepolia).
    constructor(address tokenAddress, uint256 sourceChainId_) {
        token = CustomBridgeToken(tokenAddress);
        sourceChainId = sourceChainId_;
    }

    /// @notice Burns the caller's tokens and starts a cross-chain transfer.
    /// @dev The burn happens through the token's bridge-only `burn`, so no
    ///      approval step is needed: calling this function is the consent.
    ///      If the caller holds fewer tokens than `amount`, the burn
    ///      reverts and no transfer is recorded.
    /// @param destinationChainId EVM chain id of the destination chain.
    /// @param recipient Account that will receive the tokens there.
    /// @param amount Tokens to bridge, in 18-decimal base units.
    /// @return transferId Unique id of this transfer, for tracking and for
    ///         the relayer to present on the destination chain.
    function bridgeTokens(uint256 destinationChainId, address recipient, uint256 amount)
        external
        returns (bytes32 transferId)
    {
        if (amount == 0) revert SourceBridge__ZeroAmount();
        if (recipient == address(0)) revert SourceBridge__ZeroRecipient();
        if (destinationChainId == sourceChainId) revert SourceBridge__SameChain();

        nonce += 1;
        transferId = keccak256(abi.encode(sourceChainId, destinationChainId, msg.sender, recipient, amount, nonce));

        transfers[transferId] = TransferRecord({
            sender: msg.sender,
            recipient: recipient,
            amount: amount,
            destinationChainId: destinationChainId,
            nonce: nonce,
            exists: true
        });

        // Burn last-but-atomically: if this reverts (insufficient balance),
        // the nonce and record above roll back with it.
        token.burn(msg.sender, amount);

        emit BridgeTransferInitiated(
            transferId, sourceChainId, destinationChainId, msg.sender, recipient, amount, nonce
        );
    }

    /// @notice Whether a transferId was initiated on this bridge.
    /// @param transferId Id to look up.
    /// @return True when the transfer exists.
    function transferExists(bytes32 transferId) external view returns (bool) {
        return transfers[transferId].exists;
    }
}
