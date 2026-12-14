# Plan-only unit tests. Mock provider only: no AWS credentials or API calls.
# Shared variables describe a provider-only deployment; runs override them for the
# consumer-only and GWLB cases.

mock_provider "aws" {
  source = "./tests/mocks"
}

variables {
  name                       = "pl-test"
  environment                = "prod"
  provider_nlb_arns          = ["arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/net/pl-test/0a1b2c3d4e5f6071"]
  acceptance_required        = true
  allowed_principals         = ["arn:aws:iam::111122223333:root", "arn:aws:iam::444455556666:root"]
  provider_notification_arns = ["arn:aws:sns:ap-south-1:123456789012:pl-test-notifications"]
  tags                       = { Project = "platform", Owner = "platform-team", CostCenter = "PLATFORM", Repo = "platform-infra" }
}

run "provider_created" {
  command = plan
  assert {
    condition     = length(aws_vpc_endpoint_service.this) == 1 && aws_vpc_endpoint_service.this[0].acceptance_required == true
    error_message = "The endpoint service must be created and require acceptance."
  }
  assert {
    condition     = tolist(aws_vpc_endpoint_service.this[0].network_load_balancer_arns) == tolist(var.provider_nlb_arns) && toset(aws_vpc_endpoint_service.this[0].supported_ip_address_types) == toset(["ipv4"])
    error_message = "The service must be backed by the NLB and accept IPv4 consumers."
  }
  assert {
    condition     = length(aws_vpc_endpoint_service_allowed_principal.this) == 2 && length(aws_vpc_endpoint_connection_notification.this) == 1
    error_message = "Two allowed principals and one notification are expected."
  }
  assert {
    condition     = length(aws_security_group.consumer) == 0 && length(aws_vpc_endpoint.this) == 0
    error_message = "No consumer resources in a provider-only deployment."
  }
}

run "consumer_not_created_without_subnets" {
  command = plan
  variables {
    consumer_vpc_id       = "vpc-0123456789abcdef0"
    consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
    consumer_subnet_ids   = []
  }
  assert {
    condition     = length(aws_security_group.consumer) == 0 && length(aws_vpc_endpoint.this) == 0 && length(data.aws_subnet.consumer) == 0
    error_message = "The consumer side must stay off while consumer_subnet_ids is empty."
  }
}

run "module_tags_cannot_be_overridden" {
  command = plan
  variables {
    tags = { ManagedBy = "someone-else", Module = "x", Environment = "dev", Project = "platform" }
  }
  assert {
    condition     = aws_vpc_endpoint_service.this[0].tags["ManagedBy"] == "devotica-terraform" && aws_vpc_endpoint_service.this[0].tags["Module"] == "terraform-aws-privatelink" && aws_vpc_endpoint_service.this[0].tags["Environment"] == "prod"
    error_message = "Caller tags must not override module tags."
  }
  assert {
    condition     = aws_vpc_endpoint_service.this[0].tags["Project"] == "platform"
    error_message = "Caller tags must still be applied."
  }
}

