# 단일 호스트의 상태, 자원 부족과 컨테이너 장애를 각기 다른 경보로 전송한다.
variable "alarm_topic_arn" {
  type    = string
  default = null
  validation {
    condition     = var.alarm_topic_arn == null || can(regex("^arn:aws:sns:ap-northeast-2:[0-9]{12}:roomaround-dev-ops$", var.alarm_topic_arn))
    error_message = "서울 dev 전용 SNS 주제 ARN을 지정하세요."
  }
}

locals {
  monitoring = var.alarm_topic_arn != null
  namespace  = "Roomaround/Dev"
  alarms = {
    StatusCheckFailed  = { statistic = "Maximum", comparison = "GreaterThanThreshold", threshold = 0, periods = 2 }
    MemoryAvailableMiB = { statistic = "Minimum", comparison = "LessThanThreshold", threshold = 128, periods = 5 }
    DiskUsedPercent    = { statistic = "Maximum", comparison = "GreaterThanOrEqualToThreshold", threshold = 85, periods = 5 }
    ContainerFailed    = { statistic = "Maximum", comparison = "GreaterThanThreshold", threshold = 0, periods = 3 }
  }
}

resource "aws_sns_topic" "ops" {
  count = local.monitoring ? 1 : 0
  name  = "roomaround-dev-ops"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cloudwatch.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = var.alarm_topic_arn
      Condition = {
        StringEquals = { "aws:SourceAccount" = split(":", var.alarm_topic_arn)[4] }
        ArnEquals = { "aws:SourceArn" = [
          for metric in keys(local.alarms) :
          "arn:aws:cloudwatch:ap-northeast-2:${split(":", var.alarm_topic_arn)[4]}:alarm:roomaround-dev-${metric}"
        ] }
      }
    }]
  })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_cloudwatch_metric_alarm" "dev" {
  for_each            = local.monitoring ? local.alarms : {}
  alarm_name          = "roomaround-dev-${each.key}"
  namespace           = each.key == "StatusCheckFailed" ? "AWS/EC2" : local.namespace
  dimensions          = each.key == "StatusCheckFailed" ? { InstanceId = aws_instance.api.id } : {}
  metric_name         = each.key
  period              = 60
  evaluation_periods  = each.value.periods
  statistic           = each.value.statistic
  comparison_operator = each.value.comparison
  threshold           = each.value.threshold
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.ops[0].arn]
  ok_actions          = [aws_sns_topic.ops[0].arn]
}

resource "aws_cloudwatch_log_group" "events" {
  count             = local.monitoring ? 1 : 0
  name              = "/roomaround/dev/events"
  retention_in_days = 7
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_cloudwatch_log_stream" "api" {
  count          = local.monitoring ? 1 : 0
  name           = "api"
  log_group_name = aws_cloudwatch_log_group.events[0].name
  lifecycle {
    prevent_destroy = true
  }
}
