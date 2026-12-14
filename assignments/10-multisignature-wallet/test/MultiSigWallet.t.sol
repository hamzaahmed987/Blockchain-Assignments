// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {MultiSigWallet} from "../src/MultiSigWallet.sol";

/// @title MultiSigWalletTest
/// @notice Tests for the 2-of-3 wallet: funding, submission, the threshold
///         rule, double-confirmation and double-execution protection,
///         revocation, and owner-only access.
contract MultiSigWalletTest is TestBase {
    MultiSigWallet internal wallet;

    address internal owner1 = address(0x1111);
    address internal owner2 = address(0x2222);
    address internal owner3 = address(0x3333);
    address internal recipient = address(0x9999);
    address internal outsider = address(0xDEAD);

    uint256 internal constant PAYMENT = 1 ether;

    /// @notice Deploys the wallet with three owners and funds it with 5 ETH
    ///         through a plain transfer, exercising the receive() path.
    function setUp() public {
        wallet = new MultiSigWallet(owner1, owner2, owner3);
        vm.deal(address(this), 5 ether);
        (bool success,) = address(wallet).call{value: 5 ether}("");
        assertTrue(success);
    }

    /// @dev Submits a 1 ETH payment to `recipient` as owner1 and returns
    ///      its index.
    function _submitPayment() internal returns (uint256 txIndex) {
        vm.prank(owner1);
        txIndex = wallet.submitTransaction(recipient, PAYMENT, "");
    }

    /// @notice The wallet reports exactly the three owners and threshold 2.
    function testOwnersAndThreshold() public view {
        address[] memory owners = wallet.getOwners();
        assertEq(owners.length, 3);
        assertEq(owners[0], owner1);
        assertEq(owners[1], owner2);
        assertEq(owners[2], owner3);
        assertEq(wallet.getThreshold(), 2);
        assertTrue(wallet.isOwner(owner1));
        assertFalse(wallet.isOwner(outsider));
    }

    /// @notice Duplicate or zero owners are rejected at deployment, so the
    ///         2-of-3 model can never silently collapse to fewer people.
    function testConstructorRejectsDuplicateAndZeroOwners() public {
        vm.expectRevert(MultiSigWallet.MultiSigWallet__InvalidOwner.selector);
        new MultiSigWallet(owner1, owner1, owner3);
        vm.expectRevert(MultiSigWallet.MultiSigWallet__InvalidOwner.selector);
        new MultiSigWallet(owner1, owner2, address(0));
    }

    /// @notice Anyone can fund the wallet with a plain ETH transfer.
    function testReceiveAcceptsEth() public {
        vm.deal(outsider, 2 ether);
        vm.prank(outsider);
        (bool success,) = address(wallet).call{value: 2 ether}("");
        assertTrue(success);
        assertEq(address(wallet).balance, 7 ether);
    }

    /// @notice Submitting records the transaction and returns its index,
    ///         starting with zero confirmations.
    function testSubmitTransaction() public {
        uint256 txIndex = _submitPayment();
        assertEq(txIndex, 0);
        assertEq(wallet.getTransactionCount(), 1);
        (address to, uint256 value,, bool executed, uint256 numConfirmations) = wallet.getTransaction(txIndex);
        assertEq(to, recipient);
        assertEq(value, PAYMENT);
        assertFalse(executed);
        assertEq(numConfirmations, 0);
    }

    /// @notice One approval is not enough: execution below the threshold
    ///         reverts and no ETH moves.
    function testOneApprovalIsInsufficient() public {
        uint256 txIndex = _submitPayment();
        vm.prank(owner1);
        wallet.confirmTransaction(txIndex);
        assertEq(wallet.getConfirmationCount(txIndex), 1);

        vm.prank(owner1);
        vm.expectRevert();
        wallet.executeTransaction(txIndex);
        assertEq(recipient.balance, 0);
        assertEq(address(wallet).balance, 5 ether);
    }

    /// @notice The same owner confirming twice reverts, so one person can
    ///         never satisfy the 2-of-3 threshold alone.
    function testSameOwnerConfirmingTwiceReverts() public {
        uint256 txIndex = _submitPayment();
        vm.startPrank(owner1);
        wallet.confirmTransaction(txIndex);
        vm.expectRevert();
        wallet.confirmTransaction(txIndex);
        vm.stopPrank();
        assertEq(wallet.getConfirmationCount(txIndex), 1);
        assertTrue(wallet.isConfirmed(txIndex, owner1));
        assertFalse(wallet.isConfirmed(txIndex, owner2));
    }

    /// @notice A second, distinct approval reaches the threshold and
    ///         execution pays the recipient exactly the proposed amount.
    function testSecondApprovalAllowsExecute() public {
        uint256 txIndex = _submitPayment();
        vm.prank(owner1);
        wallet.confirmTransaction(txIndex);
        vm.prank(owner2);
        wallet.confirmTransaction(txIndex);
        assertEq(wallet.getConfirmationCount(txIndex), 2);

        // The third owner, who never confirmed, may still trigger execution.
        vm.prank(owner3);
        wallet.executeTransaction(txIndex);

        assertEq(recipient.balance, PAYMENT);
        assertEq(address(wallet).balance, 5 ether - PAYMENT);
        (,,, bool executed,) = wallet.getTransaction(txIndex);
        assertTrue(executed);
    }

    /// @notice An executed transaction can never execute again, even though
    ///         its confirmations still satisfy the threshold.
    function testExecutingAgainReverts() public {
        uint256 txIndex = _submitPayment();
        vm.prank(owner1);
        wallet.confirmTransaction(txIndex);
        vm.prank(owner2);
        wallet.confirmTransaction(txIndex);
        vm.prank(owner1);
        wallet.executeTransaction(txIndex);

        vm.prank(owner2);
        vm.expectRevert();
        wallet.executeTransaction(txIndex);
        assertEq(recipient.balance, PAYMENT);
    }

    /// @notice Non-owners cannot submit, confirm, revoke or execute.
    function testNonOwnerCannotAct() public {
        uint256 txIndex = _submitPayment();
        vm.startPrank(outsider);
        vm.expectRevert(MultiSigWallet.MultiSigWallet__NotOwner.selector);
        wallet.submitTransaction(recipient, PAYMENT, "");
        vm.expectRevert(MultiSigWallet.MultiSigWallet__NotOwner.selector);
        wallet.confirmTransaction(txIndex);
        vm.expectRevert(MultiSigWallet.MultiSigWallet__NotOwner.selector);
        wallet.revokeConfirmation(txIndex);
        vm.expectRevert(MultiSigWallet.MultiSigWallet__NotOwner.selector);
        wallet.executeTransaction(txIndex);
        vm.stopPrank();
    }

    /// @notice Revoking a confirmation drops the count below the threshold
    ///         and blocks execution until another owner confirms.
    function testRevokeDropsBelowThreshold() public {
        uint256 txIndex = _submitPayment();
        vm.prank(owner1);
        wallet.confirmTransaction(txIndex);
        vm.prank(owner2);
        wallet.confirmTransaction(txIndex);
        assertEq(wallet.getConfirmationCount(txIndex), 2);

        vm.prank(owner2);
        wallet.revokeConfirmation(txIndex);
        assertEq(wallet.getConfirmationCount(txIndex), 1);
        assertFalse(wallet.isConfirmed(txIndex, owner2));

        vm.prank(owner1);
        vm.expectRevert();
        wallet.executeTransaction(txIndex);

        // Owner3 can supply the replacement confirmation.
        vm.prank(owner3);
        wallet.confirmTransaction(txIndex);
        vm.prank(owner1);
        wallet.executeTransaction(txIndex);
        assertEq(recipient.balance, PAYMENT);
    }

    /// @notice Revoking a confirmation that was never given reverts.
    function testRevokeWithoutConfirmationReverts() public {
        uint256 txIndex = _submitPayment();
        vm.prank(owner1);
        vm.expectRevert();
        wallet.revokeConfirmation(txIndex);
    }

    /// @notice Confirming or executing a transaction index that does not
    ///         exist reverts instead of acting on empty storage.
    function testUnknownTransactionReverts() public {
        vm.startPrank(owner1);
        vm.expectRevert();
        wallet.confirmTransaction(99);
        vm.expectRevert();
        wallet.executeTransaction(99);
        vm.stopPrank();
    }
}
