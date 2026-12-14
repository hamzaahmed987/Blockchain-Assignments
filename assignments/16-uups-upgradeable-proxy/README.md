# Assignment 16 — UUPS Upgradeable Proxy

## Objective

Build an upgradeable contract with the UUPS pattern (ERC-1822) on an
ERC-1967 proxy: deploy a V1 counter behind a proxy, use it, then upgrade
the **same proxy address** to V2 — preserving state, gaining new functions —
with the upgrade restricted to the owner.

## What was built

- **`UupsCounterV1`** (`src/CounterV1.sol`) — the V1 implementation. Storage:
  `owner` (slot 0), `value` (slot 1), `initialized` (slot 2).
  `initialize(owner, initialValue)` runs once in place of a constructor;
  `setValue` and `increment` are the V1 features; `version()` returns 1;
  `proxiableUUID()` returns the ERC-1967 implementation slot; and
  `upgradeToAndCall(newImplementation, data)` — restricted to the owner —
  performs the upgrade.
- **`UupsCounterV2`** (`src/CounterV2.sol`) — inherits V1, so the storage
  layout is identical by construction. It adds `decrement()` and `double()`
  and overrides `version()` to return 2.
- **`UupsCounterProxy`** (`src/CounterProxy.sol`) — a minimal ERC-1967
  proxy. Its constructor records the implementation and delegatecalls the
  encoded `initialize(...)` data, so the proxy is owned from the moment it
  exists. Its fallback delegatecalls every call to the current
  implementation; `receive()` accepts ETH; `implementation()` reads the
  current implementation address.

## How it works, step by step

1. **Deploy V1.** Its constructor sets `initialized = true` in its *own*
   storage, locking the bare implementation so nobody can initialise it,
   become its owner, and abuse its upgrade function.
2. **Deploy the proxy** with the V1 address and ABI-encoded
   `initialize(owner, 10)` data. The proxy stores V1's address in the
   ERC-1967 slot and delegatecalls the initialize data, so `owner` and
   `value` are written into the **proxy's** storage atomically — there is
   no window for an attacker to initialise first.
