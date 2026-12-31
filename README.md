# merkle-airdrop

[![CI](https://github.com/lazy-ants/merkle-airdrop/actions/workflows/ci.yml/badge.svg)](https://github.com/lazy-ants/merkle-airdrop/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A small, dependency-free Solidity airdrop contract built with [Foundry](https://book.getfoundry.sh/).
Recipients prove membership in a Merkle tree; after the claim period the owner sweeps what is left.

## Design

- **Double-hashed leaves** `keccak256(bytes.concat(keccak256(abi.encode(index, account, amount))))`
  so an inner node can never be replayed as a leaf. Pairs are hashed in sorted order
  (compatible with OpenZeppelin `MerkleProof` and common tree generators).
- **Packed claim bitmap**: one storage slot tracks 256 claims.
- **Anyone can submit a claim**, tokens always go to the `account` in the leaf (gas-sponsored claims).
- **Checks-effects-interactions**: the claimed bit is set before the token transfer.
- **`SafeTransferLib`** supports tokens that return nothing (USDT) and reverts on `false` returns
  or non-contract tokens.
- **Immutable config**: token, root, deadline and owner cannot change after deployment.
  `sweep` is owner-only and only after `deadline`.

## Build the tree

List the recipients in `airdrop/recipients.csv`, one `address,amount` per line, amounts as integers
in the token's base units ([example](airdrop/example.csv)):

```bash
forge script script/BuildTree.s.sol
```

This prints `MERKLE_ROOT` and the total to fund, and writes `airdrop/claims.json` with the
arguments of `claim` (`index`, `account`, `amount`, `proof`) for every recipient. Publish that file:
without a proof nobody can claim. `RECIPIENTS` and `CLAIMS` override the two paths, which have to
stay inside `airdrop/`; everything there except the example is ignored by git.

A malformed address, a wrong checksum, a duplicate, a zero or a fractional amount stops the script
with the line number. The root and proofs are the same as those of OpenZeppelin's
`StandardMerkleTree` for the leaf types `["uint256", "address", "uint256"]`.

## Develop

```bash
forge install foundry-rs/forge-std@v1.18.0 --no-git
forge test -vvv
forge fmt
```

Tests cover every leaf (indices 0, 1, 255, 256 to cross bitmap words), double claims, wrong
amount/account/proof, second-preimage attempt, deadline boundaries, sweep access control,
non-standard tokens and a fuzz test over arbitrary claims. The tree builder is tested against the
contract itself: every proof it makes has to claim, for lists of 1 to 40 recipients.

## Deploy

```bash
export TOKEN=0x... MERKLE_ROOT=0x... CLAIM_DAYS=30 OWNER=0x...
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --account <keystore>
```

The settings are final and unclaimed tokens stay in the contract until the deadline, so the script
stops before sending anything if `TOKEN` has no code on the chain behind `--rpc-url`, the root is
zero, or `CLAIM_DAYS` is not between 1 and 3650 (a Unix timestamp there would lock the rest for good).

> Not audited. Review before putting real funds behind it. Fee-on-transfer and rebasing tokens
> are not supported: fund the contract with the exact amount and verify balances.

## License

MIT © Lazy Ants
