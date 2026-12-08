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

variable "telemetry_endpoint_url" {
  description = "Optional OTLP/HTTP collector base URL (https, port 443). null skips it."
  type        = string
  default     = null
}

variable "telemetry_headers" {
  description = "Collector auth headers. Write-only: never stored in state."
  type        = map(string)
  default     = {}
  sensitive   = true
  ephemeral   = true
}

variable "workspace_spend_limit_cents" {
  description = "Monthly workspace cap in cents (\"500\" = $5). Workspace limits via API are early-access; null skips."
  type        = string
  default     = null
}
