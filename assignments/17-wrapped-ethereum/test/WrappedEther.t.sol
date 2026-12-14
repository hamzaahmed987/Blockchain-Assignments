// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {WrappedEther} from "../src/WrappedEther.sol";

/// @title WrappedEtherTest
/// @notice Tests for Assignment 17: Wrapped Ether (WETH).
/// @dev Every test checks the 1:1 invariant from a different angle: WETH
///      minted equals ETH deposited, WETH burned equals ETH returned, and
///      total supply always equals the ETH the contract holds.
contract WrappedEtherTest is TestBase {
    /// @notice Mirror of {WrappedEther.Deposit} for `expectEmit` checks.
    event Deposit(address indexed dst, uint256 wad);

    /// @notice Mirror of {WrappedEther.Withdrawal} for `expectEmit` checks.
    event Withdrawal(address indexed src, uint256 wad);

    WrappedEther internal weth;
    address internal alice;
    address internal bob;

    /// @notice Deploys WETH and funds two users with 10 ETH each.
    function setUp() public {
        weth = new WrappedEther();
        alice = vm.addr(1);
        bob = vm.addr(2);
        vm.label(alice, "alice");
        vm.label(bob, "bob");
        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    /// @notice The token reports the standard WETH identity.
    function testTokenMetadata() public view {
        assertEq(weth.name(), "Wrapped Ether");
        assertEq(weth.symbol(), "WETH");
        assertEq(uint256(weth.decimals()), 18);
        assertEq(weth.totalSupply(), 0);
    }

    /// @notice Depositing 2 ETH mints exactly 2 WETH, backed by the ETH now
    ///         held in the contract.
    function testDepositMintsOneToOne() public {
        vm.expectEmit(true, false, false, true, address(weth));
        emit Deposit(alice, 2 ether);

        vm.prank(alice);
        weth.deposit{value: 2 ether}();

        assertEq(weth.balanceOf(alice), 2 ether);
        assertEq(address(weth).balance, 2 ether);
        assertEq(weth.totalSupply(), 2 ether);
        assertEq(alice.balance, 8 ether);
    }

    /// @notice A plain ETH transfer (empty call data) wraps via `receive()`.
    function testPlainEtherTransferWraps() public {
        vm.prank(alice);
        (bool success,) = address(weth).call{value: 1 ether}("");

        assertTrue(success, "plain transfer should succeed and wrap");
        assertEq(weth.balanceOf(alice), 1 ether);
        assertEq(weth.totalSupply(), 1 ether);
    }

    /// @notice Unwrapping 0.5 of 2 WETH burns that WETH and returns the ETH,
    ///         leaving exact balances on both sides.
    function testWithdrawBurnsAndReturnsEther() public {
        vm.startPrank(alice);
        weth.deposit{value: 2 ether}();

        vm.expectEmit(true, false, false, true, address(weth));
        emit Withdrawal(alice, 0.5 ether);
        weth.withdraw(0.5 ether);
        vm.stopPrank();

        assertEq(weth.balanceOf(alice), 1.5 ether);
        assertEq(alice.balance, 8.5 ether);
        assertEq(address(weth).balance, 1.5 ether);
        assertEq(weth.totalSupply(), 1.5 ether);
    }

    /// @notice Withdrawing more WETH than held reverts with the exact error.
    function testWithdrawMoreThanBalanceReverts() public {
        vm.startPrank(alice);
        weth.deposit{value: 1 ether}();

        vm.expectRevert(abi.encodeWithSelector(WrappedEther.InsufficientBalance.selector, alice, 2 ether, 1 ether));
        weth.withdraw(2 ether);
        vm.stopPrank();

        // Nothing moved: the failed withdrawal left state untouched.
        assertEq(weth.balanceOf(alice), 1 ether);
        assertEq(address(weth).balance, 1 ether);
    }

    /// @notice WETH moves between wallets like any ERC-20, without touching
    ///         the ETH backing or the total supply.
    function testTransferBetweenWallets() public {
        vm.startPrank(alice);
        weth.deposit{value: 3 ether}();
        bool ok = weth.transfer(bob, 1.25 ether);
        vm.stopPrank();

        assertTrue(ok, "transfer should return true");
        assertEq(weth.balanceOf(alice), 1.75 ether);
        assertEq(weth.balanceOf(bob), 1.25 ether);
        assertEq(weth.totalSupply(), 3 ether);
        assertEq(address(weth).balance, 3 ether);
    }

    /// @notice Bob can unwrap WETH he received from Alice: the backing ETH
    ///         follows whoever holds the token.
    function testRecipientCanUnwrapTransferredWeth() public {
        vm.startPrank(alice);
        weth.deposit{value: 2 ether}();
        weth.transfer(bob, 2 ether);
        vm.stopPrank();

        vm.prank(bob);
        weth.withdraw(2 ether);

        assertEq(weth.balanceOf(bob), 0);
        assertEq(bob.balance, 12 ether);
        assertEq(weth.totalSupply(), 0);
        assertEq(address(weth).balance, 0);
    }

    /// @notice Approve + transferFrom spends the allowance down correctly.
    function testApproveAndTransferFrom() public {
        vm.startPrank(alice);
        weth.deposit{value: 2 ether}();
        weth.approve(bob, 0.75 ether);
        vm.stopPrank();

        assertEq(weth.allowance(alice, bob), 0.75 ether);

        vm.prank(bob);
        bool ok = weth.transferFrom(alice, bob, 0.5 ether);

        assertTrue(ok, "transferFrom should return true");
        assertEq(weth.balanceOf(alice), 1.5 ether);
        assertEq(weth.balanceOf(bob), 0.5 ether);
        assertEq(weth.allowance(alice, bob), 0.25 ether);
    }

    /// @notice Spending beyond the allowance reverts.
    function testTransferFromBeyondAllowanceReverts() public {
        vm.startPrank(alice);
        weth.deposit{value: 2 ether}();
        weth.approve(bob, 0.1 ether);
        vm.stopPrank();

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(WrappedEther.InsufficientAllowance.selector, bob, 1 ether, 0.1 ether));
        weth.transferFrom(alice, bob, 1 ether);
    }

    /// @notice Across many users and operations, total supply always equals
    ///         the ETH held by the contract — the 1:1 backing invariant.
    function testTotalSupplyAlwaysEqualsEtherHeld() public {
        vm.prank(alice);
        weth.deposit{value: 4 ether}();
        vm.prank(bob);
        weth.deposit{value: 1 ether}();
        vm.prank(alice);
        weth.withdraw(1.5 ether);
        vm.prank(bob);
        weth.transfer(alice, 0.25 ether);

        assertEq(weth.totalSupply(), address(weth).balance);
        assertEq(weth.totalSupply(), 3.5 ether);
        assertEq(weth.balanceOf(alice) + weth.balanceOf(bob), weth.totalSupply());
    }
}
