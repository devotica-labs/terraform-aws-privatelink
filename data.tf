# Consumer subnet lookup: enforces private-only placement, VPC membership and one
# subnet per AZ. Keyed by list position so it works when subnets are created in the
# same plan (the read is then deferred to apply, so offline plans still work).
data "aws_subnet" "consumer" {
  for_each = local.create_consumer ? { for i, id in var.consumer_subnet_ids : tostring(i) => id } : {}
  id       = each.value
}
