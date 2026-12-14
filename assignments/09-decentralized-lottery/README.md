# Assignment 09 — Decentralized Lottery

## Objective

Build a decentralized lottery that runs itself: players enter by paying an
entry fee in test USDC, Chainlink Automation detects when the round interval
has passed and triggers the draw, and Chainlink VRF supplies provably fair
randomness to pick the winner, who receives the entire prize pool. The next
round then opens automatically.

## What was built

- **`TestUsdc`** — an ERC-20 token with 6 decimals, matching real USDC
  (1 USDC = 1,000,000 base units), with a public `mint` that works as a
  testnet faucet so any player can get entry-fee tokens.
- **`DecentralizedLottery`** — the lottery itself. Entry fees are pulled with
  `transferFrom`, so entering and paying are one atomic transaction. The
  contract implements the Chainlink Automation interface
  (`checkUpkeep` / `performUpkeep`) and requests randomness from a Chainlink
  VRF v2.5 coordinator through a locally declared `IVrfCoordinator`
  interface. Only the coordinator can call `fulfillRandomWords`, which is the
  fairness guarantee: nobody can declare themselves the winner.
- **`MockVrfCoordinator`** — a local coordinator with the same interface. It
  records each request and fulfils it with a chosen word, which makes the
  winner deterministic in tests (`word % playerCount` is the winning index).
- **14 Foundry tests** covering entry, approval failures, every upkeep
  condition, the draw locking entries, prize payout, the next round opening,
  and rejection of a non-coordinator callback.

## How it works, step by step

1. **Get test USDC.** A player calls `mint(100_000_000)` on `TestUsdc` and
   receives 100 tUSDC.
2. **Approve, then enter.** The player approves the lottery for the entry fee
   (default 10 USDC = `10_000_000` base units) and calls `enterLottery()`.
   The contract pulls the fee with `transferFrom` and adds the player to the
   `players` array. Paying twice adds two entries — two tickets, double the
   chance — exactly like a raffle.
3. **Automation watches the clock.** Chainlink Automation nodes call
   `checkUpkeep` off-chain every block. It returns `true` only when all four
   conditions hold: the round interval has elapsed, the state is `OPEN`, at
   least one player entered, and the contract holds a prize. An empty round
   therefore never wastes VRF fees drawing a winner from nobody.
4. **The draw is triggered.** Automation calls `performUpkeep`, which
   re-checks the conditions on-chain, flips the state to `CALCULATING`
   (locking new entries while randomness is in flight), and requests one
   random word from the VRF coordinator against the funded subscription.
5. **VRF answers.** The coordinator verifies the VRF proof on-chain and calls
   `fulfillRandomWords`. The winner is `players[word % players.length]` and
   receives the contract's full USDC balance.
6. **The next round opens itself.** Before paying, the contract clears the
   players array, increments the round number, resets the round clock, and
   returns to `OPEN` — so the lottery repeats forever with no operator.

Events `EnteredLottery`, `RequestedRandomWords`, and `WinnerPicked` record
every step for block explorers and indexers.

## Files

