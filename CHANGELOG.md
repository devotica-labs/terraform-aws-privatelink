# Changelog

## [0.1.0] - 2026-12-14

### Added
- Initial release of terraform-aws-privatelink.
- Provider side: `aws_vpc_endpoint_service` backed by an NLB (from terraform-aws-nlb) or a GWLB
  (mutually exclusive). `acceptance_required` must be set explicitly (plan-time check).
  Allowed principals as separate resources, with the wildcard `*` rejected. SNS notifications on
  Connect/Accept/Reject/Delete via `aws_vpc_endpoint_connection_notification`
  (`connection_notification_arn`). Optional private DNS name with a `dns_verification_details`
  output for caller-managed TXT records.
- Consumer side: Interface `aws_vpc_endpoint` with a module-created security group that has no
  ingress and no egress, private DNS enabled by default, and multi-AZ subnets checked at plan
  time (private, in `consumer_vpc_id`, one per AZ).
- Side selection from list lengths only (`provider_nlb_arns`/`gateway_load_balancer_arns`,
  `consumer_subnet_ids`), so a service name from the same stack never breaks resource counts.
  Same-account deployments use two module calls in one apply.
- CloudWatch alarms on AWS PrivateLink metrics: `EndpointsCount` (no connected endpoints) and
  `RstPacketsSent` on `AWS/PrivateLinkServices` (dimension `Service Id`), and `PacketsDropped`
  on `AWS/PrivateLinkEndpoints` (dimensions `Endpoint Type`, `Service Name`, `VPC Endpoint Id`, `VPC Id`).
- Endpoint state monitoring gap documented (no CloudWatch metric): use the
  `consumer_endpoint_state` output, connection notifications or EventBridge.
- Module tags (`ManagedBy`, `Module`, `Environment`) merged last so callers cannot override them.
- OPA policies enforcing required tags, no wildcard principals and Interface endpoints, with
  warnings for auto-accept in prod/staging, missing notifications in prod, and disabled private DNS.
- Opt-in private DNS verification (`verify_private_dns`, default `false`) using
  `aws_vpc_endpoint_service_private_dns_verification` with `wait_for_verification`. A second
  apply, once the TXT record from `dns_verification_details` is published. New output
  `private_dns_verification_requested`.
- Examples: basic (minimal, same account, sandbox), complete (both sides, every security option,
  prod; offline plan fixture for `policy.yml`), provider and consumer (cross-account split), and
  ci (offline plan fixture for the shared CI conftest job).
- Unit, contract and integration tests (integration runs on demand with real AWS resources);
  CI workflow and module policy gate. `docs/DESIGN.md` one-page design.
