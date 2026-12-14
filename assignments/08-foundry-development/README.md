# Assignment 8 — Foundry Development, Testing, and Deployment

## Objective

Learn the complete Foundry workflow end to end: write a contract, build it
with `forge build`, test it with `forge test` (including a call that must
revert), deploy it to a local Anvil node with `forge script`, read and write
its state with `cast`, and finally run the same deployment script against a
public testnet (Sepolia) with environment-variable credentials and Etherscan
verification.

## What was built

- **`FoundryCounter`** (`src/FoundryCounter.sol`) — a counter starting at 0
  with `number()`, `setNumber(uint256)`, `increment()`, and `decrement()`.
  Decrementing at zero reverts with the custom error `CounterAtZero`, and
  every change emits `NumberChanged(newValue)`. The contract is deliberately
  small so the focus stays on the tooling around it.
- **`FoundryCounterTest`** (`test/FoundryCounter.t.sol`) — 7 tests covering
  successful calls, event emission, a set/increment/decrement sequence, and
  the decrement-at-zero revert asserted with `vm.expectRevert`.
- **`DeployFoundryCounter`** (`script/DeployFoundryCounter.s.sol`) — a deploy
  script that creates the counter and sets it to 42, so the deployment can
  be verified immediately. It contains no network details and no keys; the
  RPC URL and signer come from the command line, so the identical file
  deploys to Anvil and to Sepolia.

## Files

| File | Purpose |
| --- | --- |
| `src/FoundryCounter.sol` | The counter contract |
| `test/FoundryCounter.t.sol` | Foundry test suite (7 tests) |
| `script/DeployFoundryCounter.s.sol` | Deployment script for Anvil and testnets |
| `README.md` | This walkthrough |

## Step-by-step walkthrough

Run every command from the repository root. First make sure Foundry is on
your `PATH`:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge --version
```

### 1. Build

```bash
forge build
```

Expected output: `Compiling … files with Solc 0.8.26`, then
`Compiler run successful`. Artifacts (ABI and bytecode JSON) land in `out/`.

### 2. Run the tests

Run this assignment's suite with full traces:

```bash
forge test --match-path "assignments/08-*/test/*" -vvv
```

Expected output: each test reported as `[PASS]` and the summary line
`7 passed; 0 failed; 0 skipped`, including
`test_DecrementAtZeroReverts` — the test that proves decrementing at zero
reverts with `CounterAtZero`.

Useful variations:

```bash
# Run a single test by name
forge test --match-test test_DecrementAtZeroReverts -vvv

# Run every assignment's tests in the repository
forge test

# Even more detail: full call traces for passing tests too
forge test --match-path "assignments/08-*/test/*" -vvvv
```

### 3. Start a local chain (Anvil)

In a **separate terminal** that stays open:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
anvil
```

Anvil prints 10 funded test accounts with their private keys and starts
listening on `http://127.0.0.1:8545` (chain ID 31337). The first account is:

- Address: `0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266`
- Private key: `0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80`

> This is **Anvil's well-known public test key**. Every Foundry installation
> prints the same key, it is funded only on your local node, and it must
> only ever be used for local development — never on a public network and
> never with real funds.

### 4. Deploy to Anvil

Back in the first terminal:

```bash
forge script assignments/08-foundry-development/script/DeployFoundryCounter.s.sol \
  --rpc-url http://127.0.0.1:8545 \
  --broadcast \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

Expected output includes:

```text
Script ran successfully.
== Return ==
counter: contract FoundryCounter 0x5FbDB2315678afecb367f032d93F642f64180aa3
...
ONCHAIN EXECUTION COMPLETE & SUCCESSFUL.
```

On a fresh Anvil node the counter deploys to
`0x5FbDB2315678afecb367f032d93F642f64180aa3` (the first contract from the
first account). Without `--broadcast`, Foundry only simulates the script;
with it, the deployment and the initial `setNumber(42)` are sent as real
transactions. Save the address for the next steps:

```bash
COUNTER=0x5FbDB2315678afecb367f032d93F642f64180aa3
```

(If your Anvil node already had transactions, copy the address the script
printed instead.)

### 5. Read state with `cast call`

`cast call` performs a read-only call — no transaction, no gas, no key:

```bash
cast call $COUNTER "number()(uint256)" --rpc-url http://127.0.0.1:8545
```

Expected output: `42` — the value the deploy script set.

### 6. Send a transaction with `cast send`

`cast send` signs and broadcasts a real transaction:

```bash
cast send $COUNTER "increment()" \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

