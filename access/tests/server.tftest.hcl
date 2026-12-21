mock_provider "aws" {}
variables {
  environment    = "dev"
  aws_account_id = "000000000000"
  operator_arn   = "arn:aws:iam::000000000000:user/example"
  bucket_suffix  = "testonly0000"
}
run "default_off" {
  command = plan
  assert {
    condition = (
      length(aws_sns_topic.ops) == 0 && length(aws_iam_role.server) == 0 && length(aws_iam_role.api) == 0 &&
      length(aws_iam_role.monitoring) == 0 && length(aws_iam_role_policy.read_monitoring) == 0 &&
      length(aws_iam_role_policy.write_monitoring) == 0 && length(aws_iam_role_policy.signals) == 0
    )
    error_message = "기본 상태에서 서버 접근을 만들 수 없습니다."
  }
}
run "network_window" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z" }
  }
  assert {
    condition = (
      alltrue([for p in aws_iam_role_policy.read_server :
        !contains(jsondecode(p.policy).Statement[0].Action, "ec2:DescribeInstanceAttribute") &&
        jsondecode(p.policy).Statement[1].Condition.StringEquals["aws:ResourceTag/Project"] == "roomaround"
      ]) &&
      length(aws_iam_role.server) == 2 && length(aws_iam_role_policy.launch) == 0 &&
      aws_iam_role_policy.network[0].role == "roomaround-dev-server-apply" &&
      alltrue([for a in jsondecode(aws_iam_role_policy.session[0].policy).Statement[0].Action : a == "ssm:UpdateInstanceInformation" || startswith(a, "ssmmessages:")]) &&
      alltrue([for r in aws_iam_role.server : jsondecode(r.assume_role_policy).Statement[0].Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until]) &&
      alltrue([for s in jsondecode(aws_iam_role_policy.network[0].policy).Statement : s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until])
    )
    error_message = "네트워크 단계의 기한 또는 역할 경계 오류입니다."
  }
}
run "launch_window" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z", launch = {
      ami_id            = "ami-00000000000000000", subnet_id = "subnet-00000000000000000",
      security_group_id = "sg-00000000000000000", allocation_id = "eipalloc-00000000000000000"
    } }
  }
  assert {
    condition = (
      aws_iam_role_policy.launch[0].role == "roomaround-dev-server-apply" &&
      jsondecode(aws_iam_role_policy.launch[0].policy).Statement[0].Resource == "arn:aws:iam::000000000000:role/roomaround-dev-api" &&
      jsondecode(aws_iam_role_policy.launch[0].policy).Statement[0].Condition.StringEquals["iam:PassedToService"] == "ec2.amazonaws.com" &&
      alltrue([for s in jsondecode(aws_iam_role_policy.launch[0].policy).Statement : s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until])
    )
    error_message = "역할 전달과 기한을 확인하세요."
  }
}
run "reject_broad_id" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z", launch = {
      ami_id = "*", subnet_id = "*", security_group_id = "*", allocation_id = "*"
    } }
  }
  expect_failures = [var.server_access]
}

