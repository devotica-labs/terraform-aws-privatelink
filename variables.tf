################################################################################
# GROUP A — Shared
################################################################################

variable "name" {
  type        = string
  description = <<-EOT
    Base name for all resources created by this module (endpoint service, endpoint,
    security group, alarms). 1-40 characters: lowercase letters, digits and hyphens,
    not starting or ending with a hyphen.

    [Devotica recommendation: service name plus environment, e.g. "payments-api-prod"]
  EOT
  validation {
    condition     = can(regex("^[a-z0-9-]{1,40}$", var.name)) && !startswith(var.name, "-") && !endswith(var.name, "-")
    error_message = "name must be 1-40 lowercase alphanumeric characters and hyphens, not starting or ending with a hyphen."
  }
}

variable "environment" {
  type        = string
  default     = "prod"
  description = <<-EOT
    Deployment environment. Used in tags and OPA policy evaluation.

    Options:
      "prod"    — Production. [Devotica default]
      "staging" — Pre-production.
      "dev"     — Development.
      "sandbox" — Ephemeral.
  EOT
  validation {
    condition     = contains(["prod", "staging", "dev", "sandbox"], var.environment)
    error_message = "environment must be one of: prod, staging, dev, sandbox."
  }
}

variable "tags" {
  type        = map(string)
  default     = {}
  description = "Tags for all taggable resources. Supply Project, Owner, CostCenter and Repo. ManagedBy, Module and Environment are set by the module and cannot be overridden."
}

################################################################################
# GROUP B — Provider side
# Set in the account that EXPOSES the service. Leave provider_nlb_arns and
# gateway_load_balancer_arns empty to skip provider-side creation.
################################################################################

variable "provider_nlb_arns" {
  type        = list(string)
  default     = []
  description = <<-EOT
    NLB ARNs backing the PrivateLink endpoint service — the nlb_arn output of
    terraform-aws-nlb. Setting this turns the provider side on.

    Rules:
    - Network Load Balancer ARNs only (".../loadbalancer/net/...")
    - Same region as the endpoint service
    - Up to 10 NLBs (AWS limit)

    Leave empty for a consumer-only deployment.

    [Devotica recommendation: a single NLB from terraform-aws-nlb]
    PCI-DSS 1.3.1: PrivateLink keeps service traffic on the AWS network, never the internet.
  EOT
  validation {
    condition = length(var.provider_nlb_arns) <= 10 && alltrue([
      for arn in var.provider_nlb_arns :
      can(regex("^arn:aws[a-z-]*:elasticloadbalancing:[a-z0-9-]+:[0-9]{12}:loadbalancer/net/", arn))
    ])
    error_message = "provider_nlb_arns must be up to 10 NLB ARNs (arn:...elasticloadbalancing:...:loadbalancer/net/...)."
  }
}

variable "acceptance_required" {
  type        = bool
  default     = null
  description = <<-EOT
    Whether each new consumer connection must be approved by the provider before
    traffic flows. Must be set explicitly whenever the provider side is created —
    there is no default, and the plan fails if it is left unset.

    Options:
      true  — Manual approval of every connection request.
              [Devotica recommendation for external sharing: other companies,
               customers, or accounts outside your control]
      false — Requests from principals in allowed_principals are accepted
              automatically. Only for trusted intra-organization automation.
              WARNING: every listed principal can connect immediately.

    PCI-DSS 1.3.1: Restrict network access to only authorised systems.
  EOT
}

variable "allowed_principals" {
  type        = list(string)
  default     = []
  description = <<-EOT
    AWS principals allowed to request a connection to the endpoint service.
    Empty means nobody can connect. The wildcard "*" is rejected.

    Accepted formats:
      "arn:aws:iam::123456789012:root"                         — an entire account
      "arn:aws:iam::123456789012:role/my-role"                 — a specific role
      "arn:aws:iam::123456789012:user/my-user"                 — a specific user
      "arn:aws:organizations::123456789012:organization/o-xxx" — an organization
      "arn:aws:organizations::123456789012:ou/o-xxx/ou-xxx"    — an OU

    [Devotica recommendation: account ARNs (arn:aws:iam::ACCOUNT:root)]
    Security: even with acceptance_required = false, only these principals can connect.
  EOT
  validation {
    condition = alltrue([
      for p in var.allowed_principals :
      can(regex("^arn:aws[a-z-]*:(iam|organizations)::", p))
    ])
    error_message = "All allowed_principals must be IAM or Organizations ARNs."
  }
  validation {
    condition     = !contains(var.allowed_principals, "*")
    error_message = "The wildcard principal \"*\" is not permitted. List specific account, role, organization or OU ARNs."
  }
}

variable "provider_private_dns_name" {
  type        = string
  default     = null
  description = <<-EOT
    Optional private DNS name for the endpoint service, e.g. "payments.internal.example.com".
    AWS returns a TXT record (see the dns_verification_details output) that you publish
    in the domain's public DNS zone to prove ownership. After verification, consumers
    with private DNS enabled resolve this name to their endpoint's private IPs.

    [Devotica recommendation: set for production services so consumers use a stable name]
    Leave null to use the AWS-generated endpoint DNS names.
  EOT
}

variable "verify_private_dns" {
  type        = bool
  default     = false
  description = <<-EOT
    Ask AWS to verify ownership of provider_private_dns_name, using the
    aws_vpc_endpoint_service_private_dns_verification resource.

    The TXT record from the dns_verification_details output must ALREADY exist in the
    domain's public DNS zone, so this is a second apply:
      1. Apply with provider_private_dns_name set and verify_private_dns = false.
      2. Publish the TXT record from dns_verification_details.
      3. Apply again with verify_private_dns = true. The apply waits until AWS
         confirms the domain and fails if verification does not succeed.

    Requires provider_private_dns_name. [Devotica default: false]
  EOT
}

