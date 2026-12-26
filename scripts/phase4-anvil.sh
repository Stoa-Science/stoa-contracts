#!/usr/bin/env bash
# scripts/phase4-anvil.sh
# Local exit gate for the chain leg. Starts anvil, reads its dev accounts from the process
# output, and broadcasts the 90/5/5 deposit plus a milestone release. Keys are never printed.
# This script refuses every RPC that is not loopback anvil.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="${PATH}:${HOME}/.foundry/bin"

if ! command -v anvil >/dev/null 2>&1 || ! command -v forge >/dev/null 2>&1 || ! command -v cast >/dev/null 2>&1; then
  echo "Foundry (anvil, forge, cast) is not installed." >&2
  exit 1
fi

RPC="http://127.0.0.1:8545"
LOG="$(mktemp)"
ANVIL_PID=""

cleanup() {
  if [[ -n "${ANVIL_PID}" ]]; then
    kill "${ANVIL_PID}" >/dev/null 2>&1 || true
    wait "${ANVIL_PID}" >/dev/null 2>&1 || true
  fi
  rm -f "${LOG}"
}
trap cleanup EXIT

anvil --host 127.0.0.1 --port 8545 --chain-id 31337 >"${LOG}" 2>&1 &
ANVIL_PID="$!"

ready=""
for _ in $(seq 1 50); do
  if cast chain-id --rpc-url "${RPC}" >/dev/null 2>&1; then
    ready="yes"
    break
  fi
  sleep 0.1
done
if [[ -z "${ready}" ]]; then
  echo "Anvil did not start on 127.0.0.1:8545." >&2
  exit 1
fi

chain="$(cast chain-id --rpc-url "${RPC}")"
if [[ "${chain}" != "31337" ]]; then
  echo "Refusing local exit gate. Chain ${chain} is not anvil." >&2
  exit 1
fi

DEPLOYER_PRIVATE_KEY="$(awk '/^Private Keys/{p=1; next} /^Wallet/{p=0} p && $1 == "(0)" {print $2; exit}' "${LOG}")"
ORACLE_PRIVATE_KEY="$(awk '/^Private Keys/{p=1; next} /^Wallet/{p=0} p && $1 == "(1)" {print $2; exit}' "${LOG}")"
TREASURY_ADDRESS="$(awk '/^Available Accounts/{p=1; next} /^Private Keys/{p=0} p && $1 == "(2)" {print $2; exit}' "${LOG}")"
DISCIPLINE_POOL_ADDRESS="$(awk '/^Available Accounts/{p=1; next} /^Private Keys/{p=0} p && $1 == "(3)" {print $2; exit}' "${LOG}")"
PAYOUT_VAULT_ADDRESS="$(awk '/^Available Accounts/{p=1; next} /^Private Keys/{p=0} p && $1 == "(4)" {print $2; exit}' "${LOG}")"

if [[ ! "${DEPLOYER_PRIVATE_KEY}" =~ ^0x[0-9a-fA-F]{64}$ ]] || [[ ! "${ORACLE_PRIVATE_KEY}" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
  echo "Could not read anvil dev keys." >&2
  exit 1
fi
if [[ ! "${TREASURY_ADDRESS}" =~ ^0x[0-9a-fA-F]{40}$ ]] || [[ ! "${DISCIPLINE_POOL_ADDRESS}" =~ ^0x[0-9a-fA-F]{40}$ ]] || [[ ! "${PAYOUT_VAULT_ADDRESS}" =~ ^0x[0-9a-fA-F]{40}$ ]]; then
  echo "Could not read anvil dev addresses." >&2
  exit 1
fi

export DEPLOYER_PRIVATE_KEY ORACLE_PRIVATE_KEY TREASURY_ADDRESS DISCIPLINE_POOL_ADDRESS PAYOUT_VAULT_ADDRESS

cd "${ROOT}/contracts"
forge script script/LocalExit.s.sol --rpc-url "${RPC}" --broadcast --non-interactive
echo "Anvil exit gate passed: 10 dollars split 90/5/5 and a milestone release unlocked a tranche."
unset DEPLOYER_PRIVATE_KEY ORACLE_PRIVATE_KEY
