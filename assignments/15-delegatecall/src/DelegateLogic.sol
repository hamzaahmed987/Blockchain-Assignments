// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title DelegateLogic
/// @notice Contract "B" in this assignment: the logic contract whose code is
///         executed by contract A through `delegatecall`.
/// @dev The storage layout declared here is a contract between this file and
///      {DelegateCaller}: slot 0 is `value`, slot 1 is `lastSender`. When A
///      delegatecalls into this code, the `SSTORE` instructions write into
///      A's storage at those same slots, so A must declare the same
///      variables in the same order with the same types. Changing the order
///      in either contract silently corrupts the other's data — this is the
///      single most important rule of `delegatecall` and of proxies.
contract DelegateLogic {
    /// @notice Emitted when {setValue} runs.
    /// @param sender The `msg.sender` the code observed. Under `delegatecall`
    ///        this is the original external caller, preserved by the EVM.
    /// @param newValue The value that was stored.
    event DelegateValueSet(address indexed sender, uint256 newValue);

    /// @notice Storage slot 0: the stored value.
    uint256 public value;

    /// @notice Storage slot 1: who the code saw as `msg.sender`.
    address public lastSender;

    /// @notice Stores `newValue` and records `msg.sender`.
    /// @dev Called directly, this writes this contract's own storage and
    ///      `msg.sender` is whoever called. Called through `delegatecall`
    ///      from {DelegateCaller}, the same bytecode writes the *caller's*
    ///      storage while `msg.sender` is still the original external
    ///      caller — the code runs "as if" it were part of contract A.
    /// @param newValue The value to store in slot 0.
    /// @return The value that was stored.
    function setValue(uint256 newValue) external returns (uint256) {
        value = newValue;
        lastSender = msg.sender;
        emit DelegateValueSet(msg.sender, newValue);
        return newValue;
    }
}
