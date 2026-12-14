# Assignment 21 — Custom Cross-Chain Bridge (Authorized Relayer)

## Objective

Build a cross-chain token bridge without Chainlink: a source-chain contract burns tokens and emits an event, an authorized off-chain **relayer** (backend service) watches for that event, and a destination-chain contract mints the matching tokens when the relayer presents the transfer. This is the classic first bridge design — simple, fully under your control, and with trust assumptions worth understanding precisely, especially next to CCIP in Assignment 20.

## What was built

| File | Purpose |
| --- | --- |
| `src/CustomBridgeToken.sol` | ERC-20 whose mint and burn are reserved for the chain's bridge contract. One instance per chain. |
| `src/SourceBridge.sol` | Source side: `bridgeTokens(destinationChainId, recipient, amount)` burns the caller's tokens, derives a unique transferId, records the transfer, emits `BridgeTransferInitiated` with every field the relayer needs. |
| `src/DestinationBridge.sol` | Destination side: only the authorized relayer can `processTransfer(transferId, recipient, amount, sourceChainId)`; each transferId mints exactly once; the owner can rotate the relayer. |
| `test/CustomBridgeTest.t.sol` | 9 tests: end-to-end burn → relay → mint, replay protection, relayer authorization and rotation, input validation. |
| `script/DeploySourceBridge.s.sol` / `script/DeployDestinationBridge.s.sol` | Deploy each side; the destination script takes the relayer address from the environment. |

## How it works

### The transferId

Every transfer gets an id that commits to all of its facts:

```
transferId = keccak256(abi.encode(sourceChainId, destinationChainId,
                                  sender, recipient, amount, nonce))
```

The nonce increments per transfer, so two identical transfers (same user, recipient, amount) still get distinct ids. The destination side uses this id as its replay key: `processedTransferIds[transferId]` flips to true on first processing, and any second attempt reverts. Retries, duplicated relayer submissions and replay attacks can therefore never double-mint.

### Step by step: the relayer model

