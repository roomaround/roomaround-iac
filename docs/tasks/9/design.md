# 앱과 Flyway의 설정을 버전 단위로 분리한다

[명세](spec.md) · [계획](plan.md) · [ADR 0005](https://github.com/roomaround/roomaround-iac/wiki/ADR-0005)

## 설정과 권한

#6 상태 검증 뒤 #7 서버와 #8 배포 권한을 준비한다. 별도 승인 후 dev_delivery.runtime_access를 true로 설정한다. instance_id가 없으면 이행 역할과 두 읽기 정책을 제거한다. API 호스트는 /roomaround/dev/api/config만 읽고 develop의 migrate-dev.yml 재사용 작업만 /roomaround/dev/migrate/config를 읽는다. [배포 신뢰 조건](../8/design.md)을 그대로 적용한다. 이행 작업은 임시 실행기에서만 실행한다. 앱에 AWS 키와 메타데이터 접근을 제공하지 않는다. 서버 교체 시 기존 호스트의 역할 접근을 종료하고 기존 세션이 설정을 읽을 수 없음을 확인한다. 새 호스트는 새 인스턴스에 발급된 세션으로만 조회하며, 마지막 정상 버전과 Apple 키를 비공개 기록에서 대조한 후 시작한다.

담당자가 보안 입력으로 서울에 두 표준 SecureString을 등록한다. 값은 이슈, 명령 인자, CI와 Terraform에 넣지 않는다. 두 JSON 모두 host, username, password만 공통으로 가진다. 서울 Supabase 세션 풀러의 5432 포트와 postgres DB를 사용한다. 승인된 서로 다른 전체 사용자 이름과 프로젝트를 외부 설정에서 대조한다. 앱의 DDL 거부와 이행 계정의 실제 권한, 전용 CA로 서버 인증서와 호스트 이름을 검증한다. 앱과 이행 실행기에 프로젝트 대시보드에서 검증한 공개 CA 인증서만 /opt/roomaround/db-ca.crt로 설치한다. 관리자 소유로 두고 컨테이너의 비특권 사용자가 읽을 수 있게 한다. 두 연결은 roomaround 스키마만 지정한다.

앱 JSON에만 auth를 추가한다. [인증 설정](https://github.com/roomaround/roomaround-be/blob/develop/docs/api/auth.md)의 clients, terms-version, privacy-version과 선택 사항인 google-presenters, Apple 사용 시 apple.team-id, apple.key-id, apple.private-key(PEM 헤더·줄바꿈 없는 단일 행 Base64 PKCS#8 DER), apple.key(Base64 32바이트)를 중첩 객체로 지정한다. 줄바꿈, Spring 치환식과 앞뒤 공백은 금지한다. Apple 저장 키는 기존 토큰을 복호화해야 하므로 일반 비밀번호처럼 바꾸지 않는다.

## 실행 계약

- [실행 도구](../../../scripts/runtime.py)는 AWS CLI v2, GNU timeout과 신뢰하는 관리자 소유의 /opt/roomaround를 전제로 한다. AWS CLI 디버그와 이력, 셸 추적은 끈다. 계정과 사용자 인자는 비공개 설정에서 읽는다. [버전 선택](https://docs.aws.amazon.com/cli/latest/reference/ssm/get-parameter.html)은 양의 정수만 사용한다.
- 이행 작업에서 `python3 -B scripts/runtime.py migrate "$ACCOUNT" "$MIGRATION_USER" "$VERSION" ready`를 실행한다. 백엔드 #24의 scripts/dev_db.sh와 scripts/db/DevDatabase.java, 검증한 JAR과 같은 커밋의 SQL 및 Java 21을 준비한다. check는 사전 검사, ready는 이행 완료 검사다. 별도 승인한 migrate에만 APPROVED_TARGET=V5, RESTORE_POINT=confirmed, LEGACY_WRITERS=stopped를 전달한다. 실행기 종료 요청을 받으면 별도 세션의 DB 작업이 끝날 때까지 기다린 뒤 실패를 전달한다. 중단 시에는 실제 이력을 대조하고 자동 재실행하지 않는다. 자식 프로세스 종료 후 임시 실행기를 폐기한다. 이력과 체크섬을 검증하고 실패하면 배포를 중단한다.
- API는 #10과 같은 프로젝트에서 관리자 소유 compose.api.yaml, compose.edge.yaml, [compose.tls.yaml](../../../edge/compose.tls.yaml), start.sh, Caddyfile과 미리 받은 ECR 이미지를 사용한다. `python3 -B scripts/runtime.py api "$ACCOUNT" "$APP_USER" "$VERSION" "$DIGEST" "$ROOMAROUND_HOST" "$LAST_GOOD" "$PREVIOUS_APP_USER"`으로 새 설정과 기존 설정을 먼저 검증한다. 최초 실행이나 같은 설정의 이미지 재배포만 마지막 두 인자를 생략한다. 잠금 안에서 중지된 컨테이너까지 검색하고, 기존 API가 하나라면 설정 버전과 주입한 환경값 전체를 대조한다. 설정 교체는 컨테이너의 이미지와 직전 정상 버전 파일도 일치해야 한다. 성공 시 관리자 소유 설치 경로의 runtime-version에 버전 번호만 원자적으로 교체한다. 기존 배포 기록이 있는데 컨테이너가 없거나 복수이면 중단한다. 암호를 바꿀 때에는 승인된 두 앱 역할을 따로 준비하고 이행 역할은 허용하지 않는다. 호스트 이름은 실제 Caddy 설정과 일치해야 한다. 호스트의 /run은 tmpfs여야 한다. Compose는 160초 뒤 종료를 요청하고 5초 뒤 강제 종료한다. 종료 요청은 Compose와 필요한 복구, 임시 파일 정리가 끝날 때까지 보류한다. 강제 종료로 /run/roomaround-api-*가 남으면 재실행을 거부한다. 관리자가 실행 중인 작업이 없음을 확인하고 실제 컨테이너와 정상 설정을 대조한 뒤 잔여 파일을 제거한다. Docker 관리자에게 환경변수가 보이므로 inspect 원문과 compose config를 출력하지 않는다.
- 설정 교체 때는 이미지와 DB 스키마를 유지한다. 기존 계정이 여전히 유효할 때 이전 설정으로 재생성할 수 있다. 설정 교체 전 버전 파일을 미리 작성하고, 재생성이나 정상 버전 기록이 실패하면 이전 설정으로 복구를 시도한다. 복구해도 배포는 실패로 처리한다. 강제 종료로 기록이 어긋났다면 먼저 외부 요청과 배포를 중지한다. 컨테이너 환경을 출력하지 않고 비공개 설정과 대조한 뒤, 정상 응답과 일치하는 버전만 관리자가 기록에 복원한다. 둘 다 실패하면 외부 연결을 차단하고 DB 암호와 설정을 맞춘 뒤 재시도한다. 정상 확인 후 비공개 release.json의 사용자와 버전을 일치시키고 이전 자격 증명을 폐기한다. 복구가 끝날 때까지 이미지 배포와 설정 교체를 동시에 시작하지 않는다. 새 이미지 배포 실패 시에는 별도로 이전 다이제스트와 호환되는 설정으로 실행한다.
