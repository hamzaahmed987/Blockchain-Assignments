// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title FeeEngineProxy
/// @notice A minimal ERC-1967 proxy for the Assignment 19 engine. This is
///         the address users, the stablecoin token and the collateral token
///         all know; it holds every byte of state and forwards every call to
///         the current implementation with `delegatecall`.
/// @dev Why delegatecall matters: the implementation's code runs against the
///      proxy's storage with the original `msg.sender` preserved. Upgrading
///      therefore means changing one storage slot (the implementation
///      address) while balances, debts and the owner stay exactly where they
///      were. The slot is the ERC-1967 slot,
///      keccak256("eip1967.proxy.implementation") - 1, chosen so it can never
///      collide with the implementation's own storage variables.
contract FeeEngineProxy {
    /// @notice Emitted when the implementation is set at deployment.
    event Upgraded(address indexed implementation);

    /// @notice The initializer call during deployment reverted.
    error FeeEngineProxy__InitializationFailed();

    /// @notice A zero implementation address was passed.
    error FeeEngineProxy__ZeroImplementation();

    /// @notice ERC-1967 implementation slot.
    bytes32 private constant IMPLEMENTATION_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /// @notice Deploys the proxy pointing at `implementation` and immediately
    ///         delegatecalls `data` (the encoded `initialize(...)` call) so
    ///         the engine is initialized in the same transaction it appears.
    /// @param implementationAddress Address of the FeeEngineV1 logic contract.
    /// @param data Encoded initializer calldata.
    constructor(address implementationAddress, bytes memory data) {
        if (implementationAddress == address(0)) revert FeeEngineProxy__ZeroImplementation();
        bytes32 slot = IMPLEMENTATION_SLOT;
        assembly {
            sstore(slot, implementationAddress)
        }
        emit Upgraded(implementationAddress);

        if (data.length > 0) {
            (bool success, bytes memory returnData) = implementationAddress.delegatecall(data);
            if (!success) {
                // Surface the initializer's own revert reason when present.
                if (returnData.length > 0) {
                    assembly {
                        revert(add(returnData, 0x20), mload(returnData))
                    }
                }
                revert FeeEngineProxy__InitializationFailed();
            }
        }
    }

    /// @notice The current implementation address, read from the ERC-1967
    ///         slot. Lets anyone verify which version is live.
    /// @return The implementation the proxy currently delegates to.
    function implementation() external view returns (address) {
        bytes32 slot = IMPLEMENTATION_SLOT;
        address current;
        assembly {
            current := sload(slot)
        }
        return current;
    }

    /// @notice Forwards every call to the implementation via delegatecall,
    ///         returning or reverting with whatever the implementation does.
    fallback() external payable {
        bytes32 slot = IMPLEMENTATION_SLOT;
        address current;
        assembly {
            current := sload(slot)
        }
        assembly {
            // Copy the full calldata to memory and delegatecall with it.
            calldatacopy(0, 0, calldatasize())
            let result := delegatecall(gas(), current, 0, calldatasize(), 0, 0)
            // Copy back whatever came back, success or revert data alike.
            returndatacopy(0, 0, returndatasize())
            switch result
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }

    /// @notice Accepts plain ETH transfers; the engine itself never needs ETH,
    ///         but a proxy that rejects it can surprise integrators.
    receive() external payable {}
}
