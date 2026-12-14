// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {AuthorizationToken} from "../src/AuthorizationToken.sol";

/// @title DeployAuthorizationToken
/// @notice Deploys the EIP-3009 authorisation token. The initial supply is
///         minted to the deployer and can be overridden with the
///         AUTH_INITIAL_SUPPLY environment variable (in base units, 18
///         decimals); it defaults to 1,000,000 AUTH.
contract DeployAuthorizationToken is ScriptBase {
    /// @notice Runs the deployment inside a broadcast block.
    /// @return token The deployed authorisation token.
    function run() external returns (AuthorizationToken token) {
        uint256 initialSupply = vm.envOr("AUTH_INITIAL_SUPPLY", uint256(1_000_000 ether));

        vm.startBroadcast();
        token = new AuthorizationToken(initialSupply);
        vm.stopBroadcast();
    }
}
