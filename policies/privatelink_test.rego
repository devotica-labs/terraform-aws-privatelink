package privatelink
import rego.v1

good_tags(env) := {"ManagedBy": "devotica-terraform", "Module": "terraform-aws-privatelink", "Environment": env, "Project": "p", "Owner": "o", "CostCenter": "c"}

# Shallow override: a key in `extra` replaces the base value entirely.
override(base, extra) := object.union(object.remove(base, object.keys(extra)), extra)

service(env, overrides) := {
	"address": "module.pl.aws_vpc_endpoint_service.this[0]", "type": "aws_vpc_endpoint_service", "mode": "managed",
	"change": {"after": override({"acceptance_required": true, "tags": good_tags(env)}, overrides)},
}

principal(arn) := {
	"address": sprintf("module.pl.aws_vpc_endpoint_service_allowed_principal.this[%q]", [arn]),
	"type": "aws_vpc_endpoint_service_allowed_principal", "mode": "managed",
	"change": {"after": {"principal_arn": arn}},
}

notification := {"address": "module.pl.aws_vpc_endpoint_connection_notification.this[\"sns\"]", "type": "aws_vpc_endpoint_connection_notification", "mode": "managed", "change": {"after": {}}}

endpoint(overrides) := {
	"address": "module.pl.aws_vpc_endpoint.this[0]", "type": "aws_vpc_endpoint", "mode": "managed",
	"change": {"after": override({"vpc_endpoint_type": "Interface", "private_dns_enabled": true, "tags": good_tags("prod")}, overrides)},
}

security_group(overrides) := {
	"address": "module.pl.aws_security_group.consumer[0]", "type": "aws_security_group", "mode": "managed",
	"change": {"after": override({"tags": good_tags("prod")}, overrides)},
}

compliant := {"resource_changes": [service("prod", {}), principal("arn:aws:iam::111122223333:root"), notification, endpoint({}), security_group({})]}

test_compliant_plan_passes if {
	count(deny) == 0 with input as compliant
	count(warn) == 0 with input as compliant
}

# Rule 1
test_missing_tag_on_service_denied if {
	"module.pl.aws_vpc_endpoint_service.this[0] missing tag Owner" in deny with input as {"resource_changes": [service("prod", {"tags": object.remove(good_tags("prod"), ["Owner"])}), notification]}
}

test_missing_tag_on_endpoint_denied if {
	"module.pl.aws_vpc_endpoint.this[0] missing tag CostCenter" in deny with input as {"resource_changes": [endpoint({"tags": object.remove(good_tags("prod"), ["CostCenter"])}), security_group({})]}
}

test_missing_tag_on_security_group_denied if {
	"module.pl.aws_security_group.consumer[0] missing tag Project" in deny with input as {"resource_changes": [endpoint({}), security_group({"tags": object.remove(good_tags("prod"), ["Project"])})]}
}

# Rule 2
test_wildcard_principal_denied if {
	"module.pl.aws_vpc_endpoint_service_allowed_principal.this[\"*\"]: allowed principal '*' is not permitted — use specific account or org ARNs" in deny with input as {"resource_changes": [service("prod", {}), principal("*"), notification]}
}

test_specific_principal_allowed if {
	count(deny) == 0 with input as {"resource_changes": [service("prod", {}), principal("arn:aws:iam::444455556666:root"), notification]}
}

# Rule 3
test_gateway_endpoint_denied if {
	"module.pl.aws_vpc_endpoint.this[0]: vpc_endpoint_type must be Interface for PrivateLink" in deny with input as {"resource_changes": [endpoint({"vpc_endpoint_type": "Gateway"}), security_group({})]}
}

# Rule 4
test_auto_accept_in_prod_warns if {
	"module.pl.aws_vpc_endpoint_service.this[0]: acceptance_required = false in prod — all principals in allowed_principals can connect without approval" in warn with input as {"resource_changes": [service("prod", {"acceptance_required": false}), notification]}
}

test_auto_accept_in_staging_warns if {
	"module.pl.aws_vpc_endpoint_service.this[0]: acceptance_required = false in staging — all principals in allowed_principals can connect without approval" in warn with input as {"resource_changes": [service("staging", {"acceptance_required": false})]}
}

test_auto_accept_in_dev_no_warning if {
	count(warn) == 0 with input as {"resource_changes": [service("dev", {"acceptance_required": false}), notification]}
}

# Rule 5
test_prod_without_notifications_warns if {
	"module.pl.aws_vpc_endpoint_service.this[0]: no connection notifications configured in prod — you will not be alerted when consumers request access" in warn with input as {"resource_changes": [service("prod", {})]}
}

# Rule 6
test_private_dns_disabled_warns if {
	"module.pl.aws_vpc_endpoint.this[0]: private_dns_enabled = false — consumers must use the raw endpoint DNS name" in warn with input as {"resource_changes": [endpoint({"private_dns_enabled": false}), security_group({})]}
}
