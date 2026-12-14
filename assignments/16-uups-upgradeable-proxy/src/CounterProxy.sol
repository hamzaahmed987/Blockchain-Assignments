// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title UupsCounterProxy
/// @notice A minimal ERC-1967 proxy: the permanent address users interact
///         with, forwarding every call to the current implementation.
/// @dev The proxy holds all the state and the ETH; the implementation holds
///      only code. The fallback delegatecalls into the implementation, so
///      the implementation's code reads and writes *this* contract's storage
///      with the original caller preserved as `msg.sender` (Assignment 15's
///      mechanism, put to work).
///
///      The implementation address lives in the ERC-1967 slot — a
///      pseudorandom storage slot derived from a hash — instead of slot 0,
///      so it can never collide with the implementation's own variables,
///      which Solidity lays out sequentially from slot 0.
///
///      This proxy is intentionally tiny because it is a UUPS proxy: the
///      upgrade logic lives in the implementation (see
///      `UupsCounterV1.upgradeToAndCall`), not here. A transparent proxy
///      would instead carry admin functions in the proxy itself.
contract UupsCounterProxy {
    /// @notice The ERC-1967 implementation slot:
    ///         `bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1)`.
    bytes32 internal constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /// @notice Emitted when the proxy is first pointed at an implementation.
    /// @param implementation The initial implementation contract.
    event Upgraded(address indexed implementation);

    /// @notice Deploys the proxy pointing at `implementationAddress` and
    ///         immediately runs `initData` against it.
    /// @dev Initialising inside the constructor closes the window where an
    ///      attacker could call `initialize` first and seize ownership: by
    ///      the time the proxy address exists, it is already initialised.
    /// @param implementationAddress The V1 implementation contract.
    /// @param initData ABI-encoded `initialize(owner, initialValue)` call,
    ///        delegatecalled so the values land in the proxy's storage.
    constructor(address implementationAddress, bytes memory initData) {
        assembly {
            sstore(IMPLEMENTATION_SLOT, implementationAddress)
        }
        emit Upgraded(implementationAddress);

        if (initData.length > 0) {
            (bool success, bytes memory returnData) = implementationAddress.delegatecall(initData);
            if (!success) {
                // Surface the implementation's exact revert reason.
                assembly {
                    revert(add(returnData, 0x20), mload(returnData))
                }
            }
        }
    }

    /// @notice Returns the current implementation address.
    /// @dev A convenience reader for the ERC-1967 slot. It cannot clash with
    ///      implementation functions because the counter defines no
    ///      `implementation()` of its own; calls matching this selector are
    ///      answered by the proxy, everything else falls through to the
    ///      fallback and is delegatecalled.
    /// @return The implementation the proxy currently forwards to.
    function implementation() external view returns (address) {
        address current;
        assembly {
            current := sload(IMPLEMENTATION_SLOT)
        }
        return current;
    }

    /// @notice Forwards every call to the implementation via delegatecall.
    /// @dev Written in assembly because Solidity cannot express "delegatecall
    ///      with the exact calldata I received and return whatever comes
    ///      back, success or revert" at a higher level. The steps are:
    ///      copy calldata to memory, delegatecall, copy return data back,
    ///      then return it on success or revert with it on failure.
    fallback() external payable {
        assembly {
            // Load the implementation address from the ERC-1967 slot.
            let impl := sload(IMPLEMENTATION_SLOT)

            // Copy the full incoming calldata to memory starting at 0.
            calldatacopy(0, 0, calldatasize())

            // Delegatecall: run the implementation's code against this
            // proxy's storage, preserving msg.sender and msg.value.
            let success := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)

            // Copy whatever the implementation returned (or reverted with).
            returndatacopy(0, 0, returndatasize())

            // Hand the bytes back verbatim: return on success, revert on
            // failure, so callers see the implementation's exact behaviour.
            switch success
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }

    /// @notice Accepts plain ETH transfers. The balance belongs to the proxy
    ///         and therefore survives upgrades, like its storage does.
    receive() external payable {}
}
