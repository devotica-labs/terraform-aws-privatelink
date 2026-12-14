output "endpoint_service_name" {
  description = "Share this with the consumer team (their consumer_service_name)."
  value       = module.privatelink.endpoint_service_name
}

output "endpoint_service_id" {
  description = "Endpoint service ID, for accepting connections."
  value       = module.privatelink.endpoint_service_id
}

output "dns_verification_details" {
  description = "TXT record to publish to verify the private DNS name."
  value       = module.privatelink.dns_verification_details
}
