# Remote state: Azure Blob, Entra ID auth only (shared keys are disabled).
# Locally this uses your az login; in CI, GitHub OIDC (ARM_USE_OIDC=true).
# Created by bootstrap/azure-state.sh.
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-claude-platform-tfstate"
    storage_account_name = "stclaudetf2dc340ff"
    container_name       = "tfstate"
    key                  = "02-agents.tfstate"
    use_azuread_auth     = true
  }
}
