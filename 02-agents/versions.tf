terraform {
  required_version = ">= 1.11"
  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "~> 0.1.0"
    }
  }
}

# Workspace identity. Locally: an `ant auth login` profile for the workspace,
# or ANTHROPIC_API_KEY from a key created in that workspace.
# In CI: the federation profile named by ANTHROPIC_PROFILE.
# workspace_id makes the provider stop if the credential acts in another workspace.
provider "anthropic" {
  organization_id = var.organization_id
  workspace_id    = var.workspace_id
}
