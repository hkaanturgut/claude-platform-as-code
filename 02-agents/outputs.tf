output "agent_id" {
  value = anthropic_beta_agent.reviewer.id
}

output "agent_version" {
  value = anthropic_beta_agent.reviewer.version
}

output "environment_id" {
  value = anthropic_beta_environment.locked.id
}

output "vault_id" {
  value = anthropic_beta_vault.tools.id
}
