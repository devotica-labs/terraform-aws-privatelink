# terraform-aws-privatelink

> Devotica · AWS PrivateLink (provider and consumer) · Enterprise Module

[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)

A production-grade Terraform module for both sides of an AWS PrivateLink connection: the endpoint service that exposes a service from one account, and the interface endpoint that reaches it from another — without VPC peering, internet exposure or overlapping-CIDR problems. Designed to be PCI-DSS and RBI-compliant out of the box — an explicit acceptance decision, no wildcard principals, deny-by-default endpoint security groups and private DNS. Clients choose who may connect and where; the security baseline is not negotiable.

---

## What this module does

**Provider side** (the account exposing the service)
- Puts your Network Load Balancer (from terraform-aws-nlb) — or a Gateway Load Balancer — behind a PrivateLink endpoint service.
- Lets only the AWS accounts, roles, organizations or OUs you list request a connection, and makes you decide whether each request needs your approval.
- Notifies an SNS topic when a consumer requests, is accepted for, is rejected from or drops a connection.
- Gives your service a private DNS name and hands you the TXT record that proves you own the domain.

**Consumer side** (the account connecting to the service)
- Creates an interface endpoint with one network interface in each of your private subnets (one per Availability Zone).
- Attaches a security group with no rules, so nothing reaches the endpoint until you allow it.
- Turns on private DNS, so applications use the provider's DNS name instead of endpoint IDs.

**Both sides** raise CloudWatch alarms from PrivateLink's own metrics when you give the module an SNS topic.

The provider side switches on when `provider_nlb_arns` (or `gateway_load_balancer_arns`) is non-empty; the consumer side when `consumer_subnet_ids` is non-empty.

---

## Deployment guide (cross-account)

| Step | Who | What |
|---|---|---|
| 1 | Provider | Deploy the NLB with **terraform-aws-nlb** (for PrivateLink: `cross_zone_load_balancing = "on"`, and decide `enforce_security_group_inbound_rules_on_private_link_traffic`). |
| 2 | Provider | Deploy this module with provider variables only: `provider_nlb_arns = [module.nlb.nlb_arn]`, `acceptance_required`, `allowed_principals`, `provider_notification_arns`, optionally `provider_private_dns_name`. |
| 3 | Provider | Share `terraform output endpoint_service_name` with the consumer team. |
| 4 | Consumer | Deploy this module with consumer variables only: `consumer_vpc_id`, `consumer_subnet_ids`, `consumer_service_name`. With approval required, the endpoint starts as `pendingAcceptance`. |
| 5 | Provider | Accept the connection (VPC → Endpoint services → Endpoint connections) when the Connect notification arrives. The consumer's `consumer_endpoint_state` becomes `available`. |
| 6 | Provider | If `provider_private_dns_name` is set: publish the TXT record from `dns_verification_details` and verify the domain (see below). |
| 7 | Consumer | Add an `aws_vpc_security_group_ingress_rule` on `consumer_security_group_id` for each application that uses the endpoint. |
| 8 | Consumer | Point the application at the provider's DNS name (private DNS on) or the first `consumer_endpoint_dns_entries` name (private DNS off). |

**Same account:** use two module calls in one root stack — one with provider variables, one with consumer variables and `consumer_service_name = module.privatelink_provider.endpoint_service_name`. Terraform creates the service before the endpoint in a single apply. One module call cannot feed its own output back as an input. See [`examples/basic`](examples/basic).

---

## What you must decide (required inputs)

Some inputs have no default on purpose: they decide who can reach your service and where, and the right answer depends on your trust model. Each variable's description lists the options, the trade-offs, any PCI-DSS or RBI note and the Devotica recommendation in [brackets] — see the [Inputs](#inputs) table.

