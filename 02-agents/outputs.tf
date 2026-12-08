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

output "skill_id" {
  value = anthropic_skill.plan_risk.id
}

output "memory_store_id" {
  value = anthropic_beta_memory_store.playbook.id
}

output "deployment_id" {
  value = try(anthropic_beta_deployment.weekly_review[0].id, null)
}

output "deployment_status" {
  value = try(anthropic_beta_deployment.weekly_review[0].status, null)
}

output "upcoming_runs_at" {
  value = try(anthropic_beta_deployment.weekly_review[0].schedule.cron.upcoming_runs_at, [])
}