| File | Purpose |
| --- | --- |
| `src/TestUsdc.sol` | 6-decimal ERC-20 faucet token used for entry fees and prizes |
| `src/DecentralizedLottery.sol` | Lottery logic, Automation interface, VRF request/callback |
| `src/MockVrfCoordinator.sol` | Local VRF coordinator for deterministic tests |
| `test/DecentralizedLottery.t.sol` | 14 tests for the full round lifecycle |
| `script/DeployDecentralizedLottery.s.sol` | Deployment script driven by environment variables |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/09-*/test/*" -vvv
```

Expected result: **14 tests passed, 0 failed.** The trace shows a player
entering with approved USDC, `checkUpkeep` flipping from `false` to `true`
after the interval, the mock coordinator fulfilling the request, the winner's
balance increasing by the full pool, and round 2 opening empty.

## Deploy and use on a testnet

The lottery needs two Chainlink services configured around it. Every
network-specific value comes from the Chainlink documentation or the
Chainlink web UIs and is passed in through environment variables — nothing is
hard-coded.

### 1. Create and fund a VRF subscription

1. Open the Chainlink VRF subscription manager for your testnet
   (vrf.chain.link) and connect the wallet that will own the subscription.
2. Create a subscription and note its **subscription ID**.
3. Fund it with testnet LINK from the Chainlink faucet (faucets.chain.link).
   Each draw is paid from this balance.

### 2. Collect the network values

From the Chainlink VRF supported-networks documentation page for your
testnet, copy:

- the **VRF coordinator address** for the network, and
- the **key hash** (gas lane) for the network.

### 3. Deploy

```bash
export SEPOLIA_RPC_URL="<your testnet RPC URL>"
export PRIVATE_KEY="<deployer key, kept in your shell/.env only>"
export VRF_COORDINATOR_ADDRESS="<coordinator from Chainlink docs>"
export VRF_SUBSCRIPTION_ID="<id from the subscription UI>"
export VRF_KEY_HASH="<key hash from Chainlink docs>"
# Optional: LOTTERY_USDC_ADDRESS (an existing USDC token; a fresh TestUsdc
# faucet token is deployed when unset), LOTTERY_ENTRY_FEE in base units
# (default 10000000 = 10 USDC), LOTTERY_INTERVAL_SECONDS (default 3600).

forge script assignments/09-decentralized-lottery/script/DeployDecentralizedLottery.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

### 4. Connect the lottery to Chainlink

1. **VRF consumer:** in the subscription UI, add the deployed lottery address
   as a consumer of your subscription. Without this step the coordinator
   rejects the lottery's randomness requests.
2. **Automation upkeep:** in the Chainlink Automation UI
   (automation.chain.link), register a new upkeep, choose the custom-logic
   trigger, and enter the lottery address. Automation will then call
   `checkUpkeep` continuously and `performUpkeep` whenever a draw is due.
   Fund the upkeep with testnet LINK from the faucet as prompted.

### 5. Play a round

```bash
# Mint 100 tUSDC from the faucet token, approve the fee, and enter.
cast send "$USDC_ADDRESS" "mint(uint256)" 100000000 \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY"
cast send "$USDC_ADDRESS" "approve(address,uint256)" "$LOTTERY_ADDRESS" 10000000 \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY"
cast send "$LOTTERY_ADDRESS" "enterLottery()" \
  --rpc-url "$SEPOLIA_RPC_URL" --private-key "$PRIVATE_KEY"

# Read the round state at any time.
cast call "$LOTTERY_ADDRESS" "getPlayerCount()(uint256)" --rpc-url "$SEPOLIA_RPC_URL"
cast call "$LOTTERY_ADDRESS" "getPrizePool()(uint256)" --rpc-url "$SEPOLIA_RPC_URL"
cast call "$LOTTERY_ADDRESS" "getRecentWinner()(address)" --rpc-url "$SEPOLIA_RPC_URL"
```

After the interval passes, Automation triggers the draw, VRF answers, the
winner is paid, and `getRoundNumber()` advances — the whole cycle with no
human operator.

## Screenshot — proof it works

Real `forge test` run for this assignment — 14 passed, 0 failed:

![Assignment 09 test results](screenshots/09-decentralized-lottery-tests.svg)

## Key concepts learned

- **Pull payments with `transferFrom`:** approve-then-enter makes entry and
  payment atomic; nobody is entered without paying.
- **Chainlink Automation:** `checkUpkeep` is simulated off-chain for free,
  `performUpkeep` re-verifies on-chain before acting.
- **Chainlink VRF:** verifiable randomness with an on-chain proof, a funded
  subscription, gas lanes (key hash), and a consumer allowlist.
- **State machines:** `OPEN` / `CALCULATING` locks entries while the draw is
  in flight, closing a timing attack.
- **Checks-effects-interactions:** round state resets before the prize
  transfer, so the next round is already clean when money moves.
- **Token decimals:** USDC's 6 decimals versus the usual 18, and why amounts
  are handled in base units everywhere.
