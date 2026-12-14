# Assignment 02 — Solidity Programming: SimpleStorage

## Objective

Write a first Solidity smart contract that stores a value on-chain, updates
it through a transaction, reads it back for free, and announces every change
with an event.

## What was built

`SimpleStorage` holds one `uint256` in persistent contract storage:

- The constructor sets the initial value at deployment.
- `setValue(uint256)` replaces the value and emits
  `ValueChanged(oldValue, newValue, updatedBy)`.
- `getValue()` returns the current value and is marked `view`, so it is
  answered by a local call with no transaction and no gas.

## How it works, step by step

1. **Deployment** — the deploy transaction runs the constructor once with an
   initial value (42 by default in the script). The value is written into
   the contract's storage, which every node replicates.
2. **Reading state (a call)** — `getValue()` is `view`: it only reads
   storage. A node answers it locally via `eth_call`. No signature, no gas,
   no block, and state cannot change. This is how frontends display data.
3. **Writing state (a transaction)** — `setValue(100)` changes storage, so
   it must be a signed transaction. It pays gas for the storage write, is
   included in a block, and only then is the new value final. Every node
   re-executes it and arrives at the same state.
4. **Events** — the update emits `ValueChanged` into the transaction
   receipt's logs. Contracts cannot read logs, but off-chain apps can
   subscribe to them and update a UI the moment a value changes, instead of
   polling `getValue()`.

|                | Call (`getValue`)        | Transaction (`setValue`)     |
| -------------- | ------------------------ | ---------------------------- |
| Changes state  | Never                    | Yes                          |
| Needs signature| No                       | Yes                          |
| Costs gas      | No                       | Yes                          |
| Waits for block| No, instant local answer | Yes, until mined             |
| Result         | Return value             | Receipt with logs/events     |

## Files

- `src/SimpleStorage.sol` — the contract.
- `test/SimpleStorage.t.sol` — 7 tests: initial value, constructor argument,
  updates, repeated updates, the `ValueChanged` event, reads leaving state
  untouched, and updates from any account.
- `script/DeploySimpleStorage.s.sol` — deployment script; initial value from
  the `INITIAL_VALUE` environment variable (default 42).

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/02-*/test/*" -vvv
```

## Deploy and use it

Start a local chain in one terminal:

```bash
anvil
```

Deploy (Anvil prints funded test accounts and their keys on startup; use one
of those keys locally, and use an environment variable or a hardware wallet
for any public network — never paste a real key into a command or a file):

```bash
export RPC_URL=http://127.0.0.1:8545
export PRIVATE_KEY=<anvil-test-account-key>
export INITIAL_VALUE=42

forge script assignments/02-solidity-programming/script/DeploySimpleStorage.s.sol \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

Note the deployed contract address from the output, then interact with it:

```bash
export CONTRACT=<deployed-address>

# Read: a free local call, returns 42
cast call "$CONTRACT" "getValue()(uint256)" --rpc-url "$RPC_URL"

# Write: a signed transaction that pays gas and emits ValueChanged
cast send "$CONTRACT" "setValue(uint256)" 100 \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY"

# Read again: now returns 100
cast call "$CONTRACT" "getValue()(uint256)" --rpc-url "$RPC_URL"
```

## Key concepts learned

- Contract storage persists between transactions and is replicated by all
  nodes; writing it costs gas, reading it through a `view` function is free.
- The constructor runs once at deployment and initializes state.
- `msg.sender` identifies the caller of the current transaction.
- Events log what happened for off-chain consumers; indexed parameters make
  logs searchable.
- Calls vs transactions: reads are local and instant, writes are signed,
  mined, and paid for.

## Screenshot — proof it works

Real `forge test` run for this assignment — 7 passed, 0 failed:

![Assignment 02 test results](screenshots/02-solidity-programming-tests.svg)

## Remix IDE — proof

The same `SimpleStorage` contract in Remix IDE (Remix VM, solc 0.8.26):
written in the editor, compiled with no errors, deployed with initial
value 42, then `setValue(786)` and `getValue()` returning 786.

**1. Contract in the Remix editor**
![Remix editor](screenshots/remix-1-editor.svg)

**2. Compiled successfully — solc 0.8.26, no errors**
![Remix compiled](screenshots/remix-2-compiled.svg)

**3. Deployed on Remix VM with constructor value 42**
![Remix deployed](screenshots/remix-3-deployed.svg)

**4. `setValue(786)` then `getValue()` returns 786**
![Remix set and get value](screenshots/remix-4-set-get-value.svg)

## Expected result

All 7 tests pass. Deploying with `INITIAL_VALUE=42` and calling `getValue()`
returns 42; after `setValue(100)` the receipt contains a `ValueChanged`
event with old value 42, new value 100, and the sender's address, and
`getValue()` returns 100.
