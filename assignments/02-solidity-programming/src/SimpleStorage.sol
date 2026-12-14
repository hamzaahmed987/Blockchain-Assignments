// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title SimpleStorage
/// @notice Stores a single unsigned integer on-chain and lets anyone update it.
/// @dev This is the smallest useful smart contract: one piece of persistent
///      state, one function that writes it, and one function that reads it.
///      It demonstrates the core distinction in Ethereum between a
///      transaction (a signed, mined, gas-paying state change) and a call
///      (a free, local read of current state).
contract SimpleStorage {
    /// @notice Emitted every time the stored value changes.
    /// @dev Events are written to the transaction receipt's log. They are
    ///      cheap to emit, cannot be read by other contracts, and exist so
    ///      off-chain applications (frontends, indexers) can follow changes
    ///      without polling the contract.
    /// @param oldValue The value before the update.
    /// @param newValue The value after the update.
    /// @param updatedBy The account that sent the update transaction.
    event ValueChanged(uint256 oldValue, uint256 newValue, address indexed updatedBy);

    /// @dev The stored value. It lives in the contract's persistent storage,
    ///      so it survives between transactions and is replicated by every
    ///      node. It is private because reads go through {getValue}, which
    ///      keeps the public interface explicit and documented.
    uint256 private s_value;

    /// @notice Deploys the contract with a starting value.
    /// @dev The constructor runs exactly once, as part of the deployment
    ///      transaction, and its code is not stored on-chain afterwards.
    /// @param initialValue The value the contract starts with.
    constructor(uint256 initialValue) {
        s_value = initialValue;
    }

    /// @notice Replaces the stored value with a new one.
    /// @dev This is a state-changing function, so calling it requires a
    ///      transaction: it must be signed, it pays gas, and it takes effect
    ///      when mined into a block. The old value is captured before the
    ///      write so the event can report the full change.
    /// @param newValue The value to store.
    function setValue(uint256 newValue) external {
        uint256 oldValue = s_value;
        s_value = newValue;
        emit ValueChanged(oldValue, newValue, msg.sender);
    }

    /// @notice Returns the currently stored value.
    /// @dev `view` promises the function does not modify state. A node can
    ///      therefore answer it with a local `eth_call`: no signature, no
    ///      gas, no block needed, and the state is left untouched.
    /// @return The value currently held in storage.
    function getValue() external view returns (uint256) {
        return s_value;
    }
}
