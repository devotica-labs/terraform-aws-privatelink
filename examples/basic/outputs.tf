output "endpoint_service_name" {
  description = "Endpoint service name created by the provider call."
  value       = module.privatelink_provider.endpoint_service_name
}

output "consumer_endpoint_state" {
  description = "Consumer endpoint state (available without approval: acceptance is not required)."
  value       = module.privatelink_consumer.consumer_endpoint_state
}

output "consumer_endpoint_dns_entries" {
  description = "Endpoint DNS names the consumer uses (private DNS is off here)."
  value       = module.privatelink_consumer.consumer_endpoint_dns_entries
}
