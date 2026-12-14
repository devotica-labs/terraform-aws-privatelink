# Devotica terraform-aws-privatelink — Provider Example
# All security-sensitive settings are enforced by the module and cannot be changed.
# Review each variable description before changing values for your environment.
#
# Provider-only deployment — the account exposing the service. Deploy this first.
# Every ARN below is illustrative.

provider "aws" {
  region = "ap-south-1"
}

module "privatelink" {
  source = "../.."

  name        = "payments-api-prod"
  environment = "prod"

  # nlb_arn output of terraform-aws-nlb
  provider_nlb_arns = ["arn:aws:elasticloadbalancing:ap-south-1:111122223333:loadbalancer/net/payments-api-prod/0a1b2c3d4e5f6071"]

  # Every consumer connection must be approved (external sharing).
  acceptance_required = true

  # Only these accounts may request a connection.
  allowed_principals = [
    "arn:aws:iam::444455556666:root",
    "arn:aws:iam::777788889999:root",
  ]

  # Check the dns_verification_details output and add the TXT record to your DNS
  # provider; AWS enables private DNS for consumers once the domain is verified.
  provider_private_dns_name = "payments-api.internal.example.com"

  # Connect / Accept / Reject / Delete events. The topic policy must allow vpce.amazonaws.com.
  provider_notification_arns = ["arn:aws:sns:ap-south-1:111122223333:privatelink-connection-requests"]

  tags = {
    Project    = "payments"
    Owner      = "platform@devotica.com"
    CostCenter = "PLATFORM"
    Repo       = "payments-infra"
  }
}

# After apply, share module.privatelink.endpoint_service_name with the consumer team
# (terraform output endpoint_service_name), then accept their connection request when
# the Connect notification arrives.
