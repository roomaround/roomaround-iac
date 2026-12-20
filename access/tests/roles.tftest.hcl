mock_provider "aws" {}

variables {
  environment    = "dev"
  aws_account_id = "000000000000"
  operator_arn   = "arn:aws:iam::000000000000:user/example"
  bucket_suffix  = "testonly0000"
}

run "only_designated_operator" {
  command = plan
  assert {
    condition = alltrue([for trust in [aws_iam_role.terraform.assume_role_policy, aws_iam_role.bootstrap.assume_role_policy] :
      length(jsondecode(trust).Statement) == 1 &&
      jsondecode(trust).Statement[0].Effect == "Allow" &&
      !can(jsondecode(trust).Statement[0].Condition) &&
      length(jsondecode(trust).Statement[0].Principal) == 1 &&
      jsondecode(trust).Statement[0].Principal.AWS == var.operator_arn &&
      jsondecode(trust).Statement[0].Action == "sts:AssumeRole"
    ])
    error_message = "두 역할 모두 승인된 사용자만 허용해야 합니다."
  }
}

run "limited_to_dev" {
  override_resource {
    target = aws_iam_policy.state_boundary
    values = { arn = "arn:aws:iam::000000000000:policy/roomaround-dev-state-boundary" }
  }
  override_resource {
    target = aws_iam_role.terraform
    values = { arn = "arn:aws:iam::000000000000:role/roomaround-dev-terraform" }
  }
  assert {
    condition = (
      aws_iam_role.terraform.permissions_boundary == aws_iam_policy.state_boundary.arn &&
      alltrue([for s in jsondecode(aws_iam_policy.state_boundary.policy).Statement :
        startswith(s.Resource, "arn:aws:s3:::roomaround-dev-tfstate-testonly0000") &&
        !strcontains(s.Resource, "*") &&
        (!contains(s.Action, "s3:DeleteObject") || endswith(s.Resource, ".tflock"))
      ]) &&
      [for s in jsondecode(aws_iam_role_policy.manage_state.policy).Statement : s.Resource
      if contains(s.Action, "iam:PutRolePolicy")] == ["arn:aws:iam::000000000000:role/roomaround-dev-terraform"]
    )
    error_message = "관리 역할의 권한 변경 범위와 실행 역할의 권한 경계를 확인하세요."
  }
}

run "reject_prod" {
  command = plan
  variables {
    environment = "prod"
  }
  expect_failures = [var.environment]
}

run "reject_account_wide_trust" {
  command = plan
  variables {
    operator_arn = "arn:aws:iam::000000000000:root"
  }
  expect_failures = [var.operator_arn]
}
