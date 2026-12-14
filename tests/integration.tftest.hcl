# Integration tests — apply + assert + destroy.
# Requires real AWS credentials AND pre-existing infrastructure in one account:
# an NLB for the endpoint service, and a VPC with two private subnets in different
# AZs for the consumer endpoint. Not run in local unit/contract runs.
#
# Run manually (every value below is an example — use your own):
#   terraform test -filter=tests/integration.tftest.hcl \
#     -var='provider_nlb_arns=["arn:aws:elasticloadbalancing:ap-south-1:111122223333:loadbalancer/net/integ-test-nlb/0a1b2c3d4e5f6071"]' \
#     -var='allowed_principals=["arn:aws:iam::111122223333:root"]' \
#     -var=consumer_vpc_id=vpc-0123456789abcdef0 \
#     -var='consumer_subnet_ids=["subnet-0123456789abcdef0","subnet-0123456789abcdef1"]'

provider "aws" {
  region = "ap-south-1"
}

# Caller-supplied values (provider_nlb_arns, allowed_principals, consumer_vpc_id,
# consumer_subnet_ids) are passed ONLY with -var, never set here: in terraform test,
# values in this file take precedence over -var and would silently replace them.
variables {
  name        = "integ-test-pl"
  environment = "sandbox"

  # Same-account test: auto-accept so the endpoint becomes available without a
  # manual approval step.
  acceptance_required = false

  tags = { Project = "integration-test", Owner = "platform@example.com", CostCenter = "TEST", Ephemeral = "true" }
}

run "provider_side" {
  command = apply

  variables {
    # Consumer side off for this run; the consumer run below needs the service name.
    consumer_subnet_ids = []
  }

  assert {
    condition     = output.endpoint_service_id != null && startswith(output.endpoint_service_name, "com.amazonaws.vpce.")
    error_message = "Endpoint service must be created and expose its service name."
  }
  assert {
    condition     = output.endpoint_service_state == "Available"
    error_message = "Endpoint service must be Available after apply."
  }
  assert {
    condition     = length(aws_vpc_endpoint_service_allowed_principal.this) == length(var.allowed_principals)
    error_message = "Every allowed principal must be registered."
  }
}

run "consumer_side" {
  command = apply

  variables {
    # consumer_vpc_id and consumer_subnet_ids come from -var; the service name comes
    # from the provider run, as in the two-call same-account pattern.
    consumer_service_name        = run.provider_side.endpoint_service_name
    consumer_private_dns_enabled = false
  }

  assert {
    condition     = output.consumer_endpoint_id != null && aws_vpc_endpoint.this[0].vpc_endpoint_type == "Interface"
    error_message = "Consumer Interface endpoint must be created."
  }
  assert {
    condition     = output.consumer_endpoint_state == "available"
    error_message = "With acceptance_required = false the endpoint must be available."
  }
  assert {
    condition     = length(aws_security_group.consumer[0].ingress) == 0 && length(aws_security_group.consumer[0].egress) == 0
    error_message = "The module-owned endpoint security group must have no rules."
  }
}
