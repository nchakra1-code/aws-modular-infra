################################################################################
# VPC
################################################################################

resource "aws_vpc" "this" {
  cidr_block           = var.cidr_block
  enable_dns_support   = var.enable_dns_support
  enable_dns_hostnames = var.enable_dns_hostnames

  tags = merge(var.tags, { Name = var.name })
}

# Take ownership of the default security group and strip every rule from it,
# so nothing can accidentally rely on it. Teams must create explicit SGs.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name}-default-sg-locked" })
}

################################################################################
# Internet Gateway
################################################################################

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name}-igw" })
}

################################################################################
# Public subnets
################################################################################

resource "aws_subnet" "public" {
  for_each = var.subnets

  vpc_id                  = aws_vpc.this.id
  cidr_block              = each.value.cidr_block
  availability_zone       = each.value.availability_zone
  map_public_ip_on_launch = each.value.map_public_ip_on_launch

  tags = merge(
    var.tags,
    each.value.tags,
    {
      Name = "${var.name}-${each.key}"
      Tier = "public"
    },
  )
}

################################################################################
# Routing - one route table per subnet, default route to the IGW
################################################################################

resource "aws_route_table" "public" {
  for_each = var.subnets

  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${var.name}-${each.key}-rt" })
}

resource "aws_route" "public_internet" {
  for_each = var.subnets

  route_table_id         = aws_route_table.public[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  for_each = var.subnets

  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public[each.key].id
}

################################################################################
# VPC Flow Log (CloudWatch Logs, optional)
################################################################################

resource "aws_flow_log" "this" {
  count = var.enable_flow_log ? 1 : 0

  vpc_id                   = aws_vpc.this.id
  log_destination_type     = "cloud-watch-logs"
  log_destination          = var.flow_log_cloudwatch_log_group_arn
  iam_role_arn             = var.flow_log_iam_role_arn
  traffic_type             = var.flow_log_traffic_type
  max_aggregation_interval = var.flow_log_max_aggregation_interval

  tags = merge(var.tags, { Name = "${var.name}-flow-log" })

  lifecycle {
    precondition {
      condition     = var.flow_log_cloudwatch_log_group_arn != null && var.flow_log_iam_role_arn != null
      error_message = "When enable_flow_log = true, both flow_log_cloudwatch_log_group_arn and flow_log_iam_role_arn must be set."
    }
  }
}
