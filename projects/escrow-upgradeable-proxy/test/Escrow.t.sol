// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {EscrowV1} from "../src/EscrowV1.sol";
import {EscrowV2} from "../src/EscrowV2.sol";

/// @title EscrowTest — main functionalities + the V1 → V2 UUPS upgrade
/// @notice Every test talks to the PROXY address, exactly like a real user.
///         Run with: forge test -vvv
contract EscrowTest is Test {
    EscrowV1 internal escrow; // The proxy, typed as V1.
    address internal proxy;
    address internal implementationV1;

    address internal owner = makeAddr("owner");
    address internal buyer = makeAddr("buyer");
    address internal seller = makeAddr("seller");
    address internal arbitrator = makeAddr("arbitrator");
    address internal stranger = makeAddr("stranger");

    uint256 internal constant AMOUNT = 2 ether;
    uint256 internal deadline;

    function setUp() public {
        deadline = block.timestamp + 7 days;

        // Deploy V1 + proxy and initialize through the proxy, mirroring
        // script/DeployEscrow.s.sol.
        EscrowV1 impl = new EscrowV1();
        implementationV1 = address(impl);
        ERC1967Proxy escrowProxy = new ERC1967Proxy(implementationV1, abi.encodeCall(EscrowV1.initialize, (owner)));
        proxy = address(escrowProxy);
        escrow = EscrowV1(proxy);

        vm.deal(buyer, 10 ether);
        vm.deal(seller, 1 ether);
        vm.deal(stranger, 10 ether);
    }

    /// @dev Creates and funds an escrow, returning its ID.
    function _createAndFund() internal returns (uint256 escrowId) {
        vm.prank(buyer);
        escrowId = escrow.createEscrow(seller, arbitrator, AMOUNT, deadline);
        vm.prank(buyer);
        escrow.depositFunds{value: AMOUNT}(escrowId);
    }

    // ------------------------------------------------------------------
    // Deployment / initialization
    // ------------------------------------------------------------------

    function test_ProxyStartsAtVersion1WithOwner() public view {
        assertEq(escrow.version(), 1);
        assertEq(escrow.owner(), owner);
        assertEq(escrow.escrowCount(), 0);
    }

    function test_ImplementationCannotBeInitializedDirectly() public {
        vm.expectRevert();
        EscrowV1(implementationV1).initialize(stranger);
    }

    function test_ProxyCannotBeInitializedTwice() public {
        vm.expectRevert();
        escrow.initialize(stranger);
    }

    // ------------------------------------------------------------------
    // Create + deposit
    // ------------------------------------------------------------------

    function test_CreateEscrowStoresAllRoles() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, arbitrator, AMOUNT, deadline);

        EscrowV1.Escrow memory e = escrow.getEscrow(escrowId);
        assertEq(escrowId, 1);
        assertEq(e.buyer, buyer);
        assertEq(e.seller, seller);
        assertEq(e.arbitrator, arbitrator);
        assertEq(e.amount, AMOUNT);
        assertEq(e.deadline, deadline);
        assertTrue(e.state == EscrowV1.EscrowState.Created);
    }

    function test_CreateEscrowRejectsSamePartyAndBadInput() public {
        vm.startPrank(buyer);
        vm.expectRevert(EscrowV1.SameParty.selector);
        escrow.createEscrow(buyer, arbitrator, AMOUNT, deadline); // buyer == seller

        vm.expectRevert(EscrowV1.SameParty.selector);
        escrow.createEscrow(seller, seller, AMOUNT, deadline); // seller == arbitrator

        vm.expectRevert(EscrowV1.ZeroAmount.selector);
        escrow.createEscrow(seller, arbitrator, 0, deadline);

        vm.expectRevert(EscrowV1.DeadlineInPast.selector);
        escrow.createEscrow(seller, arbitrator, AMOUNT, block.timestamp);
        vm.stopPrank();
    }

    function test_DepositFundsHoldsMoneyInProxy() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, arbitrator, AMOUNT, deadline);

        vm.prank(buyer);
        escrow.depositFunds{value: AMOUNT}(escrowId);

        assertEq(proxy.balance, AMOUNT);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Funded);
    }

    function test_DepositRejectsWrongAmountAndWrongPerson() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, arbitrator, AMOUNT, deadline);

        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.IncorrectDeposit.selector, AMOUNT, AMOUNT - 1));
        escrow.depositFunds{value: AMOUNT - 1}(escrowId);

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.NotBuyer.selector, escrowId, stranger));
        escrow.depositFunds{value: AMOUNT}(escrowId);
    }

    // ------------------------------------------------------------------
    // Accept + release (the happy path)
    // ------------------------------------------------------------------

    function test_FullHappyPathPaysSeller() public {
        uint256 escrowId = _createAndFund();
        uint256 sellerBefore = seller.balance;

        vm.prank(seller);
        escrow.acceptEscrow(escrowId);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Accepted);

        vm.prank(buyer);
        escrow.releaseFunds(escrowId);

        assertEq(seller.balance, sellerBefore + AMOUNT);
        assertEq(proxy.balance, 0);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Released);
    }

    function test_OnlySellerCanAcceptAndOnlyBuyerCanRelease() public {
        uint256 escrowId = _createAndFund();

        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.NotSeller.selector, escrowId, buyer));
        escrow.acceptEscrow(escrowId);

        vm.prank(seller);
        escrow.acceptEscrow(escrowId);

        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.NotBuyer.selector, escrowId, seller));
        escrow.releaseFunds(escrowId);
    }

    function test_CannotReleaseTwice() public {
        uint256 escrowId = _createAndFund();
        vm.prank(seller);
        escrow.acceptEscrow(escrowId);
        vm.prank(buyer);
        escrow.releaseFunds(escrowId);

        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(EscrowV1.WrongState.selector, escrowId, EscrowV1.EscrowState.Released)
        );
        escrow.releaseFunds(escrowId);
    }

    // ------------------------------------------------------------------
    // Dispute + resolve
    // ------------------------------------------------------------------

    function test_DisputeResolvedForSellerPaysSeller() public {
        uint256 escrowId = _createAndFund();
        vm.prank(seller);
        escrow.acceptEscrow(escrowId);

        vm.prank(buyer);
        escrow.raiseDispute(escrowId);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Disputed);

        uint256 sellerBefore = seller.balance;
        vm.prank(arbitrator);
        escrow.resolveDispute(escrowId, true);

        assertEq(seller.balance, sellerBefore + AMOUNT);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Released);
    }

    function test_DisputeResolvedForBuyerRefundsBuyer() public {
        uint256 escrowId = _createAndFund();
        vm.prank(seller);
        escrow.acceptEscrow(escrowId);
        vm.prank(seller);
        escrow.raiseDispute(escrowId);

        uint256 buyerBefore = buyer.balance;
        vm.prank(arbitrator);
        escrow.resolveDispute(escrowId, false);

        assertEq(buyer.balance, buyerBefore + AMOUNT);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Refunded);
    }

    function test_OnlyArbitratorResolvesAndDisputeFreezesFunds() public {
        uint256 escrowId = _createAndFund();
        vm.prank(seller);
        escrow.acceptEscrow(escrowId);
        vm.prank(buyer);
        escrow.raiseDispute(escrowId);

        // Frozen: buyer cannot release around the arbitrator.
        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(EscrowV1.WrongState.selector, escrowId, EscrowV1.EscrowState.Disputed)
        );
        escrow.releaseFunds(escrowId);

        // Only the arbitrator decides.
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.NotArbitrator.selector, escrowId, buyer));
        escrow.resolveDispute(escrowId, false);
    }

    function test_StrangerCannotRaiseDispute() public {
        uint256 escrowId = _createAndFund();
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.NotParty.selector, escrowId, stranger));
        escrow.raiseDispute(escrowId);
    }

    // ------------------------------------------------------------------
    // Refund paths
    // ------------------------------------------------------------------

    function test_SellerCanRefundBuyerVoluntarily() public {
        uint256 escrowId = _createAndFund();
        uint256 buyerBefore = buyer.balance;

        vm.prank(seller);
        escrow.refundBuyer(escrowId);

        assertEq(buyer.balance, buyerBefore + AMOUNT);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Refunded);
    }

    function test_BuyerReclaimsAfterDeadlineIfSellerNeverAccepted() public {
        uint256 escrowId = _createAndFund();

        // Too early: the seller still has time to accept.
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.DeadlineNotReached.selector, escrowId, deadline));
        escrow.refundBuyer(escrowId);

        vm.warp(deadline + 1);
        uint256 buyerBefore = buyer.balance;
        vm.prank(buyer);
        escrow.refundBuyer(escrowId);
        assertEq(buyer.balance, buyerBefore + AMOUNT);
    }

    function test_BuyerCanCancelUnfundedEscrow() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, arbitrator, AMOUNT, deadline);

        vm.prank(buyer);
        escrow.cancelEscrow(escrowId);
        assertTrue(escrow.getEscrow(escrowId).state == EscrowV1.EscrowState.Cancelled);
    }

    function test_UnknownEscrowReverts() public {
        vm.expectRevert(abi.encodeWithSelector(EscrowV1.EscrowNotFound.selector, 99));
        escrow.getEscrow(99);
    }

    // ------------------------------------------------------------------
    // UUPS upgrade V1 → V2
    // ------------------------------------------------------------------

    function test_UpgradeToV2PreservesEscrowFundsAndState() public {
        // A live, funded, accepted escrow exists before the upgrade.
        uint256 escrowId = _createAndFund();
        vm.prank(seller);
        escrow.acceptEscrow(escrowId);
        assertEq(proxy.balance, AMOUNT);

        // Owner upgrades the proxy to V2.
        EscrowV2 implV2 = new EscrowV2();
        vm.prank(owner);
        escrow.upgradeToAndCall(address(implV2), abi.encodeCall(EscrowV2.initializeV2, ()));

        EscrowV2 escrowV2 = EscrowV2(proxy);
        assertEq(escrowV2.version(), 2);
        assertEq(escrowV2.escrowCount(), 1);
        assertEq(proxy.balance, AMOUNT); // The money never moved.

        EscrowV1.Escrow memory e = escrowV2.getEscrow(escrowId);
        assertEq(e.buyer, buyer);
        assertEq(e.seller, seller);
        assertEq(e.amount, AMOUNT);
        assertTrue(e.state == EscrowV1.EscrowState.Accepted);

        // The pre-upgrade escrow still completes normally under V2 code.
        uint256 sellerBefore = seller.balance;
        vm.prank(buyer);
        escrowV2.releaseFunds(escrowId);
        assertEq(seller.balance, sellerBefore + AMOUNT);
    }

    function test_V2NewFeaturesWorkAfterUpgrade() public {
        uint256 escrowId = _createAndFund();

        EscrowV2 implV2 = new EscrowV2();
        vm.prank(owner);
        escrow.upgradeToAndCall(address(implV2), abi.encodeCall(EscrowV2.initializeV2, ()));
        EscrowV2 escrowV2 = EscrowV2(proxy);

        vm.prank(buyer);
        escrowV2.setEscrowTitle(escrowId, "Laptop purchase");
        assertEq(escrowV2.escrowTitles(escrowId), "Laptop purchase");

        uint256 newDeadline = deadline + 3 days;
        vm.prank(buyer);
        escrowV2.extendDeadline(escrowId, newDeadline);
        assertEq(escrowV2.getEscrow(escrowId).deadline, newDeadline);

        // Deadline can only move forwards.
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(EscrowV2.NewDeadlineNotLater.selector, newDeadline, deadline));
        escrowV2.extendDeadline(escrowId, deadline);
    }

    function test_OnlyOwnerCanUpgrade() public {
        EscrowV2 implV2 = new EscrowV2();
        vm.prank(stranger);
        vm.expectRevert(); // OwnableUnauthorizedAccount
        escrow.upgradeToAndCall(address(implV2), abi.encodeCall(EscrowV2.initializeV2, ()));

        assertEq(escrow.version(), 1); // Still V1.
    }
}
