# terraform-aws-privatelink — Design Summary (v0.1.0)

This document explains what the module does, every design decision and why, the monitoring gap, and what still needs a live AWS run. It is written for a lead architect or technical reviewer.

---

## Two-sided design

PrivateLink always has two parties: a provider that exposes a service behind a load balancer, and consumers that reach it through interface endpoints. One module covers both because the two sides share a contract — the provider's `endpoint_service_name` is exactly the consumer's `consumer_service_name` — and keeping both in one place keeps tagging, naming, policies and documentation consistent. Each side is created only when its inputs are set, so the same module serves a provider stack, a consumer stack, or a same-account test.

## What the client gets

- Provider: an endpoint service with an explicit acceptance decision, principal-scoped access (no wildcard), notifications on every connection event, and an optional private DNS name with opt-in verification (`verify_private_dns`, a second apply).
- Consumer: a multi-AZ Interface endpoint in private subnets with a security group that has no rules, and private DNS on by default.
- Alarms on PrivateLink's own metrics, OPA policies, basic/complete/provider/consumer examples, an offline CI fixture, mock tests and an on-demand integration test.

---

## Design decisions

### The consumer side keys on the subnet list, not the service name
`create_consumer = length(var.consumer_subnet_ids) > 0`. In a same-account stack the service name comes from the provider module's output and is unknown at plan time; a condition like `consumer_service_name != null` is then unknown too, and Terraform refuses a `count` it cannot decide. A list's length is known even when its items are not. Preconditions on the endpoint then require `consumer_vpc_id` and `consumer_service_name`. The provider side uses the same idea: the lengths of `provider_nlb_arns` / `gateway_load_balancer_arns`.

### Same account: two module calls, not one
A single call cannot feed its own `endpoint_service_name` output into its own `consumer_service_name` input — the module's inputs would depend on its own outputs. With two calls in one root stack, Terraform creates the endpoint service, then the endpoint, in one apply; no two-step apply is needed.

### Acceptance must be an explicit decision
`acceptance_required` defaults to `null` and a precondition fails the plan when the provider side is created without it. OPA warns when `false` appears in prod or staging.

### No wildcard principals
`allowed_principals` must be IAM or Organizations ARNs, and a separate validation rejects `*` with a specific message; OPA denies it in the plan as well. Principals are separate `aws_vpc_endpoint_service_allowed_principal` resources so adding or removing one does not touch the service.

### Notifications on the real resource arguments
`aws_vpc_endpoint_connection_notification` takes the SNS topic as `connection_notification_arn` (there is no `sns_topic_arn`) and has no `tags` argument. One notification per topic covers Connect, Accept, Reject and Delete.

### The consumer security group has no egress
Security groups are stateful: replies to connections the endpoint accepts are allowed automatically, and interface endpoint network interfaces never open connections of their own. So the group has no ingress (callers add `aws_vpc_security_group_ingress_rule` resources on `consumer_security_group_id`) and no egress — Terraform removes AWS's default allow-all egress rule from new groups. No inline rules are declared, so standalone rules added by callers are never removed by the module.

### Private DNS on by default
`consumer_private_dns_enabled = true`. It needs the provider's verified private DNS name and a consumer VPC with DNS support and hostnames; consumers of a service without a private DNS name set it to `false`.

### Module tags merged last
`ManagedBy`, `Module` and `Environment` are merged after `var.tags`, so callers cannot override them — tag-based SCPs and cost reports can rely on them.

---

## CloudWatch metrics — and the real gap

AWS PrivateLink publishes metrics automatically, every minute, at no extra cost (AWS PrivateLink User Guide, "CloudWatch metrics for AWS PrivateLink"):

- **`AWS/PrivateLinkServices`** (provider): ActiveConnections, BytesProcessed, EndpointsCount, NewConnections, RstPacketsSent, RstPacketsGenerated. `EndpointsCount` is published with the dimension `Service Id` only; the others with `Service Id` alone or combined with `Az`, `Load Balancer Arn` or `VPC Endpoint Id`.
- **`AWS/PrivateLinkEndpoints`** (consumer): ActiveConnections, BytesProcessed, NewConnections, PacketsDropped, RstPacketsReceived, published with `Endpoint Type`, `Service Name`, `VPC Endpoint Id`, `VPC Id` (optionally plus `Subnet Id`).

The module alarms on `EndpointsCount < 1` and `RstPacketsSent` (provider, dimension `Service Id`) and on `PacketsDropped` (consumer, the four-dimension set).

The rebuild specification used `"Endpoint Service" = <service name>` for the provider alarms and `"VPC Endpoint Id"` alone for the consumer alarm. Neither is a published dimension set, so those alarms would never receive data. The module uses the documented sets instead. `EndpointsCount` is reported only while non-zero, so its alarm treats missing data as breaching.

**Endpoint state has no metric.** `pendingAcceptance` / `available` / `rejected` / `failed` are visible only through the API. Alternatives:
- the `consumer_endpoint_state` output after each apply;
- the provider-side SNS notifications (Connect, Accept, Reject, Delete);
- an EventBridge rule on `aws.ec2` "VPC Endpoint State-change Notification" events;
- VPC flow logs plus Logs Insights for traffic-level analysis.

---

## Verification

| Check | Result |
|---|---|
| `terraform validate` (module and every example) | See the build report |
| `terraform test` (mock provider) | See the build report |
| `conftest verify` (Rego tests) | Not run locally; runs in CI via `policy.yml` |

---

## What still needs a live AWS run

- **Private DNS on a pending endpoint:** whether AWS accepts `private_dns_enabled = true` on an endpoint still in `pendingAcceptance`, or requires enabling it after acceptance.
- **Private DNS verification:** TXT publication, verification and consumer resolution.
- **GWLB consumer path:** GWLB endpoint services are consumed through `GatewayLoadBalancer` endpoints plus route-table entries, which this module does not build (its consumer side creates Interface endpoints only).
- **Alarm firing:** `EndpointsCount` with and without consumers, `RstPacketsSent` with unhealthy NLB targets, `PacketsDropped` with a blocking security group. Dimension sets come from the AWS documentation and cannot be verified offline.
- **Cross-account end to end:** request, notification, acceptance and traffic through the NLB.
- **Organizations and OU ARNs as allowed principals.**

---

*Generated by Devotica automated module build — 2026-12-04*
