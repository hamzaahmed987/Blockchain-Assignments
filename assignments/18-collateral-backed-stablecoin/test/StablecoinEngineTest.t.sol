// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {DscToken} from "../src/DscToken.sol";
import {CollateralToken} from "../src/CollateralToken.sol";
import {MockPriceFeed} from "../src/MockPriceFeed.sol";
import {StablecoinEngine} from "../src/StablecoinEngine.sol";

/// @title StablecoinEngineTest
/// @notice Tests for Assignment 18, built around one worked example:
///         collateral starts at $2,000, the borrower deposits 10 tokens
///         ($20,000) and mints 5,000 DSC, giving a health factor of exactly
///         2.0. The price then falls to $1,000 (health factor exactly 1.0,
///         the boundary) and to $900 (health factor 0.9, liquidatable).
contract StablecoinEngineTest is TestBase {
    DscToken internal dsc;
    CollateralToken internal collateral;
    MockPriceFeed internal feed;
    StablecoinEngine internal engine;

    address internal borrower = address(0xB0B);
    address internal liquidator = address(0x11CE);

    uint256 internal constant STARTING_PRICE = 2000e8; // $2,000, 8 decimals
    uint256 internal constant DEPOSIT = 10 ether; // 10 collateral tokens
    uint256 internal constant MINT = 5000 ether; // 5,000 DSC

    /// @notice Deploys the system and hands DSC ownership to the engine,
    ///         exactly as the deploy script does.
    function setUp() public {
        dsc = new DscToken();
        collateral = new CollateralToken();
        feed = new MockPriceFeed(int256(STARTING_PRICE));
        engine = new StablecoinEngine(address(dsc), address(collateral), address(feed));
        dsc.transferOwnership(address(engine));

        collateral.mint(borrower, 100 ether);
        collateral.mint(liquidator, 100 ether);
        vm.label(borrower, "borrower");
        vm.label(liquidator, "liquidator");
    }

    /// @dev Opens the standard position: deposit 10, mint 5,000.
    function _openStandardPosition() internal {
        vm.startPrank(borrower);
        collateral.approve(address(engine), DEPOSIT);
        engine.depositAndMint(DEPOSIT, MINT);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                        PRICE CONVERSIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice 10 tokens at $2,000 are worth exactly $20,000, and $5,000
    ///         buys exactly 2.5 tokens. This proves the 8-to-18 decimal
    ///         precision handling in both directions.
    function testPriceConversions() public {
        assertEq(engine.getUsdValue(10 ether), 20_000 ether);
        assertEq(engine.getUsdValue(1 ether), 2_000 ether);
        assertEq(engine.getTokenAmountFromUsd(5_000 ether), 2.5 ether);
        assertEq(engine.getTokenAmountFromUsd(2_000 ether), 1 ether);
    }

    /*//////////////////////////////////////////////////////////////
                        DEPOSIT AND MINT
    //////////////////////////////////////////////////////////////*/

    /// @notice Depositing 10 tokens ($20,000) and minting 5,000 DSC leaves
    ///         a health factor of (20000 * 50%) / 5000 = 2.0 exactly.
    function testDepositAndMintHealthFactorIsTwo() public {
        _openStandardPosition();

        assertEq(dsc.balanceOf(borrower), MINT);
        assertEq(engine.getCollateralBalanceOf(borrower), DEPOSIT);
        assertEq(engine.getDscMintedOf(borrower), MINT);
        assertEq(engine.getAccountCollateralValue(borrower), 20_000 ether);
        assertEq(engine.getHealthFactor(borrower), 2 ether); // 2.0

        (uint256 debt, uint256 value) = engine.getAccountInformation(borrower);
        assertEq(debt, MINT);
        assertEq(value, 20_000 ether);
    }

    /// @notice Deposit and mint also work as separate steps, and a user with
    ///         collateral but no debt has infinite health.
    function testDepositThenMintSeparately() public {
        vm.startPrank(borrower);
        collateral.approve(address(engine), DEPOSIT);
        engine.depositCollateral(DEPOSIT);
        assertEq(engine.getHealthFactor(borrower), type(uint256).max);
        engine.mintDsc(MINT);
        vm.stopPrank();

        assertEq(dsc.balanceOf(borrower), MINT);
        assertEq(engine.getHealthFactor(borrower), 2 ether);
    }

    /// @notice The maximum mint against $20,000 of collateral is $10,000 of
    ///         DSC (health factor exactly 1.0). One wei more reverts.
    function testMintingBeyondLimitReverts() public {
        vm.startPrank(borrower);
        collateral.approve(address(engine), DEPOSIT);
        engine.depositCollateral(DEPOSIT);

        // 10,001 DSC against $10,000 of counted backing: health factor
        // 10000/10001 < 1, so the mint must revert and create nothing.
        vm.expectRevert();
        engine.mintDsc(10_001 ether);
        assertEq(dsc.balanceOf(borrower), 0);
        assertEq(engine.getDscMintedOf(borrower), 0);

        // Exactly at the limit succeeds with health factor exactly 1.0.
        engine.mintDsc(10_000 ether);
        vm.stopPrank();
        assertEq(engine.getHealthFactor(borrower), 1 ether);
    }

    /// @notice Only the engine may mint DSC; a user calling the token
    ///         directly is rejected, which is what protects the peg.
    function testOnlyEngineCanMintDsc() public {
        vm.prank(borrower);
        vm.expectRevert(DscToken.DscToken__NotOwner.selector);
        dsc.mint(borrower, 1 ether);
    }

    /*//////////////////////////////////////////////////////////////
                        PRICE MOVES AND LIQUIDATION
    //////////////////////////////////////////////////////////////*/

    /// @notice At $1,000 the standard position sits exactly on the boundary:
    ///         collateral $10,000, counted backing $5,000, debt 5,000, health
    ///         factor exactly 1.0. It cannot be liquidated yet, but minting
    ///         or redeeming anything more would break it.
    function testHealthFactorBoundaryAtThousandDollars() public {
        _openStandardPosition();
        feed.updateAnswer(1000e8);

        assertEq(engine.getAccountCollateralValue(borrower), 10_000 ether);
        assertEq(engine.getHealthFactor(borrower), 1 ether);

        vm.prank(liquidator);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__HealthFactorOk.selector);
        engine.liquidate(borrower, 1 ether);

        vm.startPrank(borrower);
        vm.expectRevert();
        engine.mintDsc(1 ether);
        vm.expectRevert();
        engine.redeemCollateral(1 ether);
        vm.stopPrank();
    }

    /// @notice At $900 the health factor is 4500/5000 = 0.9 and liquidation
    ///         pays out exactly: covering 2,000 DSC buys 2.222... tokens of
    ///         collateral plus a 10% bonus of 0.222... tokens.
    function testLiquidationPaysBonusAndRestoresHealth() public {
        _openStandardPosition();

        // The liquidator opens a much larger position first (100 tokens,
        // 5,000 DSC) so they hold DSC to cover with and stay healthy
        // themselves after the price drop.
        vm.startPrank(liquidator);
        collateral.approve(address(engine), 100 ether);
        engine.depositAndMint(100 ether, MINT);
        vm.stopPrank();

        feed.updateAnswer(900e8); // price crashes to $900
        assertEq(engine.getAccountCollateralValue(borrower), 9_000 ether);
        assertEq(engine.getHealthFactor(borrower), 0.9 ether);

        uint256 liquidatorCollateralBefore = collateral.balanceOf(liquidator);

        vm.startPrank(liquidator);
        dsc.approve(address(engine), 2_000 ether);
        engine.liquidate(borrower, 2_000 ether);
        vm.stopPrank();

        // Exact payout: 2000/900 = 2.222... tokens, bonus 10% = 0.222...,
        // total 2.444... tokens, with integer-division truncation.
        uint256 expectedSeized = 2_444_444_444_444_444_444;
        assertEq(collateral.balanceOf(liquidator) - liquidatorCollateralBefore, expectedSeized);
        assertEq(dsc.balanceOf(liquidator), MINT - 2_000 ether);

        // Borrower: debt 5,000 -> 3,000, collateral 10 -> 7.555... tokens.
        assertEq(engine.getDscMintedOf(borrower), 3_000 ether);
        assertEq(engine.getCollateralBalanceOf(borrower), DEPOSIT - expectedSeized);

        // New health factor: (7.555... * 900 * 50%) / 3000 = 1.133..., back
        // above 1.0 and strictly better than the 0.9 it started from.
        uint256 newHealthFactor = engine.getHealthFactor(borrower);
        assertGt(newHealthFactor, 1 ether);
        assertGt(newHealthFactor, 0.9 ether);
        assertEq(newHealthFactor, 1_133_333_333_333_333_333);
    }

    /// @notice A healthy position cannot be liquidated at all.
    function testLiquidatingHealthyPositionReverts() public {
        _openStandardPosition();
        vm.prank(liquidator);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__HealthFactorOk.selector);
        engine.liquidate(borrower, 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                        BURN AND REDEEM
    //////////////////////////////////////////////////////////////*/

    /// @notice Repaying half the debt doubles the health factor from 2.0 to
    ///         (20000 * 50%) / 2500 = 4.0, and the burned DSC leaves supply.
    function testBurnDscImprovesHealthFactor() public {
        _openStandardPosition();

        vm.startPrank(borrower);
        dsc.approve(address(engine), 2_500 ether);
        engine.burnDsc(2_500 ether);
        vm.stopPrank();

        assertEq(engine.getDscMintedOf(borrower), 2_500 ether);
        assertEq(dsc.balanceOf(borrower), 2_500 ether);
        assertEq(dsc.totalSupply(), 2_500 ether);
        assertEq(engine.getHealthFactor(borrower), 4 ether);
    }

    /// @notice Withdrawing collateral while keeping health factor at or
    ///         above 1.0 works; withdrawing so much that it drops below
    ///         1.0 reverts. From 10 tokens / 5,000 DSC, redeeming 5 tokens
    ///         leaves $10,000 backing 5,000 DSC: health factor exactly 1.0.
    function testRedeemCollateralRespectsHealthFactor() public {
        _openStandardPosition();

        vm.startPrank(borrower);
        vm.expectRevert(); // redeeming 6 leaves $8,000 vs 5,000 debt: HF 0.8
        engine.redeemCollateral(6 ether);

        engine.redeemCollateral(5 ether);
        vm.stopPrank();

        assertEq(engine.getCollateralBalanceOf(borrower), 5 ether);
        assertEq(engine.getHealthFactor(borrower), 1 ether);
    }

    /// @notice Closing a position in one call: repay all 5,000 DSC and take
    ///         all 10 collateral tokens back. Debt and supply return to zero.
    function testRedeemForDscClosesPosition() public {
        _openStandardPosition();
        uint256 collateralBefore = collateral.balanceOf(borrower);

        vm.startPrank(borrower);
        dsc.approve(address(engine), MINT);
        engine.redeemForDsc(MINT, DEPOSIT);
        vm.stopPrank();

        assertEq(engine.getDscMintedOf(borrower), 0);
        assertEq(engine.getCollateralBalanceOf(borrower), 0);
        assertEq(dsc.balanceOf(borrower), 0);
        assertEq(dsc.totalSupply(), 0);
        assertEq(collateral.balanceOf(borrower), collateralBefore + DEPOSIT);
        assertEq(engine.getHealthFactor(borrower), type(uint256).max);
    }

    /*//////////////////////////////////////////////////////////////
                        INPUT VALIDATION
    //////////////////////////////////////////////////////////////*/

    /// @notice Every entry point rejects a zero amount.
    function testZeroAmountsRevert() public {
        vm.startPrank(borrower);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.depositCollateral(0);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.mintDsc(0);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.burnDsc(0);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.redeemCollateral(0);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.depositAndMint(0, 1 ether);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.redeemForDsc(1 ether, 0);
        vm.stopPrank();

        vm.prank(liquidator);
        vm.expectRevert(StablecoinEngine.StablecoinEngine__NeedsMoreThanZero.selector);
        engine.liquidate(borrower, 0);
    }
}
