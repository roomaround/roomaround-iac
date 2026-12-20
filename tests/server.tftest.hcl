mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-terraform/test" }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-00000000000000000" }
  }
}
variables {
  environment    = "dev"
  aws_account_id = "000000000000"
}
run "disabled_by_default" {
  command = plan
  assert {
    condition     = length(module.dev_server) == 0
    error_message = "활성화하지 않은 서버를 계획할 수 없습니다."
  }
}
mock_provider "aws" {
  alias = "server"
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-server-plan/test" }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-00000000000000000" }
  }
}
run "reject_state_role_for_server" {
  command = plan
  variables {
    dev_server = { ami_id = "ami-00000000000000000" }
  }
  expect_failures = [data.aws_caller_identity.current]
}
run "micro" {
  providers = { aws = aws.server }
  command   = plan
  variables {
    dev_server = { ami_id = "ami-00000000000000000" }
  }
  assert {
    condition     = length(module.dev_server) == 1 && var.dev_server.instance_type == "t4g.micro"
    error_message = "기본 서버 한 대는 ARM micro입니다."
  }
}
run "resize" {
  providers = { aws = aws.server }
  command   = plan
  variables {
    dev_server = { ami_id = "ami-00000000000000000", instance_type = "t4g.small" }
  }
}
run "reject_architecture_change" {
  providers = { aws = aws.server }
  command   = plan
  variables {
    dev_server = { ami_id = "ami-00000000000000000", instance_type = "t3.micro" }
  }
  expect_failures = [var.dev_server]
}
mock_provider "aws" {
  alias = "prod"
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-prod-terraform/test" }
  }
}

run "reject_prod" {
  providers = { aws = aws.prod }
  command   = plan
  variables {
    environment = "prod"
    dev_server  = { ami_id = "ami-00000000000000000" }
  }
  expect_failures = [var.dev_server]
}
run "host_boundaries" {
  command = plan
  module {
    source = "./modules/dev-server"
  }
  variables {
    ami_id        = "ami-00000000000000000"
    instance_type = "t4g.micro"
  }
  assert {
    condition = (
      aws_instance.api.metadata_options[0].http_tokens == "required" &&
      aws_instance.api.metadata_options[0].http_put_response_hop_limit == 1 &&
      aws_instance.api.root_block_device[0].encrypted &&
      aws_instance.api.root_block_device[0].volume_size == 20 &&
      aws_instance.api.volume_tags.Project == "roomaround" && aws_instance.api.volume_tags.Environment == "dev" &&
      aws_instance.api.credit_specification[0].cpu_credits == "standard" &&
      !aws_instance.api.associate_public_ip_address && !aws_subnet.web.map_public_ip_on_launch
    )
    error_message = "메타데이터, 암호화, CPU 크레딧과 자동 주소 설정을 확인하세요."
  }
  assert {
    condition = (
      length(aws_vpc_security_group_ingress_rule.web) == 2 &&
      alltrue([for r in aws_vpc_security_group_ingress_rule.web :
        r.ip_protocol == "tcp" && r.from_port == r.to_port && contains([80, 443], r.from_port)
      ]) &&
      aws_instance.api.iam_instance_profile == "roomaround-dev-api"
    )
    error_message = "웹과 세션 이외의 접근을 허용할 수 없습니다."
  }
}
