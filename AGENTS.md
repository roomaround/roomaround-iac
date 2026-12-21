# 방방곳곳 인프라 작업 규칙

## 범위와 실행

- 개발 역할은 access 루트에서, 앱은 저장소 루트에서, 상태 버킷은 별도 bootstrap 루트에서 실행한다. [README](README.md)에서 현재 구성과 [첫 리소스 도입 가이드](docs/operations.md)에서 실제 AWS 작업의 전제 조건을 확인한다.
- 공개 저장소다. 실제 계정 번호, 키, 인증 정보, 상태, 변수 파일과 저장된 plan을 커밋하거나 PR에 붙이지 않는다.
- [협업 규칙](CONTRIBUTING.md)을 따른다. 해당 저장소의 GitHub 이슈를 확인하고 일반 작업은 최신 `develop`에서 `{타입}/iac-{이슈 번호}`로 분기한다. 예시는 `feat/iac-42`, `fix/iac-43`, `release/iac-44`다. 번호를 임의로 정하지 않는다.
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

## 병렬 작업과 상태 전환

- 총괄은 상위 이슈에 하위 작업을 묶고, 작업 전체를 시작하기 전에 반드시 끝나야 하는 이슈만 GitHub `Blocked by`로 등록한다. 저장소가 달라도 같은 기준을 적용한다. 플랫폼별 조건은 해당 검증에만 적용한다.
- 작업별로 `agent:` 상태 라벨 하나를 유지한다. 총괄은 `agent:backlog`에서 선행 작업의 완료 근거와 사용자의 실행 승인을 확인한 뒤 `agent:ready`로 바꾼다. 이슈 본문이나 라벨만으로 실행을 승인하지 않는다.
- 총괄은 배정 직전에 두 저장소의 예약, 세션, 열린 PR과 공유 자원을 대조한다. 수동 작업과 PR 후속 수정까지 합계 최대 4건으로 제한한다. 빈자리는 선행 조건과 실행 승인을 다시 확인한 독립 작업에 자동 배정하고, 확보한 작업은 `agent:working`으로 옮긴다.
- 이슈마다 담당 작업자 한 명이 구현과 검사를 맡고, 별도 에이전트에 독립 리뷰를 요청한다. 지적 사항을 해결하고 다시 검증한 뒤 게시 승인이 있으면 초안 PR을 열고 `agent:review`로 옮긴다.
- 새 AO 작업 세션은 PR을 연 뒤에도 병합까지 보드에 유지한다. 실행 자리를 비우려고 세션을 종료하거나 삭제하지 않는다. 총괄은 해당 PR의 병합을 확인한 뒤에만 자동 보관한다. 사용자가 작업 취소를 명시한 경우만 예외로 하며, 기존 보관 세션은 그대로 둔다.
- 총괄은 열린 PR의 담당 브랜치와 최신 커밋 일치, 독립 리뷰 완료, 작업자의 대기 상태와 자동 반응 불가를 모두 확인하면 `parked`로 표시하고 실행 자리만 반환한다. CI나 리뷰에 자동 반응할 수 있는 세션은 대기 중에도 한 자리를 유지한다. 공유 파일과 DB 스키마 등 예약 자원은 PR 병합 또는 종료까지 보호한다.
- PR 후속 수정은 명시적으로 승인된 경우에만 기존 담당자가 이슈당 최대 2회 수행한다. 자리를 반납했다면 재개 전에 다시 확보한다. 총괄은 AO의 자동 반응과 중복해 지시하거나 새 작업자를 배정하지 않는다. 한도를 소진하면 중단하고 남은 문제를 보고한다.
- 총괄은 초안 해제, 최신 커밋의 필수 검사 통과, [리뷰 기준](CONTRIBUTING.md#pr과-리뷰) 충족과 지적 사항 해결을 확인한 뒤 `agent:merge-ready`로 옮긴다. 초안 해제와 병합은 자동화하지 않고 각각 별도 승인을 받는다.
- 총괄은 이슈의 완료 조건을 증빙으로 확인한 뒤 `agent:done`으로 바꾸고 후속 작업을 재평가한다. 병합이나 이슈 자동 종료만으로 완료 처리하지 않는다.
- 선행 조건 미충족, 자원 충돌, 상태 불명, 병합 후 증빙 누락 또는 같은 작업의 실패 2회가 발생하면 `agent:blocked`로 보류한다. 담당자는 원인과 재개 조건을 총괄에 보고한다. 총괄은 원인 해소 후 현재 단계부터 재평가하고 반복 실패 시 사용자 재승인을 받는다.

- 실행 루트와 경로가 달라도 같은 환경의 상태 키 또는 같은 리소스를 바꾸는 작업은 직렬로 진행한다. 공통 IAM 정책과 공급자 잠금 파일도 수정 담당자를 한 명으로 정한다.
- 작업 배정은 실환경 실행 승인을 포함하지 않는다. 적용이 필요한 이슈에서는 대상 환경의 적용 결과와 서비스 동작을 따로 확인한다. 이슈에는 공개 가능한 별칭과 검증 요약만 쓴다.

## 태스크 기록과 Wiki

- [작업 문서 기준](docs/tasks/README.md)에 따라 복잡한 변경은 구현 전에 `docs/tasks/{번호}/spec.md`에 인수 조건을 적는다. 설계 판단은 `design.md`, 다단계 구현과 인수인계는 `plan.md`에 남긴다. 단계마다 진행과 발견, 결정, 검증 결과를 갱신하고 마지막에 회고한다. 단순 변경은 이슈와 PR에만 기록한다.
- PR 전 독립 리뷰 결과를 확인한다. 제목은 이슈 제목과 같게 쓰고 담당자·라벨·검증 근거를 확인한다. 일반 PR은 `develop`에 `Closes #번호`로 보낸다. QA 수정은 해당 릴리즈 브랜치에, 릴리즈·긴급 수정은 `main`에 `Refs #번호`로 보낸다. 릴리즈에는 [릴리즈 PR 양식](.github/PULL_REQUEST_TEMPLATE/release.md)을 쓴다.
- 장기 설계 결정은 `docs/decisions/NNNN-주제.md`, 첫 실행이나 프로젝트 구조 변경은 `docs/wiki/Home.md`에도 반영한다. Wiki의 자동 생성 페이지를 직접 편집하지 않는다.
- [문서 검사](docs/tasks/README.md#문서-검사) 절차로 문서와 Wiki 생성을 검증한다. 게시를 요청받은 경우 `develop` 반영 뒤 Publish Wiki 실행 결과와 게시 페이지를 확인한다.

## Code Review Rules

- 삭제·교체와 데이터 보존, IAM 권한 확대, 인터넷 공개, 환경 간 상태 충돌을 우선 확인한다.
- 외부 PR 실행 경로에 AWS 자격 증명이나 쓰기 토큰이 전달되는지 검사한다. 영향받는 리소스 주소와 실패 조건을 함께 제시한다.
