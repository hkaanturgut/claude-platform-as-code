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

variable "mcp_server_url" {
  description = "Optional MCP server the vault credential is for. null skips the credential."
  type        = string
  default     = null
}

variable "mcp_token" {
  description = "Bearer token for the MCP server. Write-only: kept out of state and plan."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true
}
