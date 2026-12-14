# Assignment 01 — Blockchain Fundamentals

## Objective

Understand what a blockchain actually does by tracing one Bitcoin payment all
the way from a wallet to a confirmed block, and then see how Ethereum extends
the same ideas with accounts, the EVM, gas, and smart contracts. This
assignment is theory only — it builds the mental model that every later
assignment in this repository relies on.

## What was built

Course notes covering:

1. Keys, addresses, and wallets
2. Creating and signing a Bitcoin transaction
3. The mempool and what nodes check before relaying a transaction
4. What miners do: block templates, Merkle roots, proof of work, the coinbase
   transaction, and difficulty adjustment
5. Confirmations, forks, and finality
6. How Ethereum extends the model: accounts vs UTXOs, the EVM, gas, smart
   contracts, and transactions vs calls
7. An ASCII flow diagram, a Bitcoin vs Ethereum comparison table, and a
   glossary

## The journey at a glance

```text
  WALLET                     NETWORK                       MINER
  ------                     -------                       -----
  private key
      |  derive
      v
  public key --> address
      |
      |  select UTXOs, build tx, sign with private key
      v
  signed transaction ----->  node checks it
                             (signature, UTXOs exist
                              and are unspent, amounts,
                              scripts, fees)
                                  |
                                  v
                             mempool (waiting room)
                                  |
                                  |  miner picks txs, builds
                                  |  block template + coinbase,
                                  |  computes Merkle root,
                                  |  hashes header until the
                                  |  hash is below the target
                                  v
                             new block broadcast ----->  every node
                                                          re-checks the
                                                          whole block
                                                              |
                                                              v
                                                   block appended to chain
                                                   = 1 confirmation
                                                              |
                                                   more blocks on top
                                                   = 2, 3, 6 confirmations
                                                   (practically irreversible)
```

## 1. Keys, addresses, and wallets

A blockchain account starts with a **private key**: a random 256-bit number.
From it, elliptic-curve cryptography (secp256k1 on both Bitcoin and Ethereum)
derives a **public key**. Hashing the public key produces an **address** —
the identifier you share to receive funds.

- The private key is the only secret. Whoever holds it can spend the funds.
- The address is public. Anyone can see its balance and history on-chain.
- A **wallet** does not "hold coins". It holds keys and talks to the network.
  The coins themselves are entries in the shared ledger that every node keeps.
- Signing proves ownership without revealing the private key: a signature
  made with the private key can be verified by anyone using the public key,
  but cannot be forged without the private key.

## 2. Creating and signing a Bitcoin transaction

Bitcoin does not track account balances. It tracks **UTXOs** (Unspent
Transaction Outputs) — discrete chunks of bitcoin left over from previous
transactions, each locked to an address. Your "balance" is the sum of the
UTXOs your keys can unlock.

To pay someone, the wallet:

1. **Selects UTXOs** worth at least the payment amount (coin selection).
2. **Builds inputs** that reference those UTXOs by transaction ID and output
   index, and **outputs**: one paying the recipient, and usually one
   "change" output paying the remainder back to the sender.
3. **Leaves a fee**: `fee = sum(inputs) - sum(outputs)`. The difference is
   not lost — the miner who includes the transaction collects it.
4. **Signs** each input with the private key that controls it. The signature
   commits to the whole transaction, so changing any output afterwards
   invalidates it.

Example: Alice owns one UTXO of 0.5 BTC and wants to pay Bob 0.3 BTC.

```text
Inputs                    Outputs
----------------------    ------------------------------
UTXO A: 0.5 BTC (Alice)   0.300 BTC -> Bob
                          0.199 BTC -> Alice (change)
                          0.001 BTC -> miner fee (the difference)
```

After this transaction confirms, UTXO A is spent forever and two new UTXOs
exist: Bob's 0.3 BTC and Alice's 0.199 BTC change.

## 3. The mempool and what nodes check

The signed transaction is broadcast to the peer-to-peer network. Every
**full node** independently validates it before relaying it to its peers and
storing it in its **mempool** — the waiting room of unconfirmed transactions.
The main checks are:

- **Format and size**: the transaction is well-formed and within limits.
- **Inputs exist**: every referenced UTXO is real and currently unspent.
  This is what prevents **double spending** — the same UTXO cannot be spent
  twice, because once one transaction spends it, the other conflicts.
- **Signatures and scripts**: each input's unlocking script (signature plus
  public key) satisfies the locking script on the UTXO it spends. Bitcoin
  Script is a small stack-based language; the common case is "prove you hold
  the private key for this address".
- **Amounts**: outputs are positive, and total outputs do not exceed total
  inputs (the excess is the fee). Nobody can create bitcoin out of thin air
  in an ordinary transaction.
