mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:sts::000000000000:assumed-role/roomaround-dev-terraform/test" }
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
}

run "disabled" {
  command = plan
  assert {
    condition     = length(module.dev_delivery) == 0
    error_message = "기본 상태에서 배포 권한을 만들 수 없습니다."
  }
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
    environment  = "prod"
    dev_delivery = { owner_id = "1", repository_id = "2", instance_id = "i-00000000000000000" }
  }
  expect_failures = [var.dev_delivery]
}

run "reject_unbounded_subject" {
  command = plan
  variables {
    dev_delivery = { owner_id = "1", repository_id = "*", instance_id = "i-00000000000000000" }
  }
  expect_failures = [var.dev_delivery]
}

run "roles" {
  module {
    source = "./modules/dev-delivery"
  }
  variables {
    owner_id      = "1"
    repository_id = "2"
    instance_id   = "i-00000000000000000"
  }
  assert {
    condition = alltrue([for name, role in aws_iam_role.actions :
      jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals == {
        "token.actions.githubusercontent.com:aud"              = "sts.amazonaws.com"
        "token.actions.githubusercontent.com:sub"              = "repo:roomaround@1/roomaround-be@2:ref:refs/heads/develop"
        "token.actions.githubusercontent.com:ref"              = "refs/heads/develop"
        "token.actions.githubusercontent.com:repository_id"    = "2"
        "token.actions.githubusercontent.com:job_workflow_ref" = "roomaround/roomaround-be/.github/workflows/${name}-dev.yml@refs/heads/develop"
      }
    ])
    error_message = "지정 저장소, develop, 수신자와 역할별 워크플로가 모두 일치해야 합니다."
  }
  assert {
    condition = (
      aws_ecr_repository.api.image_tag_mutability == "IMMUTABLE" && !aws_ecr_repository.api.force_delete &&
      one(jsondecode(aws_ecr_lifecycle_policy.api.policy).rules).selection.tagStatus == "untagged" &&
      aws_iam_role_policy.pull[0].role == "roomaround-dev-api" &&
      alltrue([for p in [aws_iam_role_policy.pull[0], aws_iam_role_policy.publish] :
        jsondecode(p.policy).Statement[1].Resource == aws_ecr_repository.api.arn &&
        jsondecode(p.policy).Statement[0].Action == ["ecr:GetAuthorizationToken"]
      ]) &&
      !contains(jsondecode(aws_iam_role_policy.pull[0].policy).Statement[1].Action, "ecr:PutImage") &&
      contains(jsondecode(aws_iam_role_policy.publish.policy).Statement[1].Action, "ecr:PutImage")
    )
    error_message = "태그 보존과 저장소별 읽기와 쓰기 범위를 확인하세요."
  }
  assert {
    condition = (
      alltrue([for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement : s.Action == "ssm:SendCommand"]) &&
      jsondecode(aws_iam_role_policy.deploy[0].policy).Statement[0].Resource == aws_ssm_document.release.arn &&
      jsondecode(aws_iam_role_policy.deploy[0].policy).Statement[1].Resource == data.aws_instance.api[0].arn &&
      jsondecode(aws_iam_role_policy.deploy[0].policy).Statement[1].Condition.StringEquals["ssm:resourceTag/Project"] == "roomaround" &&
      jsondecode(aws_ssm_document.release.content).parameters.ImageDigest.allowedPattern == "^sha256:[0-9a-f]{64}$" &&
      jsondecode(aws_ssm_document.release.content).parameters.ImageDigest.interpolationType == "ENV_VAR" &&
      one(jsondecode(aws_ssm_document.release.content).mainSteps).inputs.timeoutSeconds == "840" &&
      one(jsondecode(aws_ssm_document.release.content).mainSteps).inputs.runCommand == [
        "set -eu",
        "exec /usr/local/sbin/roomaround-deploy \"$SSM_ImageDigest\""
      ]
    )
    error_message = "배포 대상은 지정 문서와 개발 인스턴스 하나뿐입니다."
  }
}

run "runtime_credentials" {
  module {
    source = "./modules/dev-delivery"
  }
  variables {
    owner_id           = "1"
    repository_id      = "2"
    instance_id        = "i-00000000000000000"
    runtime_account_id = "000000000000"
  }
  assert {
    condition = (
      length(aws_iam_role_policy.runtime) == 2 &&
      alltrue([for scope, grant in aws_iam_role_policy.runtime :
        grant.role == "roomaround-dev-${scope}" &&
        one(jsondecode(grant.policy).Statement) == merge({
          Effect   = "Allow"
          Action   = "ssm:GetParameter"
          Resource = "arn:aws:ssm:ap-northeast-2:000000000000:parameter/roomaround/dev/${scope}/config"
          }, scope == "api" ? {
          Condition = { ArnEquals = {
            "ec2:SourceInstanceArn" = "arn:aws:ec2:ap-northeast-2:000000000000:instance/i-00000000000000000"
          } }
        } : {})
      ]) &&
      jsondecode(aws_iam_role.actions["migrate"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:job_workflow_ref"] == "roomaround/roomaround-be/.github/workflows/migrate-dev.yml@refs/heads/develop"
    )
    error_message = "앱과 이행의 조회 범위와 워크플로가 섞였습니다."
  }
}

run "reject_wrong_audience" {
  command = plan
  module {
    source = "./modules/dev-delivery"
  }
  variables {
    owner_id      = "1"
    repository_id = "2"
    instance_id   = "i-00000000000000000"
  }
  override_data {
    target = data.aws_iam_openid_connect_provider.github
    values = { client_id_list = ["untrusted.example"] }
  }
  expect_failures = [data.aws_iam_openid_connect_provider.github]
}

run "detach_host_before_replacement" {
  command = plan
  module {
    source = "./modules/dev-delivery"
  }
  variables {
    owner_id      = "1"
    repository_id = "2"
    instance_id   = null
  }
  assert {
    condition = (
      length(data.aws_instance.api) == 0 &&
      length(aws_iam_role_policy.deploy) == 0 &&
      length(aws_iam_role_policy.pull) == 0 &&
      length(aws_iam_role_policy.runtime) == 0 && !contains(keys(aws_iam_role.actions), "migrate") &&
      aws_ecr_repository.api.name == "roomaround-dev-api"
    )
    error_message = "유실된 서버를 조회하지 않고 배포를 중지하고 저장소를 유지해야 합니다."
  }
}
