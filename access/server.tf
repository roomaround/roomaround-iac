# 서버에 전달할 고정 역할과 기한이 있는 두 실행 역할을 계정 관리자가 준비한다.
variable "server_access" {
  type = object({
    until = string
    launch = optional(object({
      ami_id            = string
      subnet_id         = string
      security_group_id = string
      allocation_id     = string
    }))
  })
  default = null
  validation {
    condition = var.server_access == null ? true : (
      can(timecmp(var.server_access.until, "2026-01-01T00:00:00Z")) &&
      (var.server_access.launch == null ? true : alltrue([
        can(regex("^ami-[0-9a-f]{17}$", var.server_access.launch.ami_id)),
        can(regex("^subnet-[0-9a-f]{17}$", var.server_access.launch.subnet_id)),
        can(regex("^sg-[0-9a-f]{17}$", var.server_access.launch.security_group_id)),
        can(regex("^eipalloc-[0-9a-f]{17}$", var.server_access.launch.allocation_id))
      ]))
    )
    error_message = "종료 시각과 검증된 서울 개발용 리소스 ID만 사용하세요."
  }
}

variable "monitoring_topic_enabled" {
  description = "계정 관리자가 전용 SNS 주제를 관리한다. 관측 작업 창을 닫은 뒤에도 유지한다."
  type        = bool
  default     = false
  nullable    = false
  validation {
    condition     = !var.monitoring_topic_enabled || (var.server_access != null && !var.bootstrap_setup)
    error_message = "초기 권한을 회수한 뒤 기존 서버의 전용 SNS 주제를 준비하세요."
  }
}

variable "monitoring_access" {
  description = "기존 서버의 관측 리소스만 계획·적용할 한시적 작업 창."
  type        = object({ until = string })
  default     = null
  validation {
    condition = var.monitoring_access == null ? true : (
      can(timecmp(var.monitoring_access.until, "2026-01-01T00:00:00Z")) &&
      var.server_access != null && !var.bootstrap_setup && var.monitoring_topic_enabled
    )
    error_message = "기존 서버 역할을 유지하고 초기 권한을 회수한 뒤 전용 SNS 주제와 종료 시각을 지정하세요."
  }
}

locals {
  enabled = var.server_access != null
  phases  = local.enabled ? toset(["plan", "apply"]) : toset([])
  launch  = try(var.server_access.launch, null)
  region  = "ap-northeast-2"
  ec2     = "arn:aws:ec2:${local.region}:${var.aws_account_id}"
  host    = "arn:aws:iam::${var.aws_account_id}:role/roomaround-dev-api"
  expiry  = { DateLessThan = { "aws:CurrentTime" = try(var.server_access.until, null) } }
  tags    = { Project = "roomaround", Environment = "dev", ManagedBy = "terraform" }
  owned   = { for k, v in local.tags : "aws:ResourceTag/${k}" => v }
  create  = { for k, v in local.tags : "aws:RequestTag/${k}" => v }

  monitoring_phases   = var.monitoring_access == null ? toset([]) : toset(["plan", "apply"])
  monitoring_expiry   = { DateLessThan = { "aws:CurrentTime" = try(var.monitoring_access.until, null) } }
  monitoring_regional = merge(local.monitoring_expiry, { StringEquals = { "aws:RequestedRegion" = local.region } })
  monitoring_topic    = "arn:aws:sns:${local.region}:${var.aws_account_id}:roomaround-dev-ops"
  monitoring_group    = "arn:aws:logs:${local.region}:${var.aws_account_id}:log-group:/roomaround/dev/events"
  monitoring_stream   = "${local.monitoring_group}:log-stream:api"
  monitoring_alarms = [
    for metric in ["StatusCheckFailed", "MemoryAvailableMiB", "DiskUsedPercent", "ContainerFailed"] :
    "arn:aws:cloudwatch:${local.region}:${var.aws_account_id}:alarm:roomaround-dev-${metric}"
  ]
}

resource "aws_sns_topic" "ops" {
  count = var.monitoring_topic_enabled ? 1 : 0
  name  = "roomaround-dev-ops"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cloudwatch.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = local.monitoring_topic
      Condition = {
        StringEquals = { "aws:SourceAccount" = var.aws_account_id }
        ArnEquals    = { "aws:SourceArn" = local.monitoring_alarms }
      }
    }]
  })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "server" {
  for_each = local.phases
  name     = "roomaround-dev-server-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "sts:AssumeRole", Principal = { AWS = var.operator_arn }
      Condition = local.expiry
    }]
  })
  lifecycle {
    precondition {
      condition     = timecmp(var.server_access.until, timeadd(plantimestamp(), "4h")) <= 0 && !var.bootstrap_setup
      error_message = "초기 권한을 회수한 후 4시간 이내의 작업 창만 열 수 있습니다."
    }
  }
}

