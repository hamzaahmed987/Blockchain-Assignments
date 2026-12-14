// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {UupsCounterV1} from "./CounterV1.sol";

/// @title UupsCounterV2
/// @notice Version 2 of the upgradeable counter: same storage, more features.
/// @dev V2 inherits V1 rather than redeclaring its variables. Inheritance is
///      the safest way to respect the storage-layout rule: `owner` stays in
///      slot 0, `value` in slot 1 and `initialized` in slot 2, exactly where
///      the proxy already holds the live data, and the upgrade function,
///      access control and initialisation guard are carried over unchanged.
///      V2 only *adds* functions — decrement and double — which is precisely
///      what an upgrade is for: new behaviour at the same address, with the
///      old state intact.
///
///      If V2 ever needed new state variables, they would be declared here,
///      after the inherited ones, so they land in fresh slots (3, 4, …) and
///      never shift the existing layout.
contract UupsCounterV2 is UupsCounterV1 {
    /// @notice Decreases the counter by one. New in V2.
    /// @dev Reverts on underflow (Solidity 0.8 checked arithmetic) when the
    ///      value is already zero, rather than wrapping to a huge number.
    function decrement() external {
        value -= 1;
        emit ValueChanged(value);
    }

    /// @notice Doubles the counter. New in V2.
    function double() external {
        value *= 2;
        emit ValueChanged(value);
    }

    /// @notice The implementation version, now 2.
    /// @dev Reading `version()` through the proxy before and after the
    ///      upgrade (1, then 2) is the simplest proof the new code is live.
    /// @return The version number, 2 for this implementation.
    function version() external pure override returns (uint256) {
        return 2;
    }
}
