# Assignment 12 — EIP-712 Typed Structured Data

## Objective

Verify EIP-712 typed structured data signatures over a `Payment` struct
(recipient and amount): build the domain separator, hash the struct with its
typehash, form the final `"\x19\x01"` digest, and recover the signer.

## What was built

`PaymentVerifier`, which implements the complete EIP-712 hashing pipeline:

- A **domain separator** built in the constructor from
  `EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)`
  with name `"PaymentVerifier"`, version `"1"`, the current `block.chainid`,
  and `address(this)`.
- The `Payment` struct and its **typehash**,
  `keccak256("Payment(address recipient,uint256 amount)")`.
- `hashPaymentStruct(payment)` — the struct hash: typehash followed by each
  field, `abi.encode`d.
- `hashPayment(payment)` — the final digest a wallet signs:
  `keccak256("\x19\x01" || domainSeparator || structHash)`.
- `recoverSigner(payment, signature)` and
  `verify(expectedSigner, payment, signature)` — signature splitting with
  length/`v` validation, then `ecrecover` and comparison.

7 Foundry tests sign the digest with a known key via `vm.sign` and check
verification, field tampering, the exact hash construction, and that a
second deployment's domain separator differs so signatures cannot replay
across contracts.

## How it works, step by step

1. **The domain is fixed at deployment.** The constructor hashes the
   application name, version, chain id, and the contract's own address into
   the domain separator. This one value is the signature's context: it says
   "this approval belongs to PaymentVerifier v1, on this chain, at this
   contract".
2. **The struct is hashed.** For `Payment{recipient, amount}`, the struct
   hash is `keccak256(abi.encode(PAYMENT_TYPEHASH, recipient, amount))`.
   The typehash commits to the field names and types, so the same values
   under a differently-shaped struct hash differently.
3. **The final digest is formed.** `"\x19\x01"` is EIP-191's version byte
   for structured data — distinct from the personal-sign prefix, so the two
   signature kinds can never be confused. The digest is
   `keccak256("\x19\x01" || domainSeparator || structHash)`.
4. **The wallet shows readable fields.** When a dApp requests an
   `eth_signTypedData_v4` signature, the wallet renders the struct —
   "recipient: 0x…, amount: 100" — plus the domain name, and the user
   approves exactly what they see. This is the step up from EIP-191's
   opaque text: the user can tell a payment of 100 from a payment of
   100,000 before signing.
5. **The contract verifies.** It rebuilds the digest from the submitted
   payment and recovers the signer. Changing the amount to 101 or swapping
   the recipient changes the struct hash, recovery yields a different
   address, and `verify` returns `false`.

## Why the domain separator matters

A signature is only as safe as its context. Because the separator contains
the chain id and the verifying contract's address, a payment approval signed
for one deployment recovers a meaningless address on any other deployment or
chain — the tests prove this by deploying a second `PaymentVerifier` and
showing the first one's signature fails there. Bumping the version string
likewise retires every outstanding signature when the application changes.

## Files

| File | Purpose |
| --- | --- |
| `src/PaymentVerifier.sol` | Domain separator, typehash, struct hash, digest, verification |
| `test/PaymentVerifier.t.sol` | 7 tests: construction, verification, tampering, cross-deployment replay |
| `script/DeployPaymentVerifier.s.sol` | Deployment script (domain derived automatically) |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/12-*/test/*" -vvv
```

Expected result: **7 tests passed, 0 failed.** Highlights: the domain
separator and digest match an independently computed EIP-712 construction,
changing amount or recipient breaks verification, and a second deployment
rejects the first deployment's signature.

## Deploy and use

No configuration is needed; the domain separator derives itself from the
chain and the deployed address:

```bash
export SEPOLIA_RPC_URL="<your testnet RPC URL>"
export PRIVATE_KEY="<deployer key, kept in your shell/.env only>"

forge script assignments/12-eip712-typed-data/script/DeployPaymentVerifier.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

Read the domain separator and a payment digest from the deployed contract,
sign the digest, and verify — the same values a wallet computes internally
during a typed-data prompt:

```bash
cast call "$VERIFIER_ADDRESS" "getDomainSeparator()(bytes32)" \
  --rpc-url "$SEPOLIA_RPC_URL"

DIGEST=$(cast call "$VERIFIER_ADDRESS" \
  "hashPayment((address,uint256))(bytes32)" "($RECIPIENT_ADDRESS,100)" \
  --rpc-url "$SEPOLIA_RPC_URL")
SIGNATURE=$(cast wallet sign --no-hash --private-key "$PRIVATE_KEY" "$DIGEST")
SIGNER=$(cast wallet address --private-key "$PRIVATE_KEY")

cast call "$VERIFIER_ADDRESS" "verify(address,(address,uint256),bytes)(bool)" \
  "$SIGNER" "($RECIPIENT_ADDRESS,100)" "$SIGNATURE" --rpc-url "$SEPOLIA_RPC_URL"
# true
```

In a real dApp the signature comes from the wallet's typed-data prompt
(`eth_signTypedData_v4`) with the domain `{name: "PaymentVerifier",
version: "1", chainId, verifyingContract}` and the `Payment` type
definition; the contract side is exactly what is built here.

## Screenshot — proof it works

Real `forge test` run for this assignment — 7 passed, 0 failed:

![Assignment 12 test results](screenshots/12-eip712-typed-data-tests.svg)

## Key concepts learned

- **Typed structured data:** signing structs instead of opaque text, so
  wallets can display human-readable fields for approval.
- **Domain separator:** binding signatures to one application, version,
  chain, and contract to prevent cross-context replay.
- **Typehash and struct hash:** how field names, types, order, and values
  are committed into one 32-byte hash.
- **The `"\x19\x01"` digest:** EIP-191 versioning that keeps structured-data
  signatures distinct from personal-sign signatures.
- **Hashing dynamic types:** string fields enter the domain hash as their
  `keccak256`, keeping every encoded field 32 bytes.
