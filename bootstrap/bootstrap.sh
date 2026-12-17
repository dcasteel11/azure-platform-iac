#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# One-time bootstrap: remote state storage and the GitHub OIDC identity
#
# Terraform cannot create the storage account that holds its own state, and
# GitHub Actions cannot log in to Azure until an identity exists. This script
# solves both chicken-and-egg problems once, with the Azure CLI, so everything
# after it is managed by Terraform.
#
# What it creates (all free or a few cents a month):
#   1. Resource group      rg-<workload>-tfstate-<region>-<instance>
#   2. Storage account     st<workload>tfstate<region><instance><suffix>
#                          - blob versioning and 30 day soft delete
#                          - Entra ID auth only (shared keys turned off)
#                          - TLS 1.2, HTTPS only, no public blob access
#   3. Blob container      tfstate
#   4. Entra app + service principal for GitHub Actions, with federated
#      credentials (OIDC) for the main branch, pull requests and the
#      "dev" and "production" environments. No client secret is ever created.
#   5. Role assignments    For the GitHub identity: Contributor and
#                          Resource Policy Contributor on the subscription,
#                          Role Based Access Control Administrator limited by
#                          a condition to Key Vault roles, and Storage Blob
#                          Data Contributor on the state account. For you:
#                          Storage Blob Data Contributor on the state account.
#   6. Custom role         "Resource Lock Operator (<workload>)": only the
#                          three Microsoft.Authorization/locks actions,
#                          assigned to the GitHub identity for prod's delete
#                          locks.
#
# Run it in Azure Cloud Shell (Bash), signed in as an Owner of the subscription:
#   GITHUB_REPO=<owner>/<repo> ./bootstrap/bootstrap.sh
#
# It is safe to run again: every step checks whether the thing already exists.
# Nothing it prints is a secret, but the IDs are still kept out of Git.
# -----------------------------------------------------------------------------
set -euo pipefail

# --- Inputs (override with environment variables) ----------------------------
GITHUB_REPO="${GITHUB_REPO:?Set GITHUB_REPO to <owner>/<repo>, for example GITHUB_REPO=myname/azure-platform-iac}"
WORKLOAD="${WORKLOAD:-plat}"
LOCATION="${LOCATION:-eastus}"
INSTANCE="${INSTANCE:-001}"
STATE_CONTAINER="${STATE_CONTAINER:-tfstate}"
# GitHub environments whose jobs may log in, separated by spaces. deploy.yml
# applies dev in "dev" and prod in "production" (ADR 0022).
GITHUB_ENVIRONMENTS="${GITHUB_ENVIRONMENTS:-dev production}"
APP_NAME="${APP_NAME:-github-${GITHUB_REPO//\//-}}"
SUBJECT_FORMAT="${SUBJECT_FORMAT:-id}"

# Short region codes, the same map as modules/naming/main.tf.
case "${LOCATION}" in
  eastus) REGION="eus" ;;
  eastus2) REGION="eus2" ;;
  centralus) REGION="cus" ;;
  westus2) REGION="wus2" ;;
  westus3) REGION="wus3" ;;
  northeurope) REGION="neu" ;;
  westeurope) REGION="weu" ;;
  uksouth) REGION="uks" ;;
  *)
    echo "Unsupported LOCATION '${LOCATION}'. Use one of the regions in modules/naming/main.tf." >&2
    exit 1
    ;;
esac

log() { printf '\n==> %s\n' "$*"; }

# --- Who and where ------------------------------------------------------------
log "Checking Azure CLI sign-in"
SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"
SUBSCRIPTION_NAME="$(az account show --query name -o tsv)"
echo "Subscription: ${SUBSCRIPTION_NAME}"

# Storage account names are global across all of Azure, so add a short suffix
# derived from the subscription ID. It is the same on every run (idempotent)
# and different for every subscription.
SUFFIX="${UNIQUE_SUFFIX:-$(printf '%s' "${SUBSCRIPTION_ID}" | sha256sum | cut -c1-4)}"

