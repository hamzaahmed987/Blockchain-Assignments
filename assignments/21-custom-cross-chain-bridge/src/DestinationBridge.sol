// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CustomBridgeToken} from "./CustomBridgeToken.sol";

/// @title DestinationBridge
/// @notice Destination-chain half of the Assignment 21 custom bridge. Only
///         the authorized relayer may call {processTransfer}, presenting a
///         transferId that was burned on the source chain; the contract
///         mints the matching amount to the recipient, exactly once per
///         transferId.
/// @dev Trust model, stated plainly: this contract cannot see the source
///      chain, so it trusts the relayer to only present transfers that
///      really happened there. That is the fundamental trade-off of a
///      custom relayer bridge versus Chainlink CCIP (Assignment 20), where a
///      decentralized oracle network attests to the source-chain event. The
///      defences that remain fully on-chain are replay protection (each
///      transferId mints at most once, so a relayer retry or a duplicated
///      submission can never double-mint) and relayer rotation (the owner
///      can replace a compromised or offline relayer key at any time).
contract DestinationBridge {
    /// @notice Emitted when a transfer is processed and tokens are minted.
    event BridgeTransferProcessed(
        bytes32 indexed transferId,
        uint256 indexed sourceChainId,
        address indexed recipient,
        uint256 amount,
        address relayer
    );

    /// @notice Emitted when the authorized relayer is rotated.
    event RelayerUpdated(address indexed previousRelayer, address indexed newRelayer);

    /// @notice The caller is not the authorized relayer.
    error DestinationBridge__NotRelayer();

    /// @notice The caller is not the contract owner.
    error DestinationBridge__NotOwner();

    /// @notice This transferId was already processed; each transfer mints
    ///         exactly once, so replays and retries revert here.
    error DestinationBridge__AlreadyProcessed(bytes32 transferId);

    /// @notice A zero amount was passed.
    error DestinationBridge__ZeroAmount();

    /// @notice A zero recipient address was passed.
    error DestinationBridge__ZeroRecipient();

    /// @notice A zero address was passed where a real address is required.
    error DestinationBridge__ZeroAddress();

    /// @notice The token minted as transfers arrive on this chain.
    CustomBridgeToken public immutable token;

    /// @notice EVM chain id of this (destination) chain.
    uint256 public immutable destinationChainId;

    /// @notice Administrator who can rotate the relayer.
    address public owner;

    /// @notice The only account allowed to process transfers: the off-chain
    ///         relayer service's signing key.
    address public relayer;

    /// @notice Transfer ids already minted against. The replay guard.
    mapping(bytes32 transferId => bool processed) public processedTransferIds;

    /// @notice Deploys the destination bridge.
    /// @param tokenAddress The {CustomBridgeToken} on this chain. The token
    ///        owner must call `setBridge` with this contract's address.
    /// @param destinationChainId_ EVM chain id of this chain.
    /// @param relayerAddress Initial authorized relayer account.
    constructor(address tokenAddress, uint256 destinationChainId_, address relayerAddress) {
        if (relayerAddress == address(0)) revert DestinationBridge__ZeroAddress();
        token = CustomBridgeToken(tokenAddress);
        destinationChainId = destinationChainId_;
        owner = msg.sender;
        relayer = relayerAddress;
    }

    /// @notice Restricts a function to the owner.
    modifier onlyOwner() {
        if (msg.sender != owner) revert DestinationBridge__NotOwner();
        _;
    }

    /// @notice Restricts a function to the authorized relayer.
    modifier onlyRelayer() {
        if (msg.sender != relayer) revert DestinationBridge__NotRelayer();
        _;
    }

    /// @notice Processes one source-chain transfer: mints `amount` to
    ///         `recipient`, exactly once per `transferId`.
    /// @dev The id is marked processed before minting (checks-effects-
    ///      interactions), so even a hypothetical re-entrant mint could not
    ///      process the same transfer twice. The relayer reads `transferId`,
    ///      `recipient`, `amount` and `sourceChainId` straight from the
    ///      source chain's `BridgeTransferInitiated` event.
    /// @param transferId Id derived on the source chain.
    /// @param recipient Account receiving the minted tokens.
    /// @param amount Tokens to mint, matching the amount burned.
    /// @param sourceChainId EVM chain id the transfer came from.
    function processTransfer(bytes32 transferId, address recipient, uint256 amount, uint256 sourceChainId)
        external
        onlyRelayer
    {
        if (amount == 0) revert DestinationBridge__ZeroAmount();
        if (recipient == address(0)) revert DestinationBridge__ZeroRecipient();
        if (processedTransferIds[transferId]) {
            revert DestinationBridge__AlreadyProcessed(transferId);
        }
        processedTransferIds[transferId] = true;

        token.mint(recipient, amount);

        emit BridgeTransferProcessed(transferId, sourceChainId, recipient, amount, msg.sender);
    }

    /// @notice Whether a transferId has already been processed here.
    /// @param transferId Id to look up.
    /// @return True when the transfer was already minted against.
    function isProcessed(bytes32 transferId) external view returns (bool) {
        return processedTransferIds[transferId];
    }

    /// @notice Rotates the authorized relayer, for example when its key is
    ///         compromised or the relayer service moves to a new account.
    ///         The old relayer loses access in the same transaction.
    /// @param newRelayer Account that becomes the authorized relayer.
    function setRelayer(address newRelayer) external onlyOwner {
        if (newRelayer == address(0)) revert DestinationBridge__ZeroAddress();
        address previousRelayer = relayer;
        relayer = newRelayer;
        emit RelayerUpdated(previousRelayer, newRelayer);
    }
}
