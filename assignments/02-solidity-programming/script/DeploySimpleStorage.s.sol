// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {SimpleStorage} from "../src/SimpleStorage.sol";

/// @title DeploySimpleStorage
/// @notice Deploys {SimpleStorage} with a configurable initial value.
/// @dev The initial value comes from the `INITIAL_VALUE` environment
///      variable and defaults to 42, so the same script works for a local
///      Anvil chain and for a public testnet without editing code.
contract DeploySimpleStorage is ScriptBase {
    /// @notice Runs the deployment.
    /// @dev Calls between `startBroadcast` and `stopBroadcast` become real
    ///      signed transactions when the script is run with `--broadcast`;
    ///      without that flag Foundry only simulates them.
    /// @return simpleStorage The deployed contract.
    function run() external returns (SimpleStorage simpleStorage) {
        uint256 initialValue = vm.envOr("INITIAL_VALUE", uint256(42));

        vm.startBroadcast();
        simpleStorage = new SimpleStorage(initialValue);
        vm.stopBroadcast();
    }
}
