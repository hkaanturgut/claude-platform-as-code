variable "location" {
  type    = string
  default = "canadacentral"
}

variable "resource_group_name" {
  description = "Created by bootstrap/azure-state.sh; the pipeline only has rights inside it."
  type        = string
  default     = "rg-claude-platform-observability"
}

variable "otlp_bearer_token" {
  description = "Bearer token the Claude Platform sends to the collector. Write-only: Key Vault only, never state."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true
}

variable "otlp_bearer_token_version" {
  description = "Bump when otlp_bearer_token changes."
  type        = number
  default     = 1
}

variable "collector_image" {
  type    = string
  default = "docker.io/otel/opentelemetry-collector-contrib:0.166.0"
}

variable "receiver_image" {
  type    = string
  default = "python:3.12-slim"
}
