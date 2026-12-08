output "otlp_endpoint_url" {
  description = "Base OTLP/HTTP URL (the Claude Platform appends /v1/traces)."
  value       = "https://${azurerm_container_app.collector.ingress[0].fqdn}"
}

output "webhook_base_url" {
  value = "https://${azurerm_container_app.receiver.ingress[0].fqdn}"
}

output "key_vault_name" {
  value = azurerm_key_vault.obs.name
}

output "application_insights_name" {
  value = azurerm_application_insights.obs.name
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.obs.workspace_id
}
