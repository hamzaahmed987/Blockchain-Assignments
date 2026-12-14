# Assignment 03 — Fund Me

## Objective

Build a crowdfunding contract that accepts ETH contributions above a
minimum amount, records who funded how much, and lets only the owner
withdraw the collected balance.

## What was built

`FundMe` provides:

- `fund()` — payable; accepts contributions of at least
  `MINIMUM_CONTRIBUTION` (0.01 ETH), records the amount per funder in a
  mapping, and tracks each funder once in an array.
- `receive()` / `fallback()` — plain ETH transfers and calls with unknown
  calldata are routed into `fund()`, so sending ETH straight to the contract
  address works and gets the same checks and bookkeeping.
- `withdraw()` — owner-only; resets every funder record, then sends the
  entire balance to the owner.
- `Funded` / `Withdrawn` events and custom errors
  (`FundMe__BelowMinimumContribution`, `FundMe__NotOwner`,
  `FundMe__WithdrawFailed`) that carry the values involved, which is cheaper
  and more informative than revert strings.
- Getters: `getAddressToAmountFunded(address)`, `getFunder(index)`,
  `getFundersCount()`, and `getOwner()`.

## How it works, step by step

1. **Deployment** — the constructor records `msg.sender` as the owner in an
   `immutable` variable: set once, then read cheaply from bytecode.
2. **Funding** — a contributor calls `fund()` with ETH attached
   (`msg.value`). Below 0.01 ETH the call reverts with the sent and minimum
   amounts. Otherwise the mapping total for that address increases; the
   address is pushed to the funders array only on its first contribution of
   the round, so repeat funders never appear twice. A `Funded` event is
   emitted.
3. **Why both a mapping and an array** — the mapping answers "how much did
   this address fund?" in one lookup, but mappings cannot be iterated. The
   array remembers every funder so withdrawal can find and reset each
   record.
4. **Withdrawing** — only the owner passes the access check. The contract
   follows checks-effects-interactions: check the caller, reset all records
   and clear the array, then send the balance with `call` (which forwards
   all remaining gas and reports success, unlike the fixed-stipend
   `transfer`). Resetting before sending means a re-entrant call during the
   transfer finds empty records and a zero balance. A `Withdrawn` event
   closes the round, and funding can start again immediately.

## Files

- `src/FundMe.sol` — the contract.
- `test/FundMe.t.sol` — 14 tests: owner recorded, funding records and event,
  below-minimum and zero-value reverts, exact-minimum success, repeat
  funding without duplicates, multiple funders, non-owner withdrawal revert,
  owner withdrawal of the full balance with records reset, funding again
  after withdrawal, plain transfer via `receive`, unknown-calldata transfer
  via `fallback`, and a below-minimum plain transfer reverting.
- `script/DeployFundMe.s.sol` — deployment script; the broadcasting account
  becomes the owner.

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/03-*/test/*" -vvv
```

## Deploy and use it

Start a local chain in one terminal:

```bash
anvil
```

Deploy (use one of the funded test keys Anvil prints for local work; for a
public network keep the key in an environment variable or hardware wallet,
never in code):

```bash
export RPC_URL=http://127.0.0.1:8545
export PRIVATE_KEY=<anvil-test-account-key>

forge script assignments/03-fund-me/script/DeployFundMe.s.sol \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

Fund it, inspect the records, and withdraw as the owner:

```bash
export CONTRACT=<deployed-address>

# Contribute 0.1 ETH (minimum is 0.01 ETH)
cast send "$CONTRACT" "fund()" --value 0.1ether \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY"

# A plain transfer works too, through receive()
cast send "$CONTRACT" --value 0.05ether \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY"

# Read the records back (free calls)
cast call "$CONTRACT" "getOwner()(address)" --rpc-url "$RPC_URL"
cast call "$CONTRACT" "getFundersCount()(uint256)" --rpc-url "$RPC_URL"
cast balance "$CONTRACT" --rpc-url "$RPC_URL"

# Withdraw the full balance (owner account only)
cast send "$CONTRACT" "withdraw()" \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY"
```

## Key concepts learned

- `payable` functions and `msg.value`: how contracts receive ETH.
- Mappings for per-address records plus an array for iteration and cleanup.
- Access control with an immutable owner and a custom error.
- Checks-effects-interactions ordering and why `call` is the right way to
  send ETH.
- `receive()` vs `fallback()`: where plain and unmatched transfers land.
- Custom errors with parameters: cheaper than strings, richer for debugging.

## Screenshot — proof it works

Real `forge test` run for this assignment — 14 passed, 0 failed:

![Assignment 03 test results](screenshots/03-fund-me-tests.svg)

## Expected result

All 14 tests pass. Funding 0.1 ETH records that amount against the funder
and emits `Funded`; funding below 0.01 ETH reverts; a non-owner withdrawal
reverts with `FundMe__NotOwner`; the owner's withdrawal moves the entire
contract balance to the owner, zeroes every funder record, and emits
`Withdrawn`.
