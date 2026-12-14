# Devotica terraform-aws-privatelink — Consumer Example
# All security-sensitive settings are enforced by the module and cannot be changed.
# Review each variable description before changing values for your environment.
#
# Consumer-only deployment — the account connecting to the service.
# consumer_service_name is the endpoint_service_name output shared by the provider.
# Every ID below is illustrative.

provider "aws" {
  region = "ap-south-1"
}

module "privatelink" {
  source = "../.."

  name        = "payments-api-consumer"
  environment = "prod"

  consumer_vpc_id = "vpc-0c1d2e3f4a5b60718"
  consumer_subnet_ids = [
    "subnet-0c1d2e3f4a5b60711",
    "subnet-0c1d2e3f4a5b60722",
    "subnet-0c1d2e3f4a5b60733",
  ]

  consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"

  # The provider's verified DNS name resolves to this endpoint inside the VPC.
  consumer_private_dns_enabled = true

  tags = {
    Project    = "checkout"
    Owner      = "checkout-team@devotica.com"
    CostCenter = "CHECKOUT"
    Repo       = "checkout-infra"
  }
}

# The endpoint has no ingress until you grant it. Allow the application on port 443.
resource "aws_vpc_security_group_ingress_rule" "app_to_endpoint" {
  security_group_id            = module.privatelink.consumer_security_group_id
  referenced_security_group_id = "sg-0c1d2e3f4a5b60799"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  description                  = "Checkout application to payments API endpoint (TLS 443)"
}

# After provider accepts, state changes from pendingAcceptance to available
# (see the consumer_endpoint_state output).
