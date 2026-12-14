# Assignment 10 — Multisignature Wallet

## Objective

Build a 2-of-3 multisignature wallet: three owners share control of the
funds, and a transaction executes only after at least two distinct owners
confirm it. This removes the single-key risk of an ordinary wallet — one
stolen key cannot move the funds, and one lost key does not lock them.

## What was built

`MultiSigWallet` with exactly three owners and a threshold of 2, enforced in
the constructor (distinct, non-zero addresses). The full lifecycle is
implemented:

- `submitTransaction(to, value, data)` — an owner proposes a payment or a
  contract call and receives its transaction index.
- `confirmTransaction(index)` — each owner confirms at most once; the
  `isConfirmed` mapping is what guarantees the two confirmations always come
  from two different people.
- `revokeConfirmation(index)` — an owner withdraws their confirmation,
  which can drop a transaction back below the threshold.
- `executeTransaction(index)` — requires at least 2 confirmations, marks the
  transaction executed **before** the external call so it can only ever run
  once, even if the recipient calls back into the wallet.
- `receive()` — anyone can fund the wallet with a plain ETH transfer.
- Getters for owners, threshold, transaction count, full transaction record,
  confirmation count, and per-owner confirmation status, plus events for
  deposit, submit, confirm, revoke, and execute.

12 Foundry tests cover funding, submission, the threshold rule,
double-confirmation and double-execution protection, revocation, and
owner-only access.

## How it works, step by step

1. **Fund the wallet.** Anyone sends ETH to the wallet address; `receive()`
   accepts it and emits `Deposit`. Funding needs no approval — only spending
   does.
2. **Submit.** Owner 1 proposes, for example, "pay 1 ETH to the supplier" by
   calling `submitTransaction(supplier, 1 ether, "")`. The transaction is
   stored with zero confirmations and its index is returned. Submitting does
   not count as confirming: approval is always an explicit step.
3. **Confirm.** Owner 1 and owner 2 each call `confirmTransaction(index)`.
   The count reaches 2, the threshold. A second confirmation from the same
   owner reverts, so one person can never satisfy the threshold alone.
4. **(Optional) Revoke.** If owner 2 spots a mistake, they call
   `revokeConfirmation(index)`; the count falls to 1 and execution is
   blocked again until another owner confirms.
5. **Execute.** Any owner calls `executeTransaction(index)`. The contract
   checks the threshold, flags the transaction executed, then makes the call
   carrying the ETH and calldata. The recipient is paid exactly once; a
   second execution attempt reverts.

Because `data` is arbitrary calldata, the same flow can operate any contract
the wallet owns — transferring ERC-20 tokens, voting in a DAO, or upgrading a
proxy — with two owners approving every action.

## Files

| File | Purpose |
| --- | --- |
| `src/MultiSigWallet.sol` | The 2-of-3 wallet: submit, confirm, revoke, execute |
| `test/MultiSigWallet.t.sol` | 12 tests for threshold, revocation, and access rules |
| `script/DeployMultiSigWallet.s.sol` | Deployment with owners read from environment variables |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/10-*/test/*" -vvv
```

Expected result: **12 tests passed, 0 failed.** The key moments: execution
with one approval reverts, the same owner confirming twice reverts, the
second distinct approval lets the payment through, executing again reverts,
and revoking drops the transaction back below the threshold.

## Deploy and use

Set the three owner addresses in the environment and deploy:

```bash
export SEPOLIA_RPC_URL="<your testnet RPC URL>"
export PRIVATE_KEY="<deployer key, kept in your shell/.env only>"
export OWNER_1="<first owner address>"
export OWNER_2="<second owner address>"
export OWNER_3="<third owner address>"

forge script assignments/10-multisignature-wallet/script/DeployMultiSigWallet.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

Then operate the wallet with `cast` (each owner uses their own key for their
own step):

```bash
# Fund the wallet with 1 ETH.
cast send "$WALLET_ADDRESS" --value 1ether \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY"

# Owner 1 proposes paying 0.1 ETH to a recipient; note the returned index.
cast send "$WALLET_ADDRESS" "submitTransaction(address,uint256,bytes)" \
  "$RECIPIENT_ADDRESS" 100000000000000000 0x \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$OWNER_1_KEY"

# Owners 1 and 2 confirm transaction 0.
cast send "$WALLET_ADDRESS" "confirmTransaction(uint256)" 0 \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$OWNER_1_KEY"
cast send "$WALLET_ADDRESS" "confirmTransaction(uint256)" 0 \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$OWNER_2_KEY"

# Check the confirmation count, then execute.
cast call "$WALLET_ADDRESS" "getConfirmationCount(uint256)(uint256)" 0 \
  --rpc-url "$SEPOLIA_RPC_URL"
cast send "$WALLET_ADDRESS" "executeTransaction(uint256)" 0 \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$OWNER_1_KEY"
```

## Screenshot — proof it works

Real `forge test` run for this assignment — 12 passed, 0 failed:

![Assignment 10 test results](screenshots/10-multisignature-wallet-tests.svg)

## Key concepts learned

- **Threshold security:** m-of-n approval spreads trust across people and
  keys instead of concentrating it in one private key.
- **Distinctness enforcement:** rejecting duplicate owners at deployment and
  keying confirmations by address keeps "2 confirmations" meaning "2
  different owners".
- **Checks-effects-interactions:** marking a transaction executed before the
  external call prevents reentrant double-execution.
- **Arbitrary calldata execution:** a wallet that can call any contract with
  any data can own and operate anything on-chain.
- **Revocation as a safety valve:** approvals stay retractable until the
  moment of execution.