1. **User burns on the source chain.** They call `bridgeTokens(destinationChainId, recipient, amount)`. Their tokens are burned — source supply drops by the amount — and `BridgeTransferInitiated` is emitted carrying transferId, both chain ids, sender, recipient, amount and nonce. The event is the relayer's complete work order.
2. **Relayer watches.** The backend service subscribes to `BridgeTransferInitiated` logs on the source chain (via an RPC provider's log subscription or polling `eth_getLogs`).
3. **Relayer waits for confirmations.** Before acting, the relayer waits for enough source-chain blocks on top of the burn transaction that a chain reorganization undoing the burn is practically impossible. The depth is a risk parameter: more confirmations, slower bridge, safer against reorgs. Skipping this step is how bridges get drained by reorged-away burns.
4. **Relayer submits on the destination chain.** From its authorized account it calls `processTransfer(transferId, recipient, amount, sourceChainId)`, copying the fields from the event. It pays destination gas itself — running the relayer means keeping that account funded.
5. **Destination mints, exactly once.** `DestinationBridge` checks the caller is the relayer, the id is unprocessed, marks it processed, and mints `amount` to `recipient`, emitting `BridgeTransferProcessed`. Destination supply rises by the amount burned in step 1: total supply across both chains is conserved.
6. **Reconciliation.** The relayer records which transferIds it has processed (and can read `isProcessed` on-chain after any restart), so crashes and retries are safe: resubmitting an already-processed id simply reverts.

### Trust assumptions, honestly stated

The destination contract **cannot see the source chain**. It trusts the relayer's key completely: whoever holds that key can call `processTransfer` with invented transferIds and mint unbacked tokens. The on-chain defences limit accidents, not a malicious or compromised relayer:

- **Replay protection** stops the same genuine transfer minting twice.
- **Relayer rotation** (`setRelayer`, owner-only) lets the operator replace a compromised or offline key, effective immediately.
- **Bridge-only mint/burn** stops users inflating supply directly.

Compare Assignment 20: with CCIP, no single key attests to the source event — a decentralized oracle network commits to it and a separate risk-management layer can halt suspicious transfers, and the receiver contract verifies router, source chain and sender on-chain. The custom bridge trades that decentralization for simplicity, zero per-message protocol fees, and full control of the relayer's confirmation policy and latency. That trade is reasonable for a course project or a trusted-operator setting, and dangerous for a public bridge holding real value — the historical bridge exploits are overwhelmingly relayer/validator key compromises of exactly this shape.

## What the tests prove

- **End to end**: user starts with 1,000 source tokens; bridging 100 burns them (balance and supply 900); the relayer processes and exactly 100 are minted to the recipient; combined supply stays 1,000.
- **transferId formula**: the returned id equals the documented `keccak256(abi.encode(...))` recomputed in the test, nonce 1 for the first transfer.
- **Replay**: processing the same transferId twice reverts with `AlreadyProcessed` and mints nothing more.
- **Authorization**: a non-relayer presenting a genuine transferId is rejected; after `setRelayer` rotation the old key fails and the new key succeeds.
- **Distinct ids**: two identical 100-token transfers get different ids, both process, 200 arrive, 800 remain.
- **Validation**: zero amount, zero recipient and same-chain bridging revert on the source side; zero amount/recipient revert on the destination side; bridging more than the balance reverts and does not advance the nonce, so no phantom transfer exists.
- **Token guards**: only the bridges can mint/burn; direct user calls revert.

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/21-*/test/*" -vvv
```

Expected result: **9 tests passed**. (Chain ids 1 and 137 in the tests stand in for the two networks; the contracts take the real chain id at deployment.)

## Deploy and operate

Deploy the source side on chain A and the destination side on chain B, installing the relayer service's account:

```bash
forge script assignments/21-custom-cross-chain-bridge/script/DeploySourceBridge.s.sol \
    --rpc-url $SOURCE_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT

BRIDGE_RELAYER_ADDRESS=<relayer service account> \
forge script assignments/21-custom-cross-chain-bridge/script/DeployDestinationBridge.s.sol \
    --rpc-url $DESTINATION_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
```

Chain ids default to the chain each script runs against (`BRIDGE_SOURCE_CHAIN_ID` / `BRIDGE_DESTINATION_CHAIN_ID` override). A manual relay of one transfer looks like this:

```bash
# 1. User starts the transfer on the source chain; note the transferId
#    from the BridgeTransferInitiated event in the receipt.
cast send $SOURCE_BRIDGE "bridgeTokens(uint256,address,uint256)" $DEST_CHAIN_ID $RECIPIENT 100000000000000000000 \
    --rpc-url $SOURCE_RPC_URL --account $MY_ACCOUNT

# 2. After enough source confirmations, the relayer processes it.
cast send $DEST_BRIDGE "processTransfer(bytes32,address,uint256,uint256)" $TRANSFER_ID $RECIPIENT 100000000000000000000 $SOURCE_CHAIN_ID \
    --rpc-url $DESTINATION_RPC_URL --account $RELAYER_ACCOUNT

# 3. Verify arrival and the processed flag.
cast call $DEST_TOKEN "balanceOf(address)(uint256)" $RECIPIENT --rpc-url $DESTINATION_RPC_URL
cast call $DEST_BRIDGE "isProcessed(bytes32)(bool)" $TRANSFER_ID --rpc-url $DESTINATION_RPC_URL
```

In production the relayer is a small backend service doing steps 2–3 automatically: subscribe to `BridgeTransferInitiated`, wait for the configured confirmation depth, submit `processTransfer`, and persist processed ids so restarts resume cleanly.

## Screenshot — proof it works

Real `forge test` run for this assignment — 9 passed, 0 failed:

![Assignment 21 test results](screenshots/21-custom-cross-chain-bridge-tests.svg)

## Key concepts learned

- Burn-and-mint bridging and supply conservation across chains.
- Event-driven cross-chain design: the source event as the relayer's complete, self-describing work order.
- Deterministic transfer ids (hash of facts + nonce) as the foundation of replay protection.
- Exactly-once processing with a processed-ids mapping, marked before minting.
- Confirmation depth as the defence against source-chain reorganizations.
- The trust spectrum: single authorized relayer (this assignment) versus a decentralized oracle network with on-chain verification (CCIP, Assignment 20) — and why key compromise is the defining risk of the relayer model.
