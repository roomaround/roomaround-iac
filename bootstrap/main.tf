# 환경별 상태 버킷과 전용 실행 역할의 상태 접근 범위를 관리한다.
terraform {
  backend "local" {}
}

variable "aws_account_id" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "승인된 계정 번호가 필요합니다."
  }
}

variable "environment" {
  type     = string
  nullable = false
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "dev 또는 prod를 지정하세요."
  }
}

variable "bucket_suffix" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[a-z0-9]{12,24}$", var.bucket_suffix))
    error_message = "최초 생성 시 정한 영문 소문자와 숫자 12~24자를 사용하세요."
  }
}

provider "aws" {
  region              = "ap-northeast-2"
  allowed_account_ids = [var.aws_account_id]
  default_tags {
    tags = {
      Project     = "roomaround"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

locals {
  prefix      = "roomaround-${var.environment}"
  bucket      = "${local.prefix}-tfstate-${var.bucket_suffix}"
  bucket_arn  = "arn:aws:s3:::${local.bucket}"
  key         = "${var.environment}/terraform.tfstate"
  state_arn   = "${local.bucket_arn}/${local.key}"
  role_prefix = "arn:aws:iam::${var.aws_account_id}:role/${local.prefix}"
}

resource "aws_s3_bucket" "state" {
  bucket        = local.bucket
  force_destroy = false
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket     = aws_s3_bucket.state.id
  depends_on = [aws_s3_bucket_public_access_block.state]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "RequireTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "DenyOtherDataPrincipals"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["s3:GetObject*", "s3:PutObject*", "s3:DeleteObject*", "s3:ListBucket*"]
        Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
        Condition = {
          ArnNotEquals = {
            "aws:PrincipalArn" = ["${local.role_prefix}-terraform", "${local.role_prefix}-bootstrap"]
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "state" {
  name = "roomaround-state"
  role = "${local.prefix}-terraform"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucketLocation", "s3:GetBucketVersioning"]
        Resource = local.bucket_arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = local.state_arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${local.state_arn}.tflock"
      }
    ]
  })
  depends_on = [
    aws_s3_bucket_policy.state,
    aws_s3_bucket_versioning.state,
    aws_s3_bucket_ownership_controls.state,
    aws_s3_bucket_server_side_encryption_configuration.state,
  ]
}

data "aws_caller_identity" "current" {
  lifecycle {
    postcondition {
      condition     = startswith(self.arn, "arn:aws:sts::${var.aws_account_id}:assumed-role/roomaround-${var.environment}-bootstrap/")
      error_message = "계정과 환경에 맞는 전용 임시 역할을 사용하세요."
    }
  }
}
