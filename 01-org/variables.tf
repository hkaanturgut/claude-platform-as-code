variable "organization_id" {
  description = "Claude Console organization ID (UUID). `ant auth status` prints it."
  type        = string
}

variable "admin_profile" {
  description = "ant CLI profile with org:admin scope."
  type        = string
  default     = "admin"
}

variable "name" {
  description = "Slug used for the workspace, service account and federation rule."
  type        = string
  default     = "agents-lab"
}

variable "github_repository_id" {
  description = "Numeric repo ID: gh api repos/OWNER/NAME --jq .id"
  type        = string
}

variable "github_repository_owner_id" {
  description = "Numeric owner ID: gh api repos/OWNER/NAME --jq .owner.id"
  type        = string
}

variable "deletion_protection" {
  description = "Provider default is true. Apply false first, then destroy (destroy archives)."
  type        = bool
  default     = true
}

variable "enable_observability" {
  description = "Wire the telemetry destination and org webhook to 03-observability."
  type        = bool
  default     = true
}

variable "enable_org_webhook" {
  description = "Organization webhooks API returns 404 for orgs without access (beta)."
  type        = bool
  default     = false
}

variable "otlp_bearer_token" {
  description = "Same token as 03-observability. Write-only: never in state or plan."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true
}

variable "otlp_bearer_token_version" {
  type    = number
  default = 1
}

variable "workspace_spend_limit_cents" {
  description = "Monthly workspace cap in cents (\"500\" = $5). Workspace limits via API are early-access; null skips."
  type        = string
  default     = null
}
