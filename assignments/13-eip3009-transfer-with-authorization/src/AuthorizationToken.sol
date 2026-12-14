// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title AuthorizationToken
/// @notice An ERC-20 token with EIP-3009 `transferWithAuthorization`: the
///         holder signs an off-chain authorisation, and anyone else (a
///         relayer) can submit it on-chain and pay the gas.
/// @dev This is the mechanism behind gasless USDC transfers. Normally moving
///      tokens needs two on-chain steps from the holder — approve, then the
///      spender's transferFrom — and the holder must own ETH for gas. With
///      EIP-3009 the holder instead signs one EIP-712 message naming the
///      sender, recipient, amount, a validity window and a random nonce.
///      Whoever submits that signature moves the tokens exactly as signed
///      and cannot alter any field. Each nonce can be used only once, which
///      is what stops the same signature being replayed for a second
///      payment, and the holder can cancel an unused authorisation by
///      signing a cancellation for its nonce.
contract AuthorizationToken {
    /// @notice Human-readable token name; also the EIP-712 domain name, so
    ///         wallets show "Authorization Token" in the signing prompt.
    string public constant name = "Authorization Token";

    /// @notice Token ticker symbol.
    string public constant symbol = "AUTH";

    /// @notice Number of decimal places (1 AUTH = 10^18 base units).
    uint8 public constant decimals = 18;

    /// @notice Total number of base units in existence.
    uint256 public totalSupply;

    /// @notice Token balance of each account, in base units.
    mapping(address account => uint256 balance) public balanceOf;

    /// @notice Amount each spender may still pull from an owner via
    ///         {transferFrom} (the classic ERC-20 approval flow, kept
    ///         alongside the signature flow).
    mapping(address owner => mapping(address spender => uint256 amount)) public allowance;

    /// @notice Whether an authorisation nonce has been used or cancelled.
    /// @dev EIP-3009 nonces are random 32-byte values chosen by the signer,
    ///      not a sequential counter. Random nonces let a holder sign many
    ///      authorisations in parallel without ordering them, and the
    ///      mapping records each one as spent the moment it is used or
    ///      cancelled. Keyed by authoriser first, because two holders may
    ///      coincidentally pick the same nonce without colliding.
    mapping(address authorizer => mapping(bytes32 nonce => bool used)) public authorizationState;

    /// @notice Type hash of the EIP-712 domain struct.
    bytes32 public constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    /// @notice Type hash of the transfer authorisation struct. This exact
    ///         string is fixed by EIP-3009; wallets build the same hash.
    bytes32 public constant TRANSFER_WITH_AUTHORIZATION_TYPEHASH = keccak256(
        "TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );

    /// @notice Type hash of the cancellation struct, fixed by EIP-3009.
    bytes32 public constant CANCEL_AUTHORIZATION_TYPEHASH =
        keccak256("CancelAuthorization(address authorizer,bytes32 nonce)");

    /// @notice EIP-712 domain version for this token.
    string public constant VERSION = "1";

    /// @dev Chain id captured at deployment, with its domain separator. If
    ///      the chain ever forks to a new id, {domainSeparator} recomputes
    ///      instead of serving the stale value, so signatures from the old
    ///      chain cannot replay on the new one.
    uint256 private immutable i_initialChainId;
    bytes32 private immutable i_initialDomainSeparator;

    /// @notice Emitted on every token movement, including the initial mint.
    event Transfer(address indexed from, address indexed to, uint256 value);

    /// @notice Emitted when an owner sets a spender's allowance.
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /// @notice Emitted when an authorisation is consumed by a transfer.
    event AuthorizationUsed(address indexed authorizer, bytes32 indexed nonce);

    /// @notice Emitted when an authorisation is cancelled by its authoriser.
    event AuthorizationCanceled(address indexed authorizer, bytes32 indexed nonce);

    /// @notice A transfer targeted the zero address.
    error AuthorizationToken__ZeroAddress();

    /// @notice The sender tried to spend more than their balance.
    error AuthorizationToken__InsufficientBalance(uint256 available, uint256 required);

    /// @notice A spender tried to pull more than its remaining allowance.
    error AuthorizationToken__InsufficientAllowance(uint256 available, uint256 required);

    /// @notice The authorisation's validity window has not started yet.
    error AuthorizationToken__AuthorizationNotYetValid();

    /// @notice The authorisation's validity window has ended.
    error AuthorizationToken__AuthorizationExpired();

    /// @notice The nonce was already used or cancelled.
    error AuthorizationToken__AuthorizationAlreadyUsed();

    /// @notice The signature does not belong to the stated authoriser.
    error AuthorizationToken__InvalidSignature();

    /// @notice Deploys the token and mints the initial supply to the deployer.
    /// @param initialSupply Base units minted to the deployer (18 decimals).
    constructor(uint256 initialSupply) {
        i_initialChainId = block.chainid;
        i_initialDomainSeparator = _buildDomainSeparator();
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;
        emit Transfer(address(0), msg.sender, initialSupply);
    }

    /// @notice Returns the EIP-712 domain separator for this token.
    /// @dev Recomputed when the chain id differs from deployment time (a
    ///      fork), served from the immutable otherwise.
    /// @return The separator mixed into every authorisation digest.
    function domainSeparator() public view returns (bytes32) {
        if (block.chainid == i_initialChainId) {
            return i_initialDomainSeparator;
        }
        return _buildDomainSeparator();
    }

    /// @dev Builds the separator from name, version, chain id and address.
    function _buildDomainSeparator() internal view returns (bytes32) {
        return keccak256(
            abi.encode(DOMAIN_TYPEHASH, keccak256(bytes(name)), keccak256(bytes(VERSION)), block.chainid, address(this))
        );
    }

    /// @notice Allows `spender` to pull up to `amount` base units from the caller.
    /// @param spender The account being approved.
    /// @param amount Maximum base units the spender may pull.
    /// @return True when the approval was recorded.
    function approve(address spender, uint256 amount) external returns (bool) {
        if (spender == address(0)) revert AuthorizationToken__ZeroAddress();
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Moves `amount` base units from the caller to `to`.
    /// @param to Recipient address.
    /// @param amount Base units to move.
    /// @return True when the transfer succeeded.
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Moves `amount` base units from `from` to `to`, spending the
    ///         caller's allowance.
    /// @param from Account whose tokens are pulled.
    /// @param to Recipient address.
    /// @param amount Base units to move.
    /// @return True when the transfer succeeded.
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed < amount) revert AuthorizationToken__InsufficientAllowance(allowed, amount);
        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /// @notice Executes a signed transfer authorisation. Callable by anyone:
    ///         the submitter (relayer) pays the gas, the tokens move from
    ///         `from` to `to` exactly as the signature specifies.
    /// @dev Checks run in a deliberate order. The validity window and nonce
    ///      are checked first because they are cheap and reject replays and
    ///      stale signatures before any cryptography. The EIP-712 digest is
    ///      then rebuilt from the submitted fields and `ecrecover` must
    ///      return `from` — if a relayer changed the recipient or amount by
    ///      even one unit, recovery yields a different address and the call
    ///      reverts. Finally the nonce is marked used BEFORE the balances
    ///      move (checks-effects-interactions), so the authorisation is
    ///      spent even if a later step were to call back into this token.
    /// @param from Holder whose tokens move; must be the signer.
    /// @param to Recipient of the tokens.
    /// @param value Base units to transfer.
    /// @param validAfter Unix time after which the authorisation is valid.
    /// @param validBefore Unix time before which it must be submitted.
    /// @param nonce Random 32-byte value chosen by the signer, single-use.
    /// @param v Recovery id of the signature (27 or 28).
    /// @param r First 32 bytes of the signature.
    /// @param s Second 32 bytes of the signature.
    function transferWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        if (block.timestamp <= validAfter) {
            revert AuthorizationToken__AuthorizationNotYetValid();
        }
        if (block.timestamp >= validBefore) {
            revert AuthorizationToken__AuthorizationExpired();
        }
        if (authorizationState[from][nonce]) {
            revert AuthorizationToken__AuthorizationAlreadyUsed();
        }

        bytes32 structHash = keccak256(
            abi.encode(TRANSFER_WITH_AUTHORIZATION_TYPEHASH, from, to, value, validAfter, validBefore, nonce)
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSeparator(), structHash));
        _requireSigner(digest, from, v, r, s);

        // Spend the nonce before moving balances: one signature, one payment.
        authorizationState[from][nonce] = true;
        emit AuthorizationUsed(from, nonce);
        _transfer(from, to, value);
    }

    /// @notice Cancels an unused authorisation so it can never be submitted.
    /// @dev Cancellation is itself authorised by signature, so only the
    ///      holder can cancel their own authorisation — a relayer who was
    ///      handed the transfer signature cannot grief it by cancelling.
    ///      Cancelling marks the same nonce as used, reusing the replay
    ///      protection: a later {transferWithAuthorization} with that nonce
    ///      reverts as already used.
    /// @param authorizer Holder who signed the authorisation being cancelled.
    /// @param nonce Nonce of the authorisation to cancel.
    /// @param v Recovery id of the cancellation signature (27 or 28).
    /// @param r First 32 bytes of the cancellation signature.
    /// @param s Second 32 bytes of the cancellation signature.
    function cancelAuthorization(address authorizer, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external {
        if (authorizationState[authorizer][nonce]) {
            revert AuthorizationToken__AuthorizationAlreadyUsed();
        }
        bytes32 structHash = keccak256(abi.encode(CANCEL_AUTHORIZATION_TYPEHASH, authorizer, nonce));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSeparator(), structHash));
        _requireSigner(digest, authorizer, v, r, s);

        authorizationState[authorizer][nonce] = true;
        emit AuthorizationCanceled(authorizer, nonce);
    }

    /// @dev Reverts unless the signature over `digest` belongs to
    ///      `expectedSigner`. `ecrecover` returns the zero address for
    ///      malformed input, which is rejected explicitly so a zero-address
    ///      authoriser can never appear to have signed.
    function _requireSigner(bytes32 digest, address expectedSigner, uint8 v, bytes32 r, bytes32 s) internal pure {
        if (v != 27 && v != 28) revert AuthorizationToken__InvalidSignature();
        address recovered = ecrecover(digest, v, r, s);
        if (recovered == address(0) || recovered != expectedSigner) {
            revert AuthorizationToken__InvalidSignature();
        }
    }

    /// @dev Shared balance bookkeeping for every transfer path.
    function _transfer(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert AuthorizationToken__ZeroAddress();
        uint256 fromBalance = balanceOf[from];
        if (fromBalance < amount) {
            revert AuthorizationToken__InsufficientBalance(fromBalance, amount);
        }
        balanceOf[from] = fromBalance - amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}
