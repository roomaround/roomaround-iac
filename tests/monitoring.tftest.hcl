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

run "wrong_region_and_name" {
  command = plan
  variables {
    dev_server          = { ami_id = "ami-00000000000000000" }
    dev_alarm_topic_arn = "arn:aws:sns:us-east-1:000000000000:other-topic"
  }
  expect_failures = [var.dev_alarm_topic_arn]
}

run "requires_server" {
  command = plan
  variables {
    dev_alarm_topic_arn = "arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops"
  }
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-terraform/test" }
  }
  expect_failures = [var.dev_alarm_topic_arn]
}

run "monitoring_execution_role" {
  command = plan
  variables {
    dev_server          = { ami_id = "ami-00000000000000000" }
    dev_alarm_topic_arn = "arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops"
  }
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-monitoring-plan/test" }
  }
}

run "reject_monitoring_role_without_activation" {
  command = plan
  variables {
    dev_server = { ami_id = "ami-00000000000000000" }
  }
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-monitoring-apply/test" }
  }
  expect_failures = [data.aws_caller_identity.current]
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
    condition = (
      length(aws_sns_topic.ops) == 0 && length(aws_cloudwatch_metric_alarm.dev) == 0 &&
      length(aws_cloudwatch_log_group.events) == 0 &&
      length(aws_cloudwatch_log_stream.api) == 0
    )
    error_message = "승인된 주제가 없으면 경보와 로그를 만들 수 없습니다."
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
  override_resource {
    target = aws_sns_topic.ops[0]
    values = { arn = "arn:aws:sns:ap-northeast-2:000000000000:roomaround-dev-ops" }
  }
  assert {
    condition = (
      aws_sns_topic.ops[0].name == "roomaround-dev-ops" &&
      one(jsondecode(aws_sns_topic.ops[0].policy).Statement) == {
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = var.alarm_topic_arn
        Condition = {
          StringEquals = { "aws:SourceAccount" = "000000000000" }
          ArnEquals = { "aws:SourceArn" = [
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-ContainerFailed",
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-DiskUsedPercent",
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-MemoryAvailableMiB",
            "arn:aws:cloudwatch:ap-northeast-2:000000000000:alarm:roomaround-dev-StatusCheckFailed"
          ] }
        }
      }
    )
    error_message = "전용 주제는 동일 계정의 네 경보에서만 서비스 발행을 허용해야 합니다."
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
        try(length(a.insufficient_data_actions), 0) == 0 && a.period == 60 && a.treat_missing_data == "breaching"
      ])
    )
    error_message = "장애와 복구가 같은 전용 주제로 가야 합니다."
  }
  assert {
    condition = (
      aws_cloudwatch_log_group.events[0].retention_in_days == 7 &&
      aws_cloudwatch_log_group.events[0].name == "/roomaround/dev/events" &&
      aws_cloudwatch_log_stream.api[0].name == "api" &&
      aws_cloudwatch_log_stream.api[0].log_group_name == aws_cloudwatch_log_group.events[0].name
    )
    error_message = "전용 스트림의 로그를 7일 보존하세요."
  }
}