run "consumer_only_deployment" {
  command = plan
  variables {
    provider_nlb_arns          = []
    acceptance_required        = null
    allowed_principals         = []
    provider_notification_arns = []
    consumer_vpc_id            = "vpc-0123456789abcdef0"
    consumer_subnet_ids        = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    consumer_service_name      = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  }
  override_data {
    target = data.aws_subnet.consumer["0"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  override_data {
    target = data.aws_subnet.consumer["1"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1b", map_public_ip_on_launch = false }
  }
  assert {
    condition     = length(aws_vpc_endpoint_service.this) == 0 && length(aws_vpc_endpoint_service_allowed_principal.this) == 0 && length(aws_vpc_endpoint_connection_notification.this) == 0
    error_message = "Provider resources must not be created in a consumer-only deployment."
  }
  assert {
    condition     = length(aws_security_group.consumer) == 1 && length(aws_vpc_endpoint.this) == 1 && aws_security_group.consumer[0].vpc_id == var.consumer_vpc_id
    error_message = "The consumer security group and endpoint must be created in the consumer VPC."
  }
  assert {
    condition     = aws_vpc_endpoint.this[0].vpc_endpoint_type == "Interface" && aws_vpc_endpoint.this[0].private_dns_enabled == true && aws_vpc_endpoint.this[0].ip_address_type == "ipv4"
    error_message = "The endpoint must be an Interface endpoint with private DNS on by default."
  }
  assert {
    condition     = toset(aws_vpc_endpoint.this[0].subnet_ids) == toset(var.consumer_subnet_ids) && aws_vpc_endpoint.this[0].service_name == var.consumer_service_name
    error_message = "The endpoint must use the given subnets and service."
  }
}

run "notifications_on_all_events" {
  command = plan
  assert {
    condition     = toset(aws_vpc_endpoint_connection_notification.this["arn:aws:sns:ap-south-1:123456789012:pl-test-notifications"].connection_events) == toset(["Connect", "Accept", "Reject", "Delete"])
    error_message = "Notifications must cover Connect, Accept, Reject and Delete."
  }
  assert {
    condition     = aws_vpc_endpoint_connection_notification.this["arn:aws:sns:ap-south-1:123456789012:pl-test-notifications"].connection_notification_arn == "arn:aws:sns:ap-south-1:123456789012:pl-test-notifications"
    error_message = "Notifications must use connection_notification_arn with the given topic."
  }
}

run "gwlb_backend" {
  command = plan
  variables {
    provider_nlb_arns          = []
    gateway_load_balancer_arns = ["arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/gwy/pl-gwlb/0a1b2c3d4e5f6071"]
  }
  assert {
    condition     = length(aws_vpc_endpoint_service.this) == 1 && tolist(aws_vpc_endpoint_service.this[0].gateway_load_balancer_arns) == tolist(var.gateway_load_balancer_arns) && aws_vpc_endpoint_service.this[0].network_load_balancer_arns == null
    error_message = "A GWLB-backed service must be created with only gateway_load_balancer_arns."
  }
}

run "alarms_created_when_sns_set" {
  command = apply # Mock provider only: no AWS API calls. Alarm dimensions use IDs known only after apply.
  variables {
    alarm_sns_topic_arn   = "arn:aws:sns:ap-south-1:123456789012:alerts"
    consumer_vpc_id       = "vpc-0123456789abcdef0"
    consumer_subnet_ids   = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  }
  override_data {
    target = data.aws_subnet.consumer["0"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  override_data {
    target = data.aws_subnet.consumer["1"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1b", map_public_ip_on_launch = false }
  }
  assert {
    condition     = aws_cloudwatch_metric_alarm.no_active_endpoints[0].metric_name == "EndpointsCount" && aws_cloudwatch_metric_alarm.no_active_endpoints[0].treat_missing_data == "breaching" && aws_cloudwatch_metric_alarm.no_active_endpoints[0].dimensions["Service Id"] == "vpce-svc-0a1b2c3d4e5f60718"
    error_message = "The provider alarm must watch EndpointsCount by Service Id and treat missing data as zero endpoints."
  }
  assert {
    condition     = aws_cloudwatch_metric_alarm.rst_packets[0].metric_name == "RstPacketsSent" && aws_cloudwatch_metric_alarm.rst_packets[0].namespace == "AWS/PrivateLinkServices"
    error_message = "The provider RST alarm must use AWS/PrivateLinkServices RstPacketsSent."
  }
  assert {
    condition     = aws_cloudwatch_metric_alarm.consumer_packets_dropped[0].namespace == "AWS/PrivateLinkEndpoints" && toset(keys(aws_cloudwatch_metric_alarm.consumer_packets_dropped[0].dimensions)) == toset(["Endpoint Type", "Service Name", "VPC Endpoint Id", "VPC Id"])
    error_message = "The consumer alarm must use the published four-dimension set."
  }
  assert {
    condition     = toset(keys(output.alarm_arns)) == toset(["no-active-endpoints", "rst-packets", "consumer-packets-dropped"])
    error_message = "alarm_arns must list every alarm."
  }
}

run "alarms_absent_without_sns" {
  command = plan
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.no_active_endpoints) + length(aws_cloudwatch_metric_alarm.rst_packets) + length(aws_cloudwatch_metric_alarm.consumer_packets_dropped) == 0 && length(output.alarm_arns) == 0
    error_message = "No alarms without alarm_sns_topic_arn."
  }
}

run "private_dns_verification_off_by_default" {
  command = plan
  variables {
    provider_private_dns_name = "payments-api.internal.example.com"
  }
  assert {
    condition     = aws_vpc_endpoint_service.this[0].private_dns_name == "payments-api.internal.example.com"
    error_message = "The private DNS name must be set on the endpoint service."
  }
  assert {
    condition     = length(aws_vpc_endpoint_service_private_dns_verification.this) == 0 && output.private_dns_verification_requested == false
    error_message = "Verification must not run unless verify_private_dns = true (the TXT record may not exist yet)."
  }
}

run "private_dns_verification_on" {
  command = plan
  variables {
    provider_private_dns_name = "payments-api.internal.example.com"
    verify_private_dns        = true
  }
  assert {
    condition     = length(aws_vpc_endpoint_service_private_dns_verification.this) == 1 && aws_vpc_endpoint_service_private_dns_verification.this[0].wait_for_verification == true
    error_message = "verify_private_dns = true must create the verification resource and wait for the result."
  }
  assert {
    condition     = output.private_dns_verification_requested == true
    error_message = "private_dns_verification_requested must report the verification."
  }
}

run "private_dns_verification_skipped_for_consumer_only" {
  command = plan
  variables {
    provider_nlb_arns          = []
    acceptance_required        = null
    allowed_principals         = []
    provider_notification_arns = []
    verify_private_dns         = true
    consumer_vpc_id            = "vpc-0123456789abcdef0"
    consumer_subnet_ids        = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    consumer_service_name      = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  }
  override_data {
    target = data.aws_subnet.consumer["0"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  override_data {
    target = data.aws_subnet.consumer["1"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1b", map_public_ip_on_launch = false }
  }
  assert {
    condition     = length(aws_vpc_endpoint_service_private_dns_verification.this) == 0
    error_message = "Verification is a provider-side resource and must not be created for a consumer-only deployment."
  }
}

# ---- rejection tests -------------------------------------------------------

run "reject_verify_private_dns_without_name" {
  command = plan
  variables {
    verify_private_dns = true
  }
  expect_failures = [aws_vpc_endpoint_service_private_dns_verification.this]
}


run "reject_nlb_and_gwlb_both_set" {
  command = plan
  variables {
    gateway_load_balancer_arns = ["arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/gwy/pl-gwlb/0a1b2c3d4e5f6071"]
  }
  expect_failures = [aws_vpc_endpoint_service.this]
}

run "reject_acceptance_required_null" {
  command = plan
  variables {
    acceptance_required = null
  }
  expect_failures = [aws_vpc_endpoint_service.this]
}

run "reject_invalid_nlb_arn" {
  command = plan
  variables {
    provider_nlb_arns = ["arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/app/web/0a1b2c3d4e5f6071"]
  }
  expect_failures = [var.provider_nlb_arns]
}

run "reject_wildcard_principal" {
  command = plan
  variables {
    allowed_principals = ["*"]
  }
  expect_failures = [var.allowed_principals]
}

run "reject_invalid_consumer_vpc_id" {
  command = plan
  variables {
    consumer_vpc_id = "not-a-vpc-id"
  }
  expect_failures = [var.consumer_vpc_id]
}

run "reject_consumer_subnets_same_az" {
  command = plan
  variables {
    consumer_vpc_id       = "vpc-0123456789abcdef0"
    consumer_subnet_ids   = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  }
  override_data {
    target = data.aws_subnet.consumer["0"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  override_data {
    target = data.aws_subnet.consumer["1"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  expect_failures = [aws_vpc_endpoint.this]
}

run "reject_consumer_subnets_wrong_vpc" {
  command = plan
  variables {
    consumer_vpc_id       = "vpc-0123456789abcdef0"
    consumer_subnet_ids   = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  }
  override_data {
    target = data.aws_subnet.consumer["0"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  override_data {
    target = data.aws_subnet.consumer["1"]
    values = { vpc_id = "vpc-0fffffffffffffff0", availability_zone = "ap-south-1b", map_public_ip_on_launch = false }
  }
  expect_failures = [aws_vpc_endpoint.this]
}

run "reject_consumer_without_service_name" {
  command = plan
  variables {
    consumer_vpc_id     = "vpc-0123456789abcdef0"
    consumer_subnet_ids = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  }
  override_data {
    target = data.aws_subnet.consumer["0"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
  }
  override_data {
    target = data.aws_subnet.consumer["1"]
    values = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1b", map_public_ip_on_launch = false }
  }
  expect_failures = [aws_vpc_endpoint.this]
}

run "reject_invalid_environment" {
  command = plan
  variables {
    environment = "production"
  }
  expect_failures = [var.environment]
}
