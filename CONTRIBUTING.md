# Contributing to Stoa

Stoa is the open porch for public science. The code is licensed under the GNU Affero General Public License, version 3 or any later version (`AGPL-3.0-or-later`). The full text is `LICENSE`.

## What we welcome

Fixes, tests, documentation, and features that help researchers publish, review, and fund work in public. Use broad language: researchers, field studies, computational models, clinical trials, and grassroots discovery.

## Setup

- Foundry (`v1.9.0` or newer).

```sh
cd contracts && forge install --no-git foundry-rs/forge-std@rev=f3dae6e6ee381f25eb6a246f7da9b85c91a68219
```

For Base Sepolia test deploys, copy `contracts/.env.example` to untracked `contracts/.env`. Leave secrets empty in git. Copy real values into untracked env files only.

## Checks

```sh
bash -n scripts/phase4-anvil.sh scripts/phase4-exit-gate.sh contracts/script/deploy.sh
cd contracts && forge test -vv
cd .. && bash scripts/phase4-exit-gate.sh
```

Escrow tests stay on a local chain or Base Sepolia. Do not deploy to mainnet, and do not put a mainnet key in the repo.

## Commits

Use a conventional commit subject: `feat:`, `fix:`, `docs:`, `test:`, `refactor:`, or `chore:`.

Keep pull requests focused. Do not commit `.env` files, deployer keys, oracle private keys, keystores, or RPC API keys.

## Security

Report vulnerabilities in private. See `SECURITY.md`. Do not open a public issue for a security bug.
