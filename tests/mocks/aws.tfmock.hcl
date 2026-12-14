# Shared mock values for unit and contract tests. No AWS calls are made.

mock_data "aws_subnet" {
  defaults = { vpc_id = "vpc-0123456789abcdef0", availability_zone = "ap-south-1a", map_public_ip_on_launch = false }
}

mock_resource "aws_vpc_endpoint_service" {
  defaults = {
    id                             = "vpce-svc-0a1b2c3d4e5f60718"
    arn                            = "arn:aws:ec2:ap-south-1:123456789012:vpc-endpoint-service/vpce-svc-0a1b2c3d4e5f60718"
    service_name                   = "com.amazonaws.vpce.ap-south-1.vpce-svc-0a1b2c3d4e5f60718"
    state                          = "available"
    base_endpoint_dns_names        = ["vpce-svc-0a1b2c3d4e5f60718.ap-south-1.vpce.amazonaws.com"]
    private_dns_name_configuration = []
    acceptance_required            = true
  }
}

mock_resource "aws_security_group" {
  defaults = { id = "sg-0123456789abcdef0", arn = "arn:aws:ec2:ap-south-1:123456789012:security-group/sg-0123456789abcdef0" }
}

mock_resource "aws_vpc_endpoint" {
  defaults = {
    id                    = "vpce-0123456789abcdef0"
    arn                   = "arn:aws:ec2:ap-south-1:123456789012:vpc-endpoint/vpce-0123456789abcdef0"
    state                 = "available"
    dns_entry             = [{ dns_name = "vpce-0123456789abcdef0.ap-south-1.vpce.amazonaws.com", hosted_zone_id = "Z1234567890" }]
    network_interface_ids = ["eni-0123456789abcdef0"]
  }
}

mock_resource "aws_vpc_endpoint_service_allowed_principal" {
  defaults = {}
}

mock_resource "aws_vpc_endpoint_service_private_dns_verification" {
  defaults = {}
}

mock_resource "aws_vpc_endpoint_connection_notification" {
  defaults = {}
}

mock_resource "aws_cloudwatch_metric_alarm" {
  defaults = { arn = "arn:aws:cloudwatch:ap-south-1:123456789012:alarm:test" }
}
