# Assignment 11 — EIP-191 Signed Data

## Objective

Verify `personal_sign` (EIP-191) signatures over plain-text messages
on-chain: hash the message, apply the Ethereum signed-message prefix,
recover the signer with `ecrecover`, and confirm it matches the expected
address.

## What was built

`MessageVerifier`, a stateless contract with four functions that mirror the
signing flow step for step:

- `getMessageHash(message)` — `keccak256` of the message text.
- `getEthSignedMessageHash(messageHash)` — wraps the hash in the EIP-191
  prefix `"\x19Ethereum Signed Message:\n32"`, reproducing byte-for-byte
  what a wallet hashes when the user approves a signing request.
- `recoverSigner(message, signature)` — splits the 65-byte signature into
  `r`, `s`, and `v` (validating the length and that `v` is 27 or 28) and
  recovers the signer's address with `ecrecover`.
- `verify(expectedSigner, message, signature)` — true only when the
  recovered address equals the expected signer.

7 Foundry tests sign with a known private key via `vm.sign`, exactly as a
wallet would, and check recovery, verification, tampering, wrong signers,
and malformed signatures.

## How it works, step by step

1. **The user signs.** A dApp asks the wallet to `personal_sign` a message,
   for example `"Sign in to the Blockchain Assignments demo"`. The wallet
   shows the readable text, and on approval signs
   `keccak256("\x19Ethereum Signed Message:\n32" || keccak256(message))`
   with the user's private key. The key itself never leaves the wallet.
2. **The signature travels.** The 65-byte signature (`r || s || v`) is sent
   to the contract together with the message. Anyone can carry it; it
   contains no secret.
3. **The contract rebuilds the digest.** `getMessageHash` and
   `getEthSignedMessageHash` recreate the exact bytes the wallet signed.
4. **Recovery proves authorship.** `ecrecover` works backwards from the
   digest and signature to the one address whose key could have produced
   it. If that address is the expected signer, the message is authentic.
5. **Tampering is caught automatically.** Changing a single character of the
   message changes the hash, so the same signature recovers a completely
   different, unrelated address and `verify` returns `false`.

## Why the prefix exists

The `"\x19Ethereum Signed Message:\n"` prefix is a safety boundary. The
leading `0x19` byte makes the signed payload an invalid RLP-encoded
transaction, so a signature collected for a harmless login message can never
be replayed as a transaction that moves funds. The length suffix (`32` here,
because a 32-byte hash is being signed) binds the signature to the exact
size of the signed data. Without reproducing this prefix exactly,
`ecrecover` would recover a meaningless address even from a genuine
signature — which is why the tests assert the prefixed hash byte-for-byte.

## Replay considerations

EIP-191 proves *who* signed *what text*, and nothing more. The same
signature verifies forever, on every chain and in every contract that asks
about the same message. A production login or authorisation flow therefore
puts freshness and context inside the message itself — a random nonce, an
expiry timestamp, the application name, and the chain id — and the verifier
checks those fields before accepting the signature. EIP-712 (next
assignment) builds that context in structurally through its domain
separator; EIP-3009 (assignment 13) adds single-use nonces and a validity
window on top of it.

## Files

| File | Purpose |
| --- | --- |
| `src/MessageVerifier.sol` | Message hashing, EIP-191 prefix, `ecrecover` verification |
| `test/MessageVerifier.t.sol` | 7 tests signing with a known key via `vm.sign` |
| `script/DeployMessageVerifier.s.sol` | Deployment script (no configuration needed) |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/11-*/test/*" -vvv
```

Expected result: **7 tests passed, 0 failed.** The genuine signature
recovers exactly the signer's address, adding one character to the message
makes verification fail, a different key's signature does not verify, and
malformed signatures (wrong length, invalid `v`) revert.

## Deploy and use

The verifier is stateless and identical on every network:

```bash
export SEPOLIA_RPC_URL="<your testnet RPC URL>"
export PRIVATE_KEY="<deployer key, kept in your shell/.env only>"

forge script assignments/11-eip191-signed-data/script/DeployMessageVerifier.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

Sign a message hash with `cast` and verify it against the deployed contract.
Note that `cast wallet sign` applies the EIP-191 prefix itself, so it signs
the message hash the same way `personal_sign` would:

```bash
MESSAGE="Sign in to the Blockchain Assignments demo"
MESSAGE_HASH=$(cast call "$VERIFIER_ADDRESS" "getMessageHash(string)(bytes32)" "$MESSAGE" \
  --rpc-url "$SEPOLIA_RPC_URL")
SIGNATURE=$(cast wallet sign --private-key "$PRIVATE_KEY" "$MESSAGE_HASH")
SIGNER=$(cast wallet address --private-key "$PRIVATE_KEY")

cast call "$VERIFIER_ADDRESS" "verify(address,string,bytes)(bool)" \
  "$SIGNER" "$MESSAGE" "$SIGNATURE" --rpc-url "$SEPOLIA_RPC_URL"
# true
```

## Screenshot — proof it works

Real `forge test` run for this assignment — 7 passed, 0 failed:

![Assignment 11 test results](screenshots/11-eip191-signed-data-tests.svg)

## Key concepts learned

- **Digital signatures as identity:** a signature proves control of a
  private key without revealing it and without an on-chain transaction.
- **EIP-191 prefixing:** why wallets prepend `"\x19Ethereum Signed
  Message:\n"` plus the length, and how it prevents transaction replay.
- **`ecrecover`:** recovering the signer address from a digest and the
  `r`, `s`, `v` signature components.
- **Signature anatomy:** the 65-byte `r || s || v` layout and validating
  length and recovery id before trusting recovery.
- **Commitment to exact bytes:** any change to the message invalidates the
  signature, which is both the security property and the replay caveat.
