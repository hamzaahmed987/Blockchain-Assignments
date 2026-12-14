// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {HamzaNFT} from "../src/HamzaNFT.sol";

/// @title HamzaNFTTest
/// @notice Tests for the HamzaNFT ERC-721 collection (Assignment 5).
/// @dev The scenario mirrors the assignment brief: mint two NFTs, check each
///      owner, transfer one of them, and confirm only that token changed
///      hands. Approval and unauthorized-transfer behaviour are covered too.
contract HamzaNFTTest is TestBase {
    /// @dev Re-declared so the test can emit the expected event for
    ///      `vm.expectEmit` comparisons.
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);

    HamzaNFT internal nft;

    // Three distinct wallets used across the tests. Fixed addresses keep the
    // traces readable; `vm.label` gives them names in Foundry output.
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);
    address internal carol = address(0xCA401);

    string internal constant URI_ONE = "ipfs://hamza-nft/1.json";
    string internal constant URI_TWO = "ipfs://hamza-nft/2.json";

    /// @notice Deploys a fresh collection before every test.
    function setUp() public {
        nft = new HamzaNFT("Hamza NFT", "HNFT");
        vm.label(alice, "Alice");
        vm.label(bob, "Bob");
        vm.label(carol, "Carol");
    }

    /// @notice The collection reports the name and symbol it was created with,
    ///         and advertises the ERC-165 / ERC-721 / metadata interfaces.
    function test_NameSymbolAndInterfaces() public view {
        assertEq(nft.name(), "Hamza NFT");
        assertEq(nft.symbol(), "HNFT");
        assertTrue(nft.supportsInterface(0x01ffc9a7)); // ERC-165
        assertTrue(nft.supportsInterface(0x80ac58cd)); // ERC-721
        assertTrue(nft.supportsInterface(0x5b5e139f)); // ERC-721 Metadata
        assertFalse(nft.supportsInterface(0xffffffff)); // Never supported, per EIP-165.
    }

    /// @notice Minting two NFTs gives them distinct, sequential IDs starting
    ///         at 1, records the right owner for each, and stores each URI.
    function test_MintTwoNftsWithDistinctIds() public {
        // The mint must emit Transfer from the zero address to the recipient.
        vm.expectEmit(true, true, true, true, address(nft));
        emit Transfer(address(0), alice, 1);
        uint256 firstId = nft.mint(alice, URI_ONE);

        uint256 secondId = nft.mint(bob, URI_TWO);

        assertEq(firstId, 1);
        assertEq(secondId, 2);
        assertEq(nft.ownerOf(firstId), alice);
        assertEq(nft.ownerOf(secondId), bob);
        assertEq(nft.tokenURI(firstId), URI_ONE);
        assertEq(nft.tokenURI(secondId), URI_TWO);
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.balanceOf(bob), 1);
        assertEq(nft.totalSupply(), 2);
    }

    /// @notice Transferring one NFT moves only that token: the new owner is
    ///         recorded, balances shift by one, and the other NFT is untouched.
    function test_TransferOneNftLeavesOtherUnchanged() public {
        uint256 firstId = nft.mint(alice, URI_ONE);
        uint256 secondId = nft.mint(alice, URI_TWO);
        assertEq(nft.balanceOf(alice), 2);

        // Alice sends token 1 to Bob; she must call as herself, hence prank.
        vm.prank(alice);
        nft.transferFrom(alice, bob, firstId);

        assertEq(nft.ownerOf(firstId), bob); // Token 1 changed hands.
        assertEq(nft.ownerOf(secondId), alice); // Token 2 did not move.
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.balanceOf(bob), 1);
    }

    /// @notice A wallet that neither owns a token nor holds an approval
    ///         cannot transfer it; the call reverts and ownership is unchanged.
    function test_UnauthorizedTransferReverts() public {
        uint256 tokenId = nft.mint(alice, URI_ONE);

        // Carol tries to take Alice's token for herself.
        vm.prank(carol);
        vm.expectRevert(abi.encodeWithSelector(HamzaNFT.NotAuthorized.selector, tokenId, carol));
        nft.transferFrom(alice, carol, tokenId);

        assertEq(nft.ownerOf(tokenId), alice);
        assertEq(nft.balanceOf(carol), 0);
    }

    /// @notice After the owner approves an address for one token, that
    ///         address can transfer it, and the approval is cleared afterwards.
    function test_ApprovedAddressCanTransfer() public {
        uint256 tokenId = nft.mint(alice, URI_ONE);

        vm.prank(alice);
        nft.approve(bob, tokenId);
        assertEq(nft.getApproved(tokenId), bob);

        // Bob (approved, but not the owner) moves the token to Carol.
        vm.prank(bob);
        nft.transferFrom(alice, carol, tokenId);

        assertEq(nft.ownerOf(tokenId), carol);
        // The approval was consumed by the transfer and must not linger.
        assertEq(nft.getApproved(tokenId), address(0));
        assertEq(nft.balanceOf(alice), 0);
        assertEq(nft.balanceOf(carol), 1);
    }

    /// @notice An operator approved for all can move any of the owner's
    ///         tokens, and revoking the approval removes that right.
    function test_OperatorApprovalForAll() public {
        uint256 tokenId = nft.mint(alice, URI_ONE);

        vm.prank(alice);
        nft.setApprovalForAll(bob, true);
        assertTrue(nft.isApprovedForAll(alice, bob));

        vm.prank(bob);
        nft.transferFrom(alice, carol, tokenId);
        assertEq(nft.ownerOf(tokenId), carol);

        // Revocation takes effect immediately.
        vm.prank(alice);
        nft.setApprovalForAll(bob, false);
        assertFalse(nft.isApprovedForAll(alice, bob));
    }

    /// @notice Querying a token that was never minted reverts instead of
    ///         returning a misleading zero address.
    function test_OwnerOfNonExistentTokenReverts() public {
        vm.expectRevert(abi.encodeWithSelector(HamzaNFT.TokenDoesNotExist.selector, 99));
        nft.ownerOf(99);
    }

    /// @notice Minting to the zero address reverts, because such a token
    ///         could never be transferred again.
    function test_MintToZeroAddressReverts() public {
        vm.expectRevert(HamzaNFT.ZeroAddress.selector);
        nft.mint(address(0), URI_ONE);
    }
}
