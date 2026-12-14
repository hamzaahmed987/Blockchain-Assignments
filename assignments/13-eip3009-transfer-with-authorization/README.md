# Assignment 13 — EIP-3009 Transfer With Authorization

## Objective

Implement EIP-3009 gasless token transfers: an ERC-20 token where the holder
signs an off-chain authorisation (an EIP-712 message) and a second wallet —
the relayer — submits it on-chain and pays the gas, moving the tokens
exactly as signed.

## What was built

`AuthorizationToken` ("Authorization Token", symbol `AUTH`, 18 decimals,
initial supply minted to the deployer) with the full EIP-3009 surface:

- `transferWithAuthorization(from, to, value, validAfter, validBefore,
  nonce, v, r, s)` — verifies the EIP-712 signature over
  `TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)`
  against the token's domain (name, version `"1"`, chain id, this contract),
  checks the validity window against `block.timestamp`, marks the nonce used
  **before** transferring, and emits `AuthorizationUsed` plus `Transfer`.
- `authorizationState(from, nonce)` — the spent-nonce registry that makes
  every authorisation single-use.
- `cancelAuthorization(from, nonce, v, r, s)` — the holder cancels an unused
  authorisation by signing a `CancelAuthorization` message for its nonce.
- The classic ERC-20 paths (`transfer`, `approve`, `transferFrom`) alongside
  the signature flow, and a domain separator that recomputes if the chain id
  ever changes (a fork), so signatures cannot replay across chains.

10 Foundry tests cover the relayer flow, replay, expiry, not-yet-valid,
wrong signer, tampered amount, cancellation, and independent nonces.

## How it works, step by step

1. **The holder signs, off-chain and for free.** The holder's wallet shows a
   typed-data prompt — from, to, value, validity window, nonce — under the
   "Authorization Token" domain. Signing costs no gas and needs no ETH,
   which is the entire point: a user who holds only tokens can still pay.
2. **Anyone can relay.** The signed authorisation is handed to a relayer (a
   merchant, a paymaster service, or any second wallet), who calls
   `transferWithAuthorization` and pays the transaction gas. The relayer
   cannot change anything: altering the recipient or amount by one unit
   changes the digest, recovery no longer returns the holder, and the call
   reverts.
3. **The token checks, in order.** Validity window first (not yet valid /
   expired), then the nonce registry (already used or cancelled), then the
   signature itself via `ecrecover` over the rebuilt EIP-712 digest.
4. **The nonce is spent, then tokens move.** `authorizationState[from][nonce]`
   is set to `true` before balances change, so the authorisation is consumed
   exactly once even under reentrancy. `AuthorizationUsed` and `Transfer`
   events record the payment.
5. **Cancellation is holder-only.** If the holder changes their mind before
   submission, they sign a `CancelAuthorization` for the nonce; submitting
   it marks the nonce spent, and the original authorisation can never be
   used. Only the holder's signature can cancel, so a relayer cannot grief
   an authorisation away.

## Nonce design

EIP-3009 nonces are random 32-byte values chosen by the signer, not a
sequential counter like a transaction nonce. That choice is deliberate: a
holder can sign many authorisations in parallel — for different merchants,
amounts, and expiry times — without ordering them, and each executes
independently whenever its relayer submits it. The tests submit two
authorisations in reverse signing order to prove there is no ordering
constraint. Replay protection comes from the `authorizationState` registry
keyed by authoriser and nonce, so two holders picking the same random nonce
never collide. The validity window bounds how long a signed authorisation
stays live, which limits exposure if a signature leaks.

This is the mechanism behind gasless USDC payments in production: the
payer signs, the merchant or a facilitator relays and absorbs the gas,
and settlement is a single on-chain transfer.

## Files

| File | Purpose |
| --- | --- |
| `src/AuthorizationToken.sol` | ERC-20 plus EIP-3009 transfer/cancel authorisation |
| `test/AuthorizationToken.t.sol` | 10 tests: relayer flow, replay, window, signer, cancellation |
| `script/DeployAuthorizationToken.s.sol` | Deployment with configurable initial supply |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/13-*/test/*" -vvv
```

Expected result: **10 tests passed, 0 failed.** The central test has the
holder sign and a separate relayer address submit: the holder's balance
falls by the value, the recipient's rises by the value, and the relayer's
token balance stays at zero. Replaying the same authorisation, submitting
it outside its window, signing with the wrong key, tampering with the
amount, and using a cancelled authorisation all revert.

## Deploy and use

```bash
export SEPOLIA_RPC_URL="<your testnet RPC URL>"
export PRIVATE_KEY="<deployer key, kept in your shell/.env only>"
# Optional: AUTH_INITIAL_SUPPLY in base units (default 1,000,000 AUTH).

forge script assignments/13-eip3009-transfer-with-authorization/script/DeployAuthorizationToken.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

The gasless flow with `cast`: the holder signs the EIP-712 digest (in a dApp
this is the wallet's typed-data prompt; here the digest is assembled from
the token's domain separator and typehash), then a relayer key submits it.

```bash
# Inspect the token's EIP-712 domain values.
cast call "$TOKEN_ADDRESS" "domainSeparator()(bytes32)" --rpc-url "$SEPOLIA_RPC_URL"
cast call "$TOKEN_ADDRESS" "TRANSFER_WITH_AUTHORIZATION_TYPEHASH()(bytes32)" \
  --rpc-url "$SEPOLIA_RPC_URL"

# After the holder signs the authorisation digest for
# (from, to, value, validAfter, validBefore, nonce), the RELAYER submits:
cast send "$TOKEN_ADDRESS" \
  "transferWithAuthorization(address,address,uint256,uint256,uint256,bytes32,uint8,bytes32,bytes32)" \
  "$HOLDER_ADDRESS" "$RECIPIENT_ADDRESS" "$VALUE" "$VALID_AFTER" "$VALID_BEFORE" \
  "$NONCE" "$V" "$R" "$S" \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$RELAYER_KEY"

# Confirm the nonce is spent and the recipient was paid.
cast call "$TOKEN_ADDRESS" "authorizationState(address,bytes32)(bool)" \
  "$HOLDER_ADDRESS" "$NONCE" --rpc-url "$SEPOLIA_RPC_URL"
cast call "$TOKEN_ADDRESS" "balanceOf(address)(uint256)" \
  "$RECIPIENT_ADDRESS" --rpc-url "$SEPOLIA_RPC_URL"
```

## Screenshot — proof it works

Real `forge test` run for this assignment — 10 passed, 0 failed:

![Assignment 13 test results](screenshots/13-eip3009-transfer-with-authorization-tests.svg)

## Key concepts learned

- **Gasless transfers:** separating authorisation (a free off-chain
  signature) from execution (an on-chain transaction someone else pays for).
- **EIP-712 in production:** the domain separator and typehash machinery
  from assignment 12 applied to a real payment standard.
- **Random single-use nonces:** parallel, unordered authorisations with
  replay protection through a spent-nonce registry.
- **Validity windows:** `validAfter` / `validBefore` bounding a signature's
  lifetime.
- **Checks-effects-interactions:** spending the nonce before moving balances
  so one signature can only ever pay once.
- **Signed cancellation:** revoking an authorisation requires the holder's
  own signature, preventing third-party griefing.