RESOURCE_GROUP="rg-${WORKLOAD}-tfstate-${REGION}-${INSTANCE}"
STORAGE_ACCOUNT="st${WORKLOAD}tfstate${REGION}${INSTANCE}${SUFFIX}"
if ((${#STORAGE_ACCOUNT} > 24)); then
  echo "Storage account name '${STORAGE_ACCOUNT}' is longer than 24 characters. Use a shorter WORKLOAD or UNIQUE_SUFFIX." >&2
  exit 1
fi

# Same required tags as modules/naming, so Azure Policy (step 10) accepts them.
TAGS=(environment=shared "workload=${WORKLOAD}" owner=platform-team cost-center=lab managed-by=bootstrap-script)

# --- 1. Resource group ----------------------------------------------------------
log "Resource group ${RESOURCE_GROUP}"
az group create \
  --name "${RESOURCE_GROUP}" \
  --location "${LOCATION}" \
  --tags "${TAGS[@]}" \
  --output none

# --- 2. Storage account ---------------------------------------------------------
log "Storage account ${STORAGE_ACCOUNT}"
if ! az storage account show --name "${STORAGE_ACCOUNT}" --resource-group "${RESOURCE_GROUP}" --output none 2>/dev/null; then
  az storage account create \
    --name "${STORAGE_ACCOUNT}" \
    --resource-group "${RESOURCE_GROUP}" \
    --location "${LOCATION}" \
    --sku Standard_LRS \
    --kind StorageV2 \
    --min-tls-version TLS1_2 \
    --https-only true \
    --allow-blob-public-access false \
    --allow-shared-key-access false \
    --tags "${TAGS[@]}" \
    --output none
else
  echo "Already exists"
fi
STORAGE_ID="$(az storage account show --name "${STORAGE_ACCOUNT}" --resource-group "${RESOURCE_GROUP}" --query id -o tsv)"

# Versioning keeps every previous state file, so a bad apply can be rolled back.
# Soft delete protects against deleting the state blob or the whole container.
az storage account blob-service-properties update \
  --account-name "${STORAGE_ACCOUNT}" \
  --resource-group "${RESOURCE_GROUP}" \
  --enable-versioning true \
  --enable-delete-retention true \
  --delete-retention-days 30 \
  --enable-container-delete-retention true \
  --container-delete-retention-days 30 \
  --output none

# Assign a role only if it is not already there.
assign_role() {
  local assignee_object_id="$1" principal_type="$2" role="$3" scope="$4"
  local existing
  existing="$(az role assignment list --assignee "${assignee_object_id}" --role "${role}" --scope "${scope}" --query 'length(@)' -o tsv)"
  if [[ "${existing}" == "0" ]]; then
    az role assignment create \
      --assignee-object-id "${assignee_object_id}" \
      --assignee-principal-type "${principal_type}" \
      --role "${role}" \
      --scope "${scope}" \
      --output none
    echo "Assigned '${role}'"
  else
    echo "'${role}' already assigned"
  fi
}

# Shared keys are off, so even you need a data-plane role to touch the blobs.
log "Giving you Storage Blob Data Contributor on the state account"
ME_OBJECT_ID="$(az ad signed-in-user show --query id -o tsv)"
assign_role "${ME_OBJECT_ID}" User "Storage Blob Data Contributor" "${STORAGE_ID}"

# --- 3. Container -----------------------------------------------------------------
# New role assignments can take a few minutes to apply, so retry.
log "Container ${STATE_CONTAINER} (retries while the new role assignment applies)"
for attempt in $(seq 1 12); do
  if az storage container create \
    --name "${STATE_CONTAINER}" \
    --account-name "${STORAGE_ACCOUNT}" \
    --auth-mode login \
    --output none 2>/dev/null; then
    echo "Ready"
    break
  fi
  if ((attempt == 12)); then
    echo "Could not create the container. Wait a few minutes and run the script again." >&2
    exit 1
  fi
  sleep 15
done

# --- 4. GitHub OIDC identity ----------------------------------------------------
log "Entra app registration ${APP_NAME}"
APP_ID="$(az ad app list --display-name "${APP_NAME}" --query '[0].appId' -o tsv)"
if [[ -z "${APP_ID}" ]]; then
  APP_ID="$(az ad app create --display-name "${APP_NAME}" --query appId -o tsv)"
  echo "Created"
else
  echo "Already exists"
fi

SP_OBJECT_ID="$(az ad sp list --filter "appId eq '${APP_ID}'" --query '[0].id' -o tsv)"
if [[ -z "${SP_OBJECT_ID}" ]]; then
  SP_OBJECT_ID="$(az ad sp create --id "${APP_ID}" --query id -o tsv)"
fi

# One federated credential per kind of workflow run that may log in.
# GitHub puts the "subject" in its OIDC token; Entra ID only accepts tokens
# whose subject matches exactly, so other repos and branches cannot log in.
#
# Subject format: GitHub now puts the owner and repo numeric IDs in the subject
# of newer repos, for example
#   repo:octo-org@1234/my-repo@5678:pull_request
# instead of the older
#   repo:octo-org/my-repo:pull_request
# The IDs never change, so a deleted repo whose name is taken over by someone
# else cannot log in. The script reads both IDs from the public GitHub API.
# Set SUBJECT_FORMAT=name for an older repo that still sends the name-only
# format. A failed login prints the subject GitHub actually sent, so compare it
# with what this script prints if in doubt.
if [[ "${SUBJECT_FORMAT}" == "id" ]]; then
  log "Looking up GitHub IDs for ${GITHUB_REPO}"
  REPO_JSON="$(curl -fsS "https://api.github.com/repos/${GITHUB_REPO}")"
  OWNER_ID="$(jq -r '.owner.id' <<<"${REPO_JSON}")"
  REPO_ID="$(jq -r '.id' <<<"${REPO_JSON}")"
  SUBJECT_REPO="${GITHUB_REPO%%/*}@${OWNER_ID}/${GITHUB_REPO#*/}@${REPO_ID}"
else
  SUBJECT_REPO="${GITHUB_REPO}"
fi

# Create the credential, or fix its subject if an earlier run used another format.
add_federated_credential() {
  local name="$1" subject="$2"
  local params current
  params="$(printf '{"name":"%s","issuer":"https://token.actions.githubusercontent.com","subject":"%s","audiences":["api://AzureADTokenExchange"]}' "${name}" "${subject}")"
  current="$(az ad app federated-credential list --id "${APP_ID}" --query "[?name=='${name}'].subject | [0]" -o tsv)"
  if [[ -z "${current}" ]]; then
    az ad app federated-credential create --id "${APP_ID}" --parameters "${params}" --output none
    echo "Created '${name}': ${subject}"
  elif [[ "${current}" != "${subject}" ]]; then
    az ad app federated-credential update --id "${APP_ID}" --federated-credential-id "${name}" --parameters "${params}" --output none
    echo "Updated '${name}': ${subject} (was ${current})"
  else
    echo "'${name}' already correct: ${subject}"
  fi
}

log "Federated credentials for ${GITHUB_REPO}"
add_federated_credential "main-branch" "repo:${SUBJECT_REPO}:ref:refs/heads/main"
add_federated_credential "pull-requests" "repo:${SUBJECT_REPO}:pull_request"
read -r -a ENVIRONMENT_LIST <<<"${GITHUB_ENVIRONMENTS}"
for env_name in "${ENVIRONMENT_LIST[@]}"; do
  add_federated_credential "env-${env_name}" "repo:${SUBJECT_REPO}:environment:${env_name}"
done

# --- 5. Roles for the GitHub identity -----------------------------------------
# Contributor can create and change resources but cannot grant access to others
# and cannot assign Azure Policy. Two narrow extra roles cover what the
# Terraform code needs (roadmap step 10, ADR 0011):
#   - Resource Policy Contributor: create and change policy assignments.
#   - Role Based Access Control Administrator, with a condition (below) that
#     only allows granting and removing the built-in Key Vault roles. Without
#     the condition this role could grant anything, including Owner.
log "Roles for the GitHub identity"
SUBSCRIPTION_SCOPE="/subscriptions/${SUBSCRIPTION_ID}"
assign_role "${SP_OBJECT_ID}" ServicePrincipal "Contributor" "${SUBSCRIPTION_SCOPE}"
assign_role "${SP_OBJECT_ID}" ServicePrincipal "Storage Blob Data Contributor" "${STORAGE_ID}"
assign_role "${SP_OBJECT_ID}" ServicePrincipal "Resource Policy Contributor" "${SUBSCRIPTION_SCOPE}"

# The Key Vault roles the pipeline may hand out. Keep this list the same as the
# role_assignments validation in modules/key-vault/variables.tf. Role GUIDs are
# looked up by name so no IDs are hard-coded here.
KEY_VAULT_ROLES=(
  "Key Vault Administrator"
  "Key Vault Reader"
  "Key Vault Secrets Officer"
  "Key Vault Secrets User"
  "Key Vault Crypto Officer"
  "Key Vault Crypto User"
  "Key Vault Crypto Service Encryption User"
  "Key Vault Certificates Officer"
  "Key Vault Certificate User"
)
ROLE_GUIDS=()
for role in "${KEY_VAULT_ROLES[@]}"; do
  guid="$(az role definition list --name "${role}" --query '[0].name' -o tsv)"
  if [[ -z "${guid}" ]]; then
    echo "Built-in role '${role}' not found." >&2
    exit 1
  fi
  ROLE_GUIDS+=("${guid}")
done
ROLE_GUID_LIST="$(IFS=,; echo "${ROLE_GUIDS[*]}")"

# Azure ABAC condition (version 2.0) for delegating role assignments: a write
# (grant) is allowed only when the role being granted is in the list, and a
# delete (removal) only when the role being removed is in the list. Every
# other action of the role is not affected.
RBAC_CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${ROLE_GUID_LIST}})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${ROLE_GUID_LIST}}))"

