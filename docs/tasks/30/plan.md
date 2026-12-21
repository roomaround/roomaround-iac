# 개발 CloudWatch와 SNS 운영 경보 적용 준비

상태: 완료 · 갱신: 2026-12-21

## 완료 조건
[명세](spec.md)의 로컬 인수 조건과 [실제 실행 전 확인 절차](design.md)를 갖춘다.

## 진행 상황
- [x] 시작 브랜치, 커밋, 저장소와 승인 범위를 확인했다. 기존 관측 모듈·수집기·서버 역할을 확인했다.
- [x] 전용 SNS 주제와 정책, 한시 관측 역할, 호스트 신호 권한을 구현하고 모의 테스트를 추가했다.
- [x] 서울 가격과 권한 근거, 실제 적용 대상 목록과 승인 후 단계별 검증 절차를 정리했다.
- [x] 격리된 검증을 수행하고 결과를 기록했다.

## 발견과 결정

- #11의 주제는 이미 존재하는 외부 리소스를 전제로 했다. 총괄이 확인한 현재 경보, 로그 그룹과 전용 주제는 모두 0개다. 주제와 정책을 기존 모듈에 넣고 기존 경보와 연결했다. 주제에 구독은 지정하지 않는다.
- 총괄 검토에서 한시 관측 적용 역할의 `iam:PutRolePolicy`가 대상 역할만 제한할 수 있고 인라인 정책의 내용은 제한할 수 없음을 지적했다. 아직 앱 상태에 없는 `publish-dev-signals`를 access의 계정 관리자 관리 대상으로 옮겼다. 관측 실행 역할에는 IAM 권한을 추가하지 않고 호스트의 신호 쓰기는 독립된 입력으로 유지한다.
- 조회와 적용 역할은 기존 서버 조회 문장을 재사용하고 관측 기한을 따로 사용한다. 기존 서버의 생성 권한과 상태 역할은 그대로 둔다. AWS 권한으로 강제할 수 있는 범위 및 계획에서 별도로 확인할 속성을 [설계](design.md)에 정리했다.

## 검증 결과와 한계

- `terraform fmt -check -recursive`, `git diff --check` 통과.
- 앱, bootstrap, access 모두 AWS 자격 증명 없이 분리한 `TF_DATA_DIR`에서 `terraform init -backend=false -input=false -lockfile=readonly` 및 `terraform validate` 통과. 모의 공급자 `terraform test`는 각각 26, 5, 16건 통과. 초기 앱 모의 테스트의 미설정 알림 액션 값이 null인 경우를 검사에 반영해 재검증했다.
- `python3 -B scripts/test_signals.py` 5건 통과. 서울 CLI 명령, 지표 값, 단일 로그 목적지 및 전송 실패 검사. `python3 -B scripts/test_init_state.py` 10건, `python3 -B scripts/test_runtime.py` 9건 통과.
- 고정된 Markdown 파서 환경의 `scripts/test_check_docs.py` 6건 및 `scripts/check_docs.py` 문서·Wiki 생성 검사 통과.
- macOS 로컬 환경에는 `systemd-analyze`가 없어 Linux 유닛 검증은 수행하지 않았다. 서비스·타이머 소스를 확인했으며 변경하지 않았다. 실제 AWS API, 백엔드 초기화, plan, apply, IAM 변경, SSM 명령, 수신 구독, 메시지 발행과 실제 경보 전이는 실행하지 않았다. 독립 리뷰 및 PR은 총괄 작업 범위다.

## 회고

역할의 기한과 실행 중인 호스트에 필요한 장기 권한의 수명은 다르다. 호스트 권한은 계정 관리자만 다루고 승인된 인스턴스에 한정한다. 실제 적용 전 이름 충돌과 대상 리소스 목록을 재확인하고, 수신 승인 후 ALARM 및 OK가 같은 주제에서 전달되는지 검증한다.
