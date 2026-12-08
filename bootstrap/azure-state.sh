#!/usr/bin/env bash
# One-time bootstrap: Azure Blob backend for Terraform state + a keyless
# GitHub Actions identity (Entra app with federated credentials).
# Idempotent: safe to re-run.
#
# Usage: SUBSCRIPTION_ID=... GITHUB_REPO=owner/name ./bootstrap/azure-state.sh
set -euo pipefail

: "${SUBSCRIPTION_ID:?set SUBSCRIPTION_ID}"
: "${GITHUB_REPO:?set GITHUB_REPO (owner/name)}"
LOCATION="${LOCATION:-canadacentral}"
RG="${RG:-rg-claude-platform-tfstate}"
APP_NAME="${APP_NAME:-gh-claude-platform-as-code}"
CONTAINER="tfstate"
# Storage account names are global: 3-24 lowercase alphanumerics.
SA="${SA:-stclaudetf$(echo -n "$SUBSCRIPTION_ID" | shasum | cut -c1-8)}"

az account set -s "$SUBSCRIPTION_ID"

az group create -n "$RG" -l "$LOCATION" --tags purpose=terraform-state repo="$GITHUB_REPO" -o none

if ! az storage account show -n "$SA" -g "$RG" -o none 2>/dev/null; then
  az storage account create -n "$SA" -g "$RG" -l "$LOCATION" \
    --sku Standard_ZRS --kind StorageV2 \
    --min-tls-version TLS1_2 --https-only true \
    --allow-blob-public-access false \
    --allow-shared-key-access false \
    -o none
fi

# Versioning + soft delete: state is recoverable after a bad apply or delete.
az storage account blob-service-properties update -n "$SA" -g "$RG" \
  --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30 \
  -o none

SA_ID=$(az storage account show -n "$SA" -g "$RG" --query id -o tsv)

# Data-plane access is Entra-only (shared keys are off), so the caller needs a data role.
ME=$(az ad signed-in-user show --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none 2>/dev/null || true

az storage container create -n "$CONTAINER" --account-name "$SA" --auth-mode login -o none

# --- GitHub Actions identity ------------------------------------------------
APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
if [ -z "$APP_ID" ]; then
  APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
fi
az ad sp show --id "$APP_ID" -o none 2>/dev/null || az ad sp create --id "$APP_ID" -o none
SP_OID=$(az ad sp show --id "$APP_ID" --query id -o tsv)

# GitHub OIDC subjects now embed immutable IDs:
#   repo:<owner>@<owner_id>/<repo>@<repo_id>:environment:<env>
# A renamed or re-created repo/owner can't reuse them.
OWNER="${GITHUB_REPO%%/*}"; NAME_="${GITHUB_REPO##*/}"
REPO_ID=$(gh api "repos/$GITHUB_REPO" --jq .id)
OWNER_ID=$(gh api "repos/$GITHUB_REPO" --jq .owner.id)
SUBJECT_PREFIX="repo:$OWNER@$OWNER_ID/$NAME_@$REPO_ID"

# Only jobs that run in these GitHub environments can sign in.
for ENV in plan production org-admin; do
  NAME="gh-env-$ENV"
  # Recreate so a changed subject format is picked up on re-run.
  az ad app federated-credential delete --id "$APP_ID" --federated-credential-id "$NAME" -o none 2>/dev/null || true
  az ad app federated-credential create --id "$APP_ID" --parameters "{
    \"name\": \"$NAME\",
    \"issuer\": \"https://token.actions.githubusercontent.com\",
    \"subject\": \"$SUBJECT_PREFIX:environment:$ENV\",
    \"audiences\": [\"api://AzureADTokenExchange\"]
  }" -o none
done

# Least privilege: blob data on this one container, nothing else in the subscription.
az role assignment create --assignee-object-id "$SP_OID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" \
  --scope "$SA_ID/blobServices/default/containers/$CONTAINER" -o none 2>/dev/null || true

# Observability resource group (03-observability): the pipeline may manage
# resources and grant roles *inside this group only*.
OBS_RG="${OBS_RG:-rg-claude-platform-observability}"
az group create -n "$OBS_RG" -l "$LOCATION" --tags purpose=claude-observability repo="$GITHUB_REPO" -o none
OBS_RG_ID=$(az group show -n "$OBS_RG" --query id -o tsv)
for ROLE in "Contributor" "Role Based Access Control Administrator" "Key Vault Secrets Officer"; do
  az role assignment create --assignee-object-id "$SP_OID" --assignee-principal-type ServicePrincipal \
    --role "$ROLE" --scope "$OBS_RG_ID" -o none 2>/dev/null || true
done
# Same for the admin running the one-time secret seeding.
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Key Vault Secrets Officer" --scope "$OBS_RG_ID" -o none 2>/dev/null || true

cat <<EOF

Backend ready. GitHub repository variables:
  ARM_CLIENT_ID=$APP_ID
  ARM_TENANT_ID=$(az account show --query tenantId -o tsv)
  ARM_SUBSCRIPTION_ID=$SUBSCRIPTION_ID
  TFSTATE_RESOURCE_GROUP=$RG
  TFSTATE_STORAGE_ACCOUNT=$SA
EOF