run "monitoring_window" {
  command = plan
  variables {
    server_access               = { until = "2026-01-01T00:00:00Z" }
    monitoring_topic_enabled    = true
    monitoring_access           = { until = "2026-01-02T00:00:00Z" }
    monitoring_host_instance_id = "i-00000000000000000"
  }
  assert {
    condition = (
      toset(keys(aws_iam_role.monitoring)) == toset(["plan", "apply"]) &&
      length(aws_sns_topic.ops) == 1 &&
      alltrue([for phase, role in aws_iam_role.monitoring :
        role.name == "roomaround-dev-monitoring-${phase}" &&
        one(jsondecode(role.assume_role_policy).Statement) == {
          Effect    = "Allow", Action = "sts:AssumeRole", Principal = { AWS = var.operator_arn }
          Condition = { DateLessThan = { "aws:CurrentTime" = var.monitoring_access.until } }
        } &&
        aws_iam_role_policy.read_monitoring[phase].role == role.name &&
        aws_iam_role_policy.read_server["monitoring-${phase}"].role == role.name &&
        one([for s in jsondecode(aws_iam_role_policy.read_monitoring[phase].policy).Statement : s
          if anytrue([for a in flatten([s.Action]) : startswith(a, "sns:")])
          ]) == {
          Effect   = "Allow"
          Action   = ["sns:GetTopicAttributes", "sns:ListTagsForResource", "sns:ListSubscriptionsByTopic"]
          Resource = "arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops"
          Condition = {
            DateLessThan = { "aws:CurrentTime" = var.monitoring_access.until }
            StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" }
          }
        } &&
        alltrue([for p in [aws_iam_role_policy.read_monitoring[phase], aws_iam_role_policy.read_server["monitoring-${phase}"]] :
          alltrue([for s in jsondecode(p.policy).Statement :
            s.Condition.DateLessThan["aws:CurrentTime"] == var.monitoring_access.until &&
            alltrue([for a in flatten([s.Action]) : can(regex("^(ec2|logs|cloudwatch|sns):(Describe|Get|List)", a))])
          ])
        ])
      ]) &&
      aws_iam_role_policy.network[0].role == "roomaround-dev-server-apply" &&
      length(aws_iam_role_policy.launch) == 0 &&
      length(aws_iam_role_policy.signals) == 1 &&
      alltrue([for phase in ["plan", "apply"] :
        aws_iam_role_policy.read_server[phase].role == "roomaround-dev-server-${phase}" &&
        alltrue([for s in jsondecode(aws_iam_role_policy.read_server[phase].policy).Statement :
          s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until
        ])
      ]) &&
      aws_iam_role_policy.write_monitoring[0].role == "roomaround-dev-monitoring-apply"
    )
    error_message = "관측 역할에는 기한이 있는 조회 권한과 적용 역할에만 쓰기 권한을 부여해야 합니다."
  }
  assert {
    condition = (
      length(jsondecode(aws_iam_role_policy.write_monitoring[0].policy).Statement) == 4 &&
      alltrue([for s in jsondecode(aws_iam_role_policy.write_monitoring[0].policy).Statement :
        s.Effect == "Allow" && s.Condition.DateLessThan["aws:CurrentTime"] == var.monitoring_access.until &&
        s.Condition.StringEquals["aws:RequestedRegion"] == "ap-northeast-2"
      ]) &&
      toset(flatten([for s in jsondecode(aws_iam_role_policy.write_monitoring[0].policy).Statement : s.Action])) == toset([
        "cloudwatch:PutMetricAlarm", "cloudwatch:TagResource",
        "logs:CreateLogGroup", "logs:PutRetentionPolicy", "logs:TagResource", "logs:CreateLogStream"
      ]) &&
      toset(flatten([for s in jsondecode(aws_iam_role_policy.write_monitoring[0].policy).Statement : s.Resource])) == toset([
        "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-StatusCheckFailed",
        "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-MemoryAvailableMiB",
        "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-DiskUsedPercent",
        "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-ContainerFailed",
        "arn:aws:logs:ap-northeast-2:000000000000:log-group:/roomaround/dev/events",
        "arn:aws:logs:ap-northeast-2:000000000000:log-group:/roomaround/dev/events:log-stream:api"
      ]) &&
      one([for s in jsondecode(aws_iam_role_policy.write_monitoring[0].policy).Statement :
        s.Condition["ForAllValues:StringEquals"]["cloudwatch:AlarmActions"] if s.Action == "cloudwatch:PutMetricAlarm"
      ]) == ["arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops"] &&
      one([for s in jsondecode(aws_iam_role_policy.write_monitoring[0].policy).Statement :
        s.Condition.Null["cloudwatch:AlarmActions"] if s.Action == "cloudwatch:PutMetricAlarm"
      ]) == "false"
    )
    error_message = "쓰기 권한은 네 경보와 로그로 제한해야 합니다."
  }
}

