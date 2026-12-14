# Contract tests — the module's public output interface. Consumer stacks and the
# provider team's handover depend on these names and shapes; renaming one is a
# breaking change and needs a major version bump. Mock provider only: no AWS calls.

mock_provider "aws" {
  source = "./tests/mocks"
}

variables {
  name                = "pl-test"
  provider_nlb_arns   = ["arn:aws:elasticloadbalancing:ap-south-1:123456789012:loadbalancer/net/pl-test/0a1b2c3d4e5f6071"]
  acceptance_required = true
  allowed_principals  = ["arn:aws:iam::111122223333:root"]
  tags                = { Project = "platform", Owner = "platform-team", CostCenter = "PLATFORM" }
}

run "provider_only_contract" {
  command = apply # Mock provider only: no AWS API calls.

  assert {
    condition     = output.endpoint_service_id == "vpce-svc-0a1b2c3d4e5f60718" && output.endpoint_service_arn != null && output.endpoint_service_state == "available"
    error_message = "Endpoint service ID, ARN and state must be exposed."
  }
  assert {
    condition     = output.endpoint_service_name == "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
    error_message = "endpoint_service_name must be the full service name consumers use."
  }
  assert {
    condition     = output.acceptance_required == true && output.dns_verification_details != null && length(output.base_endpoint_dns_names) == 1
    error_message = "acceptance_required, dns_verification_details and base_endpoint_dns_names must be exposed."
  }
  assert {
    condition = (
      output.consumer_endpoint_id == null && output.consumer_endpoint_arn == null && output.consumer_endpoint_state == null &&
      output.consumer_endpoint_dns_entries == null && output.consumer_security_group_id == null && output.consumer_network_interface_ids == null
    )
    error_message = "Consumer outputs must be null in a provider-only deployment."
  }
  assert {
    condition     = length(output.alarm_arns) == 0
    error_message = "alarm_arns must be an empty map without alarms."
  }
}

run "consumer_only_contract" {
  command = apply # Mock provider only: no AWS API calls.
  variables {
    provider_nlb_arns     = []
    acceptance_required   = null
    allowed_principals    = []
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
    condition     = output.consumer_endpoint_id == "vpce-0123456789abcdef0" && output.consumer_endpoint_arn != null && output.consumer_endpoint_state == "available"
    error_message = "Consumer endpoint ID, ARN and state must be exposed."
  }
  assert {
    condition     = output.consumer_security_group_id == "sg-0123456789abcdef0" && length(output.consumer_network_interface_ids) == 1
    error_message = "Consumer security group and network interfaces must be exposed."
  }
  assert {
    condition     = endswith(output.consumer_endpoint_dns_entries[0].dns_name, ".vpce.amazonaws.com")
    error_message = "consumer_endpoint_dns_entries must be a list of dns_name/hosted_zone_id objects."
  }
  assert {
    condition = (
      output.endpoint_service_id == null && output.endpoint_service_name == null && output.endpoint_service_arn == null &&
      output.endpoint_service_state == null && output.acceptance_required == null &&
      output.dns_verification_details == null && output.base_endpoint_dns_names == null
    )
    error_message = "Provider outputs must be null in a consumer-only deployment."
  }
}
