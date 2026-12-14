# Assignment 6 — NFT Marketplace (Class Minting Marketplace)

## Objective

Build the class minting marketplace: an ERC-20 token students hold, an
ERC-721 collection only the marketplace can mint, and a marketplace contract
that sells one NFT for exactly **5 tokens**. The buyer approves the
marketplace to spend 5 tokens, calls `buyNft()`, the payment is pulled from
the buyer into the marketplace, and one new NFT is minted to the buyer.

## What was built

Three contracts that work as one system:

- **`ClassToken`** (`src/ClassToken.sol`) — the ERC-20 class currency
  ("Class Token", `CLASS`, 18 decimals). The owner (teacher) mints tokens
  for distribution to students. Full ERC-20 surface: `transfer`, `approve`,
  `transferFrom`, `balanceOf`, `allowance`, `Transfer`/`Approval` events.
- **`ClassNFT`** (`src/ClassNFT.sol`) — the ERC-721 collection
  ("Class NFT", `CNFT`). **Only the marketplace address can mint**, set once
  by the owner through `setMarketplace`. Token IDs are sequential from 1 and
  each `tokenURI` is the base URI plus the ID (e.g.
  `ipfs://class-nft/1.json`). Ownership, approvals, transfers, and
  `supportsInterface` follow ERC-721.
- **`NftMarketplace`** (`src/NftMarketplace.sol`) — the shop. Its price is a
  constant, `NFT_PRICE = 5e18` (5 whole tokens). `buyNft()` pulls the price
  from the buyer with `transferFrom`, then mints one NFT to the buyer, and
  emits `NftPurchased(buyer, tokenId, price)`.

## How it works, step by step

1. **Deploy and wire** (the deploy script does this in order): deploy
   `ClassToken`, deploy `ClassNFT`, deploy `NftMarketplace` with both
   addresses, then call `ClassNFT.setMarketplace(marketplace)`. The last
   step breaks the circular dependency — the marketplace needs the NFT
   address, and the NFT needs to know its only authorised minter.
2. **Distribute tokens:** the teacher mints ClassTokens to students, e.g.
   `ClassToken.mint(student, 20e18)` gives a student 20 CLASS.
3. **Approve exactly the price:** the student calls
   `ClassToken.approve(marketplace, 5e18)`. This grants the marketplace an
   allowance of exactly 5 tokens — it cannot take a single unit more.
4. **Buy:** the student calls `NftMarketplace.buyNft()`. Inside one
   transaction the marketplace:
   - pulls 5 tokens from the student into itself via `transferFrom`
     (spending the allowance back down to 0), then
   - mints the next NFT (ID 1 for the first buyer, 2 for the second, …)
     directly to the student, and
   - emits `NftPurchased(student, tokenId, 5e18)`.
5. **Atomicity:** payment and minting succeed or fail together. Without an
   approval (or with too small an approval, or too low a balance) the
   payment leg reverts, no NFT is minted, and no tokens move. Students also
   cannot bypass the shop: calling `ClassNFT.mint` directly reverts with
   `OnlyMarketplaceCanMint`.

## Files

| File | Purpose |
| --- | --- |
| `src/ClassToken.sol` | ERC-20 payment token; owner mints for class distribution |
| `src/ClassNFT.sol` | ERC-721 collection; only the marketplace can mint |
| `src/NftMarketplace.sol` | Sells one NFT for exactly 5 ClassTokens via `buyNft()` |
| `test/NftMarketplace.t.sol` | Foundry test suite (6 tests) |
| `script/DeployNftMarketplace.s.sol` | Deploys all three contracts and wires the minter |
| `README.md` | This document |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/06-*/test/*" -vvv
```

Expected result: **6 passed, 0 failed**, covering:

- the price constant is exactly 5 tokens (`5e18`);
- the full purchase: approve exactly 5, buy, buyer balance −5, marketplace
  balance +5, allowance back to 0, `ownerOf(1)` is the buyer, and the
  `NftPurchased` event carries buyer, token ID, and price;
- buying without approval reverts, with balances and supply unchanged;
- buying with an approval smaller than the price reverts;
- a second purchase (by a classmate) mints the next ID, 2;
- minting directly on `ClassNFT` as a student reverts.

## Deploy and use it

Start a local chain in one terminal:

```bash
anvil
```

Deploy the whole system from a second terminal (the key is Anvil's
well-known first test account — public, local use only):

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge script assignments/06-nft-marketplace/script/DeployNftMarketplace.s.sol \
  --rpc-url http://127.0.0.1:8545 --broadcast \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

The script prints the three addresses (`token`, `nft`, `marketplace`). Then,
using Anvil's first account as the student (replace `<TOKEN>`, `<NFT>`, and
`<MARKETPLACE>` with the printed addresses):

```bash
KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
ME=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

# 1. Teacher mints 20 CLASS to the student (deployer is the token owner)
cast send <TOKEN> "mint(address,uint256)" $ME 20000000000000000000 \
  --rpc-url http://127.0.0.1:8545 --private-key $KEY

# 2. Student approves the marketplace to spend exactly 5 CLASS
cast send <TOKEN> "approve(address,uint256)" <MARKETPLACE> 5000000000000000000 \
  --rpc-url http://127.0.0.1:8545 --private-key $KEY

# 3. Student buys one NFT
cast send <MARKETPLACE> "buyNft()" \
  --rpc-url http://127.0.0.1:8545 --private-key $KEY

# 4. Verify: owner of token 1 is the student, student holds 15 CLASS,
#    marketplace holds 5 CLASS, allowance is back to 0
cast call <NFT> "ownerOf(uint256)(address)" 1 --rpc-url http://127.0.0.1:8545
cast call <TOKEN> "balanceOf(address)(uint256)" $ME --rpc-url http://127.0.0.1:8545
cast call <TOKEN> "balanceOf(address)(uint256)" <MARKETPLACE> --rpc-url http://127.0.0.1:8545
cast call <TOKEN> "allowance(address,address)(uint256)" $ME <MARKETPLACE> --rpc-url http://127.0.0.1:8545
```

For a public testnet, run the same deploy script with that network's RPC URL
and a funded testnet key from environment variables:

```bash
forge script assignments/06-nft-marketplace/script/DeployNftMarketplace.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --broadcast --private-key "$PRIVATE_KEY"
```

## Key concepts learned

- **ERC-20 allowances as payment rails:** `approve` + `transferFrom` is how a
  contract charges a user — the user grants a capped permission, the
  contract pulls exactly the price.
- **Exact approvals:** approving precisely 5 tokens means the allowance
  returns to 0 after one purchase; the marketplace can never overspend.
- **Mint-on-purchase:** NFTs are created at sale time and delivered straight
  to the buyer, with sequential IDs across all buyers.
- **Access control between contracts:** restricting `ClassNFT.mint` to the
  marketplace makes payment the only path to ownership.
- **Atomic transactions:** payment and delivery in one transaction can never
  half-complete.
- **Wiring order:** resolving the circular dependency between marketplace
  and NFT with a one-time `setMarketplace` call after deployment.

## Screenshot — proof it works

Real `forge test` run for this assignment — 6 passed, 0 failed:

![Assignment 06 test results](screenshots/06-nft-marketplace-tests.svg)

## Expected result

A student who approves exactly 5 ClassTokens and calls `buyNft()` ends with
5 fewer tokens, an allowance of 0, and ownership of the newly minted NFT;
the marketplace holds the 5-token payment; the next buyer receives the next
sequential token ID; and buying without approval reverts with nothing
minted. All 6 tests pass.
