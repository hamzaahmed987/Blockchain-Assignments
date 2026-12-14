// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {CustomBridgeToken} from "../src/CustomBridgeToken.sol";
import {SourceBridge} from "../src/SourceBridge.sol";
import {DestinationBridge} from "../src/DestinationBridge.sol";

/// @title CustomBridgeTest
/// @notice Tests for Assignment 21. Two token/bridge pairs simulate the two
///         chains (chain ids 1 and 137 stand in for the two networks), and
///         the test itself plays the relayer: read the transferId the source
///         side produced, then present it on the destination side. The user
///         starts with 1,000 source tokens and bridges 100.
contract CustomBridgeTest is TestBase {
    uint256 internal constant SOURCE_CHAIN_ID = 1;
    uint256 internal constant DEST_CHAIN_ID = 137;

    CustomBridgeToken internal sourceToken;
    CustomBridgeToken internal destToken;
    SourceBridge internal sourceBridge;
    DestinationBridge internal destBridge;

    address internal user = address(0xCAFE);
    address internal recipient = address(0xBEEF);
    address internal relayer = address(0x1234);
    address internal attacker = address(0xBAD);

    /// @notice Deploys both sides and wires each token to its bridge.
    function setUp() public {
        sourceToken = new CustomBridgeToken();
        destToken = new CustomBridgeToken();
        sourceBridge = new SourceBridge(address(sourceToken), SOURCE_CHAIN_ID);
        destBridge = new DestinationBridge(address(destToken), DEST_CHAIN_ID, relayer);

        sourceToken.setBridge(address(sourceBridge));
        destToken.setBridge(address(destBridge));

        // Give the user 1,000 source tokens. The test contract briefly acts
        // as the source bridge to mint the starting balance, then hands the
        // role back to the real SourceBridge.
        sourceToken.setBridge(address(this));
        sourceToken.mint(user, 1_000 ether);
        sourceToken.setBridge(address(sourceBridge));

        vm.label(user, "user");
        vm.label(recipient, "recipient");
        vm.label(relayer, "relayer");
    }

    /// @dev Initiates a transfer as the user and returns its transferId.
    function _initiate(address to, uint256 amount) internal returns (bytes32 transferId) {
        vm.prank(user);
        transferId = sourceBridge.bridgeTokens(DEST_CHAIN_ID, to, amount);
    }

    /// @dev Processes a transfer as the relayer.
    function _process(bytes32 transferId, address to, uint256 amount) internal {
        vm.prank(relayer);
        destBridge.processTransfer(transferId, to, amount, SOURCE_CHAIN_ID);
    }

    /// @notice The full journey: bridging 100 burns them on the source side
    ///         (balance and supply both drop to 900), then the relayer
    ///         processes the transfer and exactly 100 are minted to the
    ///         recipient on the destination side. Supply across both chains
    ///         is conserved at 1,000.
    function testBridgeEndToEnd() public {
        bytes32 transferId = _initiate(recipient, 100 ether);

        assertEq(sourceToken.balanceOf(user), 900 ether);
        assertEq(sourceToken.totalSupply(), 900 ether);
        assertTrue(sourceBridge.transferExists(transferId));
        assertFalse(destBridge.isProcessed(transferId));
        assertEq(destToken.balanceOf(recipient), 0);

        _process(transferId, recipient, 100 ether);

        assertEq(destToken.balanceOf(recipient), 100 ether);
        assertEq(destToken.totalSupply(), 100 ether);
        assertTrue(destBridge.isProcessed(transferId));
        assertEq(sourceToken.totalSupply() + destToken.totalSupply(), 1_000 ether);
    }

    /// @notice The transferId is exactly the documented hash of the transfer
    ///         facts, nonce included, so the relayer (and anyone auditing)
    ///         can recompute and verify it from the event fields.
    function testTransferIdMatchesDocumentedFormula() public {
        bytes32 transferId = _initiate(recipient, 100 ether);
        bytes32 expected =
            keccak256(abi.encode(SOURCE_CHAIN_ID, DEST_CHAIN_ID, user, recipient, uint256(100 ether), uint256(1)));
        assertEq(transferId, expected);
        assertEq(sourceBridge.nonce(), 1);
    }

    /// @notice Replay protection: processing the same transferId a second
    ///         time reverts and mints nothing more, even for the relayer.
    function testProcessingSameTransferTwiceReverts() public {
        bytes32 transferId = _initiate(recipient, 100 ether);
        _process(transferId, recipient, 100 ether);

        vm.prank(relayer);
        vm.expectRevert(
            abi.encodeWithSelector(DestinationBridge.DestinationBridge__AlreadyProcessed.selector, transferId)
        );
        destBridge.processTransfer(transferId, recipient, 100 ether, SOURCE_CHAIN_ID);

        assertEq(destToken.balanceOf(recipient), 100 ether);
        assertEq(destToken.totalSupply(), 100 ether);
    }

    /// @notice Only the authorized relayer may process transfers. A random
    ///         account presenting a genuine transferId is still rejected.
    function testNonRelayerCannotProcess() public {
        bytes32 transferId = _initiate(recipient, 100 ether);

        vm.prank(attacker);
        vm.expectRevert(DestinationBridge.DestinationBridge__NotRelayer.selector);
        destBridge.processTransfer(transferId, recipient, 100 ether, SOURCE_CHAIN_ID);

        assertEq(destToken.balanceOf(recipient), 0);
        assertFalse(destBridge.isProcessed(transferId));
    }

    /// @notice Zero amounts and zero recipients revert on both sides, and
    ///         bridging to the same chain is rejected.
    function testZeroInputsRevert() public {
        vm.startPrank(user);
        vm.expectRevert(SourceBridge.SourceBridge__ZeroAmount.selector);
        sourceBridge.bridgeTokens(DEST_CHAIN_ID, recipient, 0);
        vm.expectRevert(SourceBridge.SourceBridge__ZeroRecipient.selector);
        sourceBridge.bridgeTokens(DEST_CHAIN_ID, address(0), 100 ether);
        vm.expectRevert(SourceBridge.SourceBridge__SameChain.selector);
        sourceBridge.bridgeTokens(SOURCE_CHAIN_ID, recipient, 100 ether);
        vm.stopPrank();

        vm.startPrank(relayer);
        vm.expectRevert(DestinationBridge.DestinationBridge__ZeroAmount.selector);
        destBridge.processTransfer(keccak256("any"), recipient, 0, SOURCE_CHAIN_ID);
        vm.expectRevert(DestinationBridge.DestinationBridge__ZeroRecipient.selector);
        destBridge.processTransfer(keccak256("any"), address(0), 100 ether, SOURCE_CHAIN_ID);
        vm.stopPrank();

        assertEq(sourceToken.balanceOf(user), 1_000 ether);
        assertEq(destToken.totalSupply(), 0);
    }

    /// @notice Two identical transfers (same user, recipient and amount) get
    ///         distinct ids thanks to the nonce, and both process: 100 + 100
    ///         arrive, 800 remain on the source side.
    function testTwoIdenticalTransfersGetDistinctIdsAndBothProcess() public {
        bytes32 firstId = _initiate(recipient, 100 ether);
        bytes32 secondId = _initiate(recipient, 100 ether);

        assertTrue(firstId != secondId);
        assertEq(sourceBridge.nonce(), 2);
        assertEq(sourceToken.balanceOf(user), 800 ether);

        _process(firstId, recipient, 100 ether);
        _process(secondId, recipient, 100 ether);

        assertEq(destToken.balanceOf(recipient), 200 ether);
        assertEq(sourceToken.totalSupply() + destToken.totalSupply(), 1_000 ether);
    }

    /// @notice Bridging more than the balance reverts and records nothing:
    ///         the nonce does not advance, so no phantom transfer exists for
    ///         a relayer to pick up.
    function testBridgingMoreThanBalanceReverts() public {
        vm.prank(user);
        vm.expectRevert(CustomBridgeToken.CustomBridgeToken__InsufficientBalance.selector);
        sourceBridge.bridgeTokens(DEST_CHAIN_ID, recipient, 1_001 ether);

        assertEq(sourceBridge.nonce(), 0);
        assertEq(sourceToken.balanceOf(user), 1_000 ether);
    }

    /// @notice Relayer rotation: after the owner installs a new relayer, the
    ///         old key can no longer process and the new key can.
    function testRelayerRotation() public {
        bytes32 transferId = _initiate(recipient, 100 ether);
        address newRelayer = address(0x5678);

        destBridge.setRelayer(newRelayer);
        assertEq(destBridge.relayer(), newRelayer);

        vm.prank(relayer);
        vm.expectRevert(DestinationBridge.DestinationBridge__NotRelayer.selector);
        destBridge.processTransfer(transferId, recipient, 100 ether, SOURCE_CHAIN_ID);

        vm.prank(newRelayer);
        destBridge.processTransfer(transferId, recipient, 100 ether, SOURCE_CHAIN_ID);
        assertEq(destToken.balanceOf(recipient), 100 ether);
    }

    /// @notice Only the destination bridge can mint destination tokens and
    ///         only the source bridge can burn source tokens; users calling
    ///         the token directly are rejected.
    function testOnlyBridgesCanMintAndBurn() public {
        vm.startPrank(attacker);
        vm.expectRevert(CustomBridgeToken.CustomBridgeToken__NotBridge.selector);
        destToken.mint(attacker, 1_000 ether);
        vm.expectRevert(CustomBridgeToken.CustomBridgeToken__NotBridge.selector);
        sourceToken.burn(user, 100 ether);
        vm.stopPrank();
    }
}
