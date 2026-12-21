# 개발 VPC와 EC2, 고정 IP 및 SSM 접속 구성

상태: 완료 · 갱신: 2026-12-21

[명세](spec.md) · [설계](design.md)

- [x] 네트워크, 인스턴스와 호스트 초기화 검증
- [x] 독립 리뷰와 문서 검사
- [x] 선행 PR 반영 후 실제 적용과 동작 확인

## 검증과 회고

- `terraform fmt -check -recursive`, 백엔드 없는 init, validate와 모의 테스트 9건, `bash -n modules/dev-server/bootstrap.sh`를 실행했다. 공식 Docker Compose 릴리즈의 Linux ARM64 체크섬을 대조했다.
- 선행 #6과 함께 검증하면서 운영을 거부하는 테스트가 잘못된 역할에서 먼저 중단되는 것을 발견했다. 운영 모의 역할을 분리해 개발 서버 입력 자체의 제한을 검증했다.
- 독립 리뷰에서 현재 역할의 권한 경계와 첫 부팅 실패 시 복구 조건을 확인했다. [설계](design.md)에 적용 전제와 재실행 절차를 추가했다.
- 2026-12-21 서울에 전용 네트워크와 t4g.micro, 20 GiB gp3, EIP를 생성했다. 생성 계획의 변경과 삭제 건수는 0건이었다. ARM64 Amazon Linux 2023, SSM 온라인, Docker 및 Compose 자동 시작을 재부팅 전후에 확인했다. 외부 80/443 접속과 22/8080 차단을 검증했다. EIP 연결 후 불필요한 교체 계획은 [PR #24](https://github.com/roomaround/roomaround-iac/pull/24)로 수정했다. 전체 계획에서 예정된 리소스 변경은 0건이다.
