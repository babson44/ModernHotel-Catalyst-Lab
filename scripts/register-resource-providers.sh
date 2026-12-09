#!/usr/bin/env bash
# Registers the Azure resource providers used by the ModernHotel Catalyst Lab (run once per subscription).
# Usage: ./scripts/register-resource-providers.sh [subscription-id]
set -euo pipefail

providers=(
  Microsoft.Migrate Microsoft.OffAzure Microsoft.DependencyMap Microsoft.ApplicationMigration
  Microsoft.DataReplication Microsoft.RecoveryServices Microsoft.HybridCompute Microsoft.KeyVault Microsoft.Compute Microsoft.Network
  Microsoft.Storage Microsoft.OperationalInsights Microsoft.Sql Microsoft.DBforPostgreSQL Microsoft.Web Microsoft.App
  Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.DataMigration Microsoft.StorageMover
)

command -v az >/dev/null || { echo "Azure CLI (az) is required: https://aka.ms/azcli"; exit 1; }
if [[ $# -ge 1 ]]; then az account set --subscription "$1"; fi
echo "Subscription: $(az account show --query name -o tsv) ($(az account show --query id -o tsv))"

for p in "${providers[@]}"; do
  state="$(az provider show --namespace "$p" --query registrationState -o tsv 2>/dev/null || echo NotRegistered)"
  if [[ "$state" == "Registered" ]]; then
    printf '%-34s already registered\n' "$p"
  else
    printf '%-34s registering...\n' "$p"
    az provider register --namespace "$p" >/dev/null
  fi
done

for i in $(seq 1 45); do
  pending=()
  for p in "${providers[@]}"; do
    [[ "$(az provider show --namespace "$p" --query registrationState -o tsv 2>/dev/null)" == "Registered" ]] || pending+=("$p")
  done
  [[ ${#pending[@]} -eq 0 ]] && { echo "All resource providers are registered."; exit 0; }
  echo "Waiting for: ${pending[*]}"
  sleep 20
done
echo "WARNING: still registering: ${pending[*]} (usually fine; re-run later to confirm)."
