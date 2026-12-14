// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {HamzaNFT} from "../src/HamzaNFT.sol";

/// @title DeployHamzaNFT
/// @notice Deploys the HamzaNFT collection and mints the first two tokens to
///         the deployer, demonstrating the full Assignment 5 flow on-chain.
/// @dev Run against a local Anvil node with:
///        forge script assignments/05-erc721-nft/script/DeployHamzaNFT.s.sol \
///          --rpc-url http://127.0.0.1:8545 --broadcast \
///          --private-key <ANVIL_TEST_PRIVATE_KEY>
///      For a public testnet, pass that network's RPC URL and a key funded
///      with testnet ETH through environment variables instead (see README).
contract DeployHamzaNFT is ScriptBase {
    /// @notice Deploys HamzaNFT and mints token 1 and token 2 to the deployer.
    /// @return nft The deployed collection contract.
    function run() external returns (HamzaNFT nft) {
        // The recipient of the first mints can be overridden with the
        // NFT_RECIPIENT environment variable; by default the tokens go to
        // whoever signs the deployment transaction (msg.sender of the script
        // run is the broadcaster when --private-key is supplied).
        address recipient = vm.envOr("NFT_RECIPIENT", msg.sender);

        vm.startBroadcast();
        nft = new HamzaNFT("Hamza NFT", "HNFT");
        nft.mint(recipient, "ipfs://hamza-nft/1.json");
        nft.mint(recipient, "ipfs://hamza-nft/2.json");
        vm.stopBroadcast();
    }
}
