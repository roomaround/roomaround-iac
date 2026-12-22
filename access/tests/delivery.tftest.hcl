# 이미 설치된 개발 서버의 배포 전용 역할과 권한 상한을 검증한다.
mock_provider "aws" {}

variables {
  environment    = "dev"
  aws_account_id = "000000000000"
  operator_arn   = "arn:aws:iam::000000000000:user/example"
  bucket_suffix  = "testonly0000"
}

run "disabled_by_default" {
  command = plan
  assert {
    condition = (
      length(aws_iam_role.delivery) == 0 &&
      length(aws_iam_policy.delivery) == 0 &&
      length(aws_iam_role_policy_attachment.delivery) == 0
    )
    error_message = "별도 활성화 없이 배포 권한을 만들 수 없습니다."
  }
}

run "reject_delivery_without_server" {
  command = plan
  variables {
    delivery_access = {
      instance_id = "i-00000000000000000"
      ami_id      = "ami-00000000000000000"
      vpc_id      = "vpc-00000000000000000"
      volume_id   = "vol-00000000000000000"
    }
  }
  expect_failures = [var.delivery_access]
}

run "reject_delivery_during_bootstrap" {
  command = plan
  variables {
    server_access   = { until = "2026-01-01T00:00:00Z" }
    bootstrap_setup = true
    delivery_access = {
      instance_id = "i-00000000000000000"
      ami_id      = "ami-00000000000000000"
      vpc_id      = "vpc-00000000000000000"
      volume_id   = "vol-00000000000000000"
    }
  }
  expect_failures = [var.delivery_access, aws_iam_role.server]
}

run "reject_broad_delivery_instance" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z" }
    delivery_access = {
      instance_id = "i-*"
      ami_id      = "ami-00000000000000000"
      vpc_id      = "vpc-00000000000000000"
      volume_id   = "vol-00000000000000000"
    }
  }
  expect_failures = [var.delivery_access]
}

run "reject_broad_delivery_ami" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z" }
    delivery_access = {
      instance_id = "i-00000000000000000"
      ami_id      = "ami-*"
      vpc_id      = "vpc-00000000000000000"
      volume_id   = "vol-00000000000000000"
    }
  }
  expect_failures = [var.delivery_access]
}

run "reject_broad_delivery_vpc" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z" }
    delivery_access = {
      instance_id = "i-00000000000000000"
      ami_id      = "ami-00000000000000000"
      vpc_id      = "vpc-*"
      volume_id   = "vol-00000000000000000"
    }
  }
  expect_failures = [var.delivery_access]
}

run "reject_broad_delivery_volume" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z" }
    delivery_access = {
      instance_id = "i-00000000000000000"
      ami_id      = "ami-00000000000000000"
      vpc_id      = "vpc-00000000000000000"
      volume_id   = "vol-*"
    }
  }
  expect_failures = [var.delivery_access]
}

