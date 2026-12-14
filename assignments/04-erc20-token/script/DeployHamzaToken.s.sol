// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {HamzaToken} from "../src/HamzaToken.sol";

/// @title DeployHamzaToken
/// @notice Deploys {HamzaToken} and mints the initial supply to the deployer.
/// @dev The supply comes from the `INITIAL_SUPPLY` environment variable, in
///      the token's smallest unit, and defaults to one million HAMZA
///      (1,000,000 * 10^18). The broadcasting account receives the supply.
contract DeployHamzaToken is ScriptBase {
    /// @notice Runs the deployment.
    /// @dev Calls between `startBroadcast` and `stopBroadcast` become real
    ///      signed transactions when the script is run with `--broadcast`;
    ///      without that flag Foundry only simulates them.
    /// @return token The deployed token.
    function run() external returns (HamzaToken token) {
        uint256 initialSupply = vm.envOr("INITIAL_SUPPLY", uint256(1_000_000 ether));

        vm.startBroadcast();
        token = new HamzaToken(initialSupply);
        vm.stopBroadcast();
    }
}
