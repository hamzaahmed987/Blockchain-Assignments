# Assignment 04 — ERC-20 Token: HamzaToken

## Objective

Implement the ERC-20 fungible-token standard from scratch — metadata,
balances, transfers, and the approve/transferFrom allowance flow — with the
events, checks, and return values wallets and other contracts expect.

## What was built

`HamzaToken` (name "Hamza Token", symbol "HAMZA", 18 decimals) implements
the full ERC-20 interface with no external libraries:

- `totalSupply`, `balanceOf(address)`, `allowance(owner, spender)` —
  public state variables whose generated getters match the standard.
- `transfer(to, amount)` — moves the caller's own tokens.
- `approve(spender, amount)` — authorizes a spender to move up to `amount`
  of the caller's tokens.
- `transferFrom(from, to, amount)` — a spender moves tokens on an owner's
  behalf, consuming allowance.
- `Transfer` and `Approval` events on every movement and approval.
- Custom errors for the zero address, insufficient balance, and
  insufficient allowance, each carrying the values involved.
- The constructor mints the entire initial supply to the deployer (a
  `Transfer` from the zero address). Supply is fixed afterwards: there is
  no mint or burn function.

Amounts are integers in the smallest unit. With 18 decimals, 1 HAMZA is
`10^18` units — the same relationship as 1 ether to wei, so `100 ether` in
Solidity code reads naturally as 100 HAMZA. Decimals only affect display;
all arithmetic is on whole units.

## How it works, step by step

### Direct transfer

1. Alice calls `transfer(bob, 100 ether)`.
2. The contract rejects the zero address, checks Alice's balance covers the
   amount, subtracts from Alice, adds to Bob, and emits
   `Transfer(alice, bob, 100 ether)`.

### The approve / transferFrom flow

Contracts cannot pull tokens out of a wallet uninvited — only the owner can
move them, or someone the owner has authorized. That authorization is the
allowance flow, used by exchanges, marketplaces, and staking contracts:

1. **Approve** — the owner calls `approve(spender, 100 ether)`. The contract
   stores `allowance[owner][spender] = 100 ether` (replacing any previous
   allowance) and emits `Approval`. No tokens move yet.
2. **Spend** — the spender calls `transferFrom(owner, recipient, 40 ether)`.
   The contract checks the allowance covers 40, decreases it to 60, then
   moves the tokens and emits `Transfer`.
3. **Limits hold** — any spend above the remaining allowance reverts with
   `HamzaToken__InsufficientAllowance`, so a spender can never move more in
   total than it was approved for. Approving `type(uint256).max` is treated
   as an infinite allowance and is not decreased, a common convention for
   trusted contracts.
4. **Revoke** — the owner calls `approve(spender, 0)` at any time to cancel
   whatever allowance remains.

## Files

- `src/HamzaToken.sol` — the token contract.
- `test/HamzaToken.t.sol` — 15 tests: metadata, initial supply minted to the
  deployer, mint event, transfer between wallets, onward transfer,
  above-balance revert, zero-address transfer revert, approve setting
  allowance with event, zero-address approve revert, transferFrom spending
  a limited amount with the allowance decreasing, above-allowance revert,
  no-approval revert, zero-address transferFrom revert, approve replacing a
  previous allowance, and infinite allowance staying intact.
- `script/DeployHamzaToken.s.sol` — deployment script; initial supply from
  the `INITIAL_SUPPLY` environment variable in smallest units (default
  1,000,000 HAMZA), minted to the broadcasting account.

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/04-*/test/*" -vvv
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
# 1,000,000 HAMZA in smallest units (the default when unset)
export INITIAL_SUPPLY=1000000000000000000000000

forge script assignments/04-erc20-token/script/DeployHamzaToken.s.sol \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

Interact with the token:

```bash
export TOKEN=<deployed-address>
export OWNER=<deployer-address>
export ALICE=<second-account-address>

# Read metadata and balances (free calls)
cast call "$TOKEN" "name()(string)" --rpc-url "$RPC_URL"
cast call "$TOKEN" "symbol()(string)" --rpc-url "$RPC_URL"
cast call "$TOKEN" "totalSupply()(uint256)" --rpc-url "$RPC_URL"
cast call "$TOKEN" "balanceOf(address)(uint256)" "$OWNER" --rpc-url "$RPC_URL"

# Transfer 100 HAMZA (100 * 10^18 units) to Alice
cast send "$TOKEN" "transfer(address,uint256)" "$ALICE" 100000000000000000000 \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY"

# Approve Alice to spend up to 50 HAMZA of the owner's tokens
cast send "$TOKEN" "approve(address,uint256)" "$ALICE" 50000000000000000000 \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY"

# Check the remaining allowance
cast call "$TOKEN" "allowance(address,address)(uint256)" "$OWNER" "$ALICE" \
  --rpc-url "$RPC_URL"

# Alice spends 20 HAMZA of that allowance, sending it to herself
# (signed with Alice's key; allowance drops from 50 to 30 HAMZA)
cast send "$TOKEN" "transferFrom(address,address,uint256)" \
  "$OWNER" "$ALICE" 20000000000000000000 \
  --rpc-url "$RPC_URL" --private-key <alice-test-account-key>
```

## Key concepts learned

- ERC-20 is an interface standard: exact function signatures, events, and
  `bool` return values are what make a token work with every wallet and
  contract.
- Balances and allowances are mappings; public mappings generate the
  standard getters for free.
- Approve/transferFrom separates authorization from movement, letting
  contracts pull exactly the amount a user approved — and no more.
- Zero-address, balance, and allowance checks with descriptive custom
  errors; Solidity 0.8 checked arithmetic guards against overflow.
- Fixed supply minted in the constructor, with the mint recorded as a
  `Transfer` from the zero address.

## Screenshot — proof it works

Real `forge test` run for this assignment — 15 passed, 0 failed:

![Assignment 04 test results](screenshots/04-erc20-token-tests.svg)

## Expected result

All 15 tests pass. The deployer starts with the full 1,000,000 HAMZA supply;
transfers move balances exactly and emit `Transfer`; approving 100 and
spending 40 through `transferFrom` leaves an allowance of 60; spending above
the allowance or above the balance reverts, as does any transfer or approval
involving the zero address.
