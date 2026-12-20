# ADR 0007 · 서버와 API 장애 신호를 따로 관측한다

2026-12-21 · 설계 채택, 적용 전 · [인프라 #11](https://github.com/roomaround/roomaround-iac/issues/11)

1 GiB 호스트에서 별도 상주 에이전트를 늘리지 않도록 분당 한 번 수집한다. 기본 EC2 상태 외에 메모리, 디스크, 컨테이너용 사용자 지표를 사용한다. 단일 서버라 사용자 지표에 요청 ID나 버전 차원을 넣지 않는다. 서버를 늘리면 인스턴스 구분과 요금을 재검토한다.

원문 전체를 수집하면 민감 정보와 보존 비용이 늘어난다. 프록시의 요청 ID, 응답 코드와 이미지 다이제스트만 장애 시점에 연결한다. 제한된 수집량과 분 단위 공백을 감수한다. [CloudWatch 경보](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/AlarmThatSendsEmail.html)와 월 누적 비용 알림은 수신 경로와 발생 조건이 다르다.

[실행 절차와 검증 경계](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/11/design.md)를 따른다.
