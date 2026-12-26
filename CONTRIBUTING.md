# Contributing to Stoa

Stoa is the open porch for public science. The code is licensed under the GNU Affero General Public License, version 3 or any later version (`AGPL-3.0-or-later`). The full text is `LICENSE`.

## What we welcome

Fixes, tests, documentation, and features that help researchers publish, review, and fund work in public. Use broad language: researchers, field studies, computational models, clinical trials, and grassroots discovery.

## Setup

- Foundry.

```sh
cd contracts && forge install foundry-rs/forge-std@v1.17.0 --no-commit
```

Leave secrets empty in git. Copy real values into untracked env files only.

## Checks

```sh
cd contracts && forge test -vv
bash scripts/phase4-anvil.sh
```

Escrow tests stay on a local chain or Base Sepolia. Do not deploy to mainnet, and do not put a mainnet key in the repo.

## Commits

Use a conventional commit subject: `feat:`, `fix:`, `docs:`, `test:`, `refactor:`, or `chore:`.

Keep pull requests focused. Do not commit `.env` files, service role keys, ORCID or OSF client secrets, Stripe keys, or deployer keys.

## Security

Report vulnerabilities in private. See `SECURITY.md`. Do not open a public issue for a security bug.
