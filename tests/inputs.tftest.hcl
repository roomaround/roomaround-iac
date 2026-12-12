mock_provider "aws" {}

variables {
  aws_account_id = "000000000000"
  environment    = "dev"
}

run "development_defaults" {
  command = plan

  assert {
    condition     = var.aws_region == "ap-northeast-2"
    error_message = "기본 리전은 서울입니다."
  }
}

run "reject_invalid_account" {
  command = plan

  variables {
    aws_account_id = "00000000000X"
  }

  expect_failures = [var.aws_account_id]
}

run "reject_unknown_environment" {
  command = plan

  variables {
    environment = "production"
  }

  expect_failures = [var.environment]
}
