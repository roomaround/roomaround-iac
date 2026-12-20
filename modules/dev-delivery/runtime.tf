# 호스트와 이행 작업에 서로 다른 SecureString 한 개의 조회만 허용한다.
variable "runtime_account_id" {
  type    = string
  default = null
  validation {
    condition = var.runtime_account_id == null ? true : (
      can(regex("^[0-9]{12}$", var.runtime_account_id)) && var.instance_id != null
    )
    error_message = "검증된 개발 서버와 계정이 필요합니다."
  }
}

resource "aws_iam_role_policy" "runtime" {
  for_each = var.runtime_account_id == null ? toset([]) : toset(["api", "migrate"])
  role     = each.key == "api" ? "roomaround-dev-api" : aws_iam_role.actions["migrate"].name
  name     = "read-dev-${each.key}"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [merge({
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = "arn:aws:ssm:ap-northeast-2:${var.runtime_account_id}:parameter/roomaround/dev/${each.key}/config"
      }, each.key == "api" ? {
      Condition = { ArnEquals = {
        "ec2:SourceInstanceArn" = "arn:aws:ec2:ap-northeast-2:${var.runtime_account_id}:instance/${var.instance_id}"
      } }
    } : {})]
  })
  depends_on = [data.aws_instance.api]
}
