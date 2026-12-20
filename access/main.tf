# 최초 계정 관리자가 개발 상태용 임시 역할과 권한 상한을 준비한다.
terraform {
  backend "local" {}
}

variable "aws_account_id" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "승인된 개발 계정을 지정하세요."
  }
}

variable "environment" {
  type     = string
  nullable = false
  validation {
    condition     = var.environment == "dev"
    error_message = "최초 역할 생성은 dev만 지원합니다."
  }
}

variable "bootstrap_setup" {
  type        = bool
  default     = false
  nullable    = false
  description = "승인된 최초 버킷 구성 중에만 사용하고 앱 초기화 전에 해제한다."
}

variable "operator_arn" {
  type      = string
  nullable  = false
  sensitive = true
  validation {
    condition     = can(regex("^arn:aws:iam::${var.aws_account_id}:user/[^*?]+$", var.operator_arn))
    error_message = "승인된 계정의 단일 IAM 사용자만 지정하세요."
  }
}

variable "bucket_suffix" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[a-z0-9]{12,24}$", var.bucket_suffix))
    error_message = "승인된 영문 소문자와 숫자 12~24자의 버킷 구분자가 필요합니다."
  }
}

provider "aws" {
  region              = "ap-northeast-2"
  allowed_account_ids = [var.aws_account_id]
  default_tags {
    tags = {
      Project     = "roomaround"
      Environment = "dev"
      ManagedBy   = "terraform"
    }
  }
}

locals {
  bucket = "arn:aws:s3:::roomaround-dev-tfstate-${var.bucket_suffix}"
  state  = "${local.bucket}/dev/terraform.tfstate"
  trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = var.operator_arn }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_policy" "state_boundary" {
  name = "roomaround-dev-state-boundary"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucketLocation", "s3:GetBucketVersioning"]
        Resource = local.bucket
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = local.state
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${local.state}.tflock"
      }
    ]
  })
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "terraform" {
  name                 = "roomaround-dev-terraform"
  assume_role_policy   = local.trust
  permissions_boundary = aws_iam_policy.state_boundary.arn
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "bootstrap" {
  name               = "roomaround-dev-bootstrap"
  assume_role_policy = local.trust
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role_policy" "manage_state" {
  name = "roomaround-bootstrap-state"
  role = aws_iam_role.bootstrap.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = concat([
          "s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucket*",
          "s3:GetEncryptionConfiguration", "s3:GetLifecycleConfiguration", "s3:GetReplicationConfiguration",
          "s3:GetAccelerateConfiguration", "s3:ListTagsForResource"
          ], var.bootstrap_setup ? [
          "s3:CreateBucket", "s3:TagResource",
          "s3:PutBucketTagging", "s3:PutBucketPublicAccessBlock", "s3:PutBucketOwnershipControls",
          "s3:PutEncryptionConfiguration", "s3:PutBucketVersioning", "s3:PutBucketPolicy"
        ] : [])
        Resource = local.bucket
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion"]
        Resource = local.state
      },
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = local.state
        Condition = {
          StringLike = {
            "s3:x-amz-copy-source" = [
              "${trimprefix(local.state, "arn:aws:s3:::")}$${?}versionId=?*",
              "/${trimprefix(local.state, "arn:aws:s3:::")}$${?}versionId=?*"
            ]
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = var.bootstrap_setup ? ["iam:GetRolePolicy", "iam:PutRolePolicy"] : ["iam:GetRolePolicy"]
        Resource = aws_iam_role.terraform.arn
      }
    ]
  })
}
