// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {Any2EVMMessage, EVMTokenAmount} from "../src/CcipInterfaces.sol";
import {CcipBridgeToken} from "../src/CcipBridgeToken.sol";
import {CcipTokenSender} from "../src/CcipTokenSender.sol";
import {CcipTokenReceiver} from "../src/CcipTokenReceiver.sol";
import {MockCcipRouter} from "../src/MockCcipRouter.sol";

/// @title CcipBridgeTest
/// @notice Tests for Assignment 20. Two token instances simulate the two
///         chains: `sourceToken` where the user starts with 1,000 tokens,
///         `destToken` where they start with none. The mock router burns on
///         the source side and delivers to the receiver, which mints on the
///         destination side. The selectors 111 and 222 are local stand-ins;
///         live selectors come from the Chainlink CCIP documentation.
contract CcipBridgeTest is TestBase {
    uint64 internal constant SOURCE_SELECTOR = 111;
    uint64 internal constant DEST_SELECTOR = 222;
    uint256 internal constant FEE = 0.01 ether;

    CcipBridgeToken internal sourceToken;
    CcipBridgeToken internal destToken;
    MockCcipRouter internal router;
    CcipTokenSender internal sender;
    CcipTokenReceiver internal receiver;

    address internal user = address(0xCAFE);
    address internal attacker = address(0xBAD);

    /// @notice Deploys and wires the full bridge: roles, allowlists, delivery.
    function setUp() public {
        sourceToken = new CcipBridgeToken();
        destToken = new CcipBridgeToken();
        router = new MockCcipRouter(FEE, SOURCE_SELECTOR);
        sender = new CcipTokenSender(address(router), address(sourceToken));
        receiver = new CcipTokenReceiver(address(router), address(destToken));

        // Bridge roles, as token pools would hold them on live networks:
        // the router burns on the source side, the receiver mints on the
        // destination side.
        sourceToken.setBurner(address(router), true);
        destToken.setMinter(address(receiver), true);

        // Allowlists on both ends.
        sender.setAllowlistedDestinationChain(DEST_SELECTOR, true);
        receiver.setAllowlistedSourceChain(SOURCE_SELECTOR, true);
        receiver.setAllowlistedSender(address(sender), true);

        // Local delivery target for the mock router.
        router.setDestinationReceiver(address(receiver));

        // The user starts with 1,000 source tokens. Minting here goes
        // through a temporary minter grant to this test contract.
        sourceToken.setMinter(address(this), true);
        sourceToken.mint(user, 1_000 ether);
        sourceToken.setMinter(address(this), false);

        vm.deal(user, 1 ether);
        vm.label(user, "user");
    }

    /// @dev Bridges `amount` as the user, paying the exact fee.
    function _bridge(uint256 amount) internal returns (bytes32 messageId) {
        vm.startPrank(user);
        sourceToken.approve(address(sender), amount);
        messageId = sender.sendTokens{value: FEE}(DEST_SELECTOR, address(receiver), amount);
        vm.stopPrank();
    }

    /// @notice The complete transfer: send 100 tokens, the source balance
    ///         drops by 100, the destination balance rises by exactly 100,
    ///         the returned messageId is the one the receiver recorded, and
    ///         supply across both chains is conserved (1,000 total).
    function testBridgeOneHundredTokensEndToEnd() public {
        bytes32 messageId = _bridge(100 ether);

        assertEq(sourceToken.balanceOf(user), 900 ether);
        assertEq(destToken.balanceOf(user), 100 ether);
        assertTrue(messageId != bytes32(0));
        assertEq(receiver.lastMessageId(), messageId);
        assertEq(receiver.lastSourceChainSelector(), SOURCE_SELECTOR);
        assertEq(receiver.lastRecipient(), user);
        assertEq(receiver.lastAmount(), 100 ether);

        // Burn-and-mint conservation: 900 remain on the source side, 100
        // exist on the destination side, nothing sits in the router or the
        // sender contract.
        assertEq(sourceToken.totalSupply(), 900 ether);
        assertEq(destToken.totalSupply(), 100 ether);
        assertEq(sourceToken.balanceOf(address(router)), 0);
        assertEq(sourceToken.balanceOf(address(sender)), 0);
    }

    /// @notice Two transfers get two different message ids and both land:
    ///         100 + 50 bridged leaves 850 on the source, 150 arrived.
    function testTwoTransfersBothArrive() public {
        bytes32 firstId = _bridge(100 ether);
        bytes32 secondId = _bridge(50 ether);

        assertTrue(firstId != secondId);
        assertEq(receiver.lastMessageId(), secondId);
        assertEq(sourceToken.balanceOf(user), 850 ether);
        assertEq(destToken.balanceOf(user), 150 ether);
    }

    /// @notice The fee quote matches what sending actually charges, and
    ///         overpaying the fee refunds the excess to the wei.
    function testFeeQuoteAndExcessRefund() public {
        assertEq(sender.getFee(DEST_SELECTOR, address(receiver), 100 ether), FEE);

        uint256 balanceBefore = user.balance;
        vm.startPrank(user);
        sourceToken.approve(address(sender), 100 ether);
        sender.sendTokens{value: 0.05 ether}(DEST_SELECTOR, address(receiver), 100 ether);
        vm.stopPrank();

        // Paid 0.05, fee was 0.01, so exactly 0.04 came back.
        assertEq(balanceBefore - user.balance, FEE);
        assertEq(address(router).balance, FEE);
        assertEq(address(sender).balance, 0);
    }

    /// @notice Sending to a chain that was never allowlisted reverts before
    ///         any token moves.
    function testNonAllowlistedDestinationReverts() public {
        vm.startPrank(user);
        sourceToken.approve(address(sender), 100 ether);
        vm.expectRevert(
            abi.encodeWithSelector(
                CcipTokenSender.CcipTokenSender__DestinationChainNotAllowlisted.selector, uint64(999)
            )
        );
        sender.sendTokens{value: FEE}(999, address(receiver), 100 ether);
        vm.stopPrank();

        assertEq(sourceToken.balanceOf(user), 1_000 ether);
        assertEq(destToken.balanceOf(user), 0);
    }

    /// @notice Attaching less native token than the fee reverts.
    function testInsufficientFeeReverts() public {
        vm.startPrank(user);
        sourceToken.approve(address(sender), 100 ether);
        vm.expectRevert();
        sender.sendTokens{value: FEE - 1}(DEST_SELECTOR, address(receiver), 100 ether);
        vm.stopPrank();
        assertEq(sourceToken.balanceOf(user), 1_000 ether);
    }

    /// @notice The receiver only trusts the router: a forged `ccipReceive`
    ///         from anyone else reverts and mints nothing, even with a
    ///         perfectly formed message.
    function testCcipReceiveFromNonRouterReverts() public {
        EVMTokenAmount[] memory amounts = new EVMTokenAmount[](1);
        amounts[0] = EVMTokenAmount({token: address(destToken), amount: 100 ether});
        Any2EVMMessage memory forged = Any2EVMMessage({
            messageId: keccak256("forged"),
            sourceChainSelector: SOURCE_SELECTOR,
            sender: abi.encode(address(sender)),
            data: abi.encode(attacker),
            destTokenAmounts: amounts
        });

        vm.prank(attacker);
        vm.expectRevert(CcipTokenReceiver.CcipTokenReceiver__OnlyRouter.selector);
        receiver.ccipReceive(forged);

        assertEq(destToken.balanceOf(attacker), 0);
        assertEq(destToken.totalSupply(), 0);
    }

    /// @notice A message arriving from a source chain that is not
    ///         allowlisted is rejected at delivery, and the whole sending
    ///         transaction rolls back: no burn, no fee taken.
    function testNonAllowlistedSourceChainReverts() public {
        router.setSourceChainSelector(999); // an unconfigured source chain

        vm.startPrank(user);
        sourceToken.approve(address(sender), 100 ether);
        vm.expectRevert();
        sender.sendTokens{value: FEE}(DEST_SELECTOR, address(receiver), 100 ether);
        vm.stopPrank();

        assertEq(sourceToken.balanceOf(user), 1_000 ether);
        assertEq(destToken.balanceOf(user), 0);
        assertEq(address(router).balance, 0);
    }

    /// @notice A sender contract that is not allowlisted on the receiver is
    ///         rejected at delivery, with the same full rollback.
    function testNonAllowlistedSenderReverts() public {
        receiver.setAllowlistedSender(address(sender), false);

        vm.startPrank(user);
        sourceToken.approve(address(sender), 100 ether);
        vm.expectRevert();
        sender.sendTokens{value: FEE}(DEST_SELECTOR, address(receiver), 100 ether);
        vm.stopPrank();

        assertEq(sourceToken.balanceOf(user), 1_000 ether);
        assertEq(destToken.balanceOf(user), 0);
    }

    /// @notice Zero amounts and a zero receiver address revert on the sender.
    function testZeroAmountAndReceiverRevert() public {
        vm.startPrank(user);
        vm.expectRevert(CcipTokenSender.CcipTokenSender__ZeroAmount.selector);
        sender.sendTokens{value: FEE}(DEST_SELECTOR, address(receiver), 0);
        vm.expectRevert(CcipTokenSender.CcipTokenSender__ZeroReceiver.selector);
        sender.sendTokens{value: FEE}(DEST_SELECTOR, address(0), 100 ether);
        vm.stopPrank();
    }
}
