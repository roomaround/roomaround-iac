# 개발 VPC와 EC2, 고정 IP 및 SSM 접속 구성

상태: 진행 중 · 갱신: 2026-12-20

[명세](spec.md) · [설계](design.md)

- [x] 네트워크, 인스턴스와 호스트 초기화 검증
- [x] 독립 리뷰와 문서 검사
- [ ] 선행 PR 반영 후 별도 승인을 받아 실제 적용과 동작 확인

## 검증과 회고

- `terraform fmt -check -recursive`, 백엔드 없는 init, validate와 모의 테스트 9건, `bash -n modules/dev-server/bootstrap.sh`를 실행했다. 공식 Docker Compose 릴리즈의 Linux ARM64 체크섬을 대조했다.
- 선행 #6과 함께 검증하면서 운영을 거부하는 테스트가 잘못된 역할에서 먼저 중단되는 것을 발견했다. 운영 모의 역할을 분리해 개발 서버 입력 자체의 제한을 검증했다.
- 독립 리뷰에서 현재 역할의 권한 경계와 첫 부팅 실패 시 복구 조건을 확인했다. [설계](design.md)에 적용 전제와 재실행 절차를 추가했다.
- 실제 AWS plan, IAM 변경, EIP와 EC2 생성, 재기동, SSM과 외부 통신은 수행하지 않았다. [ADR 0002](../../decisions/0002-seoul-dev.md)의 범위에서 인프라 실행 권한과 비용 승인이 필요하다.
