mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-bootstrap/test" }
  }
}

variables {
  environment    = "dev"
  aws_account_id = "000000000000"
  bucket_suffix  = "testonly0000"
}

run "private_versioned_bucket" {
  command = plan
  assert {
    condition = (
      aws_s3_bucket.state.bucket == "roomaround-dev-tfstate-testonly0000" &&
      !aws_s3_bucket.state.force_destroy &&
      aws_s3_bucket_public_access_block.state.block_public_acls &&
      aws_s3_bucket_public_access_block.state.block_public_policy &&
      aws_s3_bucket_public_access_block.state.ignore_public_acls &&
      aws_s3_bucket_public_access_block.state.restrict_public_buckets &&
      aws_s3_bucket_ownership_controls.state.rule[0].object_ownership == "BucketOwnerEnforced" &&
      aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled" &&
      one(aws_s3_bucket_server_side_encryption_configuration.state.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    )
    error_message = "상태 버킷의 접근 차단, 보존 또는 암호화 설정을 확인하세요."
  }
}

run "only_lock_is_deletable" {
  command = plan
  assert {
    condition = (
      aws_iam_role_policy.state.role == "roomaround-dev-terraform" &&
      [for s in jsondecode(aws_iam_role_policy.state.policy).Statement : s.Resource if contains(s.Action, "s3:DeleteObject")] ==
      ["arn:aws:s3:::roomaround-dev-tfstate-testonly0000/dev/terraform.tfstate.tflock"] &&
      alltrue([for s in jsondecode(aws_iam_role_policy.state.policy).Statement :
        !strcontains(s.Resource, "*") && !strcontains(join(",", s.Action), "*") &&
        !contains(s.Action, "s3:DeleteObjectVersion") && !contains(s.Action, "s3:GetObjectVersion")
      ])
    )
    error_message = "앱 역할은 자기 환경의 잠금만 삭제할 수 있습니다."
  }
}

run "production_is_separate" {
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-prod-bootstrap/test" }
  }
  command = plan
  variables {
    environment = "prod"
  }
  assert {
    condition = (
      aws_iam_role_policy.state.role == "roomaround-prod-terraform" &&
      aws_s3_bucket.state.bucket == "roomaround-prod-tfstate-testonly0000" &&
      !strcontains(aws_s3_bucket_policy.state.policy, "roomaround-dev") &&
      !strcontains(aws_iam_role_policy.state.policy, "dev") &&
      strcontains(aws_iam_role_policy.state.policy, "/prod/terraform.tfstate") &&
      strcontains(aws_s3_bucket_policy.state.policy, "aws:SecureTransport") &&
      strcontains(aws_s3_bucket_policy.state.policy, "aws:PrincipalArn")
    )
    error_message = "운영과 개발의 역할, 버킷, 키를 분리하세요."
  }
}

run "reject_invalid_inputs" {
  command = plan
  variables {
    environment    = "stage"
    aws_account_id = "invalid"
    bucket_suffix  = "../other"
  }
  expect_failures = [var.environment, var.aws_account_id, var.bucket_suffix]
}

run "reject_dev_role_in_prod" {
  command = plan
  variables {
    environment = "prod"
  }
  expect_failures = [data.aws_caller_identity.current]
}
