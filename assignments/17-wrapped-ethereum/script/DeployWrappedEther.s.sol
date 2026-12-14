// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {WrappedEther} from "../src/WrappedEther.sol";

/// @title DeployWrappedEther
/// @notice Deploys the Wrapped Ether (WETH) contract for Assignment 17.
/// @dev WETH needs no constructor arguments and no initial funding: supply is
///      created only when users deposit ETH. Run with:
///      forge script assignments/17-wrapped-ethereum/script/DeployWrappedEther.s.sol \
///          --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
contract DeployWrappedEther is ScriptBase {
    /// @notice Deploys WETH and returns its address.
    /// @return weth The deployed {WrappedEther} contract.
    function run() external returns (WrappedEther weth) {
        vm.startBroadcast();
        weth = new WrappedEther();
        vm.stopBroadcast();
    }
}
