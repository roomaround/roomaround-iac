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