- **Locktime / sequence rules**: time-locked transactions are held until
  they become valid.
- **Fee policy**: nodes and miners prefer transactions paying a higher fee
  per byte (sat/vB), so fees decide how quickly a transaction is picked up
  when the mempool is busy. Replace-by-fee (RBF) lets a sender raise the fee
  of a stuck transaction by broadcasting a replacement that spends the same
  inputs.

A transaction that fails a consensus check is dropped and never relayed. A
transaction that passes sits in mempools until a miner includes it.

## 4. What miners do

Miners compete to append the next block. One round of mining looks like this:

1. **Build a block template**: pick transactions from the mempool, usually
   the highest fee-per-byte first, up to the block size/weight limit.
2. **Add the coinbase transaction**: the first transaction in the block,
   created by the miner, which pays the miner the **block subsidy** (newly
   issued bitcoin, halving roughly every four years) plus all fees from the
   block's transactions. This is the only way new bitcoin enters circulation.
3. **Compute the Merkle root**: hash the transactions pairwise into a binary
   tree until one hash remains. The Merkle root fingerprints the exact set
   and order of transactions — change any transaction and the root changes.
   It also lets light clients prove a transaction is in a block with a short
   Merkle proof instead of downloading the whole block.
4. **Assemble the block header**: previous block hash, Merkle root,
   timestamp, difficulty target, and a nonce.
5. **Proof of work**: hash the header (SHA-256 twice) over and over, changing
   the nonce (and other fields) each time, until the hash is numerically
   below the **target**. Finding such a hash is expensive; verifying it takes
   one hash. That asymmetry is the security of the system: rewriting history
   means redoing all that work faster than the honest network.
6. **Broadcast the block**: every node re-validates everything — proof of
   work, coinbase amount, every transaction, the Merkle root — and appends
   the block if it is valid. Invalid blocks are ignored, so a miner who
   cheats simply wastes electricity.

**Difficulty adjustment**: every 2,016 blocks (about two weeks) the target is
recalculated so blocks keep arriving roughly every 10 minutes no matter how
much total mining power joins or leaves.

Linking each header to the previous block's hash is what makes it a
**chain**: altering an old block changes its hash, which breaks every header
after it, which would all need to be re-mined.

## 5. Confirmations and finality

- A transaction in the latest block has **1 confirmation**. Each new block
  built on top adds one more.
- Occasionally two miners find a block at nearly the same time, creating a
  short **fork**. Nodes follow the chain with the most accumulated work; the
  losing block becomes an orphan and its transactions return to the mempool
  (unless they were also in the winning block).
- Because reversing a transaction means re-mining its block and every block
  after it while the honest chain keeps growing, each confirmation makes
  reversal exponentially less likely. Six confirmations is the traditional
  point where a Bitcoin payment is treated as settled.
- This is **probabilistic finality**: never mathematically absolute, but
  economically irreversible after enough work. Ethereum's proof of stake, by
  contrast, adds **economic finality** — checkpoints that are finalized when
  validators holding at least two-thirds of staked ETH attest to them, and
  reversing them would require burning at least a third of all stake.

## 6. How Ethereum extends the model

Ethereum keeps the shared-ledger idea and generalizes it: instead of only
moving coins with scripts, the chain runs arbitrary programs.

### Accounts instead of UTXOs

Ethereum uses an **account model**. Every address has a balance and a
**nonce** (a transaction counter that prevents replay). There are two kinds
of account:

- **Externally owned accounts (EOAs)** — controlled by a private key, like a
  normal wallet.
- **Contract accounts** — controlled by code deployed at the address. They
  hold ETH and persistent **storage**, and act only when called.

A payment simply decrements one balance and increments another. No coin
selection, no change outputs. The trade-off is that account state is shared
and mutable, so ordering matters in a way it does not for independent UTXOs.

### The EVM and smart contracts

The **Ethereum Virtual Machine (EVM)** is a stack-based computer that every
node runs identically. A **smart contract** is a program deployed to an
address: its bytecode is stored on-chain, and its storage persists between
calls. When a transaction calls a contract, every node executes the same
code on the same inputs and must reach the same resulting state — that
deterministic re-execution is how the network agrees without trusting anyone.

Contracts can hold and move ETH, keep records (who funded what, who owns
which token), and enforce rules (only the owner may withdraw) exactly as
written. Assignments 02–04 in this repository are small examples: storing a
value, collecting funds, and running a token ledger inside a contract.

### Gas

