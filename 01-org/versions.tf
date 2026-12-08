terraform {
  required_version = ">= 1.11"
  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "~> 0.1.0" # public beta: pin and commit .terraform.lock.hcl
    }
  }
}

# Org admin identity. Run `ant auth login --profile admin --scope org:admin` first.
# Setting `profile` makes this block ignore ANTHROPIC_API_KEY and friends.
provider "anthropic" {
  organization_id = var.organization_id
  profile         = var.admin_profile
}
