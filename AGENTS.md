# 방방곳곳 인프라 작업 규칙

## 범위와 실행

- 저장소 루트가 Terraform 실행 위치다. [README](README.md)에서 현재 구성과 [첫 리소스 도입 가이드](docs/operations.md)에서 실제 AWS 작업의 전제 조건을 확인한다.
- 공개 저장소다. 실제 계정 번호, 키, 인증 정보, 상태, 변수 파일과 저장된 plan을 커밋하거나 PR에 붙이지 않는다.
- 브랜치는 `feat/<작업명>` 등을 사용하고 `main`을 대상으로 한다. 커밋은 `chore: AWS 공급자 버전 갱신`처럼 목적별로 나눈다.
- 변경 후 아래 검사를 실행한다. 테스트를 추가할 때는 실제 공급자 호출 없이 실행되는지 확인한다.

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
terraform test
```

## 실제 변경

- 공급자 변경 시 제약 조건과 잠금 파일을 함께 검토한다. 검증 실패를 우회하려고 잠금 파일을 삭제하지 않는다.
- 실제 plan은 대상 계정, 환경, 리전과 상태 키를 확인한 뒤 실행한다. 요청된 범위에서만 apply, destroy, 상태 변경을 수행한다.
- 결과를 보고할 때 모의 테스트, 실제 plan, 적용, 서비스 동작을 구분한다.

## Code Review Rules

- 삭제·교체와 데이터 보존, IAM 권한 확대, 인터넷 공개, 환경 간 상태 충돌을 우선 확인한다.
- 외부 PR 실행 경로에 AWS 자격 증명이나 쓰기 토큰이 전달되는지 검사한다. 영향받는 리소스 주소와 실패 조건을 함께 제시한다.