RBAC_ADMIN_ROLE="Role Based Access Control Administrator"
existing_condition="$(az role assignment list --assignee "${SP_OBJECT_ID}" --role "${RBAC_ADMIN_ROLE}" --scope "${SUBSCRIPTION_SCOPE}" --query '[0].condition' -o tsv)"
if [[ -z "${existing_condition}" ]]; then
  # Also covers an assignment without any condition (shown as empty): that
  # would be too broad, so stop and let a person remove it.
  if [[ "$(az role assignment list --assignee "${SP_OBJECT_ID}" --role "${RBAC_ADMIN_ROLE}" --scope "${SUBSCRIPTION_SCOPE}" --query 'length(@)' -o tsv)" != "0" ]]; then
    echo "'${RBAC_ADMIN_ROLE}' is already assigned WITHOUT a condition. Remove it in the portal (Access control > Role assignments) and run the script again." >&2
    exit 1
  fi
  az role assignment create \
    --assignee-object-id "${SP_OBJECT_ID}" \
    --assignee-principal-type ServicePrincipal \
    --role "${RBAC_ADMIN_ROLE}" \
    --scope "${SUBSCRIPTION_SCOPE}" \
    --condition "${RBAC_CONDITION}" \
    --condition-version "2.0" \
    --description "GitHub pipeline may only grant or remove Key Vault roles" \
    --output none
  echo "Assigned '${RBAC_ADMIN_ROLE}' (Key Vault roles only)"
