# Assignment 15 — Delegatecall

## Objective

Understand `delegatecall`: contract A borrows contract B's code and runs it
against **A's own storage**, while `msg.sender` and `msg.value` from the
original call are preserved. This is the mechanism underneath every
upgradeable proxy.

## What was built

- **`DelegateLogic` (contract B, the logic)** — declares the storage layout
  `slot 0: uint256 value`, `slot 1: address lastSender`, and a
  `setValue(uint256)` function that writes both, recording `msg.sender`.
- **`DelegateCaller` (contract A, the caller)** — declares the **identical**
  layout (`value` in slot 0, `lastSender` in slot 1), then its own
  `logic` address in slot 2. Its `delegateSetValue(uint256)` function runs
  B's `setValue` code via `logic.delegatecall(...)`, checks the success
  flag, bubbles revert data if the call fails, and decodes the returned
  value.

The `logic` address sits in slot 2 on purpose: B's code only ever writes
slots 0 and 1, so it can never overwrite A's pointer to B.

## How it works, step by step

1. A user calls `A.delegateSetValue(42)`.
2. A encodes `setValue(uint256)` call data exactly as in Assignment 14 —
   only the opcode differs.
3. `logic.delegatecall(payload)` loads **B's bytecode** but executes it in
   **A's context**: `SSTORE` writes A's slots 0 and 1, `address(this)` is
   A, and `msg.sender` is still the **user** who called A.
4. Result: `A.value == 42`, `A.lastSender == user`, while `B.value` is
   still `0` and `B.lastSender` is still the zero address. B's storage was
   never touched — only its code was borrowed.
5. Contrast: calling `B.setValue(42)` directly changes B's storage (and
   `B.lastSender == user`), leaving A untouched. The tests assert both
   directions, including using both paths side by side.

### `call` vs `delegatecall`

| Aspect | `call` (Assignment 14) | `delegatecall` (this assignment) |
| --- | --- | --- |
| Code executed | B's bytecode | B's bytecode |
| Storage read/written | **B's** storage | **A's** storage |
| `address(this)` inside B's code | B | A |
| `msg.sender` inside B's code | A (the calling contract) | The original external caller (the user) |
| `msg.value` inside B's code | Whatever ETH A chose to forward | The value sent to A in the original call |
| ETH balance affected | ETH moves from A to B if `value` is set | No ETH moves; A's balance is the context |
| Typical use | Calling another contract's functions | Libraries and upgradeable proxies |

### The storage-layout rule

Delegatecalled code writes storage **by slot number**, not by variable
name. If A declared its variables in a different order than B — say
`lastSender` first and `value` second — B's `value = 42` would write 42
into A's `lastSender` slot and corrupt it. Therefore:

- A must mirror B's layout exactly for every slot B touches (same order,
  same types).
- A's own extra variables go **after** the mirrored ones.
- This same rule governs proxy upgrades: a new implementation may only
  append variables, never reorder or retype existing ones (Assignment 16).

## Files

```
15-delegatecall/
├── src/
│   ├── DelegateLogic.sol       # Contract B: logic + storage layout (slots 0-1)
│   └── DelegateCaller.sol      # Contract A: identical layout + logic address
├── test/
│   └── Delegatecall.t.sol      # 5 tests
└── script/
    └── DeployDelegatecall.s.sol
```

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/15-*/test/*" -vvv
```

The tests prove: after `user → A.delegateSetValue(42)`, `A.value == 42` and
`A.lastSender == user` (not A), while `B.value == 0` and
`B.lastSender == address(0)`; calling B directly changes B instead; both
paths keep separate state when used side by side; a second delegatecall
from another user overwrites A's state; and A's `logic` address in slot 2
survives delegatecalls.

## Deploy and use it

Set your own RPC endpoint and key in the environment (never commit a real
key), then deploy B followed by A (the script deploys in that order,
because A stores B's address in its constructor):

```bash
export RPC_URL=<your-rpc-url>
export PRIVATE_KEY=<your-private-key>

forge script assignments/15-delegatecall/script/DeployDelegatecall.s.sol \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
```

Then experiment with `cast`, using the deployed addresses printed by the
script:

```bash
export LOGIC=<DelegateLogic address>
export CALLER=<DelegateCaller address>

# Borrow B's code: writes A's storage, records YOU as lastSender
cast send $CALLER "delegateSetValue(uint256)" 42 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY

cast call $CALLER "value()(uint256)" --rpc-url $RPC_URL        # 42
cast call $CALLER "lastSender()(address)" --rpc-url $RPC_URL   # your address
cast call $LOGIC "value()(uint256)" --rpc-url $RPC_URL         # still 0
cast call $LOGIC "lastSender()(address)" --rpc-url $RPC_URL    # zero address

# Contrast: call B directly and watch B's storage change instead
cast send $LOGIC "setValue(uint256)" 7 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY
cast call $LOGIC "value()(uint256)" --rpc-url $RPC_URL         # 7
```

## Key concepts learned

- `delegatecall` runs another contract's code in the caller's context: caller's storage, caller's balance, original `msg.sender` and `msg.value`.
- The success-flag and return-data handling is identical to `call` and must still be checked.
- Storage layout is a slot-by-slot contract between the two contracts; mismatched layouts silently corrupt data.
- Extra caller variables must be appended after the mirrored layout.
- Delegatecall is the foundation of libraries and upgradeable proxies (used for real in Assignment 16).

## Screenshot — proof it works

Real `forge test` run for this assignment — 5 passed, 0 failed:

![Assignment 15 test results](screenshots/15-delegatecall-tests.svg)

## Expected result

All 5 tests pass. Calling `A.delegateSetValue(42)` sets `A.value` to 42 and
`A.lastSender` to the user's address, while B's storage remains completely
untouched — and calling B directly shows the opposite, proving the
difference between `call` and `delegatecall`.
