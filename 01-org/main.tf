data "anthropic_organization" "this" {}

# --- Workspace: the blast-radius boundary for agents and keys ---------------
resource "anthropic_workspace" "lab" {
  name                = var.name
  display_color       = "#6C5BB9"
  deletion_protection = var.deletion_protection
  tags = {
    managed_by = "terraform"
    repo       = "claude-platform-as-code"
  }
}

# --- CI identity: a service account with no stored key ----------------------
resource "anthropic_service_account" "ci" {
  name                = "${var.name}-ci"
  description         = "Deploys ${var.name} agents from GitHub Actions via OIDC."
  deletion_protection = var.deletion_protection

  # A rename replaces the account; the old one can't be archived while a rule targets it.
  lifecycle {
    create_before_destroy = true
  }
}

resource "anthropic_workspace_service_account" "ci" {
  workspace_id       = anthropic_workspace.lab.id
  service_account_id = anthropic_service_account.ci.id
  workspace_role     = "workspace_developer"
}

# --- Workload Identity Federation: GitHub Actions -> service account --------
resource "anthropic_federation_issuer" "github" {
  name                = "github-actions"
  issuer_url          = "https://token.actions.githubusercontent.com"
  deletion_protection = var.deletion_protection
}

# Only a push to main in this exact repo (matched by immutable numeric IDs, not
# names) can exchange its OIDC token. PRs from forks, pull_request_target and
# workflow_run events don't match.
resource "anthropic_federation_rule" "deploy" {
  name      = "${var.name}-deploy"
  issuer_id = anthropic_federation_issuer.github.id
  match = {
    audience = "https://api.anthropic.com"
    claims = {
      repository_id       = var.github_repository_id
      repository_owner_id = var.github_repository_owner_id
      ref                 = "refs/heads/main"
      event_name          = "push"
    }
  }
  oauth_scope            = "workspace:developer"
  token_lifetime_seconds = 900
  target = {
    service_account = { service_account_id = anthropic_service_account.ci.id }
  }
  workspace_id        = anthropic_workspace.lab.id
  deletion_protection = var.deletion_protection
}

# --- Optional governance ----------------------------------------------------
# Receivers live in 03-observability (Azure Container Apps).
data "terraform_remote_state" "obs" {
  count   = var.enable_observability ? 1 : 0
  backend = "azurerm"
  config = {
    resource_group_name  = "rg-claude-platform-tfstate"
    storage_account_name = "stclaudetf2dc340ff"
    container_name       = "tfstate"
    key                  = "03-observability.tfstate"
    use_azuread_auth     = true
  }
}

locals {
  obs = var.enable_observability ? data.terraform_remote_state.obs[0].outputs : null
}

# Traces of Messages API requests and Managed Agents sessions in agents-lab,
# metadata only, to the OTel collector. The bearer token is write-only.
resource "anthropic_beta_telemetry_destination" "otel" {
  count        = var.enable_observability ? 1 : 0
  display_name = "${var.name}-azure-monitor"
  endpoint_url = local.obs.otlp_endpoint_url
  workspaces   = { include = { workspace_ids = [anthropic_workspace.lab.id] } }
  traces       = { content_mode = "metadata_only" }

  headers_wo         = { authorization = "Bearer ${var.otlp_bearer_token}" }
  headers_wo_version = var.otlp_bearer_token_version
}

# Organization events. Terraform never sees the signing secret: regenerate it
# once and pipe it straight into Key Vault (README > Bootstrap).
# Off by default: this org gets 404 from /v1/organizations/webhooks (even GET),
# so the API isn't enabled for it yet.
resource "anthropic_beta_organization_webhook" "org" {
  count       = var.enable_observability && var.enable_org_webhook ? 1 : 0
  name        = "${var.name}-org-events"
  description = "Organization events to the Azure webhook receiver."
  url         = "${local.obs.webhook_base_url}/org"
  enabled_events = [
    "user_profile.enforcement_action_opened",
    "user_profile.enforcement_action_resolved",
  ]
}

resource "anthropic_beta_spend_limit" "workspace" {
  count  = var.workspace_spend_limit_cents == null ? 0 : 1
  amount = var.workspace_spend_limit_cents
  period = "monthly"
  scope  = { workspace = { workspace_id = anthropic_workspace.lab.id } }
}

# --- CI identity for this configuration itself -------------------------------
# The org pipeline needs an org:admin token. The API can't create an org:admin
# federation rule, so the rule targeting this account is created once in the
# Claude Console (see README > Bootstrap) and imported nowhere: it stays a
# break-glass object outside Terraform on purpose.
resource "anthropic_service_account" "org_ci" {
  name                = "${var.name}-org-ci"
  description         = "Applies 01-org from GitHub Actions (org-admin environment only)."
  organization_role   = "admin"
  deletion_protection = var.deletion_protection

  lifecycle {
    create_before_destroy = true
  }
}
