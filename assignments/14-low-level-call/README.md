# Assignment 14 — Low-Level Call

## Objective

Understand Solidity's low-level `address.call`: how contract A calls a
function on contract B by encoding the call data manually, how the success
flag and return data come back, how ETH is forwarded with a call, and what
happens when the target reverts.

## What was built

Two contracts:

- **`CallTarget` (contract B)** — the contract being called. It stores a
  `value` and the `lastCaller` it saw as `msg.sender`, returns the stored
  value from `setValue(uint256)`, has a payable twin `setValuePayable`, a
  function `alwaysReverts` that reverts with a custom error, and a
  `receive()` that accepts plain ETH.
- **`CallCaller` (contract A)** — the caller. It never uses an interface;
  every interaction is a low-level `target.call(...)`. It records
  `lastSuccess`, `lastReturnedValue` and `lastTarget`, and emits
  `CallExecuted(target, success, returnData)` after each call.

`CallCaller` exposes both failure-handling styles:

| Function | Behaviour on target revert |
| --- | --- |
| `callSetValue(target, newValue)` | Records `success == false`, keeps running |
| `callSetValueOrRevert(target, newValue)` | Bubbles the target's revert data up |
| `callAlwaysReverts(target, attemptedValue)` | Returns `success == false` plus raw revert data |
| `callAlwaysRevertsOrRevert(target, attemptedValue)` | Reverts with B's exact custom error |
| `callWithValue(target, newValue)` | Forwards `msg.value` ETH together with the call |
| `sendEther(target)` | Sends plain ETH with empty data, triggering `receive()` |

## How it works, step by step

1. **Encode the call data by hand.** `abi.encodeWithSignature("setValue(uint256)", newValue)`
   produces the 4-byte function selector followed by the ABI-encoded
   argument — exactly the bytes the compiler would build for an interface
   call, written out explicitly.
2. **Make the call.** `(bool success, bytes memory returnData) = target.call(payload);`
   The target's code runs against the **target's storage**, and inside the
   target `msg.sender` is **contract A**, not the end user.
3. **Check the success flag.** Unlike an interface call, `call` does not
   revert when the target reverts. It returns `success == false` and puts
   the encoded revert reason in `returnData`. Forgetting this check is a
   classic Solidity bug: a failed call silently looks successful.
4. **Decode the return data.** On success, `abi.decode(returnData, (uint256))`
   recovers the value B returned. The code only decodes when
   `success && returnData.length >= 32`, because decoding revert data as a
   number would produce a meaningless result.
5. **Handle failure your way.** Either record the flag and continue, or
   bubble the revert up byte-for-byte with a small assembly `revert(...)`
   so the user sees B's original custom error — this is what interface
   calls do automatically.
6. **Forward ETH.** `target.call{value: msg.value}(payload)` moves ETH and
   call data together. The target function must be `payable`; sending ETH
   to a non-payable function makes the call fail with `success == false`.
   With empty data (`""`) the target's `receive()` runs instead.

### `call` vs a direct interface call

| Aspect | Interface call `ITarget(t).setValue(x)` | Low-level `t.call(payload)` |
| --- | --- | --- |
| Call data | Built by the compiler | Encoded manually with `abi.encodeWithSignature` |
| Target reverts | Whole call reverts, reason bubbled automatically | Returns `success == false`; caller decides |
| Return value | Decoded by the compiler | Raw `bytes`; decoded manually with `abi.decode` |
| Target needs known interface | Yes, at compile time | No — any address, any function signature |
| Risk | Low | Forgetting to check `success` hides failures |

The low-level form is what proxies, multicall contracts and generic
executors are built on, because they must call functions they do not know
at compile time.

## Files

```
14-low-level-call/
├── src/
│   ├── CallTarget.sol          # Contract B: value, lastCaller, reverting fn, receive()
│   └── CallCaller.sol          # Contract A: low-level call variants
├── test/
│   └── LowLevelCall.t.sol      # 9 tests
└── script/
    └── DeployLowLevelCall.s.sol
```

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/14-*/test/*" -vvv
```

The tests prove: A's call updates B's `value` and B records A (not the user)
as `lastCaller`; the returned data is decoded correctly and `lastSuccess`
is `true`; `CallExecuted` is emitted; calling the reverting function
returns `success == false` with B's encoded custom error in the
non-bubbling variant and reverts with that exact error in the bubbling
variant; forwarding 1 ETH with `callWithValue` moves the balance to B while
storing the value; plain ETH triggers `receive()`; repeated calls overwrite
state as expected.

## Deploy and use it

Set your own RPC endpoint and key in the environment (never commit a real
key), then deploy both contracts:

```bash
export RPC_URL=<your-rpc-url>
export PRIVATE_KEY=<your-private-key>

forge script assignments/14-low-level-call/script/DeployLowLevelCall.s.sol \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
```

Then drive it with `cast`, using the deployed addresses printed by the
script:

```bash
export TARGET=<CallTarget address>
export CALLER=<CallCaller address>

# A calls B.setValue(42) through a low-level call
cast send $CALLER "callSetValue(address,uint256)" $TARGET 42 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY

# Read B's state: value is 42 and lastCaller is the CallCaller address
cast call $TARGET "value()(uint256)" --rpc-url $RPC_URL
cast call $TARGET "lastCaller()(address)" --rpc-url $RPC_URL

# Forward 0.1 ETH together with a value update
cast send $CALLER "callWithValue(address,uint256)" $TARGET 7 \
    --value 0.1ether --rpc-url $RPC_URL --private-key $PRIVATE_KEY

# The bubbling variant reverts with B's custom error
cast send $CALLER "callAlwaysRevertsOrRevert(address,uint256)" $TARGET 55 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

## Key concepts learned

- Encoding call data manually with `abi.encodeWithSignature` (selector + arguments).
- `call` returns `(success, returnData)` instead of reverting — checking `success` is the caller's job.
- Return data is raw bytes; `abi.decode` recovers typed values, and revert data must never be decoded as a return value.
- Bubbling revert data up unchanged with assembly `revert`.
- With `call`, the target's storage changes and the target sees the calling contract as `msg.sender`.
- Forwarding ETH with `call{value: ...}`, payable target functions, and `receive()` for plain transfers.
- Why `call` is the recommended way for a contract to send ETH (it forwards all remaining gas, unlike `transfer`/`send`).

## Screenshot — proof it works

Real `forge test` run for this assignment — 9 passed, 0 failed:

![Assignment 14 test results](screenshots/14-low-level-call-tests.svg)

## Expected result

All 9 tests pass. Contract A reliably updates contract B's storage through
raw low-level calls, decodes B's return value, reports `success == false`
when B reverts (or re-throws B's exact error in the strict variant), and
forwards ETH to B in the same call.
