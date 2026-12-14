// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {UupsCounterV1} from "../src/CounterV1.sol";
import {UupsCounterV2} from "../src/CounterV2.sol";
import {UupsCounterProxy} from "../src/CounterProxy.sol";

/// @title UupsProxyTest
/// @notice Tests for Assignment 16: UUPS upgradeable proxy.
/// @dev The story under test: deploy V1 behind a proxy, use it, upgrade the
///      same proxy address to V2, and prove the state survived while the new
///      functions appeared — plus the guards that keep the upgrade safe.
contract UupsProxyTest is TestBase {
    /// @notice The ERC-1967 implementation slot, for direct verification.
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    UupsCounterV1 internal v1;
    UupsCounterProxy internal proxy;
    address internal owner;
    address internal stranger;

    /// @notice Deploys V1 and a proxy initialised with owner + value 10.
    /// @dev The initialize call is ABI-encoded and handed to the proxy
    ///      constructor, which delegatecalls it so the values are written
    ///      into the proxy's storage atomically at deployment.
    function setUp() public {
        owner = vm.addr(1);
        stranger = vm.addr(2);
        vm.label(owner, "owner");
        vm.label(stranger, "stranger");

        v1 = new UupsCounterV1();
        bytes memory initData = abi.encodeWithSignature("initialize(address,uint256)", owner, uint256(10));
        proxy = new UupsCounterProxy(address(v1), initData);
    }

    /// @notice Helper: views the proxy through the V1 interface.
    /// @return The proxy address cast to the V1 implementation type. Calls
    ///         on it hit the proxy fallback and delegatecall into V1/V2.
    function _counterV1() internal view returns (UupsCounterV1) {
        return UupsCounterV1(address(proxy));
    }

    /// @notice Helper: views the proxy through the V2 interface.
    /// @return The proxy address cast to the V2 implementation type.
    function _counterV2() internal view returns (UupsCounterV2) {
        return UupsCounterV2(address(proxy));
    }

    /// @notice Initialisation through the proxy set owner and value, and the
    ///         proxy reports V1 as its implementation and version.
    function testProxyInitializesThroughProxy() public view {
        assertEq(_counterV1().owner(), owner);
        assertEq(_counterV1().value(), 10);
        assertTrue(_counterV1().initialized(), "proxy should be initialised");
        assertEq(_counterV1().version(), 1);
        assertEq(proxy.implementation(), address(v1));
    }

    /// @notice The implementation address really sits in the ERC-1967 slot.
    function testImplementationStoredInErc1967Slot() public view {
        // proxiableUUID is answered by the implementation itself and must
        // name the standard slot.
        assertEq(v1.proxiableUUID(), IMPLEMENTATION_SLOT);
    }

    /// @notice Ordinary V1 functions work through the proxy.
    function testSetValueAndIncrementThroughProxy() public {
        _counterV1().setValue(41);
        _counterV1().increment();
        assertEq(_counterV1().value(), 42);
    }

    /// @notice The full upgrade: same proxy address, value preserved, new V2
    ///         functions live, version now reports 2.
    function testUpgradeToV2PreservesStateAndAddsFunctions() public {
        // Build up some state under V1 first.
        _counterV1().setValue(21);
        address proxyAddressBefore = address(proxy);

        UupsCounterV2 v2 = new UupsCounterV2();
        vm.prank(owner);
        _counterV1().upgradeToAndCall(address(v2), "");

        // Same address, new implementation, old state intact.
        assertEq(address(proxy), proxyAddressBefore);
        assertEq(proxy.implementation(), address(v2));
        assertEq(_counterV2().value(), 21);
        assertEq(_counterV2().owner(), owner);
        assertEq(_counterV2().version(), 2);

        // New V2 behaviour works against the preserved state.
        _counterV2().double();
        assertEq(_counterV2().value(), 42);
        _counterV2().decrement();
        assertEq(_counterV2().value(), 41);
        // And the original V1 functions still work after the upgrade.
        _counterV2().increment();
        assertEq(_counterV2().value(), 42);
    }

    /// @notice Only the owner may upgrade; a stranger's attempt reverts and
    ///         the proxy keeps pointing at V1.
    function testNonOwnerCannotUpgrade() public {
        UupsCounterV2 v2 = new UupsCounterV2();

        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(UupsCounterV1.NotOwner.selector, stranger));
        _counterV1().upgradeToAndCall(address(v2), "");

        assertEq(proxy.implementation(), address(v1));
        assertEq(_counterV1().version(), 1);
    }

    /// @notice Initialise can run only once through the proxy, so ownership
    ///         cannot be seized by re-initialising.
    function testInitializeTwiceReverts() public {
        vm.prank(stranger);
        vm.expectRevert(UupsCounterV1.AlreadyInitialized.selector);
        _counterV1().initialize(stranger, 999);

        assertEq(_counterV1().owner(), owner);
        assertEq(_counterV1().value(), 10);
    }

    /// @notice Calling the V1 implementation directly changes only its own
    ///         storage; the proxy's state is completely separate.
    function testDirectImplementationCallsDoNotAffectProxy() public {
        v1.setValue(555);
        v1.increment();

        assertEq(v1.value(), 556);
        assertEq(_counterV1().value(), 10);
        // The implementation was locked at construction: it has no owner and
        // cannot be initialised by anyone.
        assertEq(v1.owner(), address(0));
        vm.expectRevert(UupsCounterV1.AlreadyInitialized.selector);
        v1.initialize(stranger, 1);
    }

    /// @notice The upgrade function refuses to run directly on the
    ///         implementation; it only makes sense through the proxy.
    function testUpgradeDirectlyOnImplementationReverts() public {
        UupsCounterV2 v2 = new UupsCounterV2();
        vm.expectRevert(UupsCounterV1.OnlyThroughProxy.selector);
        v1.upgradeToAndCall(address(v2), "");
    }

    /// @notice Upgrading to a contract that is not a UUPS implementation is
    ///         rejected, protecting the proxy from being bricked.
    function testUpgradeToNonUupsContractReverts() public {
        // The proxy itself does not implement proxiableUUID as an
        // implementation (calling it through the proxy reverts), so it is
        // rejected as an upgrade target.
        vm.prank(owner);
        vm.expectRevert(abi.encodeWithSelector(UupsCounterV1.NotUupsImplementation.selector, address(proxy)));
        _counterV1().upgradeToAndCall(address(proxy), "");

        assertEq(proxy.implementation(), address(v1));
    }

    /// @notice An upgrade can run a migration call against the new code in
    ///         the same transaction (here: double the preserved value).
    function testUpgradeWithMigrationCall() public {
        _counterV1().setValue(30);
        UupsCounterV2 v2 = new UupsCounterV2();

        bytes memory migration = abi.encodeWithSignature("double()");
        vm.prank(owner);
        _counterV1().upgradeToAndCall(address(v2), migration);

        assertEq(_counterV2().version(), 2);
        assertEq(_counterV2().value(), 60);
    }
}
