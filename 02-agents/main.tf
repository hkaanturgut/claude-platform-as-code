data "anthropic_models" "active" {
  model_lifecycle = ["active"]
}

locals {
  model_ids = [for m in data.anthropic_models.active.items : m.id]
}

# Sandbox with egress locked down: no package registries, no arbitrary hosts.
resource "anthropic_beta_environment" "locked" {
  name                = "locked-down"
  description         = "No outbound access except hosts listed here."
  deletion_protection = var.deletion_protection
  config = {
    cloud = {
      networking = {
        limited = {
          allow_package_managers = false
          allow_mcp_servers      = false
          allowed_hosts          = []
        }
      }
    }
  }
}

resource "anthropic_beta_vault" "tools" {
  display_name        = "agents-lab tools"
  deletion_protection = var.deletion_protection
  metadata            = { managed_by = "terraform" }
}

resource "anthropic_beta_vault_credential" "mcp" {
  count        = var.mcp_server_url == null ? 0 : 1
  vault_id     = anthropic_beta_vault.tools.id
  display_name = "MCP bearer"
  auth = {
    static_bearer = {
      mcp_server_url   = var.mcp_server_url
      token_wo         = var.mcp_token
      token_wo_version = 1 # bump to rotate; Terraform can't see the value change
    }
  }
}

resource "anthropic_beta_agent" "reviewer" {
  name                = "iac-reviewer"
  description         = "Reviews Terraform plans for risky changes."
  deletion_protection = var.deletion_protection
  model               = { id = var.model }
  system              = <<-EOT
    You review Terraform plan output. Flag destroys, replacements, IAM widening,
    public network exposure and secrets in plain text. Answer with a short
    risk table: resource, change, risk, why. Do not approve anything yourself.
  EOT
  tools               = [{ agent_toolset_20260401 = {} }]
  metadata            = { managed_by = "terraform" }

  lifecycle {
    precondition {
      condition     = contains(local.model_ids, var.model)
      error_message = "Model ${var.model} is not an active model in this workspace."
    }
  }
}
