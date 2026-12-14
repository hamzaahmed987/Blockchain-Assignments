# Assignment 5 — ERC-721 NFT

## Objective

Create an ERC-721 NFT contract that mints unique tokens with auto-incrementing
IDs and per-token metadata URIs, tracks ownership and balances, supports
approvals and transfers, and then prove the behaviour with tests: mint two
NFTs with distinct IDs, check the owner of each, transfer one to another
wallet, and confirm the other token is unchanged.

## What was built

`HamzaNFT` — a complete ERC-721 collection written from scratch in a single
file, with no external libraries:

- **Collection identity:** `name` ("Hamza NFT") and `symbol` ("HNFT"), set in
  the constructor.
- **Minting:** `mint(to, tokenURI)` creates a new token for `to`, stores its
  metadata URI, and returns the new token ID. IDs are assigned sequentially
  starting at **1** (1, 2, 3, …), so every token is unique and ID 0 can never
  exist.
- **Ownership reads:** `ownerOf(tokenId)`, `balanceOf(owner)`,
  `tokenURI(tokenId)`, and `totalSupply()`. Querying a token that was never
  minted reverts with a descriptive custom error instead of returning a
  misleading zero address.
- **Approvals:** `approve(approved, tokenId)` / `getApproved(tokenId)` for a
  single token, and `setApprovalForAll(operator, approved)` /
  `isApprovedForAll(owner, operator)` for operator rights over all of an
  owner's tokens — the approval marketplaces use when listing.
- **Transfers:** `transferFrom(from, to, tokenId)` checks that `from` really
  owns the token and that the caller is the owner, the per-token approved
  address, or an approved operator. The per-token approval is cleared on
  transfer so it can never be reused against the new owner, and both
  balances are updated.
- **Events:** `Transfer`, `Approval`, and `ApprovalForAll`, exactly as
  defined by EIP-721. Minting emits `Transfer` from the zero address.
- **Interface detection:** `supportsInterface` answers true for ERC-165
  (`0x01ffc9a7`), ERC-721 (`0x80ac58cd`), and ERC-721 Metadata
  (`0x5b5e139f`), so wallets and marketplaces recognise the contract.

## How it works, step by step

1. **Deploy** with a name and symbol: `new HamzaNFT("Hamza NFT", "HNFT")`.
2. **Mint the first NFT:** `mint(alice, "ipfs://hamza-nft/1.json")` returns
   token ID `1`, records Alice as owner, stores the URI, and emits
   `Transfer(0x000…0, alice, 1)`.
3. **Mint the second NFT:** `mint(bob, "ipfs://hamza-nft/2.json")` returns ID
   `2`. The counter guarantees the IDs never collide.
4. **Check ownership:** `ownerOf(1)` is Alice, `ownerOf(2)` is Bob,
   `balanceOf` returns 1 for each, and `tokenURI` returns each token's own
   metadata link.
5. **Transfer:** Alice calls `transferFrom(alice, bob, 1)`. The contract
   verifies she owns token 1 and is authorised to move it, clears any
   approval on it, moves ownership to Bob, and adjusts both balances.
   Token 2 is completely untouched.
6. **Approve and delegate:** instead of moving a token herself, Alice can
   `approve(bob, tokenId)`; Bob can then call `transferFrom` for that one
   token. After the transfer the approval is gone (`getApproved` returns the
   zero address).

## Files

| File | Purpose |
| --- | --- |
| `src/HamzaNFT.sol` | The ERC-721 collection contract |
| `test/HamzaNFT.t.sol` | Foundry test suite (8 tests) |
| `script/DeployHamzaNFT.s.sol` | Deploys the collection and mints tokens 1 and 2 to the deployer |
| `README.md` | This document |

## Run the tests

From the repository root:

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge test --match-path "assignments/05-*/test/*" -vvv
```

Expected result: **8 passed, 0 failed**, covering:

- name, symbol, and ERC-165/721/Metadata interface IDs;
- minting two NFTs with distinct IDs 1 and 2, correct owners, URIs, balances;
- transferring one NFT while the other stays with its owner, balances updated;
- an unauthorized transfer reverting with `NotAuthorized`;
- an approved address transferring, with the approval cleared afterwards;
- operator approval-for-all granting and revoking transfer rights;
- `ownerOf` on a non-existent token reverting;
- minting to the zero address reverting.

## Deploy and use it

Start a local chain in one terminal:

```bash
anvil
```

Deploy from a second terminal (the key below is Anvil's well-known first
test account — public, funded only on your local node, local use only):

```bash
export PATH="$HOME/.foundry/bin:$PATH"
forge script assignments/05-erc721-nft/script/DeployHamzaNFT.s.sol \
  --rpc-url http://127.0.0.1:8545 --broadcast \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

The script prints the deployed address, for example
`nft: contract HamzaNFT 0x5FbDB2315678afecb367f032d93F642f64180aa3`, and
mints tokens 1 and 2 to the deployer. Interact with it using `cast`
(replace `<NFT>` with the printed address):

```bash
# Who owns token 1?
cast call <NFT> "ownerOf(uint256)(address)" 1 --rpc-url http://127.0.0.1:8545

# What is token 2's metadata URI?
cast call <NFT> "tokenURI(uint256)(string)" 2 --rpc-url http://127.0.0.1:8545

# Mint a third token to yourself
cast send <NFT> "mint(address,string)" \
  0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 "ipfs://hamza-nft/3.json" \
  --rpc-url http://127.0.0.1:8545 \
  --private-key 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
```

For a public testnet, run the same script with that network's RPC URL and a
funded testnet key supplied through environment variables:

```bash
forge script assignments/05-erc721-nft/script/DeployHamzaNFT.s.sol \
  --rpc-url "$SEPOLIA_RPC_URL" --broadcast --private-key "$PRIVATE_KEY"
```

## Key concepts learned

- **Fungible vs non-fungible:** ERC-20 tracks *how much* each wallet holds;
  ERC-721 tracks *which unique token* each wallet owns.
- **Token IDs and metadata:** identity lives on-chain (ID + owner), while the
  artwork/description lives off-chain behind `tokenURI`.
- **Approval model:** per-token approval vs operator approval-for-all, and
  why approvals are cleared on transfer.
- **Events as the public record:** indexers and wallets rebuild ownership
  history from `Transfer` events, including mints from the zero address.
- **ERC-165:** how contracts advertise the interfaces they implement.

## Screenshot — proof it works

Real `forge test` run for this assignment — 8 passed, 0 failed:

![Assignment 05 test results](screenshots/05-erc721-nft-tests.svg)

## Expected result

Two minted NFTs with IDs 1 and 2, each showing its correct owner; after
transferring token 1, `ownerOf(1)` shows the new owner while `ownerOf(2)` is
unchanged; balances move by one on each side; unauthorized transfers revert;
and an approved address can transfer on the owner's behalf. All 8 tests pass.
