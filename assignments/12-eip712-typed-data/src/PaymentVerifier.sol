// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title PaymentVerifier
/// @notice Verifies EIP-712 typed structured data signatures over a
///         `Payment` struct (recipient + amount).
/// @dev EIP-191 (previous assignment) signs opaque text, so a wallet can
///      only show the user a blob. EIP-712 instead signs structured data:
///      the wallet displays "recipient: 0x…, amount: 100" for approval, and
///      the signature is bound to one application on one chain through a
///      domain separator. The digest that is actually signed is always
///      `keccak256("\x19\x01" || domainSeparator || structHash)`, where the
///      0x19 0x01 prefix is EIP-191's version byte for structured data —
///      distinct from the personal-sign prefix, so the two signature kinds
///      can never be confused for each other.
contract PaymentVerifier {
    /// @notice A payment instruction the signer authorises.
    struct Payment {
        address recipient;
        uint256 amount;
    }

    /// @notice Type hash of the EIP-712 domain struct. The string is the
    ///         canonical type definition from the EIP-712 specification;
    ///         hashing it commits to the exact field names and types.
    bytes32 public constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    /// @notice Type hash of the Payment struct. Field order and types in
    ///         this string must match the struct exactly, or wallets and
    ///         this contract would hash different things.
    bytes32 public constant PAYMENT_TYPEHASH = keccak256("Payment(address recipient,uint256 amount)");

    /// @notice Application name shown in the wallet's signing prompt.
    string public constant NAME = "PaymentVerifier";

    /// @notice Application version; bumping it invalidates old signatures.
    string public constant VERSION = "1";

    /// @notice The domain separator binding signatures to this deployment:
    ///         this name, this version, this chain, this contract address.
    /// @dev Computed once in the constructor. Because `address(this)` and
    ///      `block.chainid` are baked in, a signature made for one deployed
    ///      verifier (or one chain) recovers a different address on any
    ///      other — that is the replay protection EIP-712 adds over EIP-191.
    bytes32 public immutable DOMAIN_SEPARATOR;

    /// @notice The signature was not exactly 65 bytes (r, s and v).
    error PaymentVerifier__InvalidSignatureLength(uint256 length);

    /// @notice The recovery id `v` was neither 27 nor 28.
    error PaymentVerifier__InvalidSignatureV(uint8 v);

    /// @notice Builds the domain separator for this deployment.
    /// @dev String fields are hashed before encoding, per EIP-712: dynamic
    ///      types (string, bytes, arrays) enter the struct hash as their
    ///      keccak256, keeping every field exactly 32 bytes.
    constructor() {
        DOMAIN_SEPARATOR = keccak256(
            abi.encode(DOMAIN_TYPEHASH, keccak256(bytes(NAME)), keccak256(bytes(VERSION)), block.chainid, address(this))
        );
    }

    /// @notice Returns this deployment's EIP-712 domain separator.
    /// @return The separator mixed into every digest this contract verifies.
    function getDomainSeparator() external view returns (bytes32) {
        return DOMAIN_SEPARATOR;
    }

    /// @notice Hashes a Payment struct (the "struct hash" in EIP-712).
    /// @dev The typehash comes first, then each field in declaration order,
    ///      each padded to 32 bytes by `abi.encode`.
    /// @param payment The payment to hash.
    /// @return The struct hash, before the domain separator is applied.
    function hashPaymentStruct(Payment memory payment) public pure returns (bytes32) {
        return keccak256(abi.encode(PAYMENT_TYPEHASH, payment.recipient, payment.amount));
    }

    /// @notice Builds the final EIP-712 digest a wallet signs for `payment`.
    /// @dev `"\x19\x01"` is the EIP-191 prefix for version 0x01 (structured
    ///      data). Wallets construct this exact digest internally when the
    ///      user approves the typed-data prompt, so reproducing it here is
    ///      what lets `ecrecover` find the signer again.
    /// @param payment The payment that was signed.
    /// @return The 32-byte digest that was signed.
    function hashPayment(Payment memory payment) public view returns (bytes32) {
        return keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, hashPaymentStruct(payment)));
    }

    /// @notice Recovers the address that signed `payment`.
    /// @param payment The payment that was signed.
    /// @param signature 65-byte signature: r (32) || s (32) || v (1).
    /// @return signer The recovered signer address.
    function recoverSigner(Payment memory payment, bytes memory signature) public view returns (address signer) {
        (bytes32 r, bytes32 s, uint8 v) = _splitSignature(signature);
        signer = ecrecover(hashPayment(payment), v, r, s);
    }

    /// @notice Checks that `expectedSigner` authorised exactly this payment.
    /// @dev Changing any field — a different recipient or a larger amount —
    ///      changes the struct hash, so the recovered address no longer
    ///      matches and verification fails. The signature commits to the
    ///      whole struct, not to individual fields.
    /// @param expectedSigner Address the signature must belong to.
    /// @param payment The payment that was signed.
    /// @param signature 65-byte signature over the payment.
    /// @return True only when the recovered signer equals `expectedSigner`.
    function verify(address expectedSigner, Payment memory payment, bytes memory signature) public view returns (bool) {
        address recovered = recoverSigner(payment, signature);
        return recovered != address(0) && recovered == expectedSigner;
    }

    /// @dev Splits a 65-byte signature into `r`, `s` and `v`, validating the
    ///      length and that `v` is 27 or 28. In memory a `bytes` value
    ///      begins with a 32-byte length word, so r is at offset 32, s at
    ///      offset 64 and v is the first byte of the word at offset 96.
    function _splitSignature(bytes memory signature) internal pure returns (bytes32 r, bytes32 s, uint8 v) {
        if (signature.length != 65) {
            revert PaymentVerifier__InvalidSignatureLength(signature.length);
        }
        assembly {
            r := mload(add(signature, 32))
            s := mload(add(signature, 64))
            v := byte(0, mload(add(signature, 96)))
        }
        if (v != 27 && v != 28) {
            revert PaymentVerifier__InvalidSignatureV(v);
        }
    }
}
