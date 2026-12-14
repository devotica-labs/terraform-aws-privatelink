locals {
  # Module-owned tags merged last — cannot be overridden by var.tags.
  common_tags = merge(var.tags, {
    ManagedBy   = "devotica-terraform"
    Module      = "terraform-aws-privatelink"
    Environment = var.environment
  })

  # Which sides to create. Both use list lengths only, which are known at plan time
  # even when list items or the service name come from another module's unknown
  # outputs — so count/for_each never depend on unknown values.
  create_provider = length(var.provider_nlb_arns) > 0 || length(var.gateway_load_balancer_arns) > 0
  create_consumer = length(var.consumer_subnet_ids) > 0

  alarms_enabled = var.alarm_sns_topic_arn != null

  nlb_and_gwlb_both_set       = length(var.provider_nlb_arns) > 0 && length(var.gateway_load_balancer_arns) > 0
  acceptance_required_missing = local.create_provider && var.acceptance_required == null
}
