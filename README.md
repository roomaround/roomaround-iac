# 방방곳곳 인프라

[처음 합류했다면 Wiki부터 읽기](https://github.com/roomaround/roomaround-iac/wiki) · [설계 결정과 작업 이력](https://github.com/roomaround/roomaround-iac/wiki/Records) · [기여 가이드](CONTRIBUTING.md) · [작업 기록 작성법](docs/tasks/README.md)

[![Verify](https://github.com/roomaround/roomaround-iac/actions/workflows/verify.yml/badge.svg)](https://github.com/roomaround/roomaround-iac/actions/workflows/verify.yml)

[방방곳곳 API](https://github.com/roomaround/roomaround-be)의 AWS 인프라를 Terraform으로 관리합니다. 현재 구성은 공급자 버전, 대상 계정과 환경 입력, 공통 태그 및 테스트를 포함합니다. AWS 리소스, 원격 상태 저장소, 배포 워크플로는 아직 구성하지 않았습니다.

## AWS 접근 없이 검증하기

`Terraform >= 1.14.0, < 2.0.0`을 사용합니다. CI 버전은 1.14.1입니다. 첫 초기화에는 공급자를 다운로드할 네트워크 연결이 필요합니다.

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
terraform test
```

[테스트](tests/inputs.tftest.hcl)는 AWS 공급자를 모의 객체로 대체하고 기본 리전, 잘못된 계정 번호, 지원하지 않는 환경 이름을 확인합니다. 실제 계정 일치 여부나 IAM 권한은 검사하지 않습니다.

## 설정 위치

| 파일 | 관리 항목 |
| --- | --- |
| [versions.tf](versions.tf) | Terraform과 AWS 공급자의 허용 버전 |
| [.terraform.lock.hcl](.terraform.lock.hcl) | 선택된 공급자 버전과 체크섬 |
| [variables.tf](variables.tf) | 계정 번호와 환경은 필수 입력이며 기본 리전은 서울입니다. |
| [providers.tf](providers.tf) | 대상 계정 제한과 프로젝트, 환경, 관리 도구 태그 |

## 실제 인프라를 추가하기 전에

환경 변수 하나로는 Terraform 상태가 분리되지 않습니다. [첫 리소스 도입 가이드](docs/operations.md)에서 상태 저장소, 계정, 권한을 먼저 확인합니다. 작업 규칙은 [AGENTS.md](AGENTS.md), 현재 구성의 근거는 [ADR 0001](docs/decisions/0001-validation.md)에 있습니다.
