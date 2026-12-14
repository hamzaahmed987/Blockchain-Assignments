// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {EscrowV1} from "../src/EscrowV1.sol";

/// @title DeployEscrow — deploys EscrowV1 behind a UUPS (ERC1967) proxy
/// @notice Run against a local Anvil node:
///           anvil
///           forge script script/DeployEscrow.s.sol \
///             --rpc-url http://127.0.0.1:8545 \
///             --private-key <anvil-account-0-private-key> --broadcast
///         The printed PROXY address is the escrow system's permanent
///         address — users and future upgrades all use that one address.
contract DeployEscrow is Script {
    function run() external returns (address proxy, address implementation) {
        address deployer = msg.sender;

        vm.startBroadcast();

        // 1. Deploy the V1 implementation (the logic).
        EscrowV1 escrowV1 = new EscrowV1();
        implementation = address(escrowV1);

        // 2. Deploy the proxy pointing at V1, and initialize it in the
        //    same transaction so it can never be hijacked uninitialized.
        //    The deployer becomes the owner (the only upgrade authority).
        bytes memory initData = abi.encodeCall(EscrowV1.initialize, (deployer));
        ERC1967Proxy escrowProxy = new ERC1967Proxy(implementation, initData);
        proxy = address(escrowProxy);

        vm.stopBroadcast();

        console.log("EscrowV1 implementation:", implementation);
        console.log("Escrow proxy (use this address):", proxy);
        console.log("Owner (upgrade authority):", deployer);
        console.log("Version:", EscrowV1(proxy).version());
    }
}
