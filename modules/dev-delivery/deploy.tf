# 단일 개발 서버에서 고정 배포 명령에 이미지 다이제스트만 전달한다.
data "aws_instance" "api" {
  count       = var.instance_id == null ? 0 : 1
  instance_id = var.instance_id
  instance_tags = {
    Name        = "roomaround-dev-api"
    Project     = "roomaround"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
  lifecycle {
    postcondition {
      condition     = self.iam_instance_profile == "roomaround-dev-api"
      error_message = "개발 호스트의 전용 인스턴스 프로필을 확인하세요."
    }
  }
}

resource "aws_ssm_document" "release" {
  name            = "roomaround-dev-release"
  document_type   = "Command"
  document_format = "JSON"
  content = jsonencode({
    schemaVersion = "2.2"
    parameters = {
      ImageDigest = {
        type              = "String"
        interpolationType = "ENV_VAR"
        allowedPattern    = "^sha256:[0-9a-f]{64}$"
      }
    }
    mainSteps = [{
      action = "aws:runShellScript"
      name   = "release"
      inputs = {
        timeoutSeconds = "600"
        runCommand = [
          "set -eu",
          "exec /usr/local/sbin/roomaround-deploy \"$SSM_ImageDigest\""
        ]
      }
    }]
  })
}

resource "aws_iam_role_policy" "deploy" {
  count = var.instance_id == null ? 0 : 1
  name  = "deploy-dev-api"
  role  = aws_iam_role.actions["deploy"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ssm:SendCommand"
        Resource = aws_ssm_document.release.arn
      },
      {
        Effect   = "Allow"
        Action   = "ssm:SendCommand"
        Resource = data.aws_instance.api[0].arn
        Condition = {
          StringEquals = {
            "ssm:resourceTag/Project"     = "roomaround"
            "ssm:resourceTag/Environment" = "dev"
          }
        }
      }
    ]
  })
}