resource "aws_iam_role_policy" "read_server" {
  # 상태를 새로 만들지 않고 EC2 경보의 의존 리소스를 조회할 수 있어야 한다.
  for_each = merge(
    { for phase in local.phases : phase => {
      name = aws_iam_role.server[phase].name, expiry = local.expiry
    } },
    { for phase in local.monitoring_phases : "monitoring-${phase}" => {
      name = aws_iam_role.monitoring[phase].name, expiry = local.monitoring_expiry
    } }
  )
  name = "read-dev-server"
  role = each.value.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ec2:DescribeImages", "ec2:DescribeImageAttribute", "ec2:DescribeInstanceTypes",
        "ec2:DescribeInstances", "ec2:DescribeInstanceCreditSpecifications",
        "ec2:DescribeInstanceStatus", "ec2:DescribeVolumes", "ec2:DescribeVolumeAttribute", "ec2:DescribeVolumesModifications",
        "ec2:DescribeNetworkInterfaces", "ec2:DescribeInstanceEventWindows", "ec2:DescribeIamInstanceProfileAssociations",
        "ec2:DescribeAddresses", "ec2:DescribeAddressesAttribute", "ec2:DescribeVpcs", "ec2:DescribeVpcAttribute",
        "ec2:DescribeSubnets", "ec2:DescribeRouteTables", "ec2:DescribeInternetGateways",
        "ec2:DescribeSecurityGroups", "ec2:DescribeSecurityGroupRules", "ec2:DescribeTags", "ec2:DescribeAvailabilityZones",
        "ec2:DescribeNetworkAcls", "ec2:DescribeDhcpOptions", "ec2:DescribeVpcBlockPublicAccessOptions"
      ]
      Resource  = "*"
      Condition = merge(each.value.expiry, { StringEquals = { "aws:RequestedRegion" = local.region } })
      }, {
      Effect    = "Allow"
      Action    = "ec2:DescribeInstanceAttribute"
      Resource  = "${local.ec2}:instance/*"
      Condition = merge(each.value.expiry, { StringEquals = local.owned })
    }]
  })
}

resource "aws_iam_role" "monitoring" {
  for_each = local.monitoring_phases
  name     = "roomaround-dev-monitoring-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "sts:AssumeRole", Principal = { AWS = var.operator_arn }
      Condition = local.monitoring_expiry
    }]
  })
  lifecycle {
    precondition {
      condition     = timecmp(var.monitoring_access.until, timeadd(plantimestamp(), "4h")) <= 0
      error_message = "관측 작업 창은 4시간 이내로 제한하세요."
    }
  }
}

resource "aws_iam_role_policy" "read_monitoring" {
  for_each = local.monitoring_phases
  name     = "read-dev-monitoring"
  role     = aws_iam_role.monitoring[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = ["cloudwatch:DescribeAlarms", "cloudwatch:DescribeAlarmHistory", "cloudwatch:ListTagsForResource"]
      Resource  = local.monitoring_alarms
      Condition = local.monitoring_regional
      }, {
      Effect    = "Allow"
      Action    = ["logs:DescribeLogGroups", "cloudwatch:GetMetricStatistics"]
      Resource  = "*"
      Condition = local.monitoring_regional
      }, {
      Effect    = "Allow"
      Action    = ["logs:DescribeLogStreams", "logs:ListTagsForResource"]
      Resource  = local.monitoring_group
      Condition = local.monitoring_regional
      }, {
      Effect    = "Allow"
      Action    = "logs:GetLogEvents"
      Resource  = local.monitoring_stream
      Condition = local.monitoring_regional
      }, {
      Effect    = "Allow"
      Action    = ["sns:GetTopicAttributes", "sns:ListTagsForResource", "sns:ListSubscriptionsByTopic"]
      Resource  = local.monitoring_topic
      Condition = local.monitoring_regional
    }]
  })
}

resource "aws_iam_role_policy" "write_monitoring" {
  count = var.monitoring_access == null ? 0 : 1
  name  = "write-dev-monitoring"
  role  = aws_iam_role.monitoring["apply"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "cloudwatch:PutMetricAlarm"
      Resource = local.monitoring_alarms
      Condition = merge(local.monitoring_regional, {
        "ForAllValues:StringEquals" = { "cloudwatch:AlarmActions" = [local.monitoring_topic] }
        Null                        = { "cloudwatch:AlarmActions" = "false" }
      })
      }, {
      Effect    = "Allow"
      Action    = "cloudwatch:TagResource"
      Resource  = local.monitoring_alarms
      Condition = local.monitoring_regional
      }, {
      Effect    = "Allow"
      Action    = ["logs:CreateLogGroup", "logs:PutRetentionPolicy", "logs:TagResource"]
      Resource  = local.monitoring_group
      Condition = local.monitoring_regional
      }, {
      Effect    = "Allow"
      Action    = "logs:CreateLogStream"
      Resource  = local.monitoring_stream
      Condition = local.monitoring_regional
    }]
  })
}

