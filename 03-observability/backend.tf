terraform {
  backend "azurerm" {
    resource_group_name  = "rg-claude-platform-tfstate"
    storage_account_name = "stclaudetf2dc340ff"
    container_name       = "tfstate"
    key                  = "03-observability.tfstate"
    use_azuread_auth     = true
  }
}
