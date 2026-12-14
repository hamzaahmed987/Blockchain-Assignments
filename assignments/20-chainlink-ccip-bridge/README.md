# Assignment 20 — Chainlink CCIP Token Bridge

## Objective

Bridge tokens between two chains with Chainlink CCIP (Cross-Chain Interoperability Protocol): a sender contract on the source chain hands tokens and a message to the CCIP router, Chainlink's network carries it across, and a receiver contract on the destination chain mints the arrived tokens to the recipient. The local test suite runs the complete flow end to end through a mock router that plays Chainlink's role inside one EVM.

## What was built

| File | Purpose |
| --- | --- |
| `src/CcipInterfaces.sol` | CCIP message types and interfaces mirroring Chainlink's client library: `EVM2AnyMessage`, `EVMTokenAmount`, `Any2EVMMessage`, `IRouterClient` (`getFee`, `ccipSend`), `IAny2EVMMessageReceiver` (`ccipReceive`). |
| `src/CcipBridgeToken.sol` | ERC-20 with minter/burner roles for bridge contracts. One instance per chain; burn on the source side, mint on the destination side, supply conserved. |
| `src/CcipTokenSender.sol` | Source side: destination-chain allowlist, builds the CCIP message, approves the router, pays the fee in native token, refunds excess, emits `TokensSent` with the messageId. |
| `src/CcipTokenReceiver.sol` | Destination side: `ccipReceive` accepts deliveries only from the router, only from allowlisted source chains and senders, exactly once per messageId; mints to the recipient decoded from the message data. |
| `src/MockCcipRouter.sol` | Local router: collects the fee, pulls and burns the tokens, delivers the message to the configured receiver, returns a deterministic messageId. |
| `test/CcipBridgeTest.t.sol` | 9 tests: full 100-token transfer, fee quote/refund, every allowlist and trust check. |
| `script/DeployCcipSender.s.sol` / `script/DeployCcipReceiver.s.sol` | Deploy each side, reading router address and chain selectors from environment variables. |

## How CCIP works

CCIP separates three jobs. The **router** contract on each chain is the entry and exit point. **Token pools** hold the mint/burn or lock/release logic for each token on each chain. Chainlink's **off-chain network** (a decentralized oracle network with a separate risk-management layer) watches the source chain, attests that the message is final, and executes it on the destination chain through that chain's router. Chains are identified by **chain selectors** — Chainlink-assigned `uint64` values, distinct from EVM chain ids.

A transfer in this assignment, traced end to end:

1. **Source transaction** — the user approves `CcipTokenSender` and calls `sendTokens(destinationChainSelector, receiver, amount)` with native token attached for the fee. The sender checks the destination is allowlisted, pulls the tokens, builds an `EVM2AnyMessage` (receiver contract ABI-encoded, the user's own address encoded in `data` as the final recipient, one `EVMTokenAmount`, fee token = zero address meaning "pay in native token"), quotes the fee with `router.getFee`, approves the router, and calls `router.ccipSend{value: fee}`. Excess native token is refunded.
2. **messageId** — `ccipSend` returns the message's unique id, emitted in `TokensSent`. This id is the tracking handle for the whole journey.
3. **CCIP explorer** — on a live network, pasting the messageId into the CCIP explorer (ccip.chain.link) shows the message moving through its states: sent on the source chain, committed by the oracle network, then executed on the destination chain, with both transaction hashes linked.
4. **Destination delivery** — the destination router calls `CcipTokenReceiver.ccipReceive`. The receiver verifies the caller is the router, the source chain selector is allowlisted, the source sender contract is allowlisted, and the messageId was never processed. It then decodes the recipient from `data` and mints the arrived amount to them, recording `lastMessageId` so the arrival can be matched to the source transaction.
5. **Destination balance** — the recipient's balance on the destination token rises by exactly the bridged amount; the source side burned the same amount, so cross-chain supply is conserved.

In the tests, `MockCcipRouter` compresses steps 2–4 into the sending transaction: it takes the fee, burns the source tokens, and delivers to the receiver immediately. The sender and receiver contracts cannot tell the difference — they speak the same interfaces they would speak to Chainlink's deployed routers.

## What the tests prove

- **100-token transfer**: user starts with 1,000 source tokens; after bridging 100, source balance 900, destination balance exactly 100, returned messageId equals the receiver's `lastMessageId`, source supply 900 + destination supply 100 = 1,000 conserved, nothing stranded in router or sender.
- **Two transfers** (100 then 50) get distinct messageIds and both arrive: 850 remain, 150 arrived.
- **Fees**: the quote equals the charge; attaching 0.05 against a 0.01 fee refunds exactly 0.04. Attaching less than the fee reverts.
- **Allowlists**: sending to a non-allowlisted destination reverts before any token moves; a delivery from a non-allowlisted source chain or sender contract is rejected and the whole sending transaction rolls back — no burn, no fee taken.
- **Router-only delivery**: a forged `ccipReceive` from any other account reverts and mints nothing, even with a perfectly formed message. This check is what makes mint-on-arrival safe.
- Zero amount and zero receiver revert.

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/20-*/test/*" -vvv
```

Expected result: **9 tests passed**. (The selectors 111 and 222 in the tests are local stand-ins; live selectors come from the Chainlink documentation as described next.)

## Deploy to testnets

1. **Pick two CCIP-supported testnets** (for example Ethereum Sepolia and one other) from the Chainlink CCIP documentation at docs.chain.link/ccip — the "Supported Networks" / CCIP Directory pages list, per network, the **router address** and **chain selector**. Copy both values for both chains from there; they are network configuration, not constants to guess.
2. **Fund the deployer** with each testnet's native token from a faucet — Chainlink's faucet hub at faucets.chain.link links the official faucets — since deployment gas and the CCIP fee are paid in native token.
3. **Deploy the sender side** on the source chain:

   ```bash
   CCIP_ROUTER_ADDRESS=<source chain router from Chainlink docs> \
   CCIP_DESTINATION_CHAIN_SELECTOR=<destination selector from Chainlink docs> \
   forge script assignments/20-chainlink-ccip-bridge/script/DeployCcipSender.s.sol \
       --rpc-url $SOURCE_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
   ```

4. **Deploy the receiver side** on the destination chain, passing the sender address from step 3 so it can be allowlisted:

   ```bash
   CCIP_ROUTER_ADDRESS=<destination chain router from Chainlink docs> \
   CCIP_SOURCE_CHAIN_SELECTOR=<source selector from Chainlink docs> \
   CCIP_SOURCE_SENDER_ADDRESS=<CcipTokenSender address from step 3> \
   forge script assignments/20-chainlink-ccip-bridge/script/DeployCcipReceiver.s.sol \
       --rpc-url $DESTINATION_RPC_URL --broadcast --account $DEPLOYER_ACCOUNT
   ```

5. **Token pool note** — on live CCIP, tokens move through token pools registered for the token on each chain (burn-and-mint or lock-and-release), and the router interacts with the pool rather than minting directly. This assignment's receiver holds the minter role itself, which is the same trust position a burn-and-mint pool occupies; registering a production token with CCIP means deploying Chainlink's pool contracts and configuring them through the token admin registry, as covered in the CCIP documentation's token-registration guides.
6. **Bridge and track**:

   ```bash
   # Quote the fee, approve, then send with the fee attached
   cast call $SENDER "getFee(uint64,address,uint256)(uint256)" $DEST_SELECTOR $RECEIVER 100000000000000000000 --rpc-url $SOURCE_RPC_URL
   cast send $SOURCE_TOKEN "approve(address,uint256)" $SENDER 100000000000000000000 --rpc-url $SOURCE_RPC_URL --account $MY_ACCOUNT
   cast send $SENDER "sendTokens(uint64,address,uint256)" $DEST_SELECTOR $RECEIVER 100000000000000000000 \
       --value <fee from the quote> --rpc-url $SOURCE_RPC_URL --account $MY_ACCOUNT
   # Take the messageId from the TokensSent event, follow it on the CCIP
   # explorer, then read the arrival on the destination chain:
   cast call $RECEIVER "lastMessageId()(bytes32)" --rpc-url $DESTINATION_RPC_URL
   cast call $DEST_TOKEN "balanceOf(address)(uint256)" $MY_ADDRESS --rpc-url $DESTINATION_RPC_URL
   ```

## Screenshot — proof it works

Real `forge test` run for this assignment — 9 passed, 0 failed:

![Assignment 20 test results](screenshots/20-chainlink-ccip-bridge-tests.svg)

## Key concepts learned

- CCIP's division of labour: routers as entry/exit points, token pools for token mechanics, the oracle network plus risk-management layer for cross-chain attestation.
- Chain selectors versus chain ids, and sourcing network configuration from the official CCIP directory.
- Message design: receiver and sender as ABI-encoded bytes, application payload in `data`, fee-token selection (zero address = native token).
- Receiver-side defence in depth: router-only delivery, source-chain and sender allowlists, and once-only message processing.
- The messageId as the end-to-end tracking handle from source transaction to explorer to destination balance.
