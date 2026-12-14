// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ScriptBase} from "../../shared/ScriptBase.sol";
import {ClassToken} from "../src/ClassToken.sol";
import {ClassNFT} from "../src/ClassNFT.sol";
import {NftMarketplace} from "../src/NftMarketplace.sol";

/// @title DeployNftMarketplace
/// @notice Deploys the full Assignment 6 system and wires it together.
/// @dev Deployment order matters because of the circular dependency between
///      the NFT and the marketplace:
///        1. ClassToken    — the payment currency.
///        2. ClassNFT      — the collection (minter not set yet).
///        3. NftMarketplace— knows both addresses from its constructor.
///        4. ClassNFT.setMarketplace(marketplace) — authorizes minting.
///      After this script, the deployer (token owner) mints ClassTokens to
///      students, and each student approves 5 tokens and calls buyNft().
contract DeployNftMarketplace is ScriptBase {
    /// @notice Deploys token, NFT and marketplace, then wires the minter.
    /// @return token The deployed ClassToken.
    /// @return nft The deployed ClassNFT collection.
    /// @return marketplace The deployed NftMarketplace, ready for purchases.
    function run() external returns (ClassToken token, ClassNFT nft, NftMarketplace marketplace) {
        vm.startBroadcast();

        token = new ClassToken("Class Token", "CLASS");
        nft = new ClassNFT("Class NFT", "CNFT", "ipfs://class-nft/");
        marketplace = new NftMarketplace(address(token), address(nft));

        // Only the marketplace may mint; without this call every purchase
        // would revert at the minting step.
        nft.setMarketplace(address(marketplace));

        vm.stopBroadcast();
    }
}
