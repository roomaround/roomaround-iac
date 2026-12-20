# 방방곳곳 인프라 작업 규칙

## 범위와 실행

- 개발 역할은 access 루트에서, 앱은 저장소 루트에서, 상태 버킷은 별도 bootstrap 루트에서 실행한다. [README](README.md)에서 현재 구성과 [첫 리소스 도입 가이드](docs/operations.md)에서 실제 AWS 작업의 전제 조건을 확인한다.
- 공개 저장소다. 실제 계정 번호, 키, 인증 정보, 상태, 변수 파일과 저장된 plan을 커밋하거나 PR에 붙이지 않는다.
- [협업 규칙](CONTRIBUTING.md)을 따른다. 해당 저장소의 GitHub 이슈를 확인하고 일반 작업은 최신 `develop`에서 `{타입}/{이슈 번호}`로 분기한다. 예시는 `feat/42`, `fix/43`, `release/44`다. 번호를 임의로 정하지 않는다.
- 변경 후 아래 검사를 실행한다. 테스트를 추가할 때는 실제 공급자 호출 없이 실행되는지 확인한다.

```sh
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

## 실제 변경

- 공급자 변경 시 제약 조건과 잠금 파일을 함께 검토한다. 검증 실패를 우회하려고 잠금 파일을 삭제하지 않는다.
- 실제 plan은 대상 계정, 환경, 리전과 상태 키를 확인한 뒤 실행한다. 요청된 범위에서만 apply, destroy, 상태 변경을 수행한다.
- 결과를 보고할 때 모의 테스트, 실제 plan, 적용, 서비스 동작을 구분한다.

## 태스크 기록과 Wiki

- [작업 문서 기준](docs/tasks/README.md)에 따라 복잡한 변경은 구현 전에 `docs/tasks/{번호}/spec.md`에 인수 조건을 적는다. 설계 판단은 `design.md`, 다단계 구현과 인수인계는 `plan.md`에 남긴다. 단계마다 진행과 발견, 결정, 검증 결과를 갱신하고 마지막에 회고한다. 단순 변경은 이슈와 PR에만 기록한다.
- PR 전 독립 리뷰 결과를 확인한다. 제목은 이슈 제목과 같게 쓰고 담당자·라벨·검증 근거를 확인한다. 일반 PR은 `develop`에 `Closes #번호`로 보낸다. QA 수정은 해당 릴리즈 브랜치에, 릴리즈·긴급 수정은 `main`에 `Refs #번호`로 보낸다. 릴리즈에는 [릴리즈 PR 양식](.github/PULL_REQUEST_TEMPLATE/release.md)을 쓴다.
- 장기 설계 결정은 `docs/decisions/NNNN-주제.md`, 첫 실행이나 프로젝트 구조 변경은 `docs/wiki/Home.md`에도 반영한다. Wiki의 자동 생성 페이지를 직접 편집하지 않는다.
- [문서 검사](docs/tasks/README.md#문서-검사) 절차로 문서와 Wiki 생성을 검증한다. 게시를 요청받은 경우 `develop` 반영 뒤 Publish Wiki 실행 결과와 게시 페이지를 확인한다.

## Code Review Rules

- 삭제·교체와 데이터 보존, IAM 권한 확대, 인터넷 공개, 환경 간 상태 충돌을 우선 확인한다.
- 외부 PR 실행 경로에 AWS 자격 증명이나 쓰기 토큰이 전달되는지 검사한다. 영향받는 리소스 주소와 실패 조건을 함께 제시한다.
