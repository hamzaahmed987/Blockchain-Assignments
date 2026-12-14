// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {PaymentVerifier} from "../src/PaymentVerifier.sol";

/// @title PaymentVerifierTest
/// @notice Tests EIP-712 verification: signing the typed-data digest with a
///         known key verifies, tampering with any field fails, and a second
///         deployment has a different domain separator so signatures do not
///         replay across contracts.
contract PaymentVerifierTest is TestBase {
    PaymentVerifier internal verifier;

    uint256 internal constant SIGNER_PRIVATE_KEY = 0xA11CE;
    address internal signer;
    address internal recipient = address(0xBEEF);
    address internal otherRecipient = address(0xCAFE);

    /// @notice Deploys the verifier and derives the signer's address.
    function setUp() public {
        verifier = new PaymentVerifier();
        signer = vm.addr(SIGNER_PRIVATE_KEY);
    }

    /// @dev The payment used across the tests: 100 units to `recipient`.
    function _payment() internal view returns (PaymentVerifier.Payment memory) {
        return PaymentVerifier.Payment({recipient: recipient, amount: 100});
    }

    /// @dev Signs `payment` exactly as a wallet's typed-data prompt would:
    ///      the contract builds the "\x19\x01" digest, `vm.sign` signs it
    ///      with the private key, and r || s || v are packed together.
    function _signPayment(PaymentVerifier target, PaymentVerifier.Payment memory payment)
        internal
        view
        returns (bytes memory signature)
    {
        bytes32 digest = target.hashPayment(payment);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(SIGNER_PRIVATE_KEY, digest);
        signature = abi.encodePacked(r, s, v);
    }

    /// @notice The domain separator is built from the name, version, chain
    ///         id and this contract's address, exactly per EIP-712.
    function testDomainSeparatorConstruction() public view {
        bytes32 expected = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes("PaymentVerifier")),
                keccak256(bytes("1")),
                block.chainid,
                address(verifier)
            )
        );
        assertEq(verifier.getDomainSeparator(), expected);
        assertEq(verifier.DOMAIN_SEPARATOR(), expected);
    }

    /// @notice The struct hash commits to the typehash and both fields, and
    ///         the final digest wraps it with "\x19\x01" and the domain.
    function testHashPaymentConstruction() public view {
        PaymentVerifier.Payment memory payment = _payment();
        bytes32 structHash =
            keccak256(abi.encode(keccak256("Payment(address recipient,uint256 amount)"), recipient, uint256(100)));
        assertEq(verifier.hashPaymentStruct(payment), structHash);
        bytes32 expectedDigest = keccak256(abi.encodePacked("\x19\x01", verifier.getDomainSeparator(), structHash));
        assertEq(verifier.hashPayment(payment), expectedDigest);
    }

    /// @notice A genuine typed-data signature recovers the signer and
    ///         verifies against them.
    function testVerifyReturnsTrueForSigner() public view {
        PaymentVerifier.Payment memory payment = _payment();
        bytes memory signature = _signPayment(verifier, payment);
        assertEq(verifier.recoverSigner(payment, signature), signer);
        assertTrue(verifier.verify(signer, payment, signature));
    }

    /// @notice Increasing the amount after signing breaks verification: the
    ///         signature authorised 100, not 101.
    function testChangedAmountFailsVerification() public view {
        bytes memory signature = _signPayment(verifier, _payment());
        PaymentVerifier.Payment memory tampered = PaymentVerifier.Payment({recipient: recipient, amount: 101});
        assertFalse(verifier.verify(signer, tampered, signature));
        assertTrue(verifier.recoverSigner(tampered, signature) != signer);
    }

    /// @notice Redirecting the payment to a different recipient also breaks
    ///         verification, even with the amount unchanged.
    function testChangedRecipientFailsVerification() public view {
        bytes memory signature = _signPayment(verifier, _payment());
        PaymentVerifier.Payment memory tampered = PaymentVerifier.Payment({recipient: otherRecipient, amount: 100});
        assertFalse(verifier.verify(signer, tampered, signature));
    }

    /// @notice A second deployment has a different domain separator (its
    ///         verifyingContract differs), so a signature made for the first
    ///         verifier does not verify on the second — no cross-contract
    ///         replay.
    function testDomainSeparatorDiffersPerDeployment() public {
        PaymentVerifier secondVerifier = new PaymentVerifier();
        assertTrue(secondVerifier.getDomainSeparator() != verifier.getDomainSeparator());

        PaymentVerifier.Payment memory payment = _payment();
        bytes memory signature = _signPayment(verifier, payment);
        assertTrue(verifier.verify(signer, payment, signature));
        assertFalse(secondVerifier.verify(signer, payment, signature));

        // Signing against the second verifier's domain verifies there.
        bytes memory secondSignature = _signPayment(secondVerifier, payment);
        assertTrue(secondVerifier.verify(signer, payment, secondSignature));
    }

    /// @notice Malformed signatures revert rather than recovering nonsense.
    function testMalformedSignatureReverts() public {
        PaymentVerifier.Payment memory payment = _payment();
        bytes memory shortSignature = new bytes(64);
        vm.expectRevert();
        verifier.recoverSigner(payment, shortSignature);

        bytes memory signature = _signPayment(verifier, payment);
        signature[64] = bytes1(uint8(29));
        vm.expectRevert();
        verifier.verify(signer, payment, signature);
    }
}