run "signals_after_window_closed" {
  command = plan
  variables {
    server_access               = { until = "2026-01-01T00:00:00Z" }
    monitoring_topic_enabled    = true
    monitoring_access           = null
    monitoring_host_instance_id = "i-00000000000000000"
  }
  assert {
    condition = (
      length(aws_sns_topic.ops) == 1 &&
      aws_sns_topic.ops[0].name == "roomaround-dev-ops" &&
      one(jsondecode(aws_sns_topic.ops[0].policy).Statement) == {
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = "arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops"
        Condition = {
          StringEquals = { "aws:SourceAccount" = "000000000000" }
          ArnEquals = { "aws:SourceArn" = [
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-StatusCheckFailed",
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-MemoryAvailableMiB",
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-DiskUsedPercent",
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-ContainerFailed"
          ] }
        }
      }
    )
    error_message = "관측 창을 닫아도 전용 주제와 같은 계정의 네 경보 발행 정책을 유지해야 합니다."
  }
  assert {
    condition = (
      length(aws_iam_role.monitoring) == 0 &&
      length(aws_iam_role_policy.write_monitoring) == 0 &&
      aws_iam_role_policy.signals[0].role == "roomaround-dev-api" &&
      aws_iam_role_policy.signals[0].name == "publish-dev-signals" &&
      jsondecode(aws_iam_role_policy.signals[0].policy).Statement == [
        {
          Effect   = "Allow"
          Action   = "cloudwatch:PutMetricData"
          Resource = "*"
          Condition = {
            StringEquals = { "cloudwatch:namespace" = "Roomaround/Dev", "aws:RequestedRegion" = "ap-northeast-2" }
            ArnEquals    = { "ec2:SourceInstanceArn" = "arn:aws:ec2:ap-northeast-2:000000000000:instance/i-00000000000000000" }
          }
        },
        {
          Effect   = "Allow"
          Action   = "logs:PutLogEvents"
          Resource = "arn:aws:logs:ap-northeast-2:000000000000:log-group:/roomaround/dev/events:log-stream:api"
          Condition = {
            ArnEquals = { "ec2:SourceInstanceArn" = "arn:aws:ec2:ap-northeast-2:000000000000:instance/i-00000000000000000" }
          }
        }
      ]
    )
    error_message = "관측 창을 닫아도 정확한 기존 호스트에 지표·로그 쓰기만 허용해야 합니다."
  }
}

run "reject_broad_monitoring_host" {
  command = plan
  variables {
    server_access               = { until = "2026-01-01T00:00:00Z" }
    monitoring_host_instance_id = "*"
  }
  expect_failures = [var.monitoring_host_instance_id]
}

run "reject_monitoring_host_without_server" {
  command = plan
  variables {
    monitoring_host_instance_id = "i-00000000000000000"
  }
  expect_failures = [var.monitoring_host_instance_id]
}

run "reject_monitoring_without_server" {
  command = plan
  variables {
    monitoring_access = { until = "2026-01-01T00:00:00Z" }
  }
  expect_failures = [var.monitoring_access]
}

run "reject_topic_without_server" {
  command = plan
  variables {
    monitoring_topic_enabled = true
  }
  expect_failures = [var.monitoring_topic_enabled]
}

run "reject_monitoring_without_topic" {
  command = plan
  variables {
    server_access     = { until = "2026-01-01T00:00:00Z" }
    monitoring_access = { until = "2026-01-01T00:00:00Z" }
  }
  expect_failures = [var.monitoring_access]
}

run "reject_monitoring_during_bootstrap" {
  command = plan
  variables {
    server_access     = { until = "2026-01-01T00:00:00Z" }
    monitoring_access = { until = "2026-01-01T00:00:00Z" }
    bootstrap_setup   = true
  }
  expect_failures = [var.monitoring_access, aws_iam_role.server]
}

run "reject_long_monitoring_window" {
  command = plan
  variables {
    server_access            = { until = "2026-01-01T00:00:00Z" }
    monitoring_access        = { until = "2099-01-01T00:00:00Z" }
    monitoring_topic_enabled = true
  }
  expect_failures = [aws_iam_role.monitoring]
}
