// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {CcipBridgeToken} from "../src/CcipBridgeToken.sol";
import {CcipTokenReceiver} from "../src/CcipTokenReceiver.sol";

/// @title DeployCcipReceiver
/// @notice Deploys the destination-chain half of the Assignment 20 bridge:
///         the token and the receiver contract, grants the receiver the
///         minter role, and allowlists the source chain and the sender
///         contract deployed on it.
/// @dev Required environment variables. Router address and chain selector
///      come from the Chainlink CCIP documentation for the networks
///      involved; the sender address is the output of DeployCcipSender run
///      against the source chain:
///      - CCIP_ROUTER_ADDRESS: CCIP router on this destination chain.
///      - CCIP_SOURCE_CHAIN_SELECTOR: selector of the source chain.
///      - CCIP_SOURCE_SENDER_ADDRESS: CcipTokenSender on the source chain.
///      Example:
///      CCIP_ROUTER_ADDRESS=0x... CCIP_SOURCE_CHAIN_SELECTOR=... \
///      CCIP_SOURCE_SENDER_ADDRESS=0x... \
///      forge script assignments/20-chainlink-ccip-bridge/script/DeployCcipReceiver.s.sol \
///          --rpc-url $DESTINATION_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
contract DeployCcipReceiver is ScriptBase {
    /// @notice Runs the deployment.
    /// @return token The destination-chain bridge token.
    /// @return receiver The receiver contract the router delivers to.
    function run() external returns (CcipBridgeToken token, CcipTokenReceiver receiver) {
        address router = vm.envAddress("CCIP_ROUTER_ADDRESS");
        uint64 sourceChainSelector = uint64(vm.envUint("CCIP_SOURCE_CHAIN_SELECTOR"));
        address sourceSender = vm.envAddress("CCIP_SOURCE_SENDER_ADDRESS");

        vm.startBroadcast();
        token = new CcipBridgeToken();
        receiver = new CcipTokenReceiver(router, address(token));
        // The receiver mints arrived tokens, so it needs the minter role.
        token.setMinter(address(receiver), true);
        receiver.setAllowlistedSourceChain(sourceChainSelector, true);
        receiver.setAllowlistedSender(sourceSender, true);
        vm.stopBroadcast();
    }
}
