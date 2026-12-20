# ADR 0003 · 앱과 상태 버킷의 수명을 분리한다

2026-12-20 · 개발 역할 적용, 버킷 검증 전 · [이슈 #6](https://github.com/roomaround/roomaround-iac/issues/6)

## 배경과 결정

앱을 다시 만들 때 상태 파일과 복구 이력까지 지워지면 Terraform이 기존 리소스를 추적하지 못한다. [별도 루트](https://github.com/roomaround/roomaround-iac/tree/develop/bootstrap)에서 환경별 버킷과 전용 역할의 상태 접근 정책을 관리한다. 버킷 생성 전에는 원격 상태가 없으므로 이 루트와 최초 개발 역할을 만드는 [access 루트](https://github.com/roomaround/roomaround-iac/tree/develop/access)의 상태를 각각 비공개 로컬 경로에 보관한다. 담당자 한 명이 변경을 직렬화하고 매번 암호화한 백업을 남긴다.

앱의 원격 상태는 환경별 버킷과 키, 역할, 초기화 경로를 분리한다. Terraform 기본 작업 공간만 사용한다. 같은 계정에서 다른 프로젝트의 접근을 막기 위해 버킷 정책이 데이터에 접근할 역할을 제한한다. 상태에는 SSE-S3를 적용하고 공개 접근과 평문 전송을 막는다. 잠금은 S3의 조건부 쓰기를 사용하는 Terraform 기본 잠금 파일로 처리한다. 버전 복구는 모든 쓰기를 중단한 뒤 별도 관리 역할로 수행한다.

## 개발 상태 역할의 예외

개발용 상태 관리 역할 두 개만 지정된 IAM 사용자 한 명에게 MFA 조건 없이 임시 세션을 허용한다. 기존 계정의 MFA 정책을 바꾸지 않는다. 원본 키가 노출되면 이 역할도 사용할 수 있다. 실행 역할에는 전용 버킷과 상태, 잠금 작업만 허용하는 권한 경계를 적용한다. 앱 리소스 권한을 추가하기 전 이 예외를 재검토한다. 운영, 배포 역할에는 이 예외를 적용하지 않는다.

## 대안과 대가

하나의 버킷에서 접두사로만 나누면 목록과 복구 권한의 범위까지 관리해야 한다. DynamoDB 잠금은 별도 테이블이 필요하고 [Terraform에서 지원 중단 예정](https://developer.hashicorp.com/terraform/language/backend/s3)이다. 버전 보존은 과거 상태와 잠금 이력까지 저장 비용을 발생시킨다. 복구 기간이 합의될 때까지 자동 만료를 두지 않는다.

로컬 상태는 다른 PC의 동시 쓰기를 차단하지 못한다. 부트스트랩 담당자가 늘어나거나 CI에서 변경하기 전에 독립된 관리용 상태 저장소를 재검토한다. 버킷 삭제 방지는 Terraform 설정이 남아 있을 때 적용되므로 별도 관리자 권한도 제한한다. [초기화와 복구 절차](https://github.com/roomaround/roomaround-iac/blob/develop/docs/operations.md)를 따른다.
