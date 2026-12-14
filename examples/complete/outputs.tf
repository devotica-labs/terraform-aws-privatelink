output "endpoint_service_name" {
  description = "Service name to share with consumers (their consumer_service_name)."
  value       = module.privatelink_service.endpoint_service_name
}

output "endpoint_service_id" {
  description = "Endpoint service ID, for accepting connection requests."
  value       = module.privatelink_service.endpoint_service_id
}

output "dns_verification_details" {
  description = "TXT record to publish before setting verify_private_dns = true."
  value       = module.privatelink_service.dns_verification_details
}

output "consumer_endpoint_state" {
  description = "pendingAcceptance until the service owner accepts, then available."
  value       = module.privatelink_endpoint.consumer_endpoint_state
}

output "consumer_endpoint_dns_entries" {
  description = "Endpoint DNS names, used while private DNS is off."
  value       = module.privatelink_endpoint.consumer_endpoint_dns_entries
}

output "alarm_arns" {
  description = "All alarms created on both sides."
  value       = merge(module.privatelink_service.alarm_arns, module.privatelink_endpoint.alarm_arns)
}
