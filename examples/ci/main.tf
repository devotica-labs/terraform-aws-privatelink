# Devotica terraform-aws-privatelink — CI Example
# All security-sensitive settings are enforced by the module and cannot be changed.
# Review each variable description before changing values for your environment.
#
# Offline plan fixture for the shared conftest job and policy.yml. NOT a deployment
# example. Provider side only — the consumer side looks up subnets, which needs AWS
# access. Placeholder credentials; `terraform plan` makes no AWS calls.

provider "aws" {
  region                      = "ap-south-1"
  access_key                  = "not-a-real-aws-key"
  secret_key                  = "not-a-real-aws-secret"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true
}

module "privatelink" {
  source = "../.."

  name                       = "ci-privatelink"
  environment                = "prod"
  provider_nlb_arns          = ["arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/net/ci-nlb/0a1b2c3d4e5f6071"]
  acceptance_required        = true
  allowed_principals         = ["arn:aws:iam::111122223333:root"]
  provider_notification_arns = ["arn:aws:sns:ap-south-1:123456789012:example-connection-requests"]
  alarm_sns_topic_arn        = "arn:aws:sns:ap-south-1:123456789012:example-network-alerts"

  tags = {
    Project    = "network-foundation"
    Owner      = "platform@devotica.com"
    CostCenter = "PLATFORM"
    Repo       = "https://github.com/devotica-labs/terraform-aws-privatelink"
  }
}
