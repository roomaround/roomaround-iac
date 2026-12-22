# 첫 리소스 도입 가이드

공개 CI에서는 세 루트를 백엔드 없이 검증한다. 아래는 별도 승인을 받은 담당자가 로컬에서 수행하는 절차다. [설계 근거](decisions/0003-state-storage.md)와 [진행 기록](tasks/6/plan.md)을 먼저 확인한다.

## 상태 저장소

| 구분 | 버킷 관리 | 앱 인프라 |
| --- | --- | --- |
| 실행 경로 | `bootstrap/` | 저장소 루트 |
| 임시 역할 이름 | `roomaround-{환경}-bootstrap` | `roomaround-{환경}-terraform` |
| 상태 위치 | 환경별 관리 디렉터리의 `terraform.tfstate` | `roomaround-{환경}-tfstate-{구분자}`의 `{환경}/terraform.tfstate` |
| 초기화 경로 | `{환경}/bootstrap/data` | `{환경}/app/data` |

### 준비

1. dev만 먼저 준비한다. prod는 별도 승인과 별도 역할이 필요하다. 첫 과금 전에 비용 할당 태그 활성화와 반영, 프로젝트별 첫 비용 메일 설정을 확인한다. 저장 용량, 잠금과 과거 버전, 요청 수에 따라 [S3 요금](https://aws.amazon.com/s3/pricing/)이 발생한다.
2. 아래 절차로 계정 관리자가 만든 전용 역할을 사용한다. 역할 신뢰 범위는 승인된 작업자로 제한한다. 관리 역할에는 해당 버킷 설정과 지정 앱 역할의 상태 정책 관리 권한만 부여한다. 앱 역할에 다른 S3 포괄 권한이나 역할 관리 권한이 없는지 확인한다. 특히 관리 역할의 정책 편집 권한은 앱 역할의 권한 경계로 제한한다. 기존 서비스 역할과 공유하지 않는다.
3. 기존 상태, 저장소 밖의 백업과 다른 작업자의 실행 여부를 확인한다. 이전이 필요하면 양쪽 소유자와 원본의 버전·계보를 확인하고 별도 이전 계획을 승인받는다. 초기화 실패를 우회하려고 상태나 캐시를 삭제하지 않는다.
4. 전용 셸에서 AWS CLI v2와 Python 3.11 이상을 사용한다. 외부에서 `AWS_PROFILE`, `TF_VAR_aws_account_id`, `TF_VAR_bucket_suffix`를 설정한다. 구분자는 최초에 임의로 정한 소문자·숫자 12~24자를 계속 사용한다. 계정 번호나 인증 정보는 파일에 적지 않는다. 프로필에는 임시 역할을 설정하고 다른 자격 증명과 사용자 지정 엔드포인트는 제거한다.

### 개발 역할 최초 준비

계정 관리자가 승인된 dev 계정에서만 한 번 실행한다. 해당 역할이나 정책, 로컬 상태가 이미 있으면 소유자와 백업부터 대조한다. 대상 IAM 사용자 ARN을 셸의 `TF_VAR_operator_arn`으로 지정한다. 프로필은 계정 관리용으로 선택하고 리전과 계정을 재확인한다.

```sh
umask 077
export AWS_REGION=ap-northeast-2 TF_WORKSPACE=default TF_VAR_environment=dev
base="$HOME/.local/state/roomaround/dev/access"
mkdir -p "$base"
export TF_DATA_DIR="$base/data"
terraform -chdir=access init -input=false -lockfile=readonly -backend-config="path=$base/terraform.tfstate"
terraform -chdir=access plan -input=false -var=bootstrap_setup=true -out="$base/roles.tfplan"
```

역할 두 개와 실행 역할의 권한 경계, 관리 역할의 인라인 정책만 생성하는지 검토한다. 승인 후 같은 셸에서 저장한 plan을 적용하고 상태를 별도로 암호화해 백업한다. 사용자 권한을 변경하지 않는다. 역할을 사용하는 두 프로필은 각각 해당 역할과 승인된 원본 프로필을 지정한다. 개발 상태 역할에만 MFA 조건을 생략한다. 비용 태그 활성 상태와 승인 범위를 확인한 뒤 새 셸에서 버킷 관리 프로필로 전환한다. 청구 데이터 반영은 별도로 확인한다.

### 첫 초기화

```sh
umask 077
export AWS_REGION=ap-northeast-2 TF_WORKSPACE=default TF_VAR_environment=dev
base="$HOME/.local/state/roomaround/$TF_VAR_environment"
export TF_DATA_DIR="$base/bootstrap/data"
python3 -B scripts/init_state.py bootstrap new
```

- 부트스트랩에서는 기존 상태·버킷·인라인 정책이 없는지 확인한다. 사전 조회에 필요한 HeadBucket과 GetRolePolicy가 거부되면 진행하지 않는다. `terraform -chdir=bootstrap plan`에서 전용 버킷과 보호 설정, 해당 역할의 인라인 정책만 확인한다. 검토할 plan은 비공개 경로에 저장하고 승인 후 적용한다. 생성과 변경 직후 로컬 상태를 암호화해 별도 보관한다.
- 최초 구성 직후 **앱 초기화 전에** 계정 관리자만 최초 준비에 쓴 access 경로와 프로필로 돌아가 `bootstrap_setup=false` 기본값으로 새 plan을 만든다. `aws_iam_role_policy.manage_state` 하나의 변경만 허용한다. 승인된 plan으로 관리 역할의 버킷 생성, 태그와 설정 편집, 역할 정책 쓰기 권한을 회수한다. 상태 파일을 다시 백업한다. 오류로 중단되면 관리 역할의 잔여 권한을 확인하고 앱 쓰기를 금지한다.
- 회수 후 관리 역할과 앱 역할 양쪽의 실제 인라인 정책, 연결 정책과 앱 권한 경계를 승인본과 대조한다. 버킷 정책 전체가 승인된 두 Deny 문장과 동일한지 확인한다. 별도 Allow, 누락되거나 달라진 제한, 다른 권한 부여가 있으면 앱 쓰기를 중단한다. 버전 관리와 버킷 정책 변경, 역할 정책 편집 권한이 없어야 한다. 조회 외에는 [CopyObject](https://docs.aws.amazon.com/AmazonS3/latest/API/API_CopyObject.html)로 동일한 상태 키의 버전을 복사할 때만 쓰기를 허용한다. IAM 전파와 권한 축소를 확인하고 별도 승인이 없는 한 초기 권한을 다시 열지 않는다.
- 버전 관리 활성화 후 [AWS 권장 시간인 15분](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)을 기다린다. 관리 역할로 퍼블릭 차단 네 항목, 소유자 강제, AES256, TLS 정책과 버전 관리를 확인한다.
- 앱 전용 프로필로 바꾼 뒤 아래 명령을 사용한다. S3 백엔드의 계정 허용 목록과 버킷 소유자, 서울 리전, 버전 관리, 기존 키와 잠금 이력을 확인한다. 초기화 과정에서도 상태가 쓰일 수 있다.

```sh
export TF_DATA_DIR="$base/app/data"
python3 -B scripts/init_state.py app new
```

각 루트에 첫 상태가 기록된 후에는 같은 경로·역할에서 `new` 대신 `existing`을 사용한다. `TF_DATA_DIR`과 프로필을 그대로 유지하고 해당 루트의 plan을 검토한다. `-var`, `-var-file`로 대상 환경을 바꾸지 않는다. 다른 환경이나 루트로 전환할 때는 전용 셸을 새로 열어 처음부터 확인한다. 검증용 셸은 실제 프로필과 초기화 경로를 공유하지 않는다.

## 잠금과 버전 복구

- 앱 역할의 쓰기 대상은 상태와 같은 경로의 `.tflock` 두 객체뿐이다. 잠금 파일만 삭제할 수 있다. 같은 키를 쓰는 두 요청은 직렬화한다. 잠금 오류가 발생하면 소유자와 실행 상태부터 확인한다. `-lock=false`로 우회하지 않는다. 작업 종료와 소유자 확인 전에는 잠금을 강제로 해제하지 않는다.
- 최초 실행이 중단돼 잠금 이력만 남아도 `new`로 우회하지 않는다. 상태와 잠금 키 각각의 모든 버전과 삭제 마커, 실행 중인 작업과 로컬 백업을 확인한다. 상태 이력이나 활성 잠금이 하나라도 있으면 기존 상태 복구 절차를 따른다. 잠금 이력만 있고 활성 잠금과 기존 리소스, 로컬 상태가 모두 없음을 담당자가 확인한 경우에만 별도 복구 승인을 받는다. 이력을 삭제하지 않고 동일한 계정 제한, 버킷과 키, 앱 역할로 격리된 새 작업 디렉터리에서 빈 상태를 초기화해 검증하고 원래 경로에서 `app existing`을 실행한다.
- 실제 점검은 첫 앱 리소스 도입 전, 승인된 격리 대상에서 진행한다. Terraform 내장 `terraform_data`와 합성 출력만 사용한다. 첫 쓰기가 잠금을 유지하는 동안 두 번째 `plan -lock-timeout=0s`가 잠금 오류로 실패하고 해제 뒤 재시도가 성공하는지 확인한다. 운영에 시험 데이터를 쓰지 않는다.
- 복구할 때 배포와 모든 쓰기를 중지한다. 버킷과 키, 실제 리소스, 계보(lineage)와 일련번호(serial), 최신 버전과 복구 대상 버전을 비교한다. 실패 당시의 `errored.tfstate`가 더 최신이면 이전 버전 복사를 중단하고 해당 상태로 복구할지 먼저 검토한다. 대조를 마친 로컬 상태와 백업은 저장소 밖의 암호화된 비공개 경로로 옮겨 보존한다. 이전 버전의 내용 조회와 복구는 승인된 관리 역할에서만 수행한다.
- 활성 잠금이 없고 쓰기가 계속 차단된 상태임을 확인한 뒤 [이전 버전을 동일 키의 새 버전으로 복사](https://docs.aws.amazon.com/AmazonS3/latest/userguide/RestoringPreviousVersions.html)한다. 현재 버전과 잠금은 삭제하지 않는다. 복원본의 내용과 보존된 직전 버전을 확인하고 기존 plan을 폐기한다. `app existing`으로 재초기화한 뒤 새 plan에서 유실된 리소스와 의도하지 않은 교체가 없는지 확인한다. 상태 복원 자체로 AWS 리소스가 복구되지는 않는다.
- 부트스트랩 로컬 상태를 잃었다면 담당자가 별도 백업을 복원한다. 백업이 없다면 실물과 관리 주체를 대조하고 import 계획을 별도 검토한다. 기존 버킷에 `new`를 재실행하지 않는다.

## 변경 전후 확인

| 시점 | 확인할 사항 |
| --- | --- |
| plan 전 | AWS 호출 주체, 공급자의 허용 계정, 리전, 환경과 백엔드 키가 의도한 대상과 일치하는지 확인한다. |
| plan 검토 | 생성·변경·교체·삭제할 리소스 주소와 예상 비용, 중단 가능성, 복구 수단을 기록한다. |
| 적용 | 승인된 대상과 범위에서 검토한 plan을 사용한다. 코드나 상태가 바뀌면 plan을 다시 확인한다. |
| 적용 후 | 실제 리소스 상태와 영향을 받는 서비스의 동작을 확인한다. 데이터 손실 위험이 있으면 코드 되돌리기만으로 복구된다고 가정하지 않는다. |

AWS 공급자와 S3 백엔드에 각각 계정 허용 목록을 지정한다. 버킷 소유자는 예상 계정 번호와 별도로 대조한다. 저장된 plan과 상태에는 민감한 값이 포함될 수 있으므로 공개 CI 아티팩트로 올리지 않는다.

## 공급자 갱신

버전 변경이 목적일 때만 `terraform init -backend=false -upgrade`를 실행한다. 공급자가 바뀌면 해당 루트에서 아래 명령으로 CI와 로컬 환경의 서명된 배포본을 확인하고 플랫폼별 체크섬을 기록한다. Linux 체크섬을 빠뜨리면 macOS에서 성공한 구성이 읽기 전용 잠금 파일을 사용하는 CI에서 실패할 수 있다.

```sh
terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64
```

잠금 파일의 공급자와 버전 차이를 확인하고 [검증 명령](../README.md)을 다시 실행한다.

[HashiCorp 스타일 가이드](https://developer.hashicorp.com/terraform/language/style), [S3 백엔드 설정](https://developer.hashicorp.com/terraform/language/backend/s3), [잠금 파일 관리](https://developer.hashicorp.com/terraform/language/files/dependency-lock)를 참고한다.

## 서울 개발 서버 최초 구성

상태 역할은 S3에만 사용한다. 앱 공급자의 별도 실행 역할과 최초 네트워크 구성 순서는 [서버 접근 절차](tasks/21/design.md)를 따른다.

## 반복 개발 배포 문서 변경

[백엔드 이슈 #100](https://github.com/roomaround/roomaround-be/issues/100)의 서버 배포는 기존 이미지와 SSM 실행 문서 계약을 사용한다. 초기 서버 구축용 server-plan/apply와 최대 4시간의 작업 창은 기존 절차대로 유지한다.

계정 관리자가 access 루트에 기존 입력을 유지하면서 `delivery_access`를 추가한다. 현재 dev 상태 및 실제 인스턴스의 태그, 인스턴스 프로필, AMI, VPC, 루트 볼륨을 대조한 네 ID를 사용한다. 최초 계획에서는 delivery plan/apply 역할, 두 권한 상한 정책 및 두 연결만 생성해야 한다. 다른 기존 역할, 인스턴스, 정책 및 상태가 바뀌면 적용하지 않는다. 원래 상태와 승인된 입력은 비공개 경로에 보존한다.

- `roomaround-dev-delivery-plan`은 앱 루트 전체 refresh에 필요한 EC2 Describe 조회, 지정 IAM 배포 역할과 GitHub OIDC 설정 조회, 기존 ECR 저장소와 SSM release 문서 조회만 수행한다. EC2가 리소스 수준 제한을 지원하는 속성 조회는 확인된 개별 ARN으로 제한하고, 목록 조회는 서울 리전으로 제한한다. IAM은 전역 서비스이므로 개별 계정의 ARN을 사용한다. 현재 OIDC URL 조회에 필요한 공급자 목록 조회만 계정 전체 범위다.
- `roomaround-dev-delivery-apply`는 같은 읽기 권한과 `roomaround-dev-release` 문서의 UpdateDocument 및 UpdateDocumentDefaultVersion만 허용한다. 문서의 생성·삭제·외부 공유, 태그 편집, SendCommand, IAM 변경, 비밀 조회, ECR 게시, EC2 변경은 허용하지 않는다. 두 역할은 각각 읽기 또는 읽기와 문서 갱신 정책을 권한 상한과 부여 정책으로 함께 사용한다.
- 지정된 기존 IAM 사용자 ARN만 수임한다. 역할의 최대 세션은 AWS의 최소 설정값인 1시간이고 반복 작업의 AWS 프로필은 `duration_seconds = 900`으로 요청한다. 키와 세션 토큰을 저장소에 남기지 않는다. 기존 S3 상태 역할을 백엔드에 유지하고 공급자의 `roomaround-dev-server` 프로필만 plan/apply에 맞는 정확한 delivery 역할로 매핑한다. 시작 전 STS 계정·역할, 서울 및 dev 상태 키를 확인한다.
- IAM의 UpdateDocument 권한은 문서 내용 중 timeout 같은 개별 필드를 제한하지 못한다. 명령 내용이 변경된 문서는 배포 역할을 통해 호스트 실행에 영향을 줄 수 있다. 적용 권한 사용 전 승인된 커밋, 저장한 전체 plan의 대상·스키마·권한·변경 속성을 재확인한다. #100에서는 release 문서의 timeout 외 변경을 허용하지 않는다. 문서 갱신 직후 기본/최신 버전과 내용, 공유 대상, 실제 상태 일치를 다시 확인한다. 다른 변경을 적용할 때에는 별도 범위 검토를 거친다.
- 이 역할로 호스트 관리 세션을 열 수 없다. 최초 실행기 교체는 승인된 최대 4시간의 별도 유지보수 접근으로 수행한다. 대상 개발 인스턴스와 지정 Session 문서만 허용하고 필요한 고정 실행 범위를 확인하며 작업 후 자체 세션 종료와 임시 수임 권한 회수를 검증한다.

계정 관리자만 access 루트의 역할 및 정책을 변경한다. 역할이 필요하지 않게 되면 승인된 입력에서 delivery_access를 제거하는 새 계획을 검토하며 기존 server_access나 상태 역할의 권한은 유지한다.
