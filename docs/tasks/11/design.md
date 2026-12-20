# 서버와 API 장애 신호를 따로 관측한다

[명세](spec.md) · [계획](plan.md) · [ADR 0007](https://github.com/roomaround/roomaround-iac/wiki/ADR-0007)

## 활성화 전

[서버](../7/design.md)와 #10의 프록시, #9의 이미지 참조를 준비한다. 담당자가 승인한 같은 계정의 서울 SNS 주제 roomaround-dev-ops와 수신 구독이 필요하다. 주제 정책은 이 계정의 해당 경보만 허용하고 구독 확인과 테스트 발송을 별도로 승인받는다. 기존 비용 이메일을 자동 구독시키지 않는다.

권한과 요금을 확인한 뒤 dev_alarm_topic_arn을 지정한다. EC2 교체와 사용자 데이터 수정이 없는지 plan에서 확인한다. 로그 그룹과 스트림의 삭제를 방지한다. 비활성화 시 로그를 먼저 보존하고 상태에서 분리할지 별도 합의한다.

- [수집기](../../../scripts/signals.py)를 /opt/roomaround/signals.py에, [서비스](../../../monitoring/roomaround-signals.service)와 [타이머](../../../monitoring/roomaround-signals.timer)를 /etc/systemd/system에 root 소유로 설치한다. AWS CLI v2와 Docker를 확인한 뒤 systemctl daemon-reload와 systemctl enable --now roomaround-signals.timer를 실행한다. 인스턴스 프로필만 사용하고 개인 AWS 설정을 두지 않는다.
- 매분 직전 60초의 프록시 기록 중 최근 200건까지 확인한다. /roomaround/dev/events의 api 스트림에서 응답 헤더 X-Request-ID를 request_id로 검색하고 시각, HTTP 상태와 이미지 다이제스트를 확인한다. 앱 오류 본문 ID는 다르다. 배포 전 요청이나 시작 직후 등 버전을 확정할 수 없으면 image를 비워 둔다. 프록시 응답일 수 있는 404, 421, 502, 504도 같은 이유로 생략한다. 이때 같은 시각의 상태 기록을 대조한다. 로그 조회 실패는 서비스 실패로 기록하므로 journalctl -u roomaround-signals.service에서 확인한다. 수집 주기 누락과 컨테이너 재생성 중 유실이 가능하므로 감사 용도로 사용하지 않는다.

## 장애와 복구

| 신호 | 연속 조건 | 첫 확인 |
| --- | --- | --- |
| EC2 상태 | 실패 2분 | AWS 상태와 SSM 연결 |
| 가용 메모리 | 128 MiB 미만 5분 | OOM, 재시작, JVM 한도와 증설 필요성 |
| 루트 디스크 | 85% 이상 5분 | 이미지와 로그 크기, 복구 이미지와 인증서 보존 |
| 컨테이너 | API 비정상 또는 Caddy 중단 3분 | 상태 검사와 마지막 배포, 이전 버전 복구 |

[누락 지표](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)도 경보 대상으로 본다. 여러 경보가 겹치면 호스트와 타이머, 쓰기 권한을 먼저 본다. 승인한 점검 시간에 API를 중단하고 지표 1, ALARM과 수신을 확인한다. 정상 버전 복구 후 지표 0, OK와 수신 시각을 대조한다. 단순 경보 상태 강제 설정만으로 수집을 검증할 수 없다.

## 비용

[서울 공개 단가](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudWatch/current/ap-northeast-2/index.json)에서 무료 한도와 세금을 제외한다. 지표 3개 × 0.30, 표준 경보 4개 × 0.10, 30일 분당 한 번의 지표 API 43,200건 × 0.00001로 월 1.732달러다. 수집 1 GB와 7일 보존 평균 0.25 GB를 가정하면 0.76 + 0.00785달러가 더해져 약 2.50달러다. SNS와 추가 조회는 별도다. [초기 추정](../5/design.md)보다 컨테이너 지표 하나와 API 호출이 늘었다.

기존 AWS Budgets의 Project 태그 대상 월 실제 비용이 0달러를 초과할 때 담당자에게 이메일을 보낸다. 중복 생성하지 않는다. 청구 갱신 지연과 태그 미지원 요금이 있어 실시간 건별 알림은 보장하지 않는다.
