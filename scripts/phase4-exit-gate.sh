#!/usr/bin/env bash
# scripts/phase4-exit-gate.sh
# Full Phase 4 exit gate: anvil split and milestone release, then the simulated Stripe test webhook.
# Local Supabase is used when it is already running. This script does not start Docker.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

bash scripts/phase4-anvil.sh
pnpm --filter @stoa/web exec vitest run src/lib/fiat.spec.ts

if curl -sf "http://127.0.0.1:54321/auth/v1/health" >/dev/null 2>&1; then
  echo "Local Supabase is reachable. Apply migrations with pnpm db:reset before relying on the webhook row."
else
  echo "Local Supabase is not running, so the webhook was simulated in the unit test and not posted to Postgres."
fi
