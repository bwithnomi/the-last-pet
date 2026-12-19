#!/usr/bin/env bash
# One command to see The Last Pet running on your machine:
#   ./demo.sh
# Starts a local chain (anvil), builds and deploys the contract, simulates a day of
# players, and opens the site at http://localhost:3000. Ctrl+C stops everything.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.foundry/bin:$PATH"

command -v anvil >/dev/null || { echo "Foundry is missing. Install it from https://getfoundry.sh, then run ./demo.sh again."; exit 1; }
command -v npm >/dev/null || { echo "Node.js is missing. Install Node 20+ and run ./demo.sh again."; exit 1; }

if cast block-number --rpc-url http://127.0.0.1:8545 >/dev/null 2>&1; then
  echo "Something is already running on port 8545. Stop it (or your other anvil) and try again."; exit 1
fi

echo "▸ starting local chain"
anvil --silent &
ANVIL_PID=$!
trap 'kill $ANVIL_PID 2>/dev/null' EXIT
until cast block-number --rpc-url http://127.0.0.1:8545 >/dev/null 2>&1; do sleep 0.2; done

echo "▸ building contract"
(cd contracts && forge build --quiet)

echo "▸ installing site dependencies (first run only)"
(cd web && [ -d node_modules ] || npm install --no-audit --no-fund)

echo "▸ hatching the pet and simulating a day of players"
(cd web && node scripts/seed-local.mjs ../contracts/out/LastPet.sol/LastPet.json --name "${PET_NAME:-Blob}" --write-env)

echo "▸ site: http://localhost:${PORT:-3000}  (pick a dev wallet top right)"
cd web && npx next dev -p "${PORT:-3000}"
