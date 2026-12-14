// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title FoundryCounter
/// @notice A simple counter used to learn the full Foundry workflow:
///         writing, testing, deploying and interacting with a contract
///         (Assignment 8).
/// @dev The contract is deliberately small so the focus stays on the tooling:
///      `forge build` compiles it, `forge test` runs its test suite,
///      `forge script` deploys it to Anvil or a testnet, and `cast` reads
///      and writes its state from the command line. The one piece of real
///      logic is the guard in `decrement`: the counter can never go below
///      zero, and trying to push it there reverts with a custom error.
contract FoundryCounter {
    /// @notice Thrown when `decrement` is called while the counter is zero.
    /// @dev A custom error is cheaper than a revert string and lets tests and
    ///      frontends identify this exact failure by its selector.
    error CounterAtZero();

    /// @notice Emitted whenever the counter value changes.
    /// @param newValue The counter value after the change.
    event NumberChanged(uint256 newValue);

    /// @dev The current counter value. Kept private with an explicit getter
    ///      so the read interface (`number()`) is part of the documented API.
    uint256 private _number;

    /// @notice Creates the counter starting at zero.
    constructor() {
        _number = 0;
    }

    /// @notice Returns the current counter value.
    /// @return value The current number.
    function number() external view returns (uint256 value) {
        return _number;
    }

    /// @notice Sets the counter to an exact value.
    /// @param newNumber The value to store.
    function setNumber(uint256 newNumber) external {
        _number = newNumber;
        emit NumberChanged(newNumber);
    }

    /// @notice Increases the counter by one.
    function increment() external {
        _number += 1;
        emit NumberChanged(_number);
    }

    /// @notice Decreases the counter by one.
    /// @dev Reverts with `CounterAtZero` when the counter is already zero.
    ///      Solidity 0.8 would also revert on the underflow itself, but the
    ///      explicit check gives a clear, named error instead of a generic
    ///      arithmetic panic — and the test suite asserts on that error.
    function decrement() external {
        if (_number == 0) revert CounterAtZero();
        _number -= 1;
        emit NumberChanged(_number);
    }
}
