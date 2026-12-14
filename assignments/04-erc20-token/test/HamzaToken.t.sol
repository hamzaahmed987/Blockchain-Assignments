// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {HamzaToken} from "../src/HamzaToken.sol";

/// @title HamzaTokenTest
/// @notice Tests for {HamzaToken}: metadata and supply, transfers, the
///         approve/transferFrom allowance flow, and every revert path.
contract HamzaTokenTest is TestBase {
    /// @dev Mirrors of the token events for `vm.expectEmit` comparisons.
    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    HamzaToken internal token;
    address internal deployer = address(0xDE9107E8);
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    uint256 internal constant INITIAL_SUPPLY = 1_000_000 ether;

    /// @notice Deploys the token from the deployer account before each test.
    function setUp() public {
        vm.prank(deployer);
        token = new HamzaToken(INITIAL_SUPPLY);
        vm.label(deployer, "deployer");
        vm.label(alice, "alice");
        vm.label(bob, "bob");
    }

    /// @notice Metadata matches the token's name, symbol and decimals.
    function testMetadata() public view {
        assertEq(token.name(), "Hamza Token");
        assertEq(token.symbol(), "HAMZA");
        assertEq(uint256(token.decimals()), 18);
    }

    /// @notice The full initial supply is minted to the deployer.
    function testInitialSupplyMintedToDeployer() public view {
        assertEq(token.totalSupply(), INITIAL_SUPPLY);
        assertEq(token.balanceOf(deployer), INITIAL_SUPPLY);
        assertEq(token.balanceOf(alice), 0);
    }

    /// @notice Deployment emits a mint Transfer from the zero address.
    function testDeploymentEmitsMintTransfer() public {
        vm.expectEmit(true, true, false, true);
        emit Transfer(address(0), deployer, INITIAL_SUPPLY);

        vm.prank(deployer);
        new HamzaToken(INITIAL_SUPPLY);
    }

    /// @notice Transfer moves tokens between two wallets and emits Transfer.
    function testTransferBetweenWallets() public {
        uint256 amount = 100 ether;

        vm.expectEmit(true, true, false, true, address(token));
        emit Transfer(deployer, alice, amount);

        vm.prank(deployer);
        bool success = token.transfer(alice, amount);

        assertTrue(success);
        assertEq(token.balanceOf(alice), amount);
        assertEq(token.balanceOf(deployer), INITIAL_SUPPLY - amount);
    }

    /// @notice Tokens can be transferred onward by their new owner.
    function testRecipientCanTransferOnward() public {
        vm.prank(deployer);
        token.transfer(alice, 50 ether);

        vm.prank(alice);
        token.transfer(bob, 20 ether);

        assertEq(token.balanceOf(alice), 30 ether);
        assertEq(token.balanceOf(bob), 20 ether);
    }

    /// @notice Transferring more than the balance reverts.
    function testTransferAboveBalanceReverts() public {
        vm.expectRevert(
            abi.encodeWithSelector(HamzaToken.HamzaToken__InsufficientBalance.selector, alice, uint256(0), 1 ether)
        );
        vm.prank(alice);
        token.transfer(bob, 1 ether);
    }

    /// @notice Transferring to the zero address reverts.
    function testTransferToZeroAddressReverts() public {
        vm.expectRevert(HamzaToken.HamzaToken__ZeroAddress.selector);
        vm.prank(deployer);
        token.transfer(address(0), 1 ether);
    }

    /// @notice Approve records the allowance and emits Approval.
    function testApproveSetsAllowance() public {
        uint256 amount = 25 ether;

        vm.expectEmit(true, true, false, true, address(token));
        emit Approval(deployer, alice, amount);

        vm.prank(deployer);
        bool success = token.approve(alice, amount);

        assertTrue(success);
        assertEq(token.allowance(deployer, alice), amount);
    }

    /// @notice Approving the zero address as spender reverts.
    function testApproveZeroAddressReverts() public {
        vm.expectRevert(HamzaToken.HamzaToken__ZeroAddress.selector);
        vm.prank(deployer);
        token.approve(address(0), 1 ether);
    }

    /// @notice A spender can move an approved amount, and the allowance
    ///         decreases by exactly what was spent.
    function testTransferFromSpendsAllowance() public {
        uint256 approved = 100 ether;
        uint256 spent = 40 ether;

        // Step 1: the owner authorizes the spender.
        vm.prank(deployer);
        token.approve(alice, approved);

        // Step 2: the spender pulls part of the allowance to a recipient.
        vm.prank(alice);
        bool success = token.transferFrom(deployer, bob, spent);

        assertTrue(success);
        assertEq(token.balanceOf(bob), spent);
        assertEq(token.balanceOf(deployer), INITIAL_SUPPLY - spent);
        assertEq(token.allowance(deployer, alice), approved - spent);
    }

    /// @notice Spending above the allowance reverts, even with enough balance.
    function testTransferFromAboveAllowanceReverts() public {
        vm.prank(deployer);
        token.approve(alice, 10 ether);

        vm.expectRevert(
            abi.encodeWithSelector(HamzaToken.HamzaToken__InsufficientAllowance.selector, alice, 10 ether, 11 ether)
        );
        vm.prank(alice);
        token.transferFrom(deployer, bob, 11 ether);
    }

    /// @notice Spending with no approval at all reverts.
    function testTransferFromWithoutApprovalReverts() public {
        vm.expectRevert(
            abi.encodeWithSelector(HamzaToken.HamzaToken__InsufficientAllowance.selector, alice, uint256(0), 1 ether)
        );
        vm.prank(alice);
        token.transferFrom(deployer, bob, 1 ether);
    }

    /// @notice transferFrom to the zero address reverts.
    function testTransferFromToZeroAddressReverts() public {
        vm.prank(deployer);
        token.approve(alice, 10 ether);

        vm.expectRevert(HamzaToken.HamzaToken__ZeroAddress.selector);
        vm.prank(alice);
        token.transferFrom(deployer, address(0), 1 ether);
    }

    /// @notice Approving again replaces the allowance instead of adding.
    function testApproveReplacesPreviousAllowance() public {
        vm.startPrank(deployer);
        token.approve(alice, 100 ether);
        token.approve(alice, 5 ether);
        vm.stopPrank();

        assertEq(token.allowance(deployer, alice), 5 ether);
    }

    /// @notice An infinite (max uint256) allowance is not decreased by use.
    function testInfiniteAllowanceIsNotDecreased() public {
        vm.prank(deployer);
        token.approve(alice, type(uint256).max);

        vm.prank(alice);
        token.transferFrom(deployer, bob, 1 ether);

        assertEq(token.allowance(deployer, alice), type(uint256).max);
        assertEq(token.balanceOf(bob), 1 ether);
    }
}
