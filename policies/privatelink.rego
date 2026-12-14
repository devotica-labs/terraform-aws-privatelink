# Evaluate against `terraform show -json` plan output:
#   conftest test plan.json --policy policies --namespace privatelink
package privatelink
import rego.v1

required_tags := {"ManagedBy", "Module", "Environment", "Project", "Owner", "CostCenter"}

resources := [rc | some rc in input.resource_changes; rc.mode == "managed"; rc.change.after != null]

endpoint_services := [rc | some rc in resources; rc.type == "aws_vpc_endpoint_service"]

endpoints := [rc | some rc in resources; rc.type == "aws_vpc_endpoint"]

environment(rc) := object.get(object.get(rc.change.after, "tags", {}), "Environment", "")

regulated_environments := {"prod", "staging"}

# 1. Required tags on endpoint service, endpoint and security group
deny contains sprintf("%s missing tag %s", [rc.address, key]) if {
	some rc in resources
	rc.type in {"aws_vpc_endpoint_service", "aws_vpc_endpoint", "aws_security_group"}
	some key in required_tags
	object.get(object.get(rc.change.after, "tags", {}), key, "") == ""
}

# 2. No wildcard allowed principal
deny contains sprintf("%s: allowed principal '*' is not permitted — use specific account or org ARNs", [rc.address]) if {
	some rc in resources
	rc.type == "aws_vpc_endpoint_service_allowed_principal"
	rc.change.after.principal_arn == "*"
}

# 3. Consumer endpoint must be Interface type
deny contains sprintf("%s: vpc_endpoint_type must be Interface for PrivateLink", [rc.address]) if {
	some rc in endpoints
	rc.change.after.vpc_endpoint_type != "Interface"
}

# 4. Warn if acceptance_required = false in prod/staging
warn contains sprintf("%s: acceptance_required = false in %s — all principals in allowed_principals can connect without approval", [rc.address, environment(rc)]) if {
	some rc in endpoint_services
	environment(rc) in regulated_environments
	rc.change.after.acceptance_required == false
}

# 5. Warn if no connection notifications in prod
warn contains sprintf("%s: no connection notifications configured in prod — you will not be alerted when consumers request access", [rc.address]) if {
	some rc in endpoint_services
	environment(rc) == "prod"
	count([n | some n in resources; n.type == "aws_vpc_endpoint_connection_notification"]) == 0
}

# 6. Warn if private DNS is disabled on a consumer endpoint
warn contains sprintf("%s: private_dns_enabled = false — consumers must use the raw endpoint DNS name", [rc.address]) if {
	some rc in endpoints
	rc.change.after.private_dns_enabled == false
}
