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

## 태스크 기록과 Wiki

- 태스크를 시작할 때 [작업 기록 작성법](docs/tasks/README.md)에 따라 `docs/tasks/YYYY-MM-DD-주제.md`에 문제와 완료 조건을 적는다. 구현 중 판단과 실패 사례, 완료 시 검증 결과와 한계를 보완해 같은 변경에 포함한다.
- 장기 설계 결정은 `docs/decisions/NNNN-주제.md`, 첫 실행이나 프로젝트 구조 변경은 `docs/wiki/Home.md`에도 반영한다. Wiki의 자동 생성 페이지를 직접 편집하지 않는다.
- `python3 scripts/render_wiki.py "$(mktemp -d)"`로 생성을 검증한다. 게시를 요청받은 경우 `main` 반영 뒤 Publish Wiki 실행 결과와 게시 페이지를 확인한다.

## Code Review Rules

- 삭제·교체와 데이터 보존, IAM 권한 확대, 인터넷 공개, 환경 간 상태 충돌을 우선 확인한다.
- 외부 PR 실행 경로에 AWS 자격 증명이나 쓰기 토큰이 전달되는지 검사한다. 영향받는 리소스 주소와 실패 조건을 함께 제시한다.
