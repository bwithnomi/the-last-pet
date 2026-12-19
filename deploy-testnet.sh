#!/usr/bin/env bash
# Hatch the real pet on a public testnet. There is exactly one shot per pet, so this script
# refuses to run twice for the same network.
#
#   PET_NAME="Blob" ./deploy-testnet.sh              # Base Sepolia (default)
#   PET_NAME="Blob" NETWORK=sepolia ./deploy-testnet.sh
#   ./deploy-testnet.sh --dry-run                    # simulate only, spends nothing
#
# Signs with the Foundry keystore "last-pet-deployer" (password in contracts/.deployer-password).
# Override with DEPLOYER_ACCOUNT / DEPLOYER_PASSWORD_FILE.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.foundry/bin:$PATH"

NETWORK="${NETWORK:-base_sepolia}"
ACCOUNT="${DEPLOYER_ACCOUNT:-last-pet-deployer}"
PASSWORD_FILE="${DEPLOYER_PASSWORD_FILE:-$PWD/contracts/.deployer-password}"
DRY_RUN=false
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=true

case "$NETWORK" in
  base_sepolia) CHAIN_ID=84532;    WEB_CHAIN=baseSepolia; EXPLORER=https://sepolia.basescan.org ;;
  sepolia)      CHAIN_ID=11155111; WEB_CHAIN=sepolia;     EXPLORER=https://sepolia.etherscan.io ;;
  *) echo "NETWORK must be base_sepolia or sepolia"; exit 1 ;;
esac
RPC="${RPC_URL:-$NETWORK}"   # a foundry.toml alias, or pass your own Alchemy/Infura URL in RPC_URL
RECORD="deployments/$NETWORK.json"

command -v forge >/dev/null || { echo "Foundry is missing: https://getfoundry.sh"; exit 1; }
[[ -f "$PASSWORD_FILE" ]] || { echo "No password file at $PASSWORD_FILE"; exit 1; }

if [[ -f "$RECORD" && "$DRY_RUN" == false ]]; then
  echo "A pet already lives (or lies buried) on $NETWORK:"; cat "$RECORD"
  echo "Every pet is a single shot. Delete $RECORD only if you really mean to hatch a new one."
  exit 1
fi

DEPLOYER=$(cast wallet address --account "$ACCOUNT" --password-file "$PASSWORD_FILE")
RPC_URL_RESOLVED=$(cd contracts && forge config --json | python3 -c "import json,sys; c=json.load(sys.stdin); print(c.get('rpc_endpoints',{}).get('$RPC','$RPC'))")
BALANCE=$(cast balance "$DEPLOYER" --rpc-url "$RPC_URL_RESOLVED")
echo "Network:  $NETWORK (chain $CHAIN_ID)"
echo "Deployer: $DEPLOYER"
echo "Balance:  $(cast from-wei "$BALANCE") ETH"

if [[ "$DRY_RUN" == false ]]; then
  [[ -n "${PET_NAME:-}" ]] || { echo "Set PET_NAME. It is carved into the contract forever."; exit 1; }
  [[ "$BALANCE" != "0" ]] || { echo "The deployer has no testnet ETH yet. Fund $DEPLOYER from a faucet first."; exit 1; }
fi

ARGS=(script script/Deploy.s.sol --rpc-url "$RPC_URL_RESOLVED" --account "$ACCOUNT" --password-file "$PASSWORD_FILE" --sender "$DEPLOYER")
if [[ "$DRY_RUN" == true ]]; then
  (cd contracts && PET_NAME="${PET_NAME:-Blob}" forge "${ARGS[@]}")
  echo; echo "Dry run only. Nothing was sent."
  exit 0
fi

(cd contracts && PET_NAME="$PET_NAME" forge "${ARGS[@]}" --broadcast)

PET=$(python3 -c "import json; r=json.load(open('contracts/broadcast/Deploy.s.sol/$CHAIN_ID/run-latest.json')); print([t['contractAddress'] for t in r['transactions'] if t.get('contractName')=='LastPet'][0])")
PET=$(cast to-check-sum-address "$PET")
TX=$(python3 -c "import json; r=json.load(open('contracts/broadcast/Deploy.s.sol/$CHAIN_ID/run-latest.json')); print(r['receipts'][0]['transactionHash'])")

mkdir -p deployments
cat > "$RECORD" <<EOF
{
  "network": "$NETWORK",
  "chainId": $CHAIN_ID,
  "name": $(python3 -c "import json,sys; print(json.dumps(sys.argv[1]))" "$PET_NAME"),
  "address": "$PET",
  "deployTx": "$TX",
  "deployedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF

printf 'NEXT_PUBLIC_CHAIN=%s\nNEXT_PUBLIC_PET_ADDRESS=%s\n' "$WEB_CHAIN" "$PET" > web/.env.local

echo
echo "▸ verifying source on Sourcify (no API key needed)"
(cd contracts && forge verify-contract "$PET" src/LastPet.sol:LastPet --chain "$CHAIN_ID" --verifier sourcify \
  --constructor-args "$(cast abi-encode 'constructor(string)' "$PET_NAME")" --watch) || echo "Verification failed; the pet is alive anyway. You can retry later."

# If the repo is linked to Vercel (.vercel), point the live site at the new pet and redeploy.
# Commands run from the repo root: the Vercel project's root directory is web/.
VERCEL_BIN="$(command -v vercel || echo "$HOME/.local/share/vercel-cli/node_modules/.bin/vercel")"
if [[ -d .vercel && -x "$VERCEL_BIN" ]]; then
  echo
  echo "▸ pointing the live site at the new pet"
  if ( true \
      && "$VERCEL_BIN" env rm NEXT_PUBLIC_CHAIN production --yes </dev/null >/dev/null 2>&1; \
         "$VERCEL_BIN" env rm NEXT_PUBLIC_PET_ADDRESS production --yes </dev/null >/dev/null 2>&1; \
         printf '%s' "$WEB_CHAIN" | "$VERCEL_BIN" env add NEXT_PUBLIC_CHAIN production >/dev/null \
      && printf '%s' "$PET" | "$VERCEL_BIN" env add NEXT_PUBLIC_PET_ADDRESS production >/dev/null \
      && "$VERCEL_BIN" deploy --prod --yes </dev/null >/dev/null); then
    echo "   Live site redeployed and now shows $PET_NAME."
  else
    echo "   Couldn't update Vercel; set the two variables below by hand and redeploy."
  fi
fi

echo
echo "🐣 $PET_NAME is alive at $PET"
echo "   $EXPLORER/address/$PET"
echo "   Record saved to $RECORD (commit it: it's your public proof of which pet is the real one)."
echo "   web/.env.local now points at it. Vercel needs:"
echo "     NEXT_PUBLIC_CHAIN=$WEB_CHAIN"
echo "     NEXT_PUBLIC_PET_ADDRESS=$PET"
echo
echo "The clock is running. Someone has to feed it within 24 hours."
