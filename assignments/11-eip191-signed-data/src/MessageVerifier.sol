// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title MessageVerifier
/// @notice Verifies EIP-191 `personal_sign` signatures over plain-text
///         messages, entirely on-chain.
/// @dev A signature proves that whoever controls a private key approved an
///      exact message, without that key ever touching the chain. The flow
///      has three steps, one per function below: hash the message, wrap the
///      hash in the EIP-191 prefix a wallet adds when signing, then use the
///      `ecrecover` precompile to work backwards from the signature to the
///      signer's address. Comparing that recovered address with the expected
///      signer is the whole verification — there is no stored secret.
contract MessageVerifier {
    /// @notice The EIP-191 prefix wallets prepend before signing a 32-byte
    ///         hash: "\x19Ethereum Signed Message:\n" followed by the length
    ///         of the signed data ("32" here, because a hash is signed).
    /// @dev The leading 0x19 byte is deliberate: it makes the signed payload
    ///      an invalid RLP-encoded transaction, so a signature collected for
    ///      a harmless login message can never be replayed as a transaction.
    string public constant ETH_SIGNED_MESSAGE_PREFIX = "\x19Ethereum Signed Message:\n32";

    /// @notice The signature was not exactly 65 bytes (r, s and v).
    error MessageVerifier__InvalidSignatureLength(uint256 length);

    /// @notice The recovery id `v` was neither 27 nor 28.
    error MessageVerifier__InvalidSignatureV(uint8 v);

    /// @notice Hashes a plain-text message.
    /// @dev Signing the hash instead of the raw text keeps the signed payload
    ///      a fixed 32 bytes no matter how long the message is.
    /// @param message The exact text that was signed, e.g. a login challenge.
    /// @return The keccak256 hash of the message bytes.
    function getMessageHash(string memory message) public pure returns (bytes32) {
        return keccak256(bytes(message));
    }

    /// @notice Applies the EIP-191 prefix to a message hash.
    /// @dev This reproduces, byte for byte, what a wallet hashes internally
    ///      when the user approves a `personal_sign` request over the hash.
    ///      If this prefix were missing or different, `ecrecover` would
    ///      recover a meaningless address even from a genuine signature.
    /// @param messageHash Hash produced by {getMessageHash}.
    /// @return The digest that was actually signed by the wallet.
    function getEthSignedMessageHash(bytes32 messageHash) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(ETH_SIGNED_MESSAGE_PREFIX, messageHash));
    }

    /// @notice Recovers the address that signed `message`.
    /// @dev Splits the 65-byte signature into its `r`, `s` and `v`
    ///      components and feeds them to `ecrecover` together with the
    ///      prefixed digest. Note that recovery always returns *some*
    ///      address for well-formed input — a signature over a different
    ///      message simply recovers a different, unrelated address, which is
    ///      why callers must compare against the expected signer ({verify}).
    /// @param message The exact text that was signed.
    /// @param signature 65-byte signature: r (32) || s (32) || v (1).
    /// @return signer The recovered signer address.
    function recoverSigner(string memory message, bytes memory signature) public pure returns (address signer) {
        bytes32 ethSignedMessageHash = getEthSignedMessageHash(getMessageHash(message));
        (bytes32 r, bytes32 s, uint8 v) = _splitSignature(signature);
        signer = ecrecover(ethSignedMessageHash, v, r, s);
    }

    /// @notice Checks that `expectedSigner` is who signed `message`.
    /// @param expectedSigner Address the signature must belong to.
    /// @param message The exact text that was signed.
    /// @param signature 65-byte signature over the message.
    /// @return True only when the recovered signer equals `expectedSigner`
    ///         (and is not the zero address `ecrecover` returns on failure).
    function verify(address expectedSigner, string memory message, bytes memory signature) public pure returns (bool) {
        address recovered = recoverSigner(message, signature);
        return recovered != address(0) && recovered == expectedSigner;
    }

    /// @dev Splits a 65-byte signature into `r`, `s` and `v`.
    ///      A signature is laid out as r (bytes 0-31), s (bytes 32-63) and
    ///      v (byte 64). In memory, a `bytes` value starts with a 32-byte
    ///      length word, so the data begins 32 bytes after the pointer:
    ///      r sits at offset 32, s at offset 64, and v is the first byte of
    ///      the word at offset 96. `v` is validated to be 27 or 28, the two
    ///      recovery ids Ethereum signatures use; anything else is malformed
    ///      input and reverts instead of recovering a nonsense address.
    function _splitSignature(bytes memory signature) internal pure returns (bytes32 r, bytes32 s, uint8 v) {
        if (signature.length != 65) {
            revert MessageVerifier__InvalidSignatureLength(signature.length);
        }
        assembly {
            r := mload(add(signature, 32))
            s := mload(add(signature, 64))
            v := byte(0, mload(add(signature, 96)))
        }
        if (v != 27 && v != 28) {
            revert MessageVerifier__InvalidSignatureV(v);
        }
    }
}