3. **Use the counter through the proxy.** `proxy.setValue(21)` hits the
   proxy fallback, which delegatecalls V1's code against the proxy's
   storage (Assignment 15's mechanism). Users only ever interact with the
   proxy address.
4. **Deploy V2.** It is just code; its own storage is irrelevant.
5. **Upgrade through the proxy.** The owner calls
   `upgradeToAndCall(v2, "")` **on the proxy address**. The fallback
   delegatecalls into V1's upgrade function, which checks: it is running
   through a proxy (not directly on the implementation), the caller is the
   owner recorded in proxy storage, and V2 proves UUPS compatibility by
   returning the ERC-1967 slot from `proxiableUUID()`. It then writes V2's
   address into the proxy's ERC-1967 slot and optionally delegatecalls
   migration data (the tests also upgrade with `double()` as migration).
6. **Same address, new behaviour, old state.** `value` is still 21, `owner`
   is unchanged, `version()` now returns 2, and `decrement()`/`double()`
   work alongside the original functions.

### The ERC-1967 slot

The implementation address lives at
`bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1)`
(`0x360894a1…bbc`), a pseudorandom slot far from the sequential slots
(0, 1, 2, …) Solidity assigns to state variables. That distance is the
point: proxy bookkeeping can never collide with application storage, no
matter how many variables future versions append.

### UUPS vs transparent proxy

| Aspect | UUPS (this assignment) | Transparent proxy |
| --- | --- | --- |
| Upgrade logic lives in | The **implementation** (`upgradeToAndCall`) | The **proxy** itself |
| Proxy size / gas | Minimal proxy, cheaper calls | Larger proxy, admin check on every call |
| Who can call implementation functions | Everyone, including the owner | Everyone except the admin |
| Main risk | Upgrading to an implementation without upgrade logic bricks the proxy forever — prevented here by the `proxiableUUID` check | Selector clashes between proxy admin functions and implementation functions |
| Standard | ERC-1822 (+ ERC-1967 slot) | ERC-1967 |

### Storage-layout rules for upgrades

- State lives in the proxy and outlives every implementation, so a new
  version must keep existing variables in the **same slots with the same
  types**. V2 inherits V1 to guarantee this.
- New variables may only be **appended** after the inherited ones.
- Constructors cannot initialise proxy state — use a one-time `initialize`
  guarded by an `initialized` flag, and lock the bare implementation.
- Immutables are safe behind a proxy (they live in bytecode, not storage);
  V1 uses one to detect whether it is running through a proxy.

## Files

```
16-uups-upgradeable-proxy/
├── src/
│   ├── CounterV1.sol           # UupsCounterV1: initialize, setValue, increment, upgradeToAndCall
│   ├── CounterV2.sol           # UupsCounterV2: adds decrement + double, version 2
│   └── CounterProxy.sol        # UupsCounterProxy: ERC-1967 proxy with delegatecall fallback
├── test/
│   └── UupsProxy.t.sol         # 10 tests
└── script/
    └── DeployUupsProxy.s.sol
```

## Run the tests

From the repository root:

```bash
forge test --match-path "assignments/16-*/test/*" -vvv
```

The tests prove: initialisation through the proxy sets owner, value and
version 1; `proxiableUUID()` returns the ERC-1967 slot; `setValue` and
`increment` work through the proxy; upgrading to V2 keeps the same proxy
address, preserves the value and owner, reports version 2, and enables
`decrement`/`double`; a non-owner upgrade reverts with `NotOwner`; a second
`initialize` reverts; calling the V1 implementation directly changes only
its own storage and never the proxy's; upgrading directly on the
implementation reverts; upgrading to a non-UUPS contract is rejected; and
an upgrade can run a migration call (`double()`) in the same transaction.

## Deploy and use it

Set your own RPC endpoint and key in the environment (never commit a real
key). Optionally set `COUNTER_OWNER` (defaults to the deployer) and
`COUNTER_INITIAL_VALUE` (defaults to 0):

```bash
export RPC_URL=<your-rpc-url>
export PRIVATE_KEY=<your-private-key>
export COUNTER_INITIAL_VALUE=10

forge script assignments/16-uups-upgradeable-proxy/script/DeployUupsProxy.s.sol \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY --broadcast
```

Interact with the **proxy** address printed by the script — never the
implementation:

```bash
export PROXY=<UupsCounterProxy address>

cast call $PROXY "version()(uint256)" --rpc-url $RPC_URL        # 1
cast call $PROXY "value()(uint256)" --rpc-url $RPC_URL          # 10
cast send $PROXY "increment()" --rpc-url $RPC_URL --private-key $PRIVATE_KEY
cast call $PROXY "implementation()(address)" --rpc-url $RPC_URL # V1 address
```

To upgrade, deploy V2 and call `upgradeToAndCall` on the proxy as the owner:

```bash
# Deploy the V2 implementation
forge create assignments/16-uups-upgradeable-proxy/src/CounterV2.sol:UupsCounterV2 \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY

export V2=<UupsCounterV2 address>

# Upgrade the proxy to V2 (empty migration data)
cast send $PROXY "upgradeToAndCall(address,bytes)" $V2 0x \
    --rpc-url $RPC_URL --private-key $PRIVATE_KEY

cast call $PROXY "version()(uint256)" --rpc-url $RPC_URL        # 2
cast call $PROXY "value()(uint256)" --rpc-url $RPC_URL          # preserved
cast send $PROXY "double()" --rpc-url $RPC_URL --private-key $PRIVATE_KEY
cast send $PROXY "decrement()" --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

## Key concepts learned

- The proxy pattern: permanent address + state in the proxy, replaceable code in the implementation, connected by `delegatecall`.
- ERC-1967's pseudorandom implementation slot and why it cannot collide with application storage.
- UUPS (ERC-1822): upgrade logic in the implementation, `proxiableUUID` compatibility checks, and how it differs from a transparent proxy.
- `initialize` instead of a constructor, one-time guards, and locking the bare implementation.
- Storage-layout discipline across versions: inherit, never reorder, only append.
- Access control on upgrades and atomic migration calls via `upgradeToAndCall`.

## Screenshot — proof it works

Real `forge test` run for this assignment — 10 passed, 0 failed:

![Assignment 16 test results](screenshots/16-uups-upgradeable-proxy-tests.svg)

## Expected result

All 10 tests pass. The counter runs as V1 behind the proxy, upgrades to V2
at the same address with its value and owner preserved, gains `decrement`
and `double`, and rejects unauthorised upgrades, re-initialisation, and
non-UUPS upgrade targets.
