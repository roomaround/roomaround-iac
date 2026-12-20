# 커밋 태그를 보존하고 이미지 게시와 호스트의 내려받기 권한을 분리한다.
resource "aws_ecr_repository" "api" {
  name                 = "roomaround-dev-api"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_ecr_lifecycle_policy" "api" {
  repository = aws_ecr_repository.api.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Remove untagged images after seven days"
      selection = {
        tagStatus   = "untagged"
        countType   = "sinceImagePushed"
        countUnit   = "days"
        countNumber = 7
      }
      action = { type = "expire" }
    }]
  })
}

locals {
  login = {
    Effect   = "Allow"
    Action   = ["ecr:GetAuthorizationToken"]
    Resource = "*"
  }
}

resource "aws_iam_role_policy" "publish" {
  role = aws_iam_role.actions["publish"].name
  name = "publish-dev-api"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [local.login, {
      Effect = "Allow"
      Action = [
        "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage"
      ]
      Resource = aws_ecr_repository.api.arn
    }]
  })
}

resource "aws_iam_role_policy" "pull" {
  count = var.instance_id == null ? 0 : 1
  role  = "roomaround-dev-api"
  name  = "pull-dev-api"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [local.login, {
      Effect   = "Allow"
      Action   = ["ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
      Resource = aws_ecr_repository.api.arn
    }]
  })
  depends_on = [data.aws_instance.api]
}
