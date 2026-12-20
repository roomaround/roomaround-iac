# 기존 GitHub 공급자에서 develop의 역할별 재사용 워크플로만 신뢰한다.
variable "owner_id" { type = string }
variable "repository_id" { type = string }
variable "instance_id" { type = string }

locals {
  issuer = "token.actions.githubusercontent.com"
  repo   = "roomaround/roomaround-be"
  branch = "refs/heads/develop"
  sub    = "repo:roomaround@${var.owner_id}/roomaround-be@${var.repository_id}:ref:${local.branch}"
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://${local.issuer}"
  lifecycle {
    postcondition {
      condition     = contains(self.client_id_list, "sts.amazonaws.com")
      error_message = "공유 공급자의 STS 수신자를 먼저 확인하세요."
    }
  }
}

resource "aws_iam_role" "actions" {
  for_each = toset(var.runtime_account_id == null ? ["publish", "deploy"] : ["publish", "deploy", "migrate"])
  name     = "roomaround-dev-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = data.aws_iam_openid_connect_provider.github.arn }
      Condition = {
        StringEquals = {
          "${local.issuer}:aud"              = "sts.amazonaws.com"
          "${local.issuer}:sub"              = local.sub
          "${local.issuer}:repository_id"    = var.repository_id
          "${local.issuer}:ref"              = local.branch
          "${local.issuer}:job_workflow_ref" = "${local.repo}/.github/workflows/${each.key}-dev.yml@${local.branch}"
        }
      }
    }]
  })
}
