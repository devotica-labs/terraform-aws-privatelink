# terraform-aws-privatelink
#
# Covers both sides of an AWS PrivateLink connection in one module.
#
# PROVIDER SIDE (the account exposing the service):
#   NLB (from terraform-aws-nlb) → aws_vpc_endpoint_service
#   Switches on when provider_nlb_arns (or gateway_load_balancer_arns) is non-empty.
#
# CONSUMER SIDE (the account connecting to the service):
#   aws_vpc_endpoint (Interface type) → network interfaces in consumer subnets
#   Switches on when consumer_subnet_ids is non-empty.
#
# Cross-account: apply the provider stack first, then pass its endpoint_service_name
# output to the consumer stack's consumer_service_name.
# Same account: use two module calls in one root stack — a single call cannot feed its
# own endpoint_service_name output back into its consumer_service_name input.
#
# Hardcoded security baseline:
# - acceptance_required must be set explicitly (precondition)
# - No wildcard allowed principal (validation)
# - Consumer endpoint type: Interface
# - Consumer security group: no ingress, no egress
# - Consumer private DNS: enabled by default
# - Private DNS verification: opt-in (verify_private_dns), second apply

################################################################################
# Provider side
################################################################################

resource "aws_vpc_endpoint_service" "this" {
  count = local.create_provider ? 1 : 0

  acceptance_required        = var.acceptance_required
  network_load_balancer_arns = length(var.provider_nlb_arns) > 0 ? var.provider_nlb_arns : null
  gateway_load_balancer_arns = length(var.gateway_load_balancer_arns) > 0 ? var.gateway_load_balancer_arns : null
  private_dns_name           = var.provider_private_dns_name
  supported_ip_address_types = ["ipv4"]

  # Principals are managed by aws_vpc_endpoint_service_allowed_principal below;
  # the inline allowed_principals argument is deliberately not set.

  tags = merge(local.common_tags, { Name = var.name })

  lifecycle {
    precondition {
      condition     = !local.nlb_and_gwlb_both_set
      error_message = "provider_nlb_arns and gateway_load_balancer_arns are mutually exclusive."
    }
    precondition {
      condition     = !local.acceptance_required_missing
      error_message = "acceptance_required must be set explicitly when creating an endpoint service. Set true for external sharing (recommended) or false for intra-org automation."
    }
  }
}

resource "aws_vpc_endpoint_service_allowed_principal" "this" {
  for_each = local.create_provider ? { for p in var.allowed_principals : p => p } : {}

  vpc_endpoint_service_id = aws_vpc_endpoint_service.this[0].id
  principal_arn           = each.value
}

# Private DNS ownership check. Opt-in and a second apply: the TXT record from the
# dns_verification_details output must already be published, or verification fails.
resource "aws_vpc_endpoint_service_private_dns_verification" "this" {
  count = local.create_provider && var.verify_private_dns ? 1 : 0

  service_id            = aws_vpc_endpoint_service.this[0].id
  wait_for_verification = true

  lifecycle {
    precondition {
      condition     = var.provider_private_dns_name != null
      error_message = "verify_private_dns = true requires provider_private_dns_name."
    }
  }
}

# The SNS ARN argument is connection_notification_arn (there is no sns_topic_arn), and
# this resource takes no tags. The topic policy must allow vpce.amazonaws.com to publish.
resource "aws_vpc_endpoint_connection_notification" "this" {
  for_each = local.create_provider ? { for arn in var.provider_notification_arns : arn => arn } : {}

  vpc_endpoint_service_id     = aws_vpc_endpoint_service.this[0].id
  connection_notification_arn = each.value
  connection_events           = ["Connect", "Accept", "Reject", "Delete"]
}

################################################################################
# Consumer side
################################################################################

resource "aws_security_group" "consumer" {
  count = local.create_consumer ? 1 : 0

  name        = "${var.name}-endpoint-sg"
  description = "Consumer endpoint security group for ${var.name}. Add ingress rules via aws_vpc_security_group_ingress_rule on consumer_security_group_id output."
  vpc_id      = var.consumer_vpc_id

  # No ingress. No egress. Interface endpoints only answer inbound connections;
  # security groups are stateful so return traffic is allowed automatically.
  # Terraform removes AWS's default allow-all egress rule from new groups. No inline
  # rules are declared, so standalone ingress rules added by callers are not removed.

  tags = merge(local.common_tags, { Name = "${var.name}-endpoint-sg" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_endpoint" "this" {
  count = local.create_consumer ? 1 : 0

  vpc_id            = var.consumer_vpc_id
  service_name      = var.consumer_service_name
  vpc_endpoint_type = "Interface"
  subnet_ids        = var.consumer_subnet_ids
  security_group_ids = concat(
    [aws_security_group.consumer[0].id],
    var.consumer_additional_security_group_ids
  )
  private_dns_enabled = var.consumer_private_dns_enabled
  ip_address_type     = var.consumer_ip_address_type

  tags = merge(local.common_tags, { Name = var.name })

  lifecycle {
    precondition {
      condition     = var.consumer_vpc_id != null
      error_message = "consumer_vpc_id must be set when consumer_subnet_ids is non-empty."
    }
    precondition {
      condition     = var.consumer_service_name != null
      error_message = "consumer_service_name must be set when consumer_subnet_ids is non-empty."
    }
    precondition {
      condition     = alltrue([for s in values(data.aws_subnet.consumer) : s.vpc_id == var.consumer_vpc_id])
      error_message = "All consumer_subnet_ids must belong to consumer_vpc_id."
    }
    precondition {
      condition     = alltrue([for s in values(data.aws_subnet.consumer) : !s.map_public_ip_on_launch])
      error_message = "Consumer subnets must be private (map_public_ip_on_launch = false)."
    }
    precondition {
      condition     = length(distinct([for s in values(data.aws_subnet.consumer) : s.availability_zone])) == length(var.consumer_subnet_ids)
      error_message = "Each consumer subnet must be in a different Availability Zone."
    }
  }
}
