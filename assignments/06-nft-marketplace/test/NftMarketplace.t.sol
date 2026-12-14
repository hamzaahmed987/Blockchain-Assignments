// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {ClassToken} from "../src/ClassToken.sol";
import {ClassNFT} from "../src/ClassNFT.sol";
import {NftMarketplace} from "../src/NftMarketplace.sol";

/// @title NftMarketplaceTest
/// @notice Tests for the class NFT marketplace (Assignment 6).
/// @dev Reproduces the classroom flow end to end: the teacher mints
///      ClassTokens to a student, the student approves exactly 5 tokens,
///      buys, and ends up owning the freshly minted NFT while the payment
///      sits in the marketplace and the allowance is fully spent.
contract NftMarketplaceTest is TestBase {
    /// @dev Re-declared so the test can emit the expected purchase event.
    event NftPurchased(address indexed buyer, uint256 indexed tokenId, uint256 price);

    ClassToken internal token;
    ClassNFT internal nft;
    NftMarketplace internal marketplace;

    address internal student = address(0x57DDE17);
    address internal classmate = address(0xC1A55);

    /// @dev 5 whole tokens: the marketplace price, in smallest units.
    uint256 internal constant PRICE = 5e18;

    /// @notice Deploys and wires the three contracts exactly like the deploy
    ///         script, then funds the student with 20 ClassTokens.
    function setUp() public {
        token = new ClassToken("Class Token", "CLASS");
        nft = new ClassNFT("Class NFT", "CNFT", "ipfs://class-nft/");
        marketplace = new NftMarketplace(address(token), address(nft));

        // Break the circular dependency: now that the marketplace exists,
        // authorize it (and only it) to mint class NFTs.
        nft.setMarketplace(address(marketplace));

        // The test contract deployed ClassToken, so it is the owner/teacher
        // and can mint the student's starting balance.
        token.mint(student, 20e18);

        vm.label(student, "Student");
        vm.label(classmate, "Classmate");
        vm.label(address(marketplace), "Marketplace");
    }

    /// @notice The marketplace price is exactly 5 tokens.
    function test_PriceIsFiveTokens() public view {
        assertEq(marketplace.NFT_PRICE(), PRICE);
    }

    /// @notice Full purchase: approve exactly 5, buy, then verify the payment
    ///         moved, the allowance returned to zero, and the student owns
    ///         the newly minted NFT (token ID 1).
    function test_BuyNftWithExactApproval() public {
        uint256 studentBefore = token.balanceOf(student);
        uint256 marketplaceBefore = token.balanceOf(address(marketplace));

        // Step 1: the student approves exactly the price — no more.
        vm.prank(student);
        token.approve(address(marketplace), PRICE);
        assertEq(token.allowance(student, address(marketplace)), PRICE);

        // Step 2: buy. The purchase event must carry buyer, token ID, price.
        vm.expectEmit(true, true, false, true, address(marketplace));
        emit NftPurchased(student, 1, PRICE);
        vm.prank(student);
        uint256 tokenId = marketplace.buyNft();

        // Payment: student paid 5, marketplace received 5, allowance spent.
        assertEq(token.balanceOf(student), studentBefore - PRICE);
        assertEq(token.balanceOf(address(marketplace)), marketplaceBefore + PRICE);
        assertEq(token.allowance(student, address(marketplace)), 0);

        // Delivery: the first purchase mints token ID 1 to the buyer.
        assertEq(tokenId, 1);
        assertEq(nft.ownerOf(tokenId), student);
        assertEq(nft.balanceOf(student), 1);
        assertEq(nft.tokenURI(tokenId), "ipfs://class-nft/1.json");
        assertEq(marketplace.totalSold(), 1);
    }

    /// @notice Buying without approving the marketplace first reverts, and
    ///         neither the payment nor the mint happens.
    function test_BuyWithoutApprovalReverts() public {
        // No approve() call: the marketplace has an allowance of 0.
        vm.prank(student);
        vm.expectRevert(
            abi.encodeWithSelector(ClassToken.InsufficientAllowance.selector, address(marketplace), 0, PRICE)
        );
        marketplace.buyNft();

        // Atomicity: balances and supply are exactly as before the attempt.
        assertEq(token.balanceOf(student), 20e18);
        assertEq(token.balanceOf(address(marketplace)), 0);
        assertEq(nft.totalSupply(), 0);
    }

    /// @notice A second purchase mints the next sequential ID, whether the
    ///         same student buys again or a classmate buys their first.
    function test_SecondPurchaseMintsNextId() public {
        // First purchase by the student -> token 1.
        vm.startPrank(student);
        token.approve(address(marketplace), PRICE);
        uint256 firstId = marketplace.buyNft();
        vm.stopPrank();

        // The teacher funds a classmate, who buys -> token 2.
        token.mint(classmate, 20e18);
        vm.startPrank(classmate);
        token.approve(address(marketplace), PRICE);
        uint256 secondId = marketplace.buyNft();
        vm.stopPrank();

        assertEq(firstId, 1);
        assertEq(secondId, 2);
        assertEq(nft.ownerOf(firstId), student);
        assertEq(nft.ownerOf(secondId), classmate);
        assertEq(token.balanceOf(address(marketplace)), 2 * PRICE);
        assertEq(marketplace.totalSold(), 2);
    }

    /// @notice Students cannot bypass payment by minting directly: only the
    ///         marketplace address may call ClassNFT.mint.
    function test_DirectMintByStudentReverts() public {
        vm.prank(student);
        vm.expectRevert(abi.encodeWithSelector(ClassNFT.OnlyMarketplaceCanMint.selector, student));
        nft.mint(student);

        assertEq(nft.totalSupply(), 0);
    }

    /// @notice Approving less than the price is not enough to buy.
    function test_BuyWithInsufficientApprovalReverts() public {
        vm.startPrank(student);
        token.approve(address(marketplace), PRICE - 1);
        vm.expectRevert(
            abi.encodeWithSelector(ClassToken.InsufficientAllowance.selector, address(marketplace), PRICE - 1, PRICE)
        );
        marketplace.buyNft();
        vm.stopPrank();

        assertEq(nft.totalSupply(), 0);
        assertEq(token.balanceOf(student), 20e18);
    }
}
