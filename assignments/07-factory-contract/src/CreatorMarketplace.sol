// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {CreatorToken} from "./CreatorToken.sol";
import {CreatorNft} from "./CreatorNft.sol";

/// @title CreatorMarketplace
/// @notice One project's NFT shop: sells that project's NFTs for a fixed
///         price in that project's own token (Assignment 7).
/// @dev Identical buying flow to the class marketplace of Assignment 6, but
///      parameterised: the payment token, the NFT collection and the price
///      are chosen by the creator when the factory deploys this contract.
///      Payment and minting happen in one transaction, so they succeed or
///      fail together — nobody pays without receiving, nobody receives
///      without paying.
contract CreatorMarketplace {
    /// @notice Emitted for every completed purchase.
    /// @param buyer The wallet that paid and received the NFT.
    /// @param tokenId The ID of the NFT minted to the buyer.
    /// @param price The amount paid, in CreatorToken smallest units.
    event NftPurchased(address indexed buyer, uint256 indexed tokenId, uint256 price);

    /// @notice The project's ERC-20 token accepted as payment.
    CreatorToken public immutable paymentToken;

    /// @notice The project's ERC-721 collection minted on each sale.
    /// @dev This marketplace is registered as the collection's minter by the
    ///      factory during project creation.
    CreatorNft public immutable nftCollection;

    /// @notice Fixed price of one NFT, in CreatorToken smallest units.
    /// @dev Set once by the creator at deployment (for example `10e18` for
    ///      10 tokens) and immutable afterwards, so buyers always know the
    ///      exact price.
    uint256 public immutable nftPrice;

    /// @notice Total NFTs sold through this marketplace.
    uint256 public totalSold;

    /// @notice Connects the marketplace to its project's token, NFT and price.
    /// @param paymentToken_ Address of the project's CreatorToken.
    /// @param nftCollection_ Address of the project's CreatorNft.
    /// @param nftPrice_ Price of one NFT in token smallest units.
    constructor(address paymentToken_, address nftCollection_, uint256 nftPrice_) {
        paymentToken = CreatorToken(paymentToken_);
        nftCollection = CreatorNft(nftCollection_);
        nftPrice = nftPrice_;
    }

    /// @notice Buys one NFT at this project's fixed token price.
    /// @dev The buyer must first approve this contract to spend at least
    ///      `nftPrice` of the project token. The payment is pulled into this
    ///      contract, then one fresh NFT (next sequential ID) is minted to
    ///      the buyer — atomically, in the same transaction.
    /// @return tokenId The ID of the NFT minted to the buyer.
    function buyNft() external returns (uint256 tokenId) {
        // Step 1: pull the payment. Reverts without approval or balance,
        // which also stops the mint below from running unpaid.
        paymentToken.transferFrom(msg.sender, address(this), nftPrice);

        // Step 2: mint one NFT directly to the buyer. Only this contract
        // holds minting rights, so payment is the only way in.
        tokenId = nftCollection.mint(msg.sender);

        totalSold += 1;
        emit NftPurchased(msg.sender, tokenId, nftPrice);
    }
}
