# 이미 구성한 개발 서버의 반복 배포 계획과 문서 갱신 역할을 분리한다.
variable "delivery_access" {
  description = "검증된 개발 서버의 기존 리소스 ID. 초기 구축 역할의 기한과 독립적으로 유지한다."
  type = object({
    instance_id = string
    ami_id      = string
    vpc_id      = string
    volume_id   = string
  })
  default = null
  validation {
    condition = var.delivery_access == null ? true : (
      var.server_access != null && !var.bootstrap_setup &&
      can(regex("^i-[0-9a-f]{17}$", var.delivery_access.instance_id)) &&
      can(regex("^ami-[0-9a-f]{17}$", var.delivery_access.ami_id)) &&
      can(regex("^vpc-[0-9a-f]{17}$", var.delivery_access.vpc_id)) &&
      can(regex("^vol-[0-9a-f]{17}$", var.delivery_access.volume_id))
    )
    error_message = "초기 구성을 완료한 승인된 기존 개발 서버, AMI, VPC, 볼륨 ID를 지정하세요."
  }
}

locals {
  delivery_phases = var.delivery_access == null ? toset([]) : toset(["plan", "apply"])
  delivery_region = { StringEquals = { "aws:RequestedRegion" = local.region } }
  delivery_owned = {
    StringEquals = merge(local.owned, { "aws:RequestedRegion" = local.region })
  }
  delivery_document   = "arn:aws:ssm:${local.region}:${var.aws_account_id}:document/roomaround-dev-release"
  delivery_repository = "arn:aws:ecr:${local.region}:${var.aws_account_id}:repository/roomaround-dev-api"
  delivery_roles      = [for phase in ["publish", "deploy", "migrate", "api"] : "arn:aws:iam::${var.aws_account_id}:role/roomaround-dev-${phase}"]
  delivery_read = [
    {
      Effect = "Allow"
      Action = [
        "ec2:DescribeImages", "ec2:DescribeInstanceTypes",
        "ec2:DescribeInstances", "ec2:DescribeInstanceCreditSpecifications",
        "ec2:DescribeInstanceStatus", "ec2:DescribeVolumes", "ec2:DescribeVolumesModifications",
        "ec2:DescribeNetworkInterfaces", "ec2:DescribeInstanceEventWindows",
        "ec2:DescribeIamInstanceProfileAssociations", "ec2:DescribeAddresses", "ec2:DescribeAddressesAttribute",
        "ec2:DescribeVpcs", "ec2:DescribeSubnets", "ec2:DescribeRouteTables", "ec2:DescribeInternetGateways",
        "ec2:DescribeSecurityGroups", "ec2:DescribeSecurityGroupRules", "ec2:DescribeTags",
        "ec2:DescribeAvailabilityZones", "ec2:DescribeNetworkAcls", "ec2:DescribeDhcpOptions",
        "ec2:DescribeVpcBlockPublicAccessOptions"
      ]
      Resource  = "*"
      Condition = local.delivery_region
    },
    {
      Effect    = "Allow"
      Action    = ["ec2:DescribeInstanceAttribute"]
      Resource  = "${local.ec2}:instance/${try(var.delivery_access.instance_id, "")}"
      Condition = local.delivery_owned
    },
    {
      Effect    = "Allow"
      Action    = ["ec2:DescribeImageAttribute"]
      Resource  = "arn:aws:ec2:${local.region}::image/${try(var.delivery_access.ami_id, "")}"
      Condition = local.delivery_region
    },
    {
      Effect    = "Allow"
      Action    = ["ec2:DescribeVolumeAttribute"]
      Resource  = "${local.ec2}:volume/${try(var.delivery_access.volume_id, "")}"
      Condition = local.delivery_owned
    },
    {
      Effect    = "Allow"
      Action    = ["ec2:DescribeVpcAttribute"]
      Resource  = "${local.ec2}:vpc/${try(var.delivery_access.vpc_id, "")}"
      Condition = local.delivery_owned
    },
    {
      Effect    = "Allow"
      Action    = ["ssm:DescribeDocument", "ssm:GetDocument", "ssm:DescribeDocumentPermission", "ssm:ListTagsForResource"]
      Resource  = local.delivery_document
      Condition = local.delivery_region
    },
    {
      Effect    = "Allow"
      Action    = ["ecr:DescribeRepositories", "ecr:GetLifecyclePolicy", "ecr:ListTagsForResource"]
      Resource  = local.delivery_repository
      Condition = local.delivery_region
    },
    {
      Effect   = "Allow"
      Action   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListRoleTags"]
      Resource = local.delivery_roles
    },
    {
      Effect   = "Allow"
      Action   = ["iam:GetOpenIDConnectProvider", "iam:ListOpenIDConnectProviderTags"]
      Resource = "arn:aws:iam::${var.aws_account_id}:oidc-provider/token.actions.githubusercontent.com"
    },
    {
      # URL을 사용하는 현재 AWS provider의 data source는 목록 조회가 필요하다.
      Effect   = "Allow"
      Action   = ["iam:ListOpenIDConnectProviders"]
      Resource = "*"
    }
  ]
  delivery_write = [{
    Effect    = "Allow"
    Action    = ["ssm:UpdateDocument", "ssm:UpdateDocumentDefaultVersion"]
    Resource  = local.delivery_document
    Condition = local.delivery_region
  }]
}

resource "aws_iam_policy" "delivery" {
  for_each = local.delivery_phases
  name     = "roomaround-dev-delivery-${each.key}"
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat(local.delivery_read, each.key == "apply" ? local.delivery_write : [])
  })
}

resource "aws_iam_role" "delivery" {
  for_each             = local.delivery_phases
  name                 = "roomaround-dev-delivery-${each.key}"
  max_session_duration = 3600
  permissions_boundary = aws_iam_policy.delivery[each.key].arn
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = var.operator_arn }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "delivery" {
  for_each   = local.delivery_phases
  role       = aws_iam_role.delivery[each.key].name
  policy_arn = aws_iam_policy.delivery[each.key].arn
}
