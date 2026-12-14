output "consumer_endpoint_state" {
  description = "pendingAcceptance until the provider accepts, then available."
  value       = module.privatelink.consumer_endpoint_state
}

output "consumer_endpoint_dns_entries" {
  description = "Endpoint DNS names, for use when private DNS is off."
  value       = module.privatelink.consumer_endpoint_dns_entries
}

output "consumer_security_group_id" {
  description = "Endpoint security group; add ingress rules to it."
  value       = module.privatelink.consumer_security_group_id
}