Computation on a shared computer must be paid for, or one user could loop
forever and halt the network. Every EVM operation costs **gas**; a
transaction declares a gas limit and a price per unit of gas, and pays
`gasUsed * gasPrice` in ETH. If execution runs out of gas, the transaction
reverts (state changes are undone) but the fee for work already done is
still paid. Gas is therefore both a fee market and a denial-of-service
defence.

### Transactions vs calls

- A **transaction** is signed, broadcast, included in a block, costs gas,
  and can change state. Deploying a contract and calling a state-changing
  function are transactions.
- A **call** (`eth_call`) runs locally on one node against current state,
  returns a result, and is discarded. It is free, instant, needs no
  signature, and cannot change state. Reading a contract's stored value with
  a `view` function is a call.

### Consensus

Ethereum replaced proof of work with **proof of stake**: validators lock
(stake) ETH, are chosen to propose blocks, and attest to others' blocks.
Dishonest behaviour is punished by **slashing** the stake. Blocks arrive
every ~12 seconds, and finalized checkpoints give the economic finality
described above.

## Bitcoin vs Ethereum

| Aspect             | Bitcoin                              | Ethereum                                   |
| ------------------ | ------------------------------------ | ------------------------------------------ |
| Purpose            | Peer-to-peer electronic cash         | Programmable shared computer               |
| State model        | UTXO set                             | Accounts with balance, nonce, storage      |
| Programming        | Bitcoin Script (limited, no loops)   | EVM bytecode, Turing-complete (gas-bound)  |
| Native asset       | BTC                                  | ETH                                        |
| Fees               | Fee = inputs − outputs, per byte     | Gas used × gas price                       |
| Block time         | ~10 minutes                          | ~12 seconds                                |
| Consensus          | Proof of work (SHA-256 mining)       | Proof of stake (validators, slashing)      |
| Finality           | Probabilistic; ~6 confirmations      | Economic; finalized checkpoints            |
| Supply             | Fixed cap of 21 million BTC          | No hard cap; issuance vs fee burn          |
| Smart contracts    | Very limited                         | Full contracts with persistent state       |
| Typical use        | Store of value, settlement           | Tokens, DeFi, NFTs, applications           |

## Glossary

- **Address** — public identifier derived from a public key; receives funds.
- **Block** — a batch of transactions plus a header linking to the previous
  block.
- **Coinbase transaction** — first transaction in a Bitcoin block; pays the
  miner subsidy plus fees.
- **Confirmation** — one block built on top of the block containing a
  transaction (the containing block itself is the first).
- **Consensus** — the rules and process by which nodes agree on one history.
- **Double spend** — trying to spend the same funds twice; prevented by
  UTXO/account checks and by ordering transactions in blocks.
- **EOA** — externally owned account, controlled by a private key.
- **EVM** — Ethereum Virtual Machine; executes contract bytecode on every node.
- **Finality** — the point where a transaction can no longer be reversed.
- **Gas** — unit of computation/storage cost on Ethereum, paid in ETH.
- **Hash** — one-way fingerprint of data; small input changes change it
  completely.
- **Mempool** — a node's pool of valid, unconfirmed transactions.
- **Merkle root** — single hash fingerprinting all transactions in a block.
- **Node** — a computer that stores the chain and validates blocks and
  transactions against the consensus rules.
- **Nonce** — in Bitcoin mining, a number varied to find a valid hash; in
  Ethereum accounts, a transaction counter preventing replay.
- **Private key** — secret number that authorizes spending/signing.
- **Proof of work / stake** — mechanisms that make block production costly
  (electricity, or locked capital) so history is expensive to rewrite.
- **Smart contract** — program with persistent state deployed on-chain.
- **UTXO** — unspent transaction output; a discrete chunk of bitcoin.

## Key concepts learned

- A blockchain is a replicated ledger where validity comes from every node
  checking the same rules, not from trusting a central party.
- Keys prove ownership; signatures authorize; hashes link history together.
- Bitcoin tracks UTXOs and moves value with scripts; miners order
  transactions and are paid by subsidy plus fees.
- Confirmations make reversal exponentially harder — security is economic.
- Ethereum generalizes the ledger into a shared computer: accounts, the EVM,
  gas-priced execution, and contracts as programs with state.
- Reading state is a free local call; changing state is a signed, mined,
  gas-paying transaction.

## Diagram

How a transaction travels from wallet to confirmed block:

![Assignment 01 diagram](screenshots/01-blockchain-fundamentals-diagram.svg)

## Expected result

After this assignment you can explain, end to end, how a payment moves from
wallet to confirmed block, what nodes and miners each verify and contribute,
why confirmations matter, and how Ethereum's account model, EVM, and gas
extend Bitcoin's design to support smart contracts — the foundation for the
Solidity contracts in the next assignments.
