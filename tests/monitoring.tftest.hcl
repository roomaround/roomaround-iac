mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-server-apply/test" }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-00000000000000000" }
  }
}

variables {
  environment    = "dev"
  aws_account_id = "000000000000"
}

run "wrong_target" {
  command = plan
  variables {
    dev_server          = { ami_id = "ami-00000000000000000" }
    dev_alarm_topic_arn = "arn:aws:sns:ap-northeast-2:111111111111:roomaround-dev-ops"
  }
  expect_failures = [var.dev_alarm_topic_arn]
}

run "disabled" {
  command = plan
  module {
    source = "./modules/dev-server"
  }
  variables {
    ami_id        = "ami-00000000000000000"
    instance_type = "t4g.micro"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.dev) == 0 && length(aws_iam_role_policy.signals) == 0 && length(aws_cloudwatch_log_group.events) == 0
    error_message = "승인된 주제가 없으면 경보, 로그와 권한을 만들 수 없습니다."
  }
}

run "signals" {
  module {
    source = "./modules/dev-server"
  }
  variables {
    ami_id          = "ami-00000000000000000"
    instance_type   = "t4g.micro"
    alarm_topic_arn = "arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops"
  }
  assert {
    condition = (
      length(aws_cloudwatch_metric_alarm.dev) == 4 &&
      aws_cloudwatch_metric_alarm.dev["StatusCheckFailed"].dimensions.InstanceId == aws_instance.api.id &&
      aws_cloudwatch_metric_alarm.dev["MemoryAvailableMiB"].threshold == 128 &&
      aws_cloudwatch_metric_alarm.dev["DiskUsedPercent"].threshold == 85 &&
      aws_cloudwatch_metric_alarm.dev["ContainerFailed"].evaluation_periods == 3 &&
      alltrue([for a in aws_cloudwatch_metric_alarm.dev :
        one(a.alarm_actions) == var.alarm_topic_arn && one(a.ok_actions) == var.alarm_topic_arn &&
        a.period == 60 && a.treat_missing_data == "breaching"
      ])
    )
    error_message = "장애와 복구가 같은 전용 주제로 가야 합니다."
  }
  assert {
    condition = (
      aws_cloudwatch_log_group.events[0].retention_in_days == 7 &&
      jsondecode(aws_iam_role_policy.signals[0].policy).Statement[0].Condition.StringEquals["cloudwatch:namespace"] == "Roomaround/Dev" &&
      jsondecode(aws_iam_role_policy.signals[0].policy).Statement[1].Resource == aws_cloudwatch_log_stream.api[0].arn
    )
    error_message = "전용 지표와 스트림만 쓰고 로그를 7일 보존하세요."
  }
}
