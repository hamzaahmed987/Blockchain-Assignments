// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {CcipBridgeToken} from "../src/CcipBridgeToken.sol";
import {CcipTokenSender} from "../src/CcipTokenSender.sol";

/// @title DeployCcipSender
/// @notice Deploys the source-chain half of the Assignment 20 bridge: the
///         token and the sender contract, with the destination chain
///         allowlisted.
/// @dev Required environment variables, both taken from the Chainlink CCIP
///      documentation for the networks involved (CCIP Directory /
///      "Supported Networks" pages list every router address and chain
///      selector; never copy them from an unverified source):
///      - CCIP_ROUTER_ADDRESS: CCIP router on this source chain.
///      - CCIP_DESTINATION_CHAIN_SELECTOR: selector of the destination chain.
///      Example:
///      CCIP_ROUTER_ADDRESS=0x... CCIP_DESTINATION_CHAIN_SELECTOR=... \
///      forge script assignments/20-chainlink-ccip-bridge/script/DeployCcipSender.s.sol \
///          --rpc-url $SOURCE_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
contract DeployCcipSender is ScriptBase {
    /// @notice Runs the deployment.
    /// @return token The source-chain bridge token.
    /// @return sender The sender contract users call to bridge.
    function run() external returns (CcipBridgeToken token, CcipTokenSender sender) {
        address router = vm.envAddress("CCIP_ROUTER_ADDRESS");
        uint64 destinationChainSelector = uint64(vm.envUint("CCIP_DESTINATION_CHAIN_SELECTOR"));

        vm.startBroadcast();
        token = new CcipBridgeToken();
        sender = new CcipTokenSender(router, address(token));
        sender.setAllowlistedDestinationChain(destinationChainSelector, true);
        vm.stopBroadcast();
    }
}
