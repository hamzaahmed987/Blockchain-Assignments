// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ClassToken} from "./ClassToken.sol";
import {ClassNFT} from "./ClassNFT.sol";

/// @title NftMarketplace
/// @notice Sells class NFTs for a fixed price of 5 ClassTokens (Assignment 6).
/// @dev The buying flow taught in class, in one transaction:
///
///        1. The student approves this marketplace to spend 5 ClassTokens
///           (`ClassToken.approve(marketplace, 5e18)`).
///        2. The student calls `buyNft()`.
///        3. The marketplace pulls the 5 tokens from the student into itself
///           with `transferFrom` — this spends the allowance from step 1.
///        4. Only after payment succeeds does the marketplace mint one new
///           ClassNFT directly to the student.
///
///      Because both steps happen in a single transaction, they succeed or
///      fail together: a student can never pay without receiving the NFT,
///      and can never receive the NFT without paying. If the approval or the
///      balance is missing, the payment leg reverts and no token is minted.
contract NftMarketplace {
    // ---------------------------------------------------------------------
    // Events
    // ---------------------------------------------------------------------

    /// @notice Emitted for every completed purchase.
    /// @param buyer The student who paid and received the NFT.
    /// @param tokenId The ID of the NFT minted to the buyer.
    /// @param price The amount paid, in ClassToken smallest units (5e18).
    event NftPurchased(address indexed buyer, uint256 indexed tokenId, uint256 price);

    // ---------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------

    /// @notice The fixed price of one NFT: 5 whole ClassTokens.
    /// @dev ClassToken has 18 decimals, so 5 tokens are written `5e18` in
    ///      smallest units. A constant keeps the price visible and immutable:
    ///      every student pays exactly the same.
    uint256 public constant NFT_PRICE = 5e18;

    /// @notice The ERC-20 token accepted as payment.
    ClassToken public immutable paymentToken;

    /// @notice The ERC-721 collection this marketplace mints from.
    /// @dev This marketplace must be registered as the collection's minter
    ///      via `ClassNFT.setMarketplace` for purchases to succeed.
    ClassNFT public immutable nftCollection;

    /// @notice Total NFTs sold through this marketplace.
    uint256 public totalSold;

    // ---------------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------------

    /// @notice Connects the marketplace to its payment token and NFT collection.
    /// @param paymentToken_ Address of the deployed ClassToken contract.
    /// @param nftCollection_ Address of the deployed ClassNFT contract.
    constructor(address paymentToken_, address nftCollection_) {
        paymentToken = ClassToken(paymentToken_);
        nftCollection = ClassNFT(nftCollection_);
    }

    // ---------------------------------------------------------------------
    // Buying
    // ---------------------------------------------------------------------

    /// @notice Buys one NFT for exactly 5 ClassTokens.
    /// @dev Before calling, the buyer must approve this contract to spend at
    ///      least `NFT_PRICE` ClassTokens. Payment is pulled first and the
    ///      NFT is minted second, inside the same transaction, so the two
    ///      legs are atomic. Token IDs are sequential across all buyers:
    ///      the first purchase mints ID 1, the second ID 2, and so on.
    /// @return tokenId The ID of the NFT minted to the buyer.
    function buyNft() external returns (uint256 tokenId) {
        // Step 1: pull the payment. This reverts if the buyer has not
        // approved the marketplace or does not hold 5 tokens, which also
        // prevents the mint below from ever running unpaid.
        paymentToken.transferFrom(msg.sender, address(this), NFT_PRICE);

        // Step 2: mint one fresh NFT straight to the buyer. Only this
        // contract is allowed to mint, which is what makes payment the
        // single entry point to owning a class NFT.
        tokenId = nftCollection.mint(msg.sender);

        totalSold += 1;

        emit NftPurchased(msg.sender, tokenId, NFT_PRICE);
    }
}
