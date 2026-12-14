# AWS publishes PrivateLink metrics automatically at no extra cost:
#   AWS/PrivateLinkServices  — provider (endpoint service) side
#   AWS/PrivateLinkEndpoints — consumer (interface endpoint) side
#
# Dimensions must match a published dimension set exactly, or the alarm sees no data:
#   AWS/PrivateLinkServices:  "Service Id" (the vpce-svc-... ID, not the service name)
#   AWS/PrivateLinkEndpoints: "Endpoint Type", "Service Name", "VPC Endpoint Id", "VPC Id"
#                             ("VPC Endpoint Id" on its own is not a published set)
# Source: AWS PrivateLink User Guide, "CloudWatch metrics for AWS PrivateLink".
#
# Endpoint STATE (pendingAcceptance, available, rejected) has NO CloudWatch metric.
# Check it via: consumer_endpoint_state output, provider SNS notifications,
# or an EventBridge rule on aws.ec2 / VPC Endpoint State-change Notification.

################################################################################
# Provider side
################################################################################

resource "aws_cloudwatch_metric_alarm" "no_active_endpoints" {
  count = local.alarms_enabled && local.create_provider ? 1 : 0

  alarm_name          = "${var.name}-no-active-endpoints"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "EndpointsCount"
  namespace           = "AWS/PrivateLinkServices"
  period              = 300
  statistic           = "Maximum"
  threshold           = 1
  alarm_description   = "No active consumer endpoints connected to ${var.name} endpoint service."
  alarm_actions       = [var.alarm_sns_topic_arn]
  ok_actions          = [var.alarm_sns_topic_arn]
  # AWS only emits this metric when count > 0, so missing data means zero endpoints.
  # A new service alarms until its first consumer is accepted.
  treat_missing_data = "breaching"

  dimensions = {
    "Service Id" = aws_vpc_endpoint_service.this[0].id
  }

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "rst_packets" {
  count = local.alarms_enabled && local.create_provider ? 1 : 0

  alarm_name          = "${var.name}-rst-packets"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "RstPacketsSent"
  namespace           = "AWS/PrivateLinkServices"
  period              = 300
  statistic           = "Sum"
  threshold           = 100
  alarm_description   = "High RST packets on ${var.name} — may indicate unhealthy NLB targets."
  alarm_actions       = [var.alarm_sns_topic_arn]
  ok_actions          = [var.alarm_sns_topic_arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    "Service Id" = aws_vpc_endpoint_service.this[0].id
  }

  tags = local.common_tags
}

################################################################################
# Consumer side
################################################################################

resource "aws_cloudwatch_metric_alarm" "consumer_packets_dropped" {
  count = local.alarms_enabled && local.create_consumer ? 1 : 0

  alarm_name          = "${var.name}-consumer-packets-dropped"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "PacketsDropped"
  namespace           = "AWS/PrivateLinkEndpoints"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "Packets dropped at consumer endpoint ${var.name} — check security group rules and service availability."
  alarm_actions       = [var.alarm_sns_topic_arn]
  ok_actions          = [var.alarm_sns_topic_arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    "Endpoint Type"   = "Interface"
    "Service Name"    = var.consumer_service_name
    "VPC Endpoint Id" = aws_vpc_endpoint.this[0].id
    "VPC Id"          = var.consumer_vpc_id
  }

  tags = local.common_tags
}