Expected output: a transaction receipt containing `status 1 (success)`, the
`transactionHash`, and a `NumberChanged` log carrying the new value. Read
the counter again to confirm the write:

```bash
cast call $COUNTER "number()(uint256)" --rpc-url http://127.0.0.1:8545
# 43
```

Try the guard as well — set the counter to 0, then decrement and watch the
transaction revert with `CounterAtZero`:

```bash
cast send $COUNTER "setNumber(uint256)" 0 \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

cast send $COUNTER "decrement()" \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
# Error: ... execution reverted: custom error ... (CounterAtZero)
```

Stop Anvil with `Ctrl+C` in its terminal when finished.

### 7. Deploy the same script to Sepolia testnet

The script does not change — only the command-line flags do. You need a
Sepolia RPC URL (from a provider such as Alchemy or Infura), a wallet
funded with Sepolia test ETH from a faucet, and an Etherscan API key for
source verification. Keep all three in environment variables so no secret
ever lands in code or in the repository:

```bash
export SEPOLIA_RPC_URL="https://eth-sepolia.g.alchemy.com/v2/<your-api-key>"
export PRIVATE_KEY="<your-testnet-wallet-private-key>"
export ETHERSCAN_API_KEY="<your-etherscan-api-key>"

forge script assignments/08-foundry-development/script/DeployFoundryCounter.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" \
  --broadcast \
  --private-key "$PRIVATE_KEY" \
  --verify \
  --etherscan-api-key "$ETHERSCAN_API_KEY"
```

Expected output: `Script ran successfully`, the deployed `counter` address,
`ONCHAIN EXECUTION COMPLETE & SUCCESSFUL`, and a verification confirmation
from Etherscan. The contract then appears on
[sepolia.etherscan.io](https://sepolia.etherscan.io) with its source code
verified and readable, and `cast` works against it exactly as locally:

```bash
cast call <DEPLOYED_ADDRESS> "number()(uint256)" --rpc-url "$SEPOLIA_RPC_URL"
# 42
```

## Key concepts learned

- **`forge build`** compiles contracts and writes ABI/bytecode artifacts to
  `out/`.
- **`forge test`** discovers `test*` functions, runs `setUp()` before each
  one for isolation, and supports `--match-path`, `--match-test`, and
  verbosity flags (`-vvv`, `-vvvv`) for traces.
- **Expecting reverts:** `vm.expectRevert` turns "this call must fail, with
  exactly this error" into a passing test.
- **Anvil** is a local Ethereum node with pre-funded, well-known test
  accounts — the safe place to deploy first.
- **`forge script`** runs Solidity deployment scripts; `--broadcast` turns
  the simulation into signed on-chain transactions, and broadcast records
  are saved under `broadcast/`.
- **`cast call` vs `cast send`:** reads are free and unsigned; writes are
  signed transactions that cost gas and return a receipt.
- **Environment-variable credentials:** RPC URLs and keys belong in the
  shell environment, never in source code; the same script then deploys
  unchanged from local Anvil to a public testnet.
- **Etherscan verification:** `--verify` publishes the source code against
  the deployed bytecode so anyone can read and interact with the contract.

## Screenshot — proof it works

Real `forge test` run for this assignment — 7 passed, 0 failed:

![Assignment 08 test results](screenshots/08-foundry-development-tests.svg)

## Expected result

`forge build` compiles cleanly; all 7 tests pass, including the
decrement-at-zero revert; the script deploys the counter to Anvil and sets
it to 42; `cast call` reads 42; `cast send increment()` succeeds and the
next read shows 43; decrementing at zero reverts on-chain just as in the
test; and the identical script deploys and verifies the contract on Sepolia
using only environment-variable credentials.