else
  echo "'${RBAC_ADMIN_ROLE}' already assigned with a condition"
fi

# --- 6. Lock role for the GitHub identity (step 23, ADR 0024) ----------------
# prod's resource groups carry CanNotDelete locks managed by Terraform.
# Contributor can read locks but cannot create or remove them, and the only
# built-in roles that can (Owner, User Access Administrator) could also grant
# any access. So the pipeline gets a tiny custom role with exactly the three
# lock actions. The role name includes the workload because custom role names
# must be unique in the tenant.
LOCK_ROLE="${LOCK_ROLE:-Resource Lock Operator (${WORKLOAD})}"
log "Custom role '${LOCK_ROLE}'"
if [[ "$(az role definition list --custom-role-only true --name "${LOCK_ROLE}" --query 'length(@)' -o tsv)" == "0" ]]; then
  az role definition create --output none --role-definition "$(cat <<JSON
{
  "Name": "${LOCK_ROLE}",
  "IsCustom": true,
  "Description": "Create, read and remove management locks. Used by the azure-platform-iac pipeline for prod delete locks.",
  "Actions": [
    "Microsoft.Authorization/locks/read",
    "Microsoft.Authorization/locks/write",
    "Microsoft.Authorization/locks/delete"
  ],
  "NotActions": [],
  "AssignableScopes": ["${SUBSCRIPTION_SCOPE}"]
}
JSON
)"
  echo "Created '${LOCK_ROLE}'"
  # A new role definition can take a minute to be usable in an assignment.
  for attempt in 1 2 3 4 5 6; do
    if [[ "$(az role definition list --custom-role-only true --name "${LOCK_ROLE}" --query 'length(@)' -o tsv)" != "0" ]]; then
      break
    fi
    echo "Waiting for the role to appear (${attempt}/6)"
    sleep 10
  done
else
  echo "'${LOCK_ROLE}' already exists"
fi
assign_role "${SP_OBJECT_ID}" ServicePrincipal "${LOCK_ROLE}" "${SUBSCRIPTION_SCOPE}"

# --- Output -------------------------------------------------------------------------
cat >backend.hcl <<EOF
# Generated by bootstrap/bootstrap.sh. Not committed (see .gitignore).
resource_group_name  = "${RESOURCE_GROUP}"
storage_account_name = "${STORAGE_ACCOUNT}"
container_name       = "${STATE_CONTAINER}"
key                  = "platform.dev.tfstate"
EOF

cat <<EOF

==> Done

1. Add these as repository secrets in GitHub
   (Settings > Secrets and variables > Actions > New repository secret).
   They are identifiers, not passwords, but they stay out of the code.

   AZURE_CLIENT_ID        ${APP_ID}
   AZURE_TENANT_ID        ${TENANT_ID}
   AZURE_SUBSCRIPTION_ID  ${SUBSCRIPTION_ID}

2. Add these as repository variables (same page, Variables tab):

   TFSTATE_RESOURCE_GROUP   ${RESOURCE_GROUP}
   TFSTATE_STORAGE_ACCOUNT  ${STORAGE_ACCOUNT}
   TFSTATE_CONTAINER        ${STATE_CONTAINER}

3. Use the remote state from your own shell:

   export ARM_SUBSCRIPTION_ID=${SUBSCRIPTION_ID}
   terraform init -backend-config=backend.hcl
   terraform plan

4. Protect the GitHub environments (dev and production): either run the
   Terraform in github/ from your own computer (see github/README.md), or
   follow docs/getting-started.md step 5 in the GitHub settings.

backend.hcl was written to the current folder.
EOF
