# Security

Report a vulnerability in private. Do not open a public GitHub issue for a security report, and do not include live keys or data from a real study.

## How to report

1. Open a draft advisory: <https://github.com/Stoa-Science/stoa-contracts/security/advisories/new>
2. Describe the affected area, who can reach it, and a way to reproduce it.
3. If the page is unavailable, the repository owner still needs to turn on private vulnerability reporting under Settings, then Code security. Until that switch is on, contact a maintainer of the Stoa-Science organization directly. Do not send the report to a public channel.

We will acknowledge the report and work on a fix before any public disclosure.

## What to include

- The version or commit you tested.
- Whether the issue is in `contracts/src/StoaProjectEscrow.sol`, `contracts/src/DeployGuard.sol`, or the deployment and exit-gate scripts (`contracts/script/`, `scripts/`).
- The impact: unauthorized fund movement, signature replay or malleability, accounting or rounding loss, denial of cascade, or network-guard bypass.

## Out of scope

- Issues solely in the web app, desktop app, shared packages, or Supabase database policies and Edge Functions. Report those on their respective `Stoa-Science` repositories.
- Mainnet deployment. Stoa contracts refuse mainnet chain ids. Do not send a mainnet key.
- Findings that only affect local Anvil dev accounts or test mocks (`MockUSDC`, `ReentrantUSDC`, `SilentUSDC`) in `contracts/test/`.
- Findings that require a compromised deployer private key or oracle private key. Treat compromised keys as rotated via `setOracle` or redeployment.

## Dependency exceptions

This repository has no Node.js runtime or development dependencies (`package.json` only defines Foundry convenience scripts). `forge-std` is pinned in `contracts/foundry.lock` and used for tests and scripts only. There are no active dependency audit exceptions.

## Supported versions

Security fixes target the default branch. Release tags, once they exist, will be listed here.
