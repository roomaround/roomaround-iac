mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-terraform/test" }
  }
}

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

run "reject_dev_role_in_prod" {
  command = plan
  variables {
    environment = "prod"
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_other_region" {
  command = plan
  variables {
    aws_region = "us-east-1"
  }
  expect_failures = [var.aws_region]
}
