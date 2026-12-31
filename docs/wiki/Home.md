# 방방곳곳 인프라

[방방곳곳 API 서버](https://github.com/roomaround/roomaround-be/wiki)가 사용할 AWS 인프라를 Terraform으로 관리합니다. 처음 합류했다면 AWS 계정에 연결하기 전에 로컬 검증부터 실행하세요. 앱 루트는 환경별 S3 상태와 잠금 파일을 사용합니다. 개발 역할과 상태 버킷은 각각 별도 루트로 관리합니다. [초기화와 복구 절차](https://github.com/roomaround/roomaround-iac/blob/develop/docs/operations.md)와 [ADR 0003](https://github.com/roomaround/roomaround-iac/wiki/ADR-0003)을 확인하세요.

이 Wiki는 [개발 브랜치](https://github.com/roomaround/roomaround-iac/tree/develop) 기준입니다. 운영 반영 이력은 [릴리즈](https://github.com/roomaround/roomaround-iac/releases)에서 확인하세요.

## 1. AWS 자격 증명 없이 검증하기

`Terraform >= 1.14.0, < 2.0.0`을 준비합니다. 첫 초기화에는 공급자를 다운로드할 네트워크 연결이 필요합니다.

```sh
git clone https://github.com/roomaround/roomaround-iac.git
cd roomaround-iac
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
terraform test
terraform -chdir=bootstrap init -backend=false -input=false -lockfile=readonly
terraform -chdir=bootstrap validate
terraform -chdir=bootstrap test
terraform -chdir=access init -backend=false -input=false -lockfile=readonly
terraform -chdir=access validate
terraform -chdir=access test
python3 -B scripts/test_init_state.py
```

[모의 테스트](https://github.com/roomaround/roomaround-iac/blob/develop/tests/inputs.tftest.hcl)는 기본 서울 리전과 잘못된 계정 번호·환경 입력 거부를 확인합니다. 테스트 통과만으로 AWS 권한이나 리소스 생성 가능 여부는 알 수 없습니다.

## 2. 변경할 파일 찾기

| 작업 | 먼저 읽을 곳 |
| --- | --- |
| 개발 서버 기동과 복구 | [EC2 준비와 교체](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/7/design.md) |
| Caddy 한 대로 HTTPS를 종료한다 | [ADR 0006](https://github.com/roomaround/roomaround-iac/wiki/ADR-0006)와 [실행 절차](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/10/design.md) |
| 공급자 버전과 플랫폼 변경 | [버전 제약](https://github.com/roomaround/roomaround-iac/blob/develop/versions.tf)과 [Linux 체크섬 실패 사례](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/2026-12-12-provider-checksums.md) |
| 계정 제한, 공통 태그, 환경 입력 변경 | [AWS 공급자](https://github.com/roomaround/roomaround-iac/blob/develop/providers.tf)와 [변수 검증](https://github.com/roomaround/roomaround-iac/blob/develop/variables.tf) |
| 서버와 API 장애 신호를 따로 관측한다 | [ADR 0007](https://github.com/roomaround/roomaround-iac/wiki/ADR-0007)와 [실행 절차](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/11/design.md) |
| 운영 가용성·복구·비용 기준과 환경 분리 | [ADR 0008](https://github.com/roomaround/roomaround-iac/wiki/ADR-0008)과 [설계 기준](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/12/design.md) |
| 실제 AWS 리소스 추가 | [첫 리소스 도입 가이드](https://github.com/roomaround/roomaround-iac/blob/develop/docs/operations.md)와 [ADR 0001](https://github.com/roomaround/roomaround-iac/wiki/ADR-0001) |
| 앱과 Flyway의 설정을 버전 단위로 분리한다 | [ADR 0005](https://github.com/roomaround/roomaround-iac/wiki/ADR-0005)와 [실행 절차](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/9/design.md) |
| 개발 이미지와 배포 권한 | [ADR 0004](https://github.com/roomaround/roomaround-iac/wiki/ADR-0004)와 [권한 검증](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/8/design.md) |

## 3. 서울 개발 서버 준비

[ADR 0002](https://github.com/roomaround/roomaround-iac/wiki/ADR-0002)에서 개발 서버 사양, 접근 권한과 복구 기준을 확인하세요. 기존 Supabase를 유지하고 ARM64 t4g.micro 한 대에서 Caddy와 Spring Boot를 실행합니다. 2026-12-21 첫 배포에 성공했습니다. [개발 API](https://roomaround-dev.kro.kr)에서 HTTPS로 연결할 수 있습니다. [첫 배포 실행 기록](https://github.com/roomaround/roomaround-be/actions/runs/50652429360)을 참고하세요. [서울 요금과 1 GiB 검증](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/5/design.md)에 비용 가정과 로컬 측정 범위를 정리했습니다.

단일 서버 장애와 재기동 중에는 API가 중단됩니다. 메모리 부족이 재현되면 t4g.small을 검토합니다. 배포 실패 시 DB와 호환되는 이전 이미지로만 복구하세요. 공유 계정에서는 방방곳곳의 접근 역할과 상태를 분리합니다. 첫 유료 작업 전에 프로젝트 비용이 월 0달러를 초과할 때 담당자에게 이메일을 보내도록 준비하세요. [진행 기록](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/5/plan.md)에서 후속 검증 범위를 확인할 수 있습니다.

`environment` 값은 리소스 태그에 쓰입니다. 이 값만 바꿔서는 Terraform 상태가 분리되지 않습니다. 대상 계정, 리전, 환경별 상태 키와 적용 권한을 따로 확인하세요. 공개 PR에는 상태 파일이나 plan 원문을 첨부하지 않습니다.

## 4. 첫 변경 제출하기

[기여 가이드](https://github.com/roomaround/roomaround-iac/blob/develop/CONTRIBUTING.md)에서 작업 유형을 확인하고 이 저장소의 이슈 번호로 브랜치를 만듭니다. 예를 들어 이슈 #42의 새 기능은 `feat/iac-42`에서 작업합니다. 복잡한 변경은 [인수 조건](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/1/spec.md)부터 정하고, 여러 단계로 진행한다면 [계획 예시](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/1/plan.md)를 참고하세요.

[설계 결정과 작업 기록](https://github.com/roomaround/roomaround-iac/wiki/Records) · [작업 기록 작성법](https://github.com/roomaround/roomaround-iac/tree/develop/docs/tasks) · [CI 결과](https://github.com/roomaround/roomaround-iac/actions/workflows/verify.yml) · [이 페이지 수정](https://github.com/roomaround/roomaround-iac/blob/develop/docs/wiki/Home.md)
