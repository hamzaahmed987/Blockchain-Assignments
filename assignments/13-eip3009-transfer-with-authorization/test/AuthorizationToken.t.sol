// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {TestBase} from "../../shared/TestBase.sol";
import {AuthorizationToken} from "../src/AuthorizationToken.sol";

/// @title AuthorizationTokenTest
/// @notice Tests the EIP-3009 gasless flow: the holder signs off-chain, a
///         different wallet (the relayer) submits and pays gas, and replay,
///         expiry, wrong-signer and cancelled authorisations all revert.
contract AuthorizationTokenTest is TestBase {
    AuthorizationToken internal token;

    uint256 internal constant HOLDER_PRIVATE_KEY = 0xA11CE;
    uint256 internal constant OTHER_PRIVATE_KEY = 0xB0B;
    uint256 internal constant INITIAL_SUPPLY = 1_000_000 ether;
    uint256 internal constant HOLDER_BALANCE = 1_000 ether;
    uint256 internal constant VALUE = 100 ether;

    address internal holder;
    address internal recipient = address(0xBEEF);
    address internal relayer = address(0xFEED);

    bytes32 internal constant NONCE = bytes32(uint256(0x1234));

    /// @notice Deploys the token, warps to a realistic timestamp so validity
    ///         windows behave as they would on-chain, and funds the holder.
    function setUp() public {
        vm.warp(1_700_000_000);
        token = new AuthorizationToken(INITIAL_SUPPLY);
        holder = vm.addr(HOLDER_PRIVATE_KEY);
        // The test contract is the deployer and holds the initial supply.
        token.transfer(holder, HOLDER_BALANCE);
    }

    /// @dev Builds the EIP-712 digest for a transfer authorisation exactly
    ///      as the holder's wallet would, from the token's domain separator
    ///      and the EIP-3009 typehash.
    function _transferDigest(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce
    ) internal view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(token.TRANSFER_WITH_AUTHORIZATION_TYPEHASH(), from, to, value, validAfter, validBefore, nonce)
        );
        return keccak256(abi.encodePacked("\x19\x01", token.domainSeparator(), structHash));
    }

    /// @dev Signs a transfer authorisation with `privateKey` and returns the
    ///      split signature components EIP-3009 takes as arguments.
    function _signTransfer(
        uint256 privateKey,
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce
    ) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 digest = _transferDigest(from, to, value, validAfter, validBefore, nonce);
        (v, r, s) = vm.sign(privateKey, digest);
    }

    /// @dev A currently-valid window: started an hour ago, ends in an hour.
    function _validWindow() internal view returns (uint256 validAfter, uint256 validBefore) {
        validAfter = block.timestamp - 1 hours;
        validBefore = block.timestamp + 1 hours;
    }

    /// @notice The token deploys with the stated name, symbol, decimals and
    ///         supply, and the classic ERC-20 paths still work.
    function testTokenMetadataAndErc20Flow() public {
        assertEq(token.name(), "Authorization Token");
        assertEq(token.symbol(), "AUTH");
        assertEq(uint256(token.decimals()), 18);
        assertEq(token.totalSupply(), INITIAL_SUPPLY);
        assertEq(token.balanceOf(holder), HOLDER_BALANCE);

        vm.startPrank(holder);
        token.approve(relayer, VALUE);
        vm.stopPrank();
        vm.prank(relayer);
        token.transferFrom(holder, recipient, VALUE);
        assertEq(token.balanceOf(recipient), VALUE);
    }

    /// @notice The core gasless flow: the holder only signs; the relayer
    ///         submits the transaction. Tokens move holder -> recipient and
    ///         the relayer's token balance is untouched.
    function testRelayerSubmitsSignedAuthorization() public {
        (uint256 validAfter, uint256 validBefore) = _validWindow();
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        assertFalse(token.authorizationState(holder, NONCE));
        // The relayer — not the holder — sends the transaction and pays gas.
        vm.prank(relayer);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);

        assertEq(token.balanceOf(holder), HOLDER_BALANCE - VALUE);
        assertEq(token.balanceOf(recipient), VALUE);
        assertEq(token.balanceOf(relayer), 0);
        assertTrue(token.authorizationState(holder, NONCE));
    }

    /// @notice Replaying the identical authorisation reverts: the nonce was
    ///         spent by the first submission, so one signature pays once.
    function testReplayedAuthorizationReverts() public {
        (uint256 validAfter, uint256 validBefore) = _validWindow();
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        vm.prank(relayer);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__AuthorizationAlreadyUsed.selector);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);
        assertEq(token.balanceOf(recipient), VALUE);
    }

    /// @notice An authorisation submitted after its validBefore deadline
    ///         reverts as expired, and no tokens move.
    function testExpiredAuthorizationReverts() public {
        uint256 validAfter = block.timestamp - 2 hours;
        uint256 validBefore = block.timestamp - 1 hours;
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__AuthorizationExpired.selector);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);
        assertEq(token.balanceOf(recipient), 0);
    }

    /// @notice An authorisation submitted before its validAfter start time
    ///         reverts as not yet valid.
    function testNotYetValidAuthorizationReverts() public {
        uint256 validAfter = block.timestamp + 1 hours;
        uint256 validBefore = block.timestamp + 2 hours;
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__AuthorizationNotYetValid.selector);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);
        assertEq(token.balanceOf(recipient), 0);
    }

    /// @notice A signature from a different key than the stated `from`
    ///         reverts: nobody can authorise spending the holder's tokens
    ///         except the holder.
    function testWrongSignerReverts() public {
        (uint256 validAfter, uint256 validBefore) = _validWindow();
        // Signed by OTHER_PRIVATE_KEY but claiming to spend holder's tokens.
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(OTHER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__InvalidSignature.selector);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);
        assertEq(token.balanceOf(recipient), 0);
    }

    /// @notice A relayer who tampers with the amount after signing is
    ///         caught: recovery no longer returns the holder.
    function testTamperedAmountReverts() public {
        (uint256 validAfter, uint256 validBefore) = _validWindow();
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__InvalidSignature.selector);
        token.transferWithAuthorization(holder, recipient, VALUE * 2, validAfter, validBefore, NONCE, v, r, s);
    }

    /// @notice After the holder cancels an authorisation by signature, the
    ///         original transfer authorisation can no longer be used.
    function testCancelledAuthorizationCannotBeUsed() public {
        (uint256 validAfter, uint256 validBefore) = _validWindow();
        (uint8 v, bytes32 r, bytes32 s) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);

        // The holder signs a cancellation for the same nonce.
        bytes32 cancelStructHash = keccak256(abi.encode(token.CANCEL_AUTHORIZATION_TYPEHASH(), holder, NONCE));
        bytes32 cancelDigest = keccak256(abi.encodePacked("\x19\x01", token.domainSeparator(), cancelStructHash));
        (uint8 cv, bytes32 cr, bytes32 cs) = vm.sign(HOLDER_PRIVATE_KEY, cancelDigest);

        // Even the relayer may submit the cancellation; only the holder's
        // signature makes it valid.
        vm.prank(relayer);
        token.cancelAuthorization(holder, NONCE, cv, cr, cs);
        assertTrue(token.authorizationState(holder, NONCE));

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__AuthorizationAlreadyUsed.selector);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v, r, s);
        assertEq(token.balanceOf(recipient), 0);
        assertEq(token.balanceOf(holder), HOLDER_BALANCE);
    }

    /// @notice A cancellation signed by someone other than the authoriser
    ///         reverts, so authorisations cannot be griefed away.
    function testCancelByWrongSignerReverts() public {
        bytes32 cancelStructHash = keccak256(abi.encode(token.CANCEL_AUTHORIZATION_TYPEHASH(), holder, NONCE));
        bytes32 cancelDigest = keccak256(abi.encodePacked("\x19\x01", token.domainSeparator(), cancelStructHash));
        (uint8 cv, bytes32 cr, bytes32 cs) = vm.sign(OTHER_PRIVATE_KEY, cancelDigest);

        vm.prank(relayer);
        vm.expectRevert(AuthorizationToken.AuthorizationToken__InvalidSignature.selector);
        token.cancelAuthorization(holder, NONCE, cv, cr, cs);
        assertFalse(token.authorizationState(holder, NONCE));
    }

    /// @notice Two authorisations with different nonces both execute: random
    ///         nonces impose no ordering between a holder's signatures.
    function testDifferentNoncesBothExecute() public {
        (uint256 validAfter, uint256 validBefore) = _validWindow();
        bytes32 nonce2 = bytes32(uint256(0x5678));
        (uint8 v1, bytes32 r1, bytes32 s1) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, NONCE);
        (uint8 v2, bytes32 r2, bytes32 s2) =
            _signTransfer(HOLDER_PRIVATE_KEY, holder, recipient, VALUE, validAfter, validBefore, nonce2);

        vm.startPrank(relayer);
        // Submitted in reverse signing order on purpose.
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, nonce2, v2, r2, s2);
        token.transferWithAuthorization(holder, recipient, VALUE, validAfter, validBefore, NONCE, v1, r1, s1);
        vm.stopPrank();
        assertEq(token.balanceOf(recipient), VALUE * 2);
    }
}