variable "provider_notification_arns" {
  type        = list(string)
  default     = []
  description = <<-EOT
    SNS topic ARNs notified on every connection event: Connect, Accept, Reject, Delete.
    Each topic's access policy must allow vpce.amazonaws.com to publish.

    [Devotica recommendation: always set for production, so connection requests are
     approved or rejected promptly]
  EOT
  validation {
    condition = alltrue([
      for arn in var.provider_notification_arns :
      can(regex("^arn:aws[a-z-]*:sns:[a-z0-9-]+:[0-9]{12}:", arn))
    ])
    error_message = "All provider_notification_arns must be valid SNS topic ARNs."
  }
}

variable "gateway_load_balancer_arns" {
  type        = list(string)
  default     = []
  description = <<-EOT
    Gateway Load Balancer ARNs for a GWLB-backed endpoint service. Mutually exclusive
    with provider_nlb_arns.

    [Devotica recommendation: use provider_nlb_arns for standard PrivateLink services;
     GWLB is only for inline security appliances]
  EOT
  validation {
    condition = alltrue([
      for arn in var.gateway_load_balancer_arns :
      can(regex("^arn:aws[a-z-]*:elasticloadbalancing:[a-z0-9-]+:[0-9]{12}:loadbalancer/gwy/", arn))
    ])
    error_message = "All gateway_load_balancer_arns must be GWLB ARNs (arn:...elasticloadbalancing:...:loadbalancer/gwy/...)."
  }
}

################################################################################
# GROUP C — Consumer side
# Set in the account that CONSUMES the service. Leave consumer_subnet_ids empty
# to skip consumer-side creation.
################################################################################

variable "consumer_vpc_id" {
  type        = string
  default     = null
  description = <<-EOT
    VPC for the consumer interface endpoint. Required when consumer_subnet_ids is set.
    The VPC needs DNS support and DNS hostnames enabled for private DNS.

    [Devotica recommendation: the application VPC that uses the service]
  EOT
  validation {
    condition     = var.consumer_vpc_id == null || can(regex("^vpc-[0-9a-f]{8,17}$", var.consumer_vpc_id))
    error_message = "consumer_vpc_id must be a valid VPC ID or null."
  }
}

variable "consumer_subnet_ids" {
  type        = list(string)
  default     = []
  description = <<-EOT
    Private subnets for the endpoint network interfaces, one per Availability Zone.
    The consumer side switches on when this list is non-empty.

    Checked at plan time: private subnets, all in consumer_vpc_id, each in a different AZ.

    [Devotica recommendation: one subnet in every AZ the provider's service supports]
  EOT
  validation {
    condition = alltrue([
      for id in var.consumer_subnet_ids :
      can(regex("^subnet-[0-9a-f]{8,17}$", id))
    ])
    error_message = "All consumer_subnet_ids must be valid subnet IDs."
  }
}

variable "consumer_service_name" {
  type        = string
  default     = null
  description = <<-EOT
    The endpoint service to connect to — the provider's endpoint_service_name output.
    Format: com.amazonaws.vpce.<region>.vpce-svc-<id>. Required when consumer_subnet_ids is set.

    [Devotica recommendation: reference the provider output directly where possible]
  EOT
}

variable "consumer_private_dns_enabled" {
  type        = bool
  default     = true
  description = <<-EOT
    Enable private DNS on the consumer endpoint, so the provider's private DNS name
    resolves to the endpoint's private IPs inside the consumer VPC.

    Requires the provider's private DNS name to be verified and the consumer VPC to
    have DNS support and DNS hostnames enabled. Set false when the provider has no
    private DNS name.

    [Devotica recommendation: true]
  EOT
}

variable "consumer_additional_security_group_ids" {
  type        = list(string)
  default     = []
  description = <<-EOT
    Additional security groups to attach to the endpoint network interfaces, on top of
    the module-created group (which has no rules). Up to 4 (AWS limit: 5 per endpoint).

    [Devotica recommendation: add ingress rules to consumer_security_group_id instead of
     attaching broad pre-existing groups]
  EOT
  validation {
    condition     = length(var.consumer_additional_security_group_ids) <= 4 && alltrue([for id in var.consumer_additional_security_group_ids : can(regex("^sg-[0-9a-f]{8,17}$", id))])
    error_message = "At most 4 additional security groups, each a valid sg- ID."
  }
}

variable "consumer_ip_address_type" {
  type        = string
  default     = "ipv4"
  description = <<-EOT
    IP address type for the endpoint network interfaces.

    Options:
      "ipv4"      — IPv4 only. [Devotica recommendation]
      "dualstack" — IPv4 and IPv6; the endpoint service must support IPv6.
  EOT
  validation {
    condition     = contains(["ipv4", "dualstack"], var.consumer_ip_address_type)
    error_message = "consumer_ip_address_type must be ipv4 or dualstack."
  }
}

variable "alarm_sns_topic_arn" {
  type        = string
  default     = null
  description = <<-EOT
    SNS topic for CloudWatch alarms. When set, the module creates alarms from AWS
    PrivateLink's own metrics:
    - Provider: no connected endpoints (EndpointsCount), RST packets sent (RstPacketsSent)
    - Consumer: packets dropped at the endpoint (PacketsDropped)

    [Devotica recommendation: always set for production on both sides]
    PCI-DSS 10.4.1.1: Automated mechanisms to review logs and security events.
    Cost: Standard CloudWatch alarm charges; the metrics themselves are free.
  EOT
}
