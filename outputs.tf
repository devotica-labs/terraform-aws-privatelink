################################################################################
# Provider side (null when the provider side is not created)
################################################################################

output "endpoint_service_id" {
  description = "ID of the VPC endpoint service. Use it to accept connections in the console or CLI."
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].id : null
}

output "endpoint_service_name" {
  description = "Service name of the VPC endpoint service — pass this to consumers as consumer_service_name. Format: com.amazonaws.vpce.<region>.vpce-svc-<id>"
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].service_name : null
}

output "endpoint_service_arn" {
  description = "ARN of the VPC endpoint service."
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].arn : null
}

output "endpoint_service_state" {
  description = "State of the endpoint service (Available after creation)."
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].state : null
}

output "acceptance_required" {
  description = "Whether new consumer connections require manual acceptance."
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].acceptance_required : null
}

output "dns_verification_details" {
  description = "Add the returned TXT record to your DNS provider to verify domain ownership. After verification AWS enables private DNS for consumers. A list of objects with name, state, type and value; empty unless provider_private_dns_name is set."
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].private_dns_name_configuration : null
}

output "private_dns_verification_requested" {
  description = "True when this module asked AWS to verify provider_private_dns_name (verify_private_dns = true). Check dns_verification_details for the resulting state."
  value       = length(aws_vpc_endpoint_service_private_dns_verification.this) > 0
}

output "base_endpoint_dns_names" {
  description = "Base DNS names of the endpoint service. Consumers can use these until private DNS is verified."
  value       = local.create_provider ? aws_vpc_endpoint_service.this[0].base_endpoint_dns_names : null
}

################################################################################
# Consumer side (null when the consumer side is not created)
################################################################################

output "consumer_endpoint_id" {
  description = "ID of the consumer VPC endpoint."
  value       = local.create_consumer ? aws_vpc_endpoint.this[0].id : null
}

output "consumer_endpoint_arn" {
  description = "ARN of the consumer VPC endpoint."
  value       = local.create_consumer ? aws_vpc_endpoint.this[0].arn : null
}

output "consumer_endpoint_state" {
  description = "pendingAcceptance if provider has acceptance_required = true. available once accepted. Not published as a CloudWatch metric."
  value       = local.create_consumer ? aws_vpc_endpoint.this[0].state : null
}

output "consumer_endpoint_dns_entries" {
  description = "DNS entries of the consumer endpoint (regional first, then one per AZ). Use the first dns_name when private DNS is off."
  value       = local.create_consumer ? aws_vpc_endpoint.this[0].dns_entry : null
}

output "consumer_security_group_id" {
  description = "ID of the consumer endpoint security group created by this module. Attach aws_vpc_security_group_ingress_rule resources to it to allow applications to reach the endpoint."
  value       = local.create_consumer ? aws_security_group.consumer[0].id : null
}

output "consumer_network_interface_ids" {
  description = "Network interface IDs of the consumer endpoint (one per subnet)."
  value       = local.create_consumer ? aws_vpc_endpoint.this[0].network_interface_ids : null
}

################################################################################
# Combined
################################################################################

output "alarm_arns" {
  description = "Map of alarm name to ARN for all CloudWatch alarms created by this module. Empty map when no alarms are created."
  value = merge(
    { for a in aws_cloudwatch_metric_alarm.no_active_endpoints : "no-active-endpoints" => a.arn },
    { for a in aws_cloudwatch_metric_alarm.rst_packets : "rst-packets" => a.arn },
    { for a in aws_cloudwatch_metric_alarm.consumer_packets_dropped : "consumer-packets-dropped" => a.arn },
  )
}
