// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {MessageVerifier} from "../src/MessageVerifier.sol";

/// @title MessageVerifierTest
/// @notice Tests EIP-191 verification by signing exactly as a wallet does:
///         `vm.sign` signs the prefixed digest with a known private key,
///         and the contract must recover that key's address.
contract MessageVerifierTest is TestBase {
    MessageVerifier internal verifier;

    /// @dev A throwaway test key. Its address is derived with `vm.addr`,
    ///      never hard-coded, so the test cannot drift from the key.
    uint256 internal constant SIGNER_PRIVATE_KEY = 0xA11CE;
    uint256 internal constant OTHER_PRIVATE_KEY = 0xB0B;

    string internal constant MESSAGE = "Sign in to the Blockchain Assignments demo";

    address internal signer;

    /// @notice Deploys the verifier and derives the signer's address.
    function setUp() public {
        verifier = new MessageVerifier();
        signer = vm.addr(SIGNER_PRIVATE_KEY);
    }

    /// @dev Produces a wallet-style 65-byte signature over `message`:
    ///      hash the text, add the EIP-191 prefix, sign that digest, and
    ///      pack r || s || v the way wallets return it.
    function _signMessage(uint256 privateKey, string memory message) internal view returns (bytes memory signature) {
        bytes32 digest = verifier.getEthSignedMessageHash(verifier.getMessageHash(message));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, digest);
        signature = abi.encodePacked(r, s, v);
    }

    /// @notice The message hash is a plain keccak256 of the text, and the
    ///         prefixed hash differs from it (the prefix really is applied).
    function testMessageHashing() public view {
        bytes32 messageHash = verifier.getMessageHash(MESSAGE);
        assertEq(messageHash, keccak256(bytes(MESSAGE)));
        bytes32 ethSignedHash = verifier.getEthSignedMessageHash(messageHash);
        assertTrue(ethSignedHash != messageHash);
        assertEq(ethSignedHash, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", messageHash)));
    }

    /// @notice A genuine signature recovers exactly the signer's address.
    function testRecoverSignerReturnsSigner() public view {
        bytes memory signature = _signMessage(SIGNER_PRIVATE_KEY, MESSAGE);
        assertEq(signature.length, 65);
        assertEq(verifier.recoverSigner(MESSAGE, signature), signer);
    }

    /// @notice verify() returns true for the real signer and message.
    function testVerifyReturnsTrueForSigner() public view {
        bytes memory signature = _signMessage(SIGNER_PRIVATE_KEY, MESSAGE);
        assertTrue(verifier.verify(signer, MESSAGE, signature));
    }

    /// @notice Changing one word of the message breaks verification: the
    ///         same signature now recovers a different address, because the
    ///         signature commits to the exact bytes that were signed.
    function testChangedMessageFailsVerification() public view {
        bytes memory signature = _signMessage(SIGNER_PRIVATE_KEY, MESSAGE);
        string memory tampered = "Sign in to the Blockchain Assignments demo!";
        assertFalse(verifier.verify(signer, tampered, signature));
        assertTrue(verifier.recoverSigner(tampered, signature) != signer);
    }

    /// @notice A signature from a different key does not verify for the
    ///         expected signer, even over the identical message.
    function testWrongSignerFailsVerification() public view {
        bytes memory signature = _signMessage(OTHER_PRIVATE_KEY, MESSAGE);
        assertFalse(verifier.verify(signer, MESSAGE, signature));
        assertEq(verifier.recoverSigner(MESSAGE, signature), vm.addr(OTHER_PRIVATE_KEY));
    }

    /// @notice Signatures that are not 65 bytes revert instead of being
    ///         silently misread.
    function testMalformedSignatureLengthReverts() public {
        bytes memory shortSignature = new bytes(64);
        vm.expectRevert();
        verifier.recoverSigner(MESSAGE, shortSignature);

        bytes memory emptySignature = new bytes(0);
        vm.expectRevert();
        verifier.verify(signer, MESSAGE, emptySignature);
    }

    /// @notice A 65-byte signature whose recovery id `v` is not 27 or 28 is
    ///         malformed and reverts.
    function testInvalidVReverts() public {
        bytes memory signature = _signMessage(SIGNER_PRIVATE_KEY, MESSAGE);
        signature[64] = bytes1(uint8(29));
        vm.expectRevert();
        verifier.recoverSigner(MESSAGE, signature);
    }
}
