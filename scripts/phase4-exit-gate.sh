#!/usr/bin/env bash
# scripts/phase4-exit-gate.sh
# Phase 4 exit gate for the chain leg: anvil split and milestone release.
# The simulated Stripe test webhook lives in the web app tests in Stoa-Science/stoa-web.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

bash scripts/phase4-anvil.sh