run "delivery_after_server_window_closed" {
  command = plan
  variables {
    server_access = {
      until = "2026-01-01T00:00:00Z"
      launch = {
        ami_id            = "ami-00000000000000000"
        subnet_id         = "subnet-00000000000000000"
        security_group_id = "sg-00000000000000000"
        allocation_id     = "eipalloc-00000000000000000"
      }
    }
    delivery_access = {
      instance_id = "i-00000000000000000"
      ami_id      = "ami-00000000000000000"
      vpc_id      = "vpc-00000000000000000"
      volume_id   = "vol-00000000000000000"
    }
  }
  override_resource {
    target          = aws_iam_policy.delivery["plan"]
    override_during = plan
    values          = { arn = "arn:aws:iam::000000000000:policy/roomaround-dev-delivery-plan" }
  }
  override_resource {
    target          = aws_iam_policy.delivery["apply"]
    override_during = plan
    values          = { arn = "arn:aws:iam::000000000000:policy/roomaround-dev-delivery-apply" }
  }
  override_resource {
    target          = aws_iam_policy.state_boundary
    override_during = plan
    values          = { arn = "arn:aws:iam::000000000000:policy/roomaround-dev-state-boundary" }
  }
  assert {
    condition = (
      toset(keys(aws_iam_role.delivery)) == toset(["plan", "apply"]) &&
      toset(keys(aws_iam_policy.delivery)) == toset(["plan", "apply"]) &&
      toset(keys(aws_iam_role_policy_attachment.delivery)) == toset(["plan", "apply"]) &&
      alltrue([for phase, role in aws_iam_role.delivery :
        role.name == "roomaround-dev-delivery-${phase}" &&
        role.max_session_duration == 3600 &&
        one(jsondecode(role.assume_role_policy).Statement) == {
          Effect = "Allow", Principal = { AWS = var.operator_arn }, Action = "sts:AssumeRole"
        } &&
        aws_iam_policy.delivery[phase].name == role.name &&
        role.permissions_boundary == aws_iam_policy.delivery[phase].arn &&
        aws_iam_role_policy_attachment.delivery[phase].role == role.name &&
        aws_iam_role_policy_attachment.delivery[phase].policy_arn == role.permissions_boundary
      ])
    )
    error_message = "배포 역할별 동일한 권한 상한과 연결 정책, 지정 작업자 신뢰 및 1시간 세션 상한을 유지해야 합니다."
  }
  assert {
    condition = (
      length(aws_iam_role.server) == 2 &&
      alltrue([for phase, role in aws_iam_role.server :
        role.name == "roomaround-dev-server-${phase}" &&
        one(jsondecode(role.assume_role_policy).Statement).Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until &&
        alltrue([for s in jsondecode(aws_iam_role_policy.read_server[phase].policy).Statement :
          s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until
        ])
      ]) &&
      aws_iam_role_policy.network[0].role == "roomaround-dev-server-apply" &&
      aws_iam_role_policy.launch[0].role == "roomaround-dev-server-apply" &&
      alltrue([for p in [aws_iam_role_policy.network[0], aws_iam_role_policy.launch[0]] :
        alltrue([for s in jsondecode(p.policy).Statement :
          s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until
        ])
      ]) &&
      aws_iam_role.terraform.permissions_boundary == aws_iam_policy.state_boundary.arn
    )
    error_message = "배포 역할 활성화가 초기 구축 기한과 기존 상태 역할 권한 상한을 변경하면 안 됩니다."
  }
  assert {
    condition = jsondecode(aws_iam_policy.delivery["plan"].policy).Statement == [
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
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" } }
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstanceAttribute"]
        Resource = "arn:aws:ec2:ap-northeast-2:000000000000:instance/i-00000000000000000"
        Condition = {
          StringEquals = {
            "aws:RequestedRegion"         = "ap-northeast-2"
            "aws:ResourceTag/Project"     = "roomaround"
            "aws:ResourceTag/Environment" = "dev"
            "aws:ResourceTag/ManagedBy"   = "terraform"
          }
        }
      },
      {
        Effect    = "Allow"
        Action    = ["ec2:DescribeImageAttribute"]
        Resource  = "arn:aws:ec2:ap-northeast-2::image/ami-00000000000000000"
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" } }
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeVolumeAttribute"]
        Resource = "arn:aws:ec2:ap-northeast-2:000000000000:volume/vol-00000000000000000"
        Condition = {
          StringEquals = {
            "aws:RequestedRegion"         = "ap-northeast-2"
            "aws:ResourceTag/Project"     = "roomaround"
            "aws:ResourceTag/Environment" = "dev"
            "aws:ResourceTag/ManagedBy"   = "terraform"
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeVpcAttribute"]
        Resource = "arn:aws:ec2:ap-northeast-2:000000000000:vpc/vpc-00000000000000000"
        Condition = {
          StringEquals = {
            "aws:RequestedRegion"         = "ap-northeast-2"
            "aws:ResourceTag/Project"     = "roomaround"
            "aws:ResourceTag/Environment" = "dev"
            "aws:ResourceTag/ManagedBy"   = "terraform"
          }
        }
      },
      {
        Effect    = "Allow"
        Action    = ["ssm:DescribeDocument", "ssm:GetDocument", "ssm:DescribeDocumentPermission", "ssm:ListTagsForResource"]
        Resource  = "arn:aws:ssm:ap-northeast-2:000000000000:document/roomaround-dev-release"
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" } }
      },
      {
        Effect    = "Allow"
        Action    = ["ecr:DescribeRepositories", "ecr:GetLifecyclePolicy", "ecr:ListTagsForResource"]
        Resource  = "arn:aws:ecr:ap-northeast-2:000000000000:repository/roomaround-dev-api"
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" } }
      },
      {
        Effect = "Allow"
        Action = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListRoleTags"]
        Resource = [
          "arn:aws:iam::000000000000:role/roomaround-dev-publish",
          "arn:aws:iam::000000000000:role/roomaround-dev-deploy",
          "arn:aws:iam::000000000000:role/roomaround-dev-migrate",
          "arn:aws:iam::000000000000:role/roomaround-dev-api"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["iam:GetOpenIDConnectProvider", "iam:ListOpenIDConnectProviderTags"]
        Resource = "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com"
      },
      {
        Effect   = "Allow"
        Action   = ["iam:ListOpenIDConnectProviders"]
        Resource = "*"
      }
    ]
    error_message = "계획 역할에는 기존 개발 리소스의 명시된 조회만 허용해야 합니다."
  }
  assert {
    condition = jsondecode(aws_iam_policy.delivery["apply"].policy).Statement == concat(
      jsondecode(aws_iam_policy.delivery["plan"].policy).Statement,
      [{
        Effect    = "Allow"
        Action    = ["ssm:UpdateDocument", "ssm:UpdateDocumentDefaultVersion"]
        Resource  = "arn:aws:ssm:ap-northeast-2:000000000000:document/roomaround-dev-release"
        Condition = { StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" } }
      }]
    )
    error_message = "적용 역할의 추가 권한은 지정한 개발 배포 문서 갱신 두 가지뿐이어야 합니다."
  }
  assert {
    condition = alltrue([for phase, policy in aws_iam_policy.delivery :
      alltrue([for action in flatten([for s in jsondecode(policy.policy).Statement : s.Action]) :
        !strcontains(action, "*") &&
        !startswith(action, "s3:") &&
        !contains([
          "ssm:SendCommand", "ssm:StartSession", "ssm:GetParameter", "ssm:ModifyDocumentPermission",
          "ssm:CreateDocument", "ssm:DeleteDocument", "iam:PassRole", "iam:PutRolePolicy",
          "ec2:RunInstances", "ec2:TerminateInstances", "ecr:PutImage"
        ], action) &&
        (phase == "apply" || !startswith(action, "ssm:UpdateDocument"))
      ])
    ])
    error_message = "배포 역할은 셸 실행 및 비밀·상태 접근, 광범위한 리소스 쓰기를 허용할 수 없습니다."
  }
}
