mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-delivery-plan/test" }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-00000000000000000" }
  }
  mock_data "aws_iam_openid_connect_provider" {
    defaults = {
      arn            = "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com"
      client_id_list = ["sts.amazonaws.com"]
    }
  }
  mock_data "aws_instance" {
    defaults = {
      arn                  = "arn:aws:ec2:ap-northeast-2:000000000000:instance/i-00000000000000000"
      iam_instance_profile = "roomaround-dev-api"
    }
  }
}

variables {
  aws_account_id = "000000000000"
  environment    = "dev"
  dev_server     = { ami_id = "ami-00000000000000000" }
  dev_delivery   = { owner_id = "1", repository_id = "2", instance_id = "i-00000000000000000" }
}

run "delivery_plan_role" {
  command = plan
}

run "delivery_apply_role" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-delivery-apply/test" }
  }
}

run "server_role_still_allowed" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-server-plan/test" }
  }
}

run "reject_runtime_role" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-deploy/test" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_role_suffix" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-delivery-plan-other/test" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_other_account" {
  command = plan
  override_data {
    target = data.aws_caller_identity.current
    values = { arn = "arn:aws:sts::111111111111:assumed-role/roomaround-dev-delivery-plan/test" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_without_delivery" {
  command = plan
  variables {
    dev_delivery = null
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_without_instance" {
  command = plan
  variables {
    dev_delivery = { owner_id = "1", repository_id = "2" }
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_without_server" {
  command = plan
  variables {
    dev_server = null
  }
  expect_failures = [data.aws_caller_identity.current]
}

run "reject_in_prod" {
  command = plan
  variables {
    environment  = "prod"
    dev_server   = null
    dev_delivery = null
  }
  expect_failures = [data.aws_caller_identity.current]
}
