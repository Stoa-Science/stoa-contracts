# Stoa contracts

The Base USDC escrow contracts for [Stoa](https://stoa.science), the open porch for public science. `contracts/src/StoaProjectEscrow.sol` splits a deposit 90% to the project, 5% to the discipline pool, and the remainder to the treasury.

License: GNU AGPLv3 or later. See `LICENSE`.

Deploys are limited to local anvil and Base Sepolia. Never deploy to mainnet, and never put a mainnet key in this repository.

## Requirements

- Foundry (`forge`, `anvil`, `cast`), version `v1.9.0` or newer
- Optional: Node.js 22 or newer and pnpm 12 if using the convenience scripts in `package.json`

## Checks

```sh
bash -n scripts/phase4-anvil.sh scripts/phase4-exit-gate.sh contracts/script/deploy.sh
cd contracts && forge install --no-git foundry-rs/forge-std@rev=f3dae6e6ee381f25eb6a246f7da9b85c91a68219 && forge test -vv
cd .. && bash scripts/phase4-exit-gate.sh
```

`forge-std` commit `f3dae6e6ee381f25eb6a246f7da9b85c91a68219` matches `v1.17.0` in `contracts/foundry.lock`.

## Base Sepolia test deploy

Copy `contracts/.env.example` to untracked `contracts/.env`, supply Base Sepolia values, export them in your shell, and run `bash contracts/script/deploy.sh`. Both `contracts/script/deploy.sh` and `DeployGuard` refuse every chain other than Base Sepolia (`84532`) for live deployment.

## Security

Report vulnerabilities in private. See `SECURITY.md`.
