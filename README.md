# Stoa contracts

The Base USDC escrow contracts for [Stoa](https://stoa.science), the open porch for public science. `contracts/src/StoaProjectEscrow.sol` splits a deposit 90% to the project, 5% to the discipline pool, and the remainder to the treasury.

License: GNU AGPLv3 or later. See `LICENSE`.

Deploys are limited to local anvil and Base Sepolia. Never deploy to mainnet, and never put a mainnet key in this repository.

## Checks

```sh
cd contracts && forge install foundry-rs/forge-std@v1.17.0 --no-commit && forge test -vv
bash scripts/phase4-anvil.sh
```

## Security

Report vulnerabilities in private. See `SECURITY.md`.
