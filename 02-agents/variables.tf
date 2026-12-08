variable "organization_id" {
  type = string
}

variable "workspace_id" {
  description = "Output workspace_id from 01-org."
  type        = string
}

variable "model" {
  type    = string
  default = "claude-sonnet-5-5"
}

variable "deletion_protection" {
  type    = bool
  default = true
}


variable "github_mcp_token" {
  description = "Fine-grained GitHub token (read-only contents + pull requests) for the GitHub MCP server. Write-only."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true
}

variable "github_mcp_token_version" {
  description = "0 = no GitHub MCP. Set to 1 to add it; bump to rotate the token."
  type        = number
  default     = 0
}

variable "enable_schedule" {
  description = "Create the weekly deployment. Runs cost API credits."
  type        = bool
  default     = true
}

variable "schedule_cron" {
  type    = string
  default = "0 9 * * 1" # Mondays 09:00 Toronto
}

variable "run_budget_cents" {
  description = "Per-session spend ceiling in USD cents (list price)."
  type        = string
  default     = "50"
}
