# Caddy 한 대로 HTTPS를 종료한다

[명세](spec.md) · [계획](plan.md) · [ADR 0006](https://github.com/roomaround/roomaround-iac/wiki/ADR-0006)

## 주소와 인증서

1. 담당자 계정에서 일반 도메인 검색 후 개발 전용 영문 호스트 하나의 등록 가능 여부와 A 레코드 편집, 만료와 연장 조건을 확인한다. 승인 전에는 등록하지 않는다. 포워딩과 프록시는 사용하지 않는다. 로그인 콜백 허용 목록에 추가하기 전 소유권을 재확인한다.
2. 승인 후 해당 이름의 A 레코드만 #7의 고정 IPv4로 지정한다. DNS 전파, 잘못된 AAAA와 CAA 제한, 외부 TCP 80과 443, 서버의 HTTPS 송신을 확인한다. [자동 HTTPS](https://caddyserver.com/docs/automatic-https)로 HTTP 전환과 HTTP-01 또는 TLS-ALPN-01 인증을 유지한다. 먼저 별도 디렉터리의 Caddyfile 전역 블록에 `acme_ca https://acme-staging-v02.api.letsencrypt.org/directory`를 추가하고 아래 명령의 프로젝트 이름을 roomaround-stage로 바꿔 발급을 시험한다. 임시 프로젝트를 down으로 종료한 뒤 원본 설정과 별도 roomaround 볼륨으로 공개 인증서를 발급한다.
3. 서버의 관리자 소유 디렉터리에 [진입점 파일](../../../edge/compose.edge.yaml), Caddyfile과 start.sh를 함께 두고 승인한 호스트명만 ROOMAROUND_HOST에 설정한다. 172.28.0.0/24가 기존 경로와 겹치면 중단한다. Caddy 주소는 172.28.0.2로 고정하고 [백엔드 인증 설정](https://github.com/roomaround/roomaround-be/blob/develop/docs/api/auth.md)에 따라 SPRING_PROFILES_ACTIVE=dev를 필수로 주입하고 ROOMAROUND_PROXY_ADDRESS와 일치시킨다.

```sh
docker compose -p roomaround -f compose.edge.yaml up -d caddy
```

앱 기동 전에는 루트에서 404, API에서는 502가 예상된다. 이후 같은 위치에 [백엔드 설정](https://github.com/roomaround/roomaround-be/blob/develop/compose.api.yaml)을 두고 같은 프로젝트 이름으로 [설정 주입 절차](../9/design.md)에 따라 -f compose.api.yaml -f compose.edge.yaml -f compose.tls.yaml을 지정한다. 전용 CA를 먼저 설치하고 API만 읽기 전용으로 연결한다. 비밀값을 포함한 config 출력은 금지한다. API에는 호스트 포트가 없다. 경로는 현재 API에 필요한 영문, 숫자, 밑줄, 하이픈과 슬래시만 허용한다. 새 경로 형식을 도입하면 허용 규칙과 테스트를 함께 수정한다.

무료 공유 도메인이 등록 도메인 단위 발급 한도에 걸리면 Caddy의 ZeroSSL 대체 발급을 사용할 수 있다. 인증기관 연락처는 승인받아 관리자 소유의 서버 전용 Caddy 설정에 입력하고 공개 저장소에는 포함하지 않는다. 인증서를 발급받은 뒤 외부에서 발급기관과 신뢰 체인, 호스트 이름을 확인한다.

## 검증과 복구

- Caddy 2.11.9를 PATH에 두고 `python3 -B scripts/test_edge.py`를 실행한다. 시스템에 신뢰 루트를 설치하지 않는다. 인증 요청의 쿼리와 헤더는 접근 기록에서 빼고 프록시에서 새 요청 ID를 발급한다. 프록시 로그는 응답 헤더 X-Request-ID로 찾는다. 백엔드 오류 본문의 requestId는 별도로 생성된다.
- 외부 단말에서 HTTP 308, 공개 체인과 호스트 일치, 관리 경로 404, 8080 차단과 API 연결을 확인한다. 서로 다른 클라이언트와 위조 헤더로 로그인 제한 키를 점검한다. 개인키가 있는 /data와 /config 볼륨을 보호하고 재시작 전후 인증서 일련번호를 비교한다. 자동 갱신 시 만료일 연장과 TLS 연결을 다시 확인한다.
- 실패 시 직전 설정과 이미지로 재생성한다. 볼륨을 삭제하지 않는다. 호스트 교체에는 보호된 백업 복원이 필요하다. 소유권 상실 전 관련 로그인 허용 목록과 DNS 연결을 해제한다.