resource "aws_iam_role_policy" "network" {
  count = local.enabled ? 1 : 0
  name  = "create-dev-network"
  role  = aws_iam_role.server["apply"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = ["ec2:CreateVpc", "ec2:CreateInternetGateway", "ec2:AllocateAddress"]
      Resource  = [for kind in ["vpc", "internet-gateway", "elastic-ip"] : "${local.ec2}:${kind}/*"]
      Condition = merge(local.expiry, { StringEquals = local.create })
      }, {
      Effect    = "Allow"
      Action    = ["ec2:CreateSubnet", "ec2:CreateSecurityGroup", "ec2:CreateRouteTable"]
      Resource  = [for kind in ["subnet", "security-group", "route-table"] : "${local.ec2}:${kind}/*"]
      Condition = merge(local.expiry, { StringEquals = local.create })
      }, {
      Effect    = "Allow"
      Action    = ["ec2:AuthorizeSecurityGroupIngress", "ec2:AuthorizeSecurityGroupEgress"]
      Resource  = "${local.ec2}:security-group-rule/*"
      Condition = merge(local.expiry, { StringEquals = local.create })
      }, {
      Effect = "Allow"
      Action = ["ec2:CreateSubnet", "ec2:CreateRouteTable", "ec2:CreateSecurityGroup", "ec2:ModifyVpcAttribute", "ec2:AttachInternetGateway", "ec2:CreateRoute", "ec2:AssociateRouteTable",
      "ec2:AuthorizeSecurityGroupIngress", "ec2:AuthorizeSecurityGroupEgress", "ec2:RevokeSecurityGroupEgress"]
      Resource  = [for kind in ["vpc", "subnet", "security-group", "internet-gateway", "route-table"] : "${local.ec2}:${kind}/*"]
      Condition = merge(local.expiry, { StringEquals = local.owned })
      }, {
      Effect   = "Allow"
      Action   = "ec2:CreateTags"
      Resource = "${local.ec2}:*/*"
      Condition = merge(local.expiry, { StringEquals = merge(local.create, {
        "ec2:CreateAction" = ["CreateVpc", "CreateSubnet", "CreateSecurityGroup", "CreateInternetGateway", "CreateRouteTable", "AllocateAddress", "AuthorizeSecurityGroupIngress", "AuthorizeSecurityGroupEgress", "RunInstances"]
      }) })
    }]
  })
}

resource "aws_iam_role_policy" "launch" {
  count = local.launch == null ? 0 : 1
  name  = "launch-dev-server"
  role  = aws_iam_role.server["apply"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "iam:PassRole", Resource = local.host
      Condition = merge(local.expiry, { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } })
      }, {
      Effect    = "Allow", Action = "ec2:RunInstances"
      Resource  = ["arn:aws:ec2:${local.region}::image/${local.launch.ami_id}", "${local.ec2}:subnet/${local.launch.subnet_id}", "${local.ec2}:security-group/${local.launch.security_group_id}"]
      Condition = local.expiry
      }, {
      Effect = "Allow", Action = "ec2:RunInstances", Resource = "${local.ec2}:instance/*"
      Condition = merge(local.expiry, { StringEquals = merge(local.create, {
        "ec2:InstanceType"    = "t4g.micro", "ec2:MetadataHttpTokens" = "required",
        "ec2:InstanceProfile" = "arn:aws:iam::${var.aws_account_id}:instance-profile/roomaround-dev-api"
      }) })
      }, {
      Effect    = "Allow", Action = "ec2:RunInstances", Resource = "${local.ec2}:volume/*"
      Condition = merge(local.expiry, { StringEquals = merge(local.create, { "ec2:VolumeType" = "gp3" }), NumericEquals = { "ec2:VolumeSize" = 20 }, Bool = { "ec2:Encrypted" = "true" } })
      }, {
      Effect    = "Allow", Action = ["ec2:RunInstances", "ec2:AssociateAddress"], Resource = "${local.ec2}:network-interface/*"
      Condition = merge(local.expiry, { ArnEquals = { "ec2:Subnet" = "${local.ec2}:subnet/${local.launch.subnet_id}" } })
      }, {
      Effect    = "Allow", Action = "ec2:AssociateAddress"
      Resource  = ["${local.ec2}:elastic-ip/${local.launch.allocation_id}", "${local.ec2}:instance/*"]
      Condition = merge(local.expiry, { StringEquals = local.owned })
    }]
  })
}
