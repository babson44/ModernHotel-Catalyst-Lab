#!/usr/bin/env bash
# Registers the resource providers and preview features the ModernHotel Catalyst Lab needs (run once per subscription).
# The list lives in scripts/lab-requirements.json (downloaded from GitHub if this script runs on its own).
# Usage: ./scripts/register-resource-providers.sh [subscription-id]
# Needs az and jq (both preinstalled in Azure Cloud Shell).
set -euo pipefail

REQ_URL="https://raw.githubusercontent.com/babson44/ModernHotel-Catalyst-Lab/main/scripts/lab-requirements.json"
GROUPS_RE="${LAB_GROUPS:-deploy|catalyst|waves|foundry}"
TIMEOUT_MIN="${TIMEOUT_MIN:-15}"

command -v az >/dev/null || { echo "Azure CLI (az) is required: https://aka.ms/azcli"; exit 1; }
command -v jq >/dev/null || { echo "jq is required (preinstalled in Azure Cloud Shell)"; exit 1; }
if [[ $# -ge 1 ]]; then az account set --subscription "$1"; fi
echo "Subscription: $(az account show --query name -o tsv) ($(az account show --query id -o tsv))"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
req_file="$script_dir/lab-requirements.json"
if [[ ! -f "$req_file" ]]; then
  req_file="$(mktemp)"
  echo "lab-requirements.json not found next to the script; downloading $REQ_URL"
  curl -fsSL "$REQ_URL" -o "$req_file"
fi

mapfile -t providers < <(jq -r --arg g "$GROUPS_RE" '.providers[] | select(.group | test("^(" + $g + ")$")) | .namespace' "$req_file")
mapfile -t features < <(jq -r --arg g "$GROUPS_RE" '.features[] | select(.group | test("^(" + $g + ")$")) | "\(.namespace)/\(.name)"' "$req_file")

feature_state() { az feature show --namespace "${1%%/*}" --name "${1#*/}" --query properties.state -o tsv 2>/dev/null || echo NotRegistered; }
provider_state() { az provider show --namespace "$1" --query registrationState -o tsv 2>/dev/null || echo NotRegistered; }

# 1. Feature flags first (slowest). Only required on internal/MCAPS subscriptions; failures elsewhere are harmless.
for f in "${features[@]}"; do
  if [[ "$(feature_state "$f")" == "Registered" ]]; then
    printf '%-60s already registered\n' "feature $f"
  else
    printf '%-60s registering...\n' "feature $f"
    az feature register --namespace "${f%%/*}" --name "${f#*/}" -o none 2>/dev/null ||
      echo "WARNING: could not register feature $f (only required on internal/MCAPS subscriptions)."
  fi
done

# 2. Providers.
for p in "${providers[@]}"; do
  if [[ "$(provider_state "$p")" == "Registered" ]]; then
    printf '%-60s already registered\n' "$p"
  else
    printf '%-60s registering...\n' "$p"
    az provider register --namespace "$p" -o none
  fi
done

# 3. Wait. A feature flag only takes effect after its provider is registered again.
declare -A reregistered=()
pending=()
for _ in $(seq 1 $((TIMEOUT_MIN * 3))); do
  pending=()
  for f in "${features[@]}"; do
    s="$(feature_state "$f")"
    if [[ "$s" != "Registered" ]]; then pending+=("feature $f ($s)"); continue; fi
    if [[ -z "${reregistered[$f]:-}" ]]; then
      echo "Feature $f is Registered; re-registering ${f%%/*} so it takes effect."
      az provider register --namespace "${f%%/*}" -o none
      reregistered[$f]=1
    fi
  done
  for p in "${providers[@]}"; do
    [[ "$(provider_state "$p")" == "Registered" ]] || pending+=("$p")
  done
  [[ ${#pending[@]} -eq 0 ]] && { echo "All resource providers and features are registered."; exit 0; }
  echo "Waiting for: ${pending[*]}"
  sleep 20
done
echo "WARNING: still pending after $TIMEOUT_MIN minutes: ${pending[*]}. Feature flags can stay Pending for a while; re-run later and deploy once everything shows Registered."