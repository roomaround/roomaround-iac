# SSM Agent의 노드 등록과 세션 채널만 허용한다.
resource "aws_iam_role" "api" {
  count = local.enabled ? 1 : 0
  name  = "roomaround-dev-api"
  lifecycle { prevent_destroy = true }
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "session" {
  count = local.enabled ? 1 : 0
  role  = aws_iam_role.api[0].name
  name  = "session"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ssm:UpdateInstanceInformation",
        "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel",
        "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel"
      ]
      Resource = "*"
    }]
  })
}

resource "aws_iam_instance_profile" "api" {
  count = local.enabled ? 1 : 0
  name  = "roomaround-dev-api"
  lifecycle { prevent_destroy = true }
  role = aws_iam_role.api[0].name
}

# 관측 실행 역할의 만료와 무관하게 승인한 기존 호스트의 신호 발행만 허용한다.
variable "monitoring_host_instance_id" {
  description = "신호 수집기를 실행할 기존 호스트 ID. 권한 회수 전까지 유지한다."
  type        = string
  default     = null
  validation {
    condition = var.monitoring_host_instance_id == null ? true : (
      can(regex("^i-[0-9a-f]{17}$", var.monitoring_host_instance_id)) &&
      var.server_access != null && !var.bootstrap_setup
    )
    error_message = "초기 권한을 회수한 뒤 승인된 기존 호스트 ID를 지정하세요."
  }
}

resource "aws_iam_role_policy" "signals" {
  count = var.monitoring_host_instance_id != null && local.enabled ? 1 : 0
  name  = "publish-dev-signals"
  role  = aws_iam_role.api[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "cloudwatch:PutMetricData"
      Resource = "*"
      Condition = {
        StringEquals = { "cloudwatch:namespace" = "Roomaround/Dev", "aws:RequestedRegion" = local.region }
        ArnEquals    = { "ec2:SourceInstanceArn" = "${local.ec2}:instance/${var.monitoring_host_instance_id}" }
      }
      }, {
      Effect   = "Allow"
      Action   = "logs:PutLogEvents"
      Resource = local.monitoring_stream
      Condition = {
        ArnEquals = { "ec2:SourceInstanceArn" = "${local.ec2}:instance/${var.monitoring_host_instance_id}" }
      }
    }]
  })
}
