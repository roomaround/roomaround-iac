mock_provider "aws" {}
variables {
  environment    = "dev"
  aws_account_id = "000000000000"
  operator_arn   = "arn:aws:iam::000000000000:user/example"
  bucket_suffix  = "testonly0000"
}
run "default_off" {
  command = plan
  assert {
    condition     = length(aws_iam_role.server) == 0 && length(aws_iam_role.api) == 0
    error_message = "기본 상태에서 서버 접근을 만들 수 없습니다."
  }
}
run "network_window" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z" }
  }
  assert {
    condition = (
      alltrue([for p in aws_iam_role_policy.read_server :
        !contains(jsondecode(p.policy).Statement[0].Action, "ec2:DescribeInstanceAttribute") &&
        jsondecode(p.policy).Statement[1].Condition.StringEquals["aws:ResourceTag/Project"] == "roomaround"
      ]) &&
      length(aws_iam_role.server) == 2 && length(aws_iam_role_policy.launch) == 0 &&
      aws_iam_role_policy.network[0].role == "roomaround-dev-server-apply" &&
      alltrue([for a in jsondecode(aws_iam_role_policy.session[0].policy).Statement[0].Action : a == "ssm:UpdateInstanceInformation" || startswith(a, "ssmmessages:")]) &&
      alltrue([for r in aws_iam_role.server : jsondecode(r.assume_role_policy).Statement[0].Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until]) &&
      alltrue([for s in jsondecode(aws_iam_role_policy.network[0].policy).Statement : s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until])
    )
    error_message = "네트워크 단계의 기한 또는 역할 경계 오류입니다."
  }
}
run "launch_window" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z", launch = {
      ami_id            = "ami-00000000000000000", subnet_id = "subnet-00000000000000000",
      security_group_id = "sg-00000000000000000", allocation_id = "eipalloc-00000000000000000"
    } }
  }
  assert {
    condition = (
      aws_iam_role_policy.launch[0].role == "roomaround-dev-server-apply" &&
      jsondecode(aws_iam_role_policy.launch[0].policy).Statement[0].Resource == "arn:aws:iam::000000000000:role/roomaround-dev-api" &&
      jsondecode(aws_iam_role_policy.launch[0].policy).Statement[0].Condition.StringEquals["iam:PassedToService"] == "ec2.amazonaws.com" &&
      alltrue([for s in jsondecode(aws_iam_role_policy.launch[0].policy).Statement : s.Condition.DateLessThan["aws:CurrentTime"] == var.server_access.until])
    )
    error_message = "역할 전달과 기한을 확인하세요."
  }
}
run "reject_broad_id" {
  command = plan
  variables {
    server_access = { until = "2026-01-01T00:00:00Z", launch = {
      ami_id = "*", subnet_id = "*", security_group_id = "*", allocation_id = "*"
    } }
  }
  expect_failures = [var.server_access]
}
