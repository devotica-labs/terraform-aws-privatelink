# terraform-aws-privatelink — Design

## Purpose

AWS PrivateLink lets one AWS account offer a service to other accounts privately:
traffic stays on the AWS network and never crosses the internet. There are always
two sides. The **service side** puts a load balancer behind an *endpoint service*.
The **consumer side** creates an *interface endpoint* in its own VPC that connects to
that service. This module builds either side, or both, with safe settings that
cannot be switched off.

Each side turns on from its inputs: the service side when you pass load balancer
ARNs, the consumer side when you pass subnets. One module call can be a service, a
consumer, or both.

## Inputs and defaults

| Input | Side | Default | What it does |
|---|---|---|---|
| `name` | Both | required | Prefix for every resource name |
| `environment` | Both | `prod` | Tag value; `prod`, `staging`, `dev` or `sandbox` |
| `tags` | Both | `{}` | Your tags (Project, Owner, CostCenter, Repo) |
| `provider_nlb_arns` / `gateway_load_balancer_arns` | Service | `[]` | The load balancer behind the service; turns the service side on |
| `acceptance_required` | Service | none (must be set) | Whether you approve each connection |
| `allowed_principals` | Service | `[]` (nobody) | Accounts, roles or org units allowed to connect |
| `provider_private_dns_name` | Service | none | A friendly DNS name for the service |
| `verify_private_dns` | Service | `false` | Ask AWS to verify that name (second apply, after the TXT record exists) |
| `provider_notification_arns` | Service | `[]` | SNS topics told about every connection event |
| `consumer_subnet_ids` | Consumer | `[]` | Private subnets, one per AZ; turns the consumer side on |
| `consumer_vpc_id` | Consumer | none | The VPC for the endpoint |
| `consumer_service_name` | Consumer | none | The service to connect to |
| `consumer_private_dns_enabled` | Consumer | `true` | Resolve the service's DNS name inside the VPC |
| `consumer_additional_security_group_ids` | Consumer | `[]` | Up to 4 extra security groups |
| `consumer_ip_address_type` | Consumer | `ipv4` | `ipv4` or `dualstack` |
| `alarm_sns_topic_arn` | Both | none (no alarms) | Where CloudWatch alarms are sent |

## Security defaults

- **No accidental auto-accept.** `acceptance_required` has no default; the plan stops
  if you leave it unset.
- **No open services.** The wildcard principal `*` is refused. Only the ARNs you list
  can ask to connect.
- **Closed endpoint.** The consumer security group starts with no rules at all. You
  grant each application explicitly.
- **Private placement.** Consumer subnets must be private, in the given VPC, and in
  different Availability Zones. This is checked before anything is created.
- **Guards fail the plan.** These rules are variable validations and resource
  preconditions, not warnings, so a bad setting stops the deployment.
- **Fixed tags.** `ManagedBy`, `Module` and `Environment` are set by the module and
  cannot be overridden.
- **Policy checks.** OPA rules in `policies/` run in CI against a plan of
  `examples/complete`.

## Outputs

| Output | Side | Use |
|---|---|---|
| `endpoint_service_name` | Service | Give this to consumers (their `consumer_service_name`) |
| `endpoint_service_id`, `_arn`, `_state` | Service | Accept connections; reference the service |
| `dns_verification_details` | Service | The TXT record to publish for the DNS name |
| `private_dns_verification_requested` | Service | Whether this apply asked AWS to verify the name |
| `base_endpoint_dns_names` | Service | DNS names usable before private DNS is ready |
| `consumer_endpoint_id`, `_arn`, `_state` | Consumer | `pendingAcceptance` until approved, then `available` |
| `consumer_endpoint_dns_entries` | Consumer | DNS names to use when private DNS is off |
| `consumer_security_group_id` | Consumer | Add ingress rules here |
| `consumer_network_interface_ids` | Consumer | One network interface per subnet |
| `alarm_arns` | Both | Every alarm the module created |

## Examples

**Service side** — expose a service behind an NLB and approve each consumer:

```hcl
module "privatelink_service" {
  source = "git::https://github.com/devotica-labs/terraform-aws-privatelink.git?ref=v0.1.0"

  name                       = "payments-api-prod"
  provider_nlb_arns          = [module.nlb.nlb_arn]
  acceptance_required        = true
  allowed_principals         = ["arn:aws:iam::444455556666:root"]
  provider_private_dns_name  = "payments-api.internal.example.com"
  verify_private_dns         = false # true on the second apply, once the TXT record exists
  provider_notification_arns = [aws_sns_topic.connection_requests.arn]
  tags                       = { Project = "payments", Owner = "platform@example.com", CostCenter = "PLATFORM" }
}
```

**Consumer side** — connect from your VPC, then allow your application in:

```hcl
module "privatelink_endpoint" {
  source = "git::https://github.com/devotica-labs/terraform-aws-privatelink.git?ref=v0.1.0"

  name                  = "payments-api-endpoint"
  consumer_vpc_id       = module.vpc.vpc_id
  consumer_subnet_ids   = module.vpc.private_subnet_ids
  consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  tags                  = { Project = "checkout", Owner = "checkout@example.com", CostCenter = "CHECKOUT" }
}

resource "aws_vpc_security_group_ingress_rule" "app_to_endpoint" {
  security_group_id            = module.privatelink_endpoint.consumer_security_group_id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}
```

Full versions: `examples/basic` (both sides, minimal, one account),
`examples/complete` (both sides, every security option), and `examples/provider` /
`examples/consumer` (the usual cross-account split).
