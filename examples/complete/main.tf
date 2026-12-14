# Devotica terraform-aws-privatelink — Complete Example
# All security-sensitive settings are enforced by the module and cannot be changed.
# Review each variable description before changing values for your environment.
#
# Service side and consumer side with every security option shown. Both module
# calls run in one account here so the example plans in one stack; in production the
# two calls usually live in different accounts (see examples/provider and
# examples/consumer). Every ID and ARN below is illustrative.
#
# This example is also the offline plan fixture for policy.yml (conftest). The
# consumer VPC and subnets are created here, so the module's subnet lookup is
# deferred to apply and `terraform plan` makes no AWS calls.

# ---------------------------------------------------------------------------
# Provider block — CI-friendly skip flags + non-AWS-shaped placeholder creds.
#
# In a real deployment, drop the skip_* flags AND the placeholder creds, and rely
# on your normal credential chain (OIDC role, profile, assume-role, etc.).
# ---------------------------------------------------------------------------
provider "aws" {
  region                      = "ap-south-1"
  access_key                  = "not-a-real-aws-key"
  secret_key                  = "not-a-real-aws-secret"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

locals {
  azs = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
  tags = {
    Project    = "payments"
    Owner      = "platform@devotica.com"
    CostCenter = "PLATFORM"
    Repo       = "https://github.com/devotica-labs/terraform-aws-privatelink"
  }
}

################################################################################
# Service side — the account that exposes the service
################################################################################

module "privatelink_service" {
  source = "../.."

  name        = "payments-api-prod"
  environment = "prod"

  # nlb_arn output of terraform-aws-nlb. Use gateway_load_balancer_arns instead for
  # a GWLB-backed service (the two are mutually exclusive).
  provider_nlb_arns = ["arn:aws:elasticloadbalancing:ap-south-1:111122223333:loadbalancer/net/payments-api-prod/0a1b2c3d4e5f6071"]

  # Every connection request must be approved by the service owner.
  acceptance_required = true

  # Only these principals may request a connection. "*" is rejected by the module.
  allowed_principals = [
    "arn:aws:iam::111122223333:root", # this account (the consumer call below)
    "arn:aws:iam::444455556666:root", # a partner account
  ]

  # Stable private name for consumers. Publish the TXT record from the
  # dns_verification_details output, then set verify_private_dns = true and apply
  # again (the record must exist first).
  provider_private_dns_name = "payments-api.internal.example.com"
  verify_private_dns        = false

  # Connect / Accept / Reject / Delete events. The topic policy must allow
  # vpce.amazonaws.com to publish.
  provider_notification_arns = ["arn:aws:sns:ap-south-1:111122223333:privatelink-connection-requests"]

  # No connected endpoints / high RST packets.
  alarm_sns_topic_arn = "arn:aws:sns:ap-south-1:111122223333:network-alerts"

  tags = local.tags
}

################################################################################
# Consumer side — the account that connects to the service
################################################################################

resource "aws_vpc" "consumer" {
  cidr_block           = "10.60.0.0/16"
  enable_dns_support   = true # required for private DNS on the endpoint
  enable_dns_hostnames = true
  tags                 = merge(local.tags, { Name = "payments-consumer" })
}

# Private subnets, one per AZ (the module refuses public subnets and duplicate AZs).
resource "aws_subnet" "consumer" {
  for_each                = toset(local.azs)
  vpc_id                  = aws_vpc.consumer.id
  availability_zone       = each.value
  cidr_block              = cidrsubnet("10.60.0.0/16", 8, index(local.azs, each.value))
  map_public_ip_on_launch = false
  tags                    = merge(local.tags, { Name = "payments-consumer-${each.value}" })
}

module "privatelink_endpoint" {
  source = "../.."

  name        = "payments-api-endpoint"
  environment = "prod"

  consumer_vpc_id       = aws_vpc.consumer.id
  consumer_subnet_ids   = [for az in local.azs : aws_subnet.consumer[az].id]
  consumer_service_name = module.privatelink_service.endpoint_service_name

  # Turn on once the service's DNS name is verified (verify_private_dns above);
  # until then consumers use consumer_endpoint_dns_entries.
  consumer_private_dns_enabled = false

  # IPv4 only (the service advertises IPv4).
  consumer_ip_address_type = "ipv4"

  # Packets dropped at the endpoint.
  alarm_sns_topic_arn = "arn:aws:sns:ap-south-1:111122223333:network-alerts"

  tags = local.tags
}

# The module's endpoint security group has no rules. Grant the application only,
# only on the service port.
resource "aws_vpc_security_group_ingress_rule" "app_to_endpoint" {
  security_group_id            = module.privatelink_endpoint.consumer_security_group_id
  referenced_security_group_id = "sg-0c1d2e3f4a5b60799" # the application tier's existing security group
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  description                  = "Checkout application to payments API endpoint (TLS 443)"
}

# acceptance_required = true: the endpoint stays pendingAcceptance until the service
# owner accepts it (see the consumer_endpoint_state output).
