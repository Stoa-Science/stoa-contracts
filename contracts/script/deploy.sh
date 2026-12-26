#!/usr/bin/env bash
# contracts/script/deploy.sh
# Deploy StoaProjectEscrow to Base Sepolia. The RPC URL and the deployer key are read from the
# environment and are never printed. Any chain other than Base Sepolia is refused, including Base mainnet.

set -euo pipefail

if [[ -z "${BASE_SEPOLIA_RPC_URL:-}" ]]; then
  echo "BASE_SEPOLIA_RPC_URL is not set" >&2
  exit 1
fi
if [[ -z "${DEPLOYER_PRIVATE_KEY:-}" ]]; then
  echo "DEPLOYER_PRIVATE_KEY is not set" >&2
  exit 1
fi

for name in USDC_ADDRESS TREASURY_ADDRESS DISCIPLINE_POOL_ADDRESS PAYOUT_VAULT_ADDRESS ORACLE_ADDRESS; do
  if [[ -z "${!name:-}" ]]; then
    echo "${name} is not set" >&2
    exit 1
  fi
done

export PATH="${PATH}:${HOME}/.foundry/bin"

if ! command -v forge >/dev/null 2>&1 || ! command -v cast >/dev/null 2>&1; then
  echo "Foundry (forge, cast) is not installed." >&2
  exit 1
fi

chain="$(cast chain-id --rpc-url "${BASE_SEPOLIA_RPC_URL}")"
if [[ "${chain}" != "84532" ]]; then
  echo "Refusing to deploy. Chain ${chain} is not Base Sepolia (84532)." >&2
  exit 1
fi

cd "$(dirname "$0")/.."
forge script script/Deploy.s.sol --rpc-url "${BASE_SEPOLIA_RPC_URL}" --broadcast
