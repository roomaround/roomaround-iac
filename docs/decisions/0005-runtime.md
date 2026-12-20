# ADR 0005 · 앱과 Flyway의 설정을 버전 단위로 분리한다

2026-12-21 · 설계 채택, 적용 전 · [인프라 #9](https://github.com/roomaround/roomaround-iac/issues/9)

[Parameter Store 접근 규칙](https://docs.aws.amazon.com/systems-manager/latest/userguide/sysman-paramstore-access.html)에 따라 서울 dev의 API 호스트와 이행 전용 워크플로가 각각 한 경로만 조회한다. 호스트 정책에는 [ec2:SourceInstanceArn](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_condition-keys.html#condition-keys-ec2-sourceinstancearn) 조건으로 현재 배포 인스턴스에서 발급한 역할 세션만 허용한다. 상위 경로 탐색과 이력 조회를 주지 않는다. 표준 SecureString과 기본 SSM 키를 전제로 한다. 값과 버전은 Terraform에 입력하지 않는다.

환경마다 한 파일을 공유하면 앱에 DDL 자격 증명이 전달된다. 역할별 JSON 묶음에 버전을 고정해 필드별로 서로 다른 세대가 섞이는 것을 막는다. 개별 키의 독립적인 회전이나 고객 관리 키가 필요하면 문서 크기, 복구 정책과 키 비용을 다시 검토한다.

[실행 절차와 검증 경계](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/9/design.md)를 따른다.
