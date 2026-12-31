# Contributing

Bug reports and focused pull requests are welcome. This is example code and has not been
audited; see the README before using it with real funds.

## Setup

[Foundry](https://book.getfoundry.sh/) with Solidity 0.8.26 (set in `foundry.toml`).

```sh
forge install foundry-rs/forge-std@v1.18.0 --no-git
forge fmt --check
forge build --sizes
forge test -vvv
```

CI runs the last three on every push and pull request; run them locally before you open one.

CI also compares the gas of the contract tests with `.gas-snapshot`. When a change moves it, update
the file with Foundry 1.11.0, the version CI uses (others count gas differently):

```sh
forge snapshot --match-contract MerkleAirdropTest --no-match-test '^testFuzz'
```

## Layout

- `src/MerkleAirdrop.sol`: the claim contract.
- `src/libraries`, `src/interfaces`: supporting code and interfaces.
- `test/`: Foundry tests and mocks.
- `script/`: the tree builder and the deployment script.

## Guidelines

- Any change to contract logic comes with tests covering the happy path, forbidden access and
  reverts, plus a regression test for a bug fix.
- Keep the contract small and explicit; please do not add dependencies.
- Keep commits focused, with a short imperative subject in the `type(scope): summary` style.
- Security issues: do not open a public issue; use GitHub's private vulnerability reporting
  on the repository.
