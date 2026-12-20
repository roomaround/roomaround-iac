# 단일 호스트의 상태, 자원 부족과 컨테이너 장애를 각기 다른 경보로 전송한다.
variable "alarm_topic_arn" {
  type    = string
  default = null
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
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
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

resource "aws_iam_role_policy" "signals" {
  count = local.monitoring ? 1 : 0
  name  = "publish-dev-signals"
  role  = aws_iam_role.api.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "cloudwatch:PutMetricData"
      Resource  = "*"
      Condition = { StringEquals = { "cloudwatch:namespace" = local.namespace } }
      }, {
      Effect   = "Allow"
      Action   = "logs:PutLogEvents"
      Resource = aws_cloudwatch_log_stream.api[0].arn
    }]
  })
}
