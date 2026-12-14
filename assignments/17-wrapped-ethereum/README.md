# Assignment 17 — Wrapped Ethereum (WETH)

## Objective

Build Wrapped Ether: an ERC-20 token backed 1:1 by ETH held in the
contract, modelled on the canonical WETH9 contract — deposit ETH to mint
WETH, burn WETH to withdraw the same amount of ETH.

## Why WETH exists

ETH is Ethereum's native currency and predates the ERC-20 standard, so it
does not implement the ERC-20 interface (`transfer`, `approve`,
`balanceOf`, …) that DeFi protocols are built around. A decentralised
exchange wants to treat both sides of a trading pair identically; it cannot
do that if one side is raw ETH and the other is an ERC-20 token. WETH fixes
this by custody: send ETH in, receive an equal amount of ERC-20 WETH; burn
WETH, receive the ETH back. The rate is always exactly 1:1 because the
contract holds one wei of ETH for every wei of WETH in circulation — which
is why WETH appears in trading pairs, lending markets and everywhere else
ETH needs to behave like a token.

## What was built

`WrappedEther` (`src/WrappedEther.sol`), a complete WETH9-style ERC-20:

- **Metadata:** name `Wrapped Ether`, symbol `WETH`, 18 decimals (matching
  ETH's wei denomination, so 1 ETH wraps into exactly 1.0 WETH).
- **`deposit()`** (payable) — mints WETH equal to the ETH sent, emitting
  `Deposit` and the ERC-20 mint `Transfer` from the zero address.
- **`receive()`** — plain ETH transfers wrap automatically, as in WETH9.
- **`withdraw(wad)`** — burns `wad` WETH and returns the same amount of
  ETH, emitting `Withdrawal` and the burn `Transfer` to the zero address.
  It follows checks-effects-interactions: the balance is reduced **before**
  the ETH is sent with `call`, so a recipient that tries to re-enter
  `withdraw` finds its balance already updated and cannot withdraw twice.
  If the ETH payout fails, the whole withdrawal reverts and the burn is
  undone.
- **`totalSupply()`** — returns the contract's ETH balance, exactly as in
  WETH9: supply and backing are the same number by construction.
- **Full ERC-20 surface:** `balanceOf`, `allowance`, `transfer`,
  `approve`, `transferFrom`, with `Transfer`/`Approval` events. A
  `type(uint256).max` allowance is treated as unlimited and never
  decremented, matching ERC-20 convention. Transfers to the zero address
  and over-balance / over-allowance moves revert with descriptive custom
  errors (`InsufficientBalance`, `InsufficientAllowance`,
  `TransferToZeroAddress`).

## How it works, step by step

1. **Wrap.** Alice calls `deposit()` with 2 ETH (or simply sends 2 ETH to
   the contract). Her WETH balance increases by 2×10¹⁸ base units and the
   contract's ETH balance grows by 2 ETH. `totalSupply()` now reports
   2 ETH worth of WETH.
2. **Use it as a token.** Alice can `transfer` WETH to Bob, or `approve` a
   protocol to `transferFrom` her account — the standard ERC-20 flows that
   raw ETH cannot participate in. The backing ETH does not move; only the
   ledger of who may claim it changes.
3. **Unwrap.** Whoever holds WETH calls `withdraw(wad)`: their balance is
   burned first, then the contract sends the same amount of ETH back with
   `call` (forwarding all gas, so contract wallets can unwrap too).
4. **Invariant.** After every operation, `totalSupply() == address(this).balance`
   and the sum of all WETH balances equals that figure. The tests assert
   this across deposits, withdrawals and transfers between users.

## Files

```
17-wrapped-ethereum/
├── src/
│   └── WrappedEther.sol            # WETH9-style ERC-20 backed 1:1 by ETH
├── test/
│   └── WrappedEther.t.sol          # 10 tests
└── script/
    └── DeployWrappedEther.s.sol
```

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/17-*/test/*" -vvv
```

The tests prove: the token reports name `Wrapped Ether`, symbol `WETH` and
18 decimals; depositing 2 ETH mints exactly 2 WETH backed by 2 ETH in the
contract; a plain ETH transfer wraps via `receive()`; unwrapping 0.5 WETH
burns it and returns 0.5 ETH with exact balances everywhere; withdrawing
more than the balance reverts and leaves state untouched; WETH transfers
between wallets without affecting supply or backing; a recipient can unwrap
WETH received from someone else; `approve` + `transferFrom` spends the
allowance down correctly and over-allowance spends revert; and across many
operations `totalSupply` always equals the ETH held.

## Deploy and use it

Set your own RPC endpoint and key in the environment (never commit a real
key), then deploy — WETH needs no constructor arguments or initial funding:

```bash
export RPC_URL=<your-rpc-url>
export PRIVATE_KEY=<your-private-key>

forge script assignments/17-wrapped-ethereum/script/DeployWrappedEther.s.sol \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
```

Then wrap, transfer and unwrap with `cast`, using the deployed address
printed by the script:

```bash
export WETH=<WrappedEther address>

# Wrap 1 ETH into 1 WETH
cast send $WETH "deposit()" --value 1ether \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY

# …or wrap with a plain ETH transfer (receive() handles it)
cast send $WETH --value 0.5ether --rpc-url $RPC_URL --private-key $PRIVATE_KEY

# Check balances and supply (amounts are in wei-units)
cast call $WETH "balanceOf(address)(uint256)" <your-address> --rpc-url $RPC_URL
cast call $WETH "totalSupply()(uint256)" --rpc-url $RPC_URL

# Transfer 0.25 WETH to another wallet
cast send $WETH "transfer(address,uint256)" <recipient> 250000000000000000 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY

# Unwrap 0.5 WETH back into ETH
cast send $WETH "withdraw(uint256)" 500000000000000000 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

## Key concepts learned

- Why ETH needs wrapping: it predates ERC-20, and DeFi protocols need a uniform token interface.
- The 1:1 custody model: mint on deposit, burn on withdraw, `totalSupply` defined by the ETH held.
- `receive()` as an automatic deposit path for plain transfers.
- Checks-effects-interactions in `withdraw` to prevent re-entrant double-withdrawals, and sending ETH with `call` instead of `transfer`.
- A complete ERC-20 implementation: balances, allowances, unlimited approvals, mint/burn `Transfer` events, and descriptive custom errors.

## Screenshot — proof it works

Real `forge test` run for this assignment — 10 passed, 0 failed:

![Assignment 17 test results](screenshots/17-wrapped-ethereum-tests.svg)

## Expected result

All 10 tests pass. Depositing ETH mints an equal amount of WETH, plain
transfers wrap automatically, withdrawing burns WETH and returns the exact
ETH, WETH moves freely between wallets through the ERC-20 interface, and
total supply always equals the ETH held by the contract.
