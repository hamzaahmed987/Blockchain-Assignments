// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {FeeStablecoin} from "../src/FeeStablecoin.sol";
import {FeeCollateralToken} from "../src/FeeCollateralToken.sol";
import {FeeMockPriceFeed} from "../src/FeeMockPriceFeed.sol";
import {FeeEngineV1} from "../src/FeeEngineV1.sol";
import {FeeEngineV2} from "../src/FeeEngineV2.sol";
import {FeeEngineProxy} from "../src/FeeEngineProxy.sol";

/// @title FeeEngineUpgradeTest
/// @notice Tests for Assignment 19. The story in numbers: collateral costs
///         $2,000, a borrower deposits 10 tokens ($20,000) and mints 5,000
///         fee-free under V1 (treasury: 0, health factor 2.0). The owner
///         upgrades the proxy to V2 with a treasury. The same proxy address
///         still reports 10 collateral and 5,000 debt, and the next mint of
///         100 sends exactly 1e18 to the treasury, 100 to the borrower, and
///         raises the debt by exactly 101, to 5,101.
contract FeeEngineUpgradeTest is TestBase {
    FeeStablecoin internal stablecoin;
    FeeCollateralToken internal collateral;
    FeeMockPriceFeed internal feed;
    FeeEngineV1 internal implementationV1;
    FeeEngineProxy internal proxy;
    FeeEngineV1 internal engine; // the proxy, spoken to with the V1 interface

    address internal borrower = address(0xB0B);
    address internal treasury = address(0x7EA5);
    address internal attacker = address(0xBAD);

    uint256 internal constant DEPOSIT = 10 ether;
    uint256 internal constant MINT = 5_000 ether;

    /// @notice Deploys V1 behind the proxy and gives the stablecoin's
    ///         ownership to the proxy, exactly as the deploy script does.
    ///         The test contract is the deployer, hence the engine owner.
    function setUp() public {
        stablecoin = new FeeStablecoin();
        collateral = new FeeCollateralToken();
        feed = new FeeMockPriceFeed(2000e8); // $2,000
        implementationV1 = new FeeEngineV1();

        bytes memory initData =
            abi.encodeCall(FeeEngineV1.initialize, (address(stablecoin), address(collateral), address(feed)));
        proxy = new FeeEngineProxy(address(implementationV1), initData);
        engine = FeeEngineV1(address(proxy));

        // Mint/burn rights belong to the proxy address, so they survive the
        // upgrade to V2 without touching the token.
        stablecoin.transferOwnership(address(proxy));

        collateral.mint(borrower, 100 ether);
        vm.label(borrower, "borrower");
        vm.label(treasury, "treasury");
    }

    /// @dev Opens the standard V1 position: deposit 10, mint 5,000.
    function _openPositionUnderV1() internal {
        vm.startPrank(borrower);
        collateral.approve(address(proxy), DEPOSIT);
        engine.depositAndMint(DEPOSIT, MINT);
        vm.stopPrank();
    }

    /// @dev Upgrades the proxy to a fresh V2 with the treasury set, the way
    ///      the owner does it in production.
    function _upgradeToV2() internal returns (FeeEngineV2 engineV2) {
        FeeEngineV2 implementationV2 = new FeeEngineV2();
        bytes memory initV2Data = abi.encodeCall(FeeEngineV2.initializeV2, (treasury));
        engine.upgradeToAndCall(address(implementationV2), initV2Data);
        engineV2 = FeeEngineV2(address(proxy));
    }

    /*//////////////////////////////////////////////////////////////
                        V1 BEHAVIOUR
    //////////////////////////////////////////////////////////////*/

    /// @notice Under V1 minting is fee-free: debt equals amount received and
    ///         the treasury (not even set yet) holds nothing.
    function testV1MintIsFeeFree() public {
        assertEq(engine.version(), 1);
        assertEq(engine.treasury(), address(0));
        assertEq(proxy.implementation(), address(implementationV1));

        _openPositionUnderV1();

        assertEq(stablecoin.balanceOf(borrower), MINT);
        assertEq(stablecoin.balanceOf(treasury), 0);
        assertEq(engine.getDebtOf(borrower), MINT);
        assertEq(engine.getCollateralBalanceOf(borrower), DEPOSIT);
        assertEq(engine.getAccountCollateralValue(borrower), 20_000 ether);
        assertEq(engine.getHealthFactor(borrower), 2 ether); // 10000/5000
    }

    /// @notice The bare implementation refuses initialization, and the proxy
    ///         refuses a second `initialize`: initializers run exactly once.
    function testInitializeRunsOnlyOnce() public {
        vm.expectRevert(FeeEngineV1.FeeEngine__AlreadyInitialized.selector);
        implementationV1.initialize(address(stablecoin), address(collateral), address(feed));

        vm.expectRevert(FeeEngineV1.FeeEngine__AlreadyInitialized.selector);
        engine.initialize(address(stablecoin), address(collateral), address(feed));
    }

    /*//////////////////////////////////////////////////////////////
                        THE UPGRADE
    //////////////////////////////////////////////////////////////*/

    /// @notice The heart of the assignment: after upgrading, the proxy
    ///         address is unchanged and the borrower's collateral and debt
    ///         are preserved to the wei, while the version reads 2 and the
    ///         treasury is set.
    function testUpgradePreservesPositionExactly() public {
        _openPositionUnderV1();

        address proxyBefore = address(proxy);
        uint256 collateralBefore = engine.getCollateralBalanceOf(borrower);
        uint256 debtBefore = engine.getDebtOf(borrower);
        uint256 healthBefore = engine.getHealthFactor(borrower);

        FeeEngineV2 engineV2 = _upgradeToV2();

        assertEq(address(proxy), proxyBefore);
        assertEq(engineV2.version(), 2);
        assertEq(engineV2.treasury(), treasury);
        assertTrue(proxy.implementation() != address(implementationV1));
        assertEq(engineV2.getCollateralBalanceOf(borrower), collateralBefore);
        assertEq(engineV2.getDebtOf(borrower), debtBefore);
        assertEq(engineV2.getHealthFactor(borrower), healthBefore);
        assertEq(stablecoin.balanceOf(borrower), MINT);
        // The collateral itself never moved: it sits in the proxy throughout.
        assertEq(collateral.balanceOf(address(proxy)), DEPOSIT);
    }

    /// @notice Only the owner may upgrade; anyone else is rejected and the
    ///         implementation stays on V1.
    function testNonOwnerUpgradeReverts() public {
        FeeEngineV2 implementationV2 = new FeeEngineV2();
        bytes memory initV2Data = abi.encodeCall(FeeEngineV2.initializeV2, (treasury));

        vm.prank(attacker);
        vm.expectRevert(FeeEngineV1.FeeEngine__NotOwner.selector);
        engine.upgradeToAndCall(address(implementationV2), initV2Data);

        assertEq(proxy.implementation(), address(implementationV1));
        assertEq(engine.version(), 1);
    }

    /// @notice `initializeV2` is a one-shot reinitializer: running it a
    ///         second time (even as the owner) reverts, so the treasury can
    ///         never be quietly swapped through it.
    function testInitializeV2TwiceReverts() public {
        FeeEngineV2 engineV2 = _upgradeToV2();
        vm.expectRevert(FeeEngineV1.FeeEngine__AlreadyInitialized.selector);
        engineV2.initializeV2(attacker);
        assertEq(engineV2.treasury(), treasury);
    }

    /*//////////////////////////////////////////////////////////////
                        V2 FEE BEHAVIOUR
    //////////////////////////////////////////////////////////////*/

    /// @notice After the upgrade, minting 100 sends exactly 1e18 to the
    ///         treasury, exactly 100 to the borrower, and raises the debt by
    ///         exactly 101 (5,000 -> 5,101). The health factor accounts for
    ///         the fee debt: (20000 * 50%) / 5101.
    function testV2MintChargesFlatOneDollarFee() public {
        _openPositionUnderV1();
        FeeEngineV2 engineV2 = _upgradeToV2();

        vm.prank(borrower);
        engineV2.mintDsc(100 ether);

        assertEq(stablecoin.balanceOf(treasury), 1e18); // exactly $1
        assertEq(stablecoin.balanceOf(borrower), MINT + 100 ether);
        assertEq(engineV2.getDebtOf(borrower), 5_101 ether);
        assertEq(stablecoin.totalSupply(), 5_101 ether);

        // Health factor with the fee included in the debt:
        // (20000 * 50%) / 5101, in 18-decimal fixed point.
        uint256 countedBacking = 10_000 ether;
        uint256 expectedHealthFactor = (countedBacking * 1e18) / engineV2.getDebtOf(borrower);
        assertEq(engineV2.getHealthFactor(borrower), expectedHealthFactor);
        // And it is strictly lower than the no-fee figure 10000/5100.
        uint256 noFeeDebt = 5_100 ether;
        assertLt(engineV2.getHealthFactor(borrower), (countedBacking * 1e18) / noFeeDebt);
    }

    /// @notice Every mint pays the fee, however small: two mints of 1 each
    ///         send 2e18 to the treasury in total and add 4 to the debt.
    function testEveryMintPaysTheFee() public {
        _openPositionUnderV1();
        FeeEngineV2 engineV2 = _upgradeToV2();

        vm.startPrank(borrower);
        engineV2.mintDsc(1 ether);
        engineV2.mintDsc(1 ether);
        vm.stopPrank();

        assertEq(stablecoin.balanceOf(treasury), 2e18);
        assertEq(stablecoin.balanceOf(borrower), MINT + 2 ether);
        assertEq(engineV2.getDebtOf(borrower), MINT + 4 ether);
    }

    /// @notice The fee counts towards the borrowing limit: with 1 token of
    ///         collateral ($2,000, counted backing $1,000) a mint of exactly
    ///         1,000 would fit fee-free, but with the $1 fee the debt would
    ///         be 1,001 and the health factor 1000/1001 < 1, so it reverts.
    ///         Minting 999 fits exactly: debt 1,000, health factor 1.0.
    function testFeeCountsTowardsBorrowingLimit() public {
        _upgradeToV2();
        FeeEngineV2 engineV2 = FeeEngineV2(address(proxy));

        vm.startPrank(borrower);
        collateral.approve(address(proxy), 1 ether);
        engineV2.depositCollateral(1 ether);

        vm.expectRevert();
        engineV2.mintDsc(1_000 ether);

        engineV2.mintDsc(999 ether);
        vm.stopPrank();

        assertEq(engineV2.getDebtOf(borrower), 1_000 ether);
        assertEq(stablecoin.balanceOf(borrower), 999 ether);
        assertEq(stablecoin.balanceOf(treasury), 1e18);
        assertEq(engineV2.getHealthFactor(borrower), 1 ether);
    }

    /// @notice Inherited V1 behaviour keeps working under V2: the borrower
    ///         can repay debt and withdraw collateral through the same proxy
    ///         after the upgrade.
    function testBurnAndRedeemStillWorkAfterUpgrade() public {
        _openPositionUnderV1();
        FeeEngineV2 engineV2 = _upgradeToV2();

        vm.startPrank(borrower);
        stablecoin.approve(address(proxy), MINT);
        engineV2.burnDsc(MINT);
        engineV2.redeemCollateral(DEPOSIT);
        vm.stopPrank();

        assertEq(engineV2.getDebtOf(borrower), 0);
        assertEq(engineV2.getCollateralBalanceOf(borrower), 0);
        assertEq(stablecoin.totalSupply(), 0);
        assertEq(collateral.balanceOf(borrower), 100 ether);
    }

    /// @notice Zero-amount calls revert under both versions.
    function testZeroAmountsRevert() public {
        vm.startPrank(borrower);
        vm.expectRevert(FeeEngineV1.FeeEngine__NeedsMoreThanZero.selector);
        engine.depositCollateral(0);
        vm.expectRevert(FeeEngineV1.FeeEngine__NeedsMoreThanZero.selector);
        engine.mintDsc(0);
        vm.stopPrank();

        FeeEngineV2 engineV2 = _upgradeToV2();
        vm.prank(borrower);
        vm.expectRevert(FeeEngineV1.FeeEngine__NeedsMoreThanZero.selector);
        engineV2.mintDsc(0);
        assertEq(stablecoin.balanceOf(treasury), 0);
    }
}
