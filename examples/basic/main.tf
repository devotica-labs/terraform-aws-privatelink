# Devotica terraform-aws-privatelink — Basic Example (same account)
# All security-sensitive settings are enforced by the module and cannot be changed.
# Review each variable description before changing values for your environment.
#
# Minimal deployment: provider and consumer in the same AWS account, in different
# VPCs, with no approval step, notifications, alarms or private DNS. For every
# security option, see examples/complete.
#
# Use TWO module calls. One module call cannot feed its own output back as an input:
# consumer_service_name would depend on the same call's endpoint_service_name. With
# two calls, Terraform creates the endpoint service first and passes its name to the
# consumer call in the same apply. The module switches the consumer side on from
# consumer_subnet_ids, so the not-yet-known service name never blocks the plan.
#
# The consumer VPC and subnets are created here so the example is self-contained.

provider "aws" {
  region = "ap-south-1"
}

locals {
  azs = ["ap-south-1a", "ap-south-1b"]
  tags = {
    Project    = "platform"
    Owner      = "platform@devotica.com"
    CostCenter = "PLATFORM"
    Repo       = "platform-infra"
  }
}

resource "aws_vpc" "consumer" {
  cidr_block           = "10.50.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "privatelink-consumer" }
}

resource "aws_subnet" "consumer" {
  for_each          = toset(local.azs)
  vpc_id            = aws_vpc.consumer.id
  availability_zone = each.value
  cidr_block        = cidrsubnet("10.50.0.0/16", 8, index(local.azs, each.value))
  tags              = { Name = "privatelink-consumer-${each.value}" }
}

module "privatelink_provider" {
  source = "../.."

  name                = "internal-api-svc"
  environment         = "sandbox"
  provider_nlb_arns   = ["arn:aws:elasticloadbalancing:ap-south-1:111122223333:loadbalancer/net/internal-api/0a1b2c3d4e5f6071"]
  acceptance_required = false # intra-account: no manual approval step
  allowed_principals  = ["arn:aws:iam::111122223333:root"]
  tags                = local.tags
}

module "privatelink_consumer" {
  source = "../.."

  name                  = "internal-api-ep"
  environment           = "sandbox"
  consumer_vpc_id       = aws_vpc.consumer.id
  consumer_subnet_ids   = [for az in local.azs : aws_subnet.consumer[az].id]
  consumer_service_name = module.privatelink_provider.endpoint_service_name

  # The provider has no private DNS name in this example.
  consumer_private_dns_enabled = false

  tags = local.tags
}
