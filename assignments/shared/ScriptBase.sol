// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title ScriptVm
/// @notice The Foundry cheatcodes used by deployment scripts in this repo.
/// @dev Declared locally so scripts compile without any external library.
///      `startBroadcast` makes the following contract creations and calls
///      real transactions signed by the account given to `forge script`.
interface ScriptVm {
    /// @notice Starts broadcasting transactions from the script signer.
    function startBroadcast() external;

    /// @notice Starts broadcasting transactions from a specific signer.
    function startBroadcast(address signer) external;

    /// @notice Stops broadcasting; later calls run only in simulation.
    function stopBroadcast() external;

    /// @notice Reads an address from an environment variable.
    function envAddress(string calldata name) external view returns (address);

    /// @notice Reads an unsigned integer from an environment variable.
    function envUint(string calldata name) external view returns (uint256);

    /// @notice Reads a string from an environment variable.
    function envString(string calldata name) external view returns (string memory);

    /// @notice Reads an address from an environment variable, falling back
    ///         to `defaultValue` when the variable is not set.
    function envOr(string calldata name, address defaultValue) external view returns (address);

    /// @notice Reads an unsigned integer from an environment variable,
    ///         falling back to `defaultValue` when the variable is not set.
    function envOr(string calldata name, uint256 defaultValue) external view returns (uint256);
}

/// @title ScriptBase
/// @notice Base contract for every deployment script in this repository.
abstract contract ScriptBase {
    /// @notice The Foundry cheatcode contract.
    ScriptVm internal constant vm = ScriptVm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
}
