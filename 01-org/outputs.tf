output "organization_name" {
  value = data.anthropic_organization.this.name
}

output "workspace_id" {
  value = anthropic_workspace.lab.id
}

output "service_account_id" {
  value = anthropic_service_account.ci.id
}

output "federation_rule_id" {
  value = anthropic_federation_rule.deploy.id
}

output "org_ci_service_account_id" {
  value = anthropic_service_account.org_ci.id
}
