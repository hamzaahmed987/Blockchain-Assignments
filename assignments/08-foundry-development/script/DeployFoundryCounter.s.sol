// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {FoundryCounter} from "../src/FoundryCounter.sol";

/// @title DeployFoundryCounter
/// @notice Deployment script for FoundryCounter, usable unchanged against a
///         local Anvil node and against a public testnet such as Sepolia
///         (Assignment 8).
/// @dev The script itself contains no network details and no keys: the RPC
///      URL and signer are supplied on the `forge script` command line, so
///      the exact same file deploys everywhere.
///
///      Local Anvil (start `anvil` in another terminal first):
///        forge script assignments/08-foundry-development/script/DeployFoundryCounter.s.sol \
///          --rpc-url http://127.0.0.1:8545 --broadcast \
///          --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
///      That key is Anvil's well-known first test account — public, funded
///      only on your local node, and for local development only.
///
///      Sepolia testnet (keys come from environment variables, never code):
///        forge script assignments/08-foundry-development/script/DeployFoundryCounter.s.sol \
///          --rpc-url "$SEPOLIA_RPC_URL" --broadcast \
///          --private-key "$PRIVATE_KEY" --verify \
///          --etherscan-api-key "$ETHERSCAN_API_KEY"
contract DeployFoundryCounter is ScriptBase {
    /// @notice Deploys FoundryCounter and sets its starting value to 42, so
    ///         the deployment can be verified immediately with `cast call`.
    /// @dev `startBroadcast` turns the following creations and calls into
    ///      real signed transactions; without `--broadcast` on the command
    ///      line, Foundry only simulates them. The initial `setNumber(42)`
    ///      proves write access works and gives `cast call ... "number()"`
    ///      a distinctive expected result right after deployment.
    /// @return counter The deployed FoundryCounter.
    function run() external returns (FoundryCounter counter) {
        vm.startBroadcast();
        counter = new FoundryCounter();
        counter.setNumber(42);
        vm.stopBroadcast();
    }
}