| Variable | Side | What it controls | Devotica recommendation |
|---|---|---|---|
| `name` | Both | Prefix for every resource | Service plus environment, e.g. `payments-api-prod` |
| `provider_nlb_arns` (or `gateway_load_balancer_arns`) | Provider | The load balancer behind the endpoint service; turns the provider side on | `[module.nlb.nlb_arn]` |
| `acceptance_required` | Provider | Whether you approve each consumer connection. No default — the plan fails if unset | `true` for external sharing; `false` only for trusted intra-org automation |
| `allowed_principals` | Provider | Who may request a connection; `*` is rejected | Account ARNs (`arn:aws:iam::<account>:root`) |
| `consumer_subnet_ids` | Consumer | Private subnets for the endpoint (one per AZ); turns the consumer side on | Every AZ the provider's service supports |
| `consumer_vpc_id` | Consumer | The consumer VPC (needs DNS support and hostnames) | The application VPC |
| `consumer_service_name` | Consumer | Which endpoint service to connect to | The provider's `endpoint_service_name` output |

---

## What is always on (non-negotiable security baseline)

These settings are hardcoded and cannot be changed by passing variables.

| Setting | Value | Why |
|---|---|---|
| Acceptance decision | `acceptance_required` must be set explicitly when the provider side is created | Nobody ships auto-accept by accident |
| Allowed principals | Specific IAM or Organizations ARNs only; `*` rejected | The service is never open to every AWS account |
| Consumer endpoint type | `Interface` | The PrivateLink endpoint type |
| Consumer security group | Module-owned, no ingress and no egress | Each application is granted explicitly; endpoints only answer connections (security groups are stateful) |
| Consumer placement | Private subnets in `consumer_vpc_id`, one per AZ | Checked at plan time |
| Private DNS | On by default for consumers | Applications use the service's name, not endpoint IDs |
| Module tags | `ManagedBy`, `Module`, `Environment` merged last | Callers cannot override them |

---

## Optional features

| Feature | Variables | Default | Notes |
|---|---|---|---|
| Connection notifications (Connect, Accept, Reject, Delete) | `provider_notification_arns` | none | SNS topic policy must allow `vpce.amazonaws.com` |
| Private DNS name | `provider_private_dns_name` | none | Domain verification required (below) |
| Private DNS verification | `verify_private_dns` | `false` | Second apply, after the TXT record is published (below) |
| GWLB backend | `gateway_load_balancer_arns` | none | Mutually exclusive with `provider_nlb_arns` |
| Extra consumer security groups (up to 4) | `consumer_additional_security_group_ids` | none | — |
| Dual-stack consumer endpoint | `consumer_ip_address_type` | `ipv4` | The service must support IPv6 |
| Consumer private DNS off | `consumer_private_dns_enabled` | `true` | Set `false` when the provider has no private DNS name |
| Alarms | `alarm_sns_topic_arn` | off | Standard alarm charges; the metrics are free |

---

## Usage

### Provider

```hcl
module "privatelink" {
  source = "git::https://github.com/devotica-labs/terraform-aws-privatelink.git?ref=v0.1.0"

  name                       = "payments-api-prod"
  provider_nlb_arns          = [module.nlb.nlb_arn]
  acceptance_required        = true
  allowed_principals         = ["arn:aws:iam::444455556666:root"]
  provider_private_dns_name  = "payments-api.internal.example.com"
  provider_notification_arns = [aws_sns_topic.privatelink_requests.arn]
  alarm_sns_topic_arn        = aws_sns_topic.platform_alerts.arn
}
```

### Consumer

```hcl
module "privatelink" {
  source = "git::https://github.com/devotica-labs/terraform-aws-privatelink.git?ref=v0.1.0"

  name                  = "payments-api-consumer"
  consumer_vpc_id       = module.vpc.vpc_id
  consumer_subnet_ids   = module.vpc.private_subnet_ids
  consumer_service_name = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
  alarm_sns_topic_arn   = aws_sns_topic.platform_alerts.arn
}

resource "aws_vpc_security_group_ingress_rule" "app_to_endpoint" {
  security_group_id            = module.privatelink.consumer_security_group_id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}
```

More examples: [`basic`](examples/basic) (minimal, same account), [`complete`](examples/complete) (both sides, every security option), [`provider`](examples/provider) and [`consumer`](examples/consumer) (the cross-account split), and [`ci`](examples/ci) (offline plan fixture for the shared CI policy job — not for deployment).

---

## Private DNS and domain verification

A private DNS name lets consumers use a name like `payments-api.internal.example.com` instead of an endpoint-specific one. AWS enables it only after you prove you control the domain:

1. Set `provider_private_dns_name` and apply. The `dns_verification_details` output returns a record with `name`, `type` (`TXT`) and `value`.
2. Publish that TXT record under the domain in its **public** DNS zone (Route 53 or your DNS provider).
3. Set `verify_private_dns = true` and apply again. The module creates `aws_vpc_endpoint_service_private_dns_verification` and waits for the result; the apply fails if AWS cannot find the TXT record. (Without the module: console → Endpoint services → Actions → Verify domain ownership, or `aws ec2 start-vpc-endpoint-service-private-dns-verification`.)
4. Once verified, consumers with `consumer_private_dns_enabled = true` resolve the name to their endpoint's private IPs (their VPC needs DNS support and DNS hostnames).

Until then, consumers can use `base_endpoint_dns_names` / `consumer_endpoint_dns_entries`. Reference: [AWS PrivateLink — Manage DNS names for VPC endpoint services](https://docs.aws.amazon.com/vpc/latest/privatelink/manage-dns-names.html).

> If the provider requires acceptance and AWS refuses private DNS on an endpoint that is still `pendingAcceptance`, apply the consumer with `consumer_private_dns_enabled = false`, let the provider accept, then set it to `true`.

---

## Monitoring

AWS PrivateLink publishes CloudWatch metrics automatically (one-minute data, no extra cost). With `alarm_sns_topic_arn` set, the module creates:

| Side | Alarm | Metric (namespace, dimensions) | Fires when |
|---|---|---|---|
| Provider | `<name>-no-active-endpoints` | `EndpointsCount` (`AWS/PrivateLinkServices`, `Service Id`) | No consumer endpoint is connected. The metric is only reported while non-zero, so missing data counts as zero — a new service alarms until its first consumer is accepted |
| Provider | `<name>-rst-packets` | `RstPacketsSent` (`AWS/PrivateLinkServices`, `Service Id`) | More than 100 resets per 5 minutes for two periods — usually unhealthy NLB targets |
| Consumer | `<name>-consumer-packets-dropped` | `PacketsDropped` (`AWS/PrivateLinkEndpoints`, `Endpoint Type`, `Service Name`, `VPC Endpoint Id`, `VPC Id`) | The endpoint drops packets |

**The gap — endpoint state.** Whether a consumer endpoint is `pendingAcceptance`, `available`, `rejected` or `failed` has no CloudWatch metric. Use the `consumer_endpoint_state` output after each apply, the provider-side Connect/Accept/Reject/Delete notifications, or an EventBridge rule on `aws.ec2` "VPC Endpoint State-change Notification" events. For traffic-level analysis, use VPC flow logs on the endpoint network interfaces (consumer) or the NLB subnets (provider) with CloudWatch Logs Insights or Athena.

---

## Compliance

| Standard | Requirement | How this module satisfies it |
|---|---|---|
| PCI-DSS 1.3.1 | Restrict inbound traffic to the CDE | Only listed principals can request access; acceptance is an explicit decision; consumer endpoints accept only security-group-approved sources |
| PCI-DSS 1.3.2 | Restrict outbound traffic from the CDE | Service traffic stays on the AWS network through private interface endpoints, never the internet; the endpoint security group has no egress |
| PCI-DSS 10.4.1.1 | Automated mechanisms review logs and security events | Alarms on connected endpoints, resets and dropped packets; SNS notifications on every connection event |

The OPA policies in [`policies/`](policies) run in this repository's CI against the offline `examples/complete` plan. To enforce them on a client deployment, run `conftest test --namespace privatelink` with these policies against that deployment's `terraform show -json` output.

---

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.44, < 7.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.75.0 |

## Resources

| Name | Type |
|------|------|
| [aws_cloudwatch_metric_alarm.consumer_packets_dropped](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.no_active_endpoints](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.rst_packets](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_security_group.consumer](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_endpoint.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint) | resource |
| [aws_vpc_endpoint_connection_notification.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint_connection_notification) | resource |
| [aws_vpc_endpoint_service.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint_service) | resource |
| [aws_vpc_endpoint_service_allowed_principal.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint_service_allowed_principal) | resource |
| [aws_vpc_endpoint_service_private_dns_verification.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint_service_private_dns_verification) | resource |
| [aws_subnet.consumer](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnet) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_name"></a> [name](#input\_name) | Base name for all resources created by this module (endpoint service, endpoint,<br/>security group, alarms). 1-40 characters: lowercase letters, digits and hyphens,<br/>not starting or ending with a hyphen.<br/><br/>[Devotica recommendation: service name plus environment, e.g. "payments-api-prod"] | `string` | n/a | yes |
| <a name="input_acceptance_required"></a> [acceptance\_required](#input\_acceptance\_required) | Whether each new consumer connection must be approved by the provider before<br/>traffic flows. Must be set explicitly whenever the provider side is created —<br/>there is no default, and the plan fails if it is left unset.<br/><br/>Options:<br/>  true  — Manual approval of every connection request.<br/>          [Devotica recommendation for external sharing: other companies,<br/>           customers, or accounts outside your control]<br/>  false — Requests from principals in allowed\_principals are accepted<br/>          automatically. Only for trusted intra-organization automation.<br/>          WARNING: every listed principal can connect immediately.<br/><br/>PCI-DSS 1.3.1: Restrict network access to only authorised systems. | `bool` | `null` | no |
| <a name="input_alarm_sns_topic_arn"></a> [alarm\_sns\_topic\_arn](#input\_alarm\_sns\_topic\_arn) | SNS topic for CloudWatch alarms. When set, the module creates alarms from AWS<br/>PrivateLink's own metrics:<br/>- Provider: no connected endpoints (EndpointsCount), RST packets sent (RstPacketsSent)<br/>- Consumer: packets dropped at the endpoint (PacketsDropped)<br/><br/>[Devotica recommendation: always set for production on both sides]<br/>PCI-DSS 10.4.1.1: Automated mechanisms to review logs and security events.<br/>Cost: Standard CloudWatch alarm charges; the metrics themselves are free. | `string` | `null` | no |
| <a name="input_allowed_principals"></a> [allowed\_principals](#input\_allowed\_principals) | AWS principals allowed to request a connection to the endpoint service.<br/>Empty means nobody can connect. The wildcard "*" is rejected.<br/><br/>Accepted formats:<br/>  "arn:aws:iam::123456789012:root"                         — an entire account<br/>  "arn:aws:iam::123456789012:role/my-role"                 — a specific role<br/>  "arn:aws:iam::123456789012:user/my-user"                 — a specific user<br/>  "arn:aws:organizations::123456789012:organization/o-xxx" — an organization<br/>  "arn:aws:organizations::123456789012:ou/o-xxx/ou-xxx"    — an OU<br/><br/>[Devotica recommendation: account ARNs (arn:aws:iam::ACCOUNT:root)]<br/>Security: even with acceptance\_required = false, only these principals can connect. | `list(string)` | `[]` | no |
| <a name="input_consumer_additional_security_group_ids"></a> [consumer\_additional\_security\_group\_ids](#input\_consumer\_additional\_security\_group\_ids) | Additional security groups to attach to the endpoint network interfaces, on top of<br/>the module-created group (which has no rules). Up to 4 (AWS limit: 5 per endpoint).<br/><br/>[Devotica recommendation: add ingress rules to consumer\_security\_group\_id instead of<br/> attaching broad pre-existing groups] | `list(string)` | `[]` | no |
| <a name="input_consumer_ip_address_type"></a> [consumer\_ip\_address\_type](#input\_consumer\_ip\_address\_type) | IP address type for the endpoint network interfaces.<br/><br/>Options:<br/>  "ipv4"      — IPv4 only. [Devotica recommendation]<br/>  "dualstack" — IPv4 and IPv6; the endpoint service must support IPv6. | `string` | `"ipv4"` | no |
| <a name="input_consumer_private_dns_enabled"></a> [consumer\_private\_dns\_enabled](#input\_consumer\_private\_dns\_enabled) | Enable private DNS on the consumer endpoint, so the provider's private DNS name<br/>resolves to the endpoint's private IPs inside the consumer VPC.<br/><br/>Requires the provider's private DNS name to be verified and the consumer VPC to<br/>have DNS support and DNS hostnames enabled. Set false when the provider has no<br/>private DNS name.<br/><br/>[Devotica recommendation: true] | `bool` | `true` | no |
| <a name="input_consumer_service_name"></a> [consumer\_service\_name](#input\_consumer\_service\_name) | The endpoint service to connect to — the provider's endpoint\_service\_name output.<br/>Format: com.amazonaws.vpce.<region>.vpce-svc-<id>. Required when consumer\_subnet\_ids is set.<br/><br/>[Devotica recommendation: reference the provider output directly where possible] | `string` | `null` | no |
| <a name="input_consumer_subnet_ids"></a> [consumer\_subnet\_ids](#input\_consumer\_subnet\_ids) | Private subnets for the endpoint network interfaces, one per Availability Zone.<br/>The consumer side switches on when this list is non-empty.<br/><br/>Checked at plan time: private subnets, all in consumer\_vpc\_id, each in a different AZ.<br/><br/>[Devotica recommendation: one subnet in every AZ the provider's service supports] | `list(string)` | `[]` | no |
| <a name="input_consumer_vpc_id"></a> [consumer\_vpc\_id](#input\_consumer\_vpc\_id) | VPC for the consumer interface endpoint. Required when consumer\_subnet\_ids is set.<br/>The VPC needs DNS support and DNS hostnames enabled for private DNS.<br/><br/>[Devotica recommendation: the application VPC that uses the service] | `string` | `null` | no |
| <a name="input_environment"></a> [environment](#input\_environment) | Deployment environment. Used in tags and OPA policy evaluation.<br/><br/>Options:<br/>  "prod"    — Production. [Devotica default]<br/>  "staging" — Pre-production.<br/>  "dev"     — Development.<br/>  "sandbox" — Ephemeral. | `string` | `"prod"` | no |
| <a name="input_gateway_load_balancer_arns"></a> [gateway\_load\_balancer\_arns](#input\_gateway\_load\_balancer\_arns) | Gateway Load Balancer ARNs for a GWLB-backed endpoint service. Mutually exclusive<br/>with provider\_nlb\_arns.<br/><br/>[Devotica recommendation: use provider\_nlb\_arns for standard PrivateLink services;<br/> GWLB is only for inline security appliances] | `list(string)` | `[]` | no |
| <a name="input_provider_nlb_arns"></a> [provider\_nlb\_arns](#input\_provider\_nlb\_arns) | NLB ARNs backing the PrivateLink endpoint service — the nlb\_arn output of<br/>terraform-aws-nlb. Setting this turns the provider side on.<br/><br/>Rules:<br/>- Network Load Balancer ARNs only (".../loadbalancer/net/...")<br/>- Same region as the endpoint service<br/>- Up to 10 NLBs (AWS limit)<br/><br/>Leave empty for a consumer-only deployment.<br/><br/>[Devotica recommendation: a single NLB from terraform-aws-nlb]<br/>PCI-DSS 1.3.1: PrivateLink keeps service traffic on the AWS network, never the internet. | `list(string)` | `[]` | no |
| <a name="input_provider_notification_arns"></a> [provider\_notification\_arns](#input\_provider\_notification\_arns) | SNS topic ARNs notified on every connection event: Connect, Accept, Reject, Delete.<br/>Each topic's access policy must allow vpce.amazonaws.com to publish.<br/><br/>[Devotica recommendation: always set for production, so connection requests are<br/> approved or rejected promptly] | `list(string)` | `[]` | no |
| <a name="input_provider_private_dns_name"></a> [provider\_private\_dns\_name](#input\_provider\_private\_dns\_name) | Optional private DNS name for the endpoint service, e.g. "payments.internal.example.com".<br/>AWS returns a TXT record (see the dns\_verification\_details output) that you publish<br/>in the domain's public DNS zone to prove ownership. After verification, consumers<br/>with private DNS enabled resolve this name to their endpoint's private IPs.<br/><br/>[Devotica recommendation: set for production services so consumers use a stable name]<br/>Leave null to use the AWS-generated endpoint DNS names. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for all taggable resources. Supply Project, Owner, CostCenter and Repo. ManagedBy, Module and Environment are set by the module and cannot be overridden. | `map(string)` | `{}` | no |
| <a name="input_verify_private_dns"></a> [verify\_private\_dns](#input\_verify\_private\_dns) | Ask AWS to verify ownership of provider\_private\_dns\_name, using the<br/>aws\_vpc\_endpoint\_service\_private\_dns\_verification resource.<br/><br/>The TXT record from the dns\_verification\_details output must ALREADY exist in the<br/>domain's public DNS zone, so this is a second apply:<br/>  1. Apply with provider\_private\_dns\_name set and verify\_private\_dns = false.<br/>  2. Publish the TXT record from dns\_verification\_details.<br/>  3. Apply again with verify\_private\_dns = true. The apply waits until AWS<br/>     confirms the domain and fails if verification does not succeed.<br/><br/>Requires provider\_private\_dns\_name. [Devotica default: false] | `bool` | `false` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_acceptance_required"></a> [acceptance\_required](#output\_acceptance\_required) | Whether new consumer connections require manual acceptance. |
| <a name="output_alarm_arns"></a> [alarm\_arns](#output\_alarm\_arns) | Map of alarm name to ARN for all CloudWatch alarms created by this module. Empty map when no alarms are created. |
| <a name="output_base_endpoint_dns_names"></a> [base\_endpoint\_dns\_names](#output\_base\_endpoint\_dns\_names) | Base DNS names of the endpoint service. Consumers can use these until private DNS is verified. |
| <a name="output_consumer_endpoint_arn"></a> [consumer\_endpoint\_arn](#output\_consumer\_endpoint\_arn) | ARN of the consumer VPC endpoint. |
| <a name="output_consumer_endpoint_dns_entries"></a> [consumer\_endpoint\_dns\_entries](#output\_consumer\_endpoint\_dns\_entries) | DNS entries of the consumer endpoint (regional first, then one per AZ). Use the first dns\_name when private DNS is off. |
| <a name="output_consumer_endpoint_id"></a> [consumer\_endpoint\_id](#output\_consumer\_endpoint\_id) | ID of the consumer VPC endpoint. |
| <a name="output_consumer_endpoint_state"></a> [consumer\_endpoint\_state](#output\_consumer\_endpoint\_state) | pendingAcceptance if provider has acceptance\_required = true. available once accepted. Not published as a CloudWatch metric. |
| <a name="output_consumer_network_interface_ids"></a> [consumer\_network\_interface\_ids](#output\_consumer\_network\_interface\_ids) | Network interface IDs of the consumer endpoint (one per subnet). |
| <a name="output_consumer_security_group_id"></a> [consumer\_security\_group\_id](#output\_consumer\_security\_group\_id) | ID of the consumer endpoint security group created by this module. Attach aws\_vpc\_security\_group\_ingress\_rule resources to it to allow applications to reach the endpoint. |
| <a name="output_dns_verification_details"></a> [dns\_verification\_details](#output\_dns\_verification\_details) | Add the returned TXT record to your DNS provider to verify domain ownership. After verification AWS enables private DNS for consumers. A list of objects with name, state, type and value; empty unless provider\_private\_dns\_name is set. |
| <a name="output_endpoint_service_arn"></a> [endpoint\_service\_arn](#output\_endpoint\_service\_arn) | ARN of the VPC endpoint service. |
| <a name="output_endpoint_service_id"></a> [endpoint\_service\_id](#output\_endpoint\_service\_id) | ID of the VPC endpoint service. Use it to accept connections in the console or CLI. |
| <a name="output_endpoint_service_name"></a> [endpoint\_service\_name](#output\_endpoint\_service\_name) | Service name of the VPC endpoint service — pass this to consumers as consumer\_service\_name. Format: com.amazonaws.vpce.<region>.vpce-svc-<id> |
| <a name="output_endpoint_service_state"></a> [endpoint\_service\_state](#output\_endpoint\_service\_state) | State of the endpoint service (Available after creation). |
| <a name="output_private_dns_verification_requested"></a> [private\_dns\_verification\_requested](#output\_private\_dns\_verification\_requested) | True when this module asked AWS to verify provider\_private\_dns\_name (verify\_private\_dns = true). Check dns\_verification\_details for the resulting state. |
<!-- END_TF_DOCS -->

---

## Support

This module is maintained by Devotica / V3 Consultancies. For issues or questions, open a GitHub issue or contact the platform team.
