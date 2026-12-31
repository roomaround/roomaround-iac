# 운영 환경의 가용성 목표와 복구 및 비용 기준 결정

상태: 진행 중 · 갱신: 2026-12-31

## 완료 조건

[이슈 #12](https://github.com/roomaround/roomaround-iac/issues/12)와 [명세](spec.md)의 인수 조건을 충족하고, [ADR 0008](../../decisions/0008-prod-baseline.md)과 [Wiki 안내](../../wiki/Home.md)에 운영 목표·분리 원칙·복구 기준·재검토 조건을 반영한다. 실제 운영 환경 생성은 별도 승인 후 후속 이슈로 진행한다.

## 진행 상황

- [x] 기존 개발 서버 실측치(`docs/tasks/{5,7,9,10,11,30}`, `docs/decisions/0002~0007`, `docs/operations.md`)와 한계를 대조했다.
- [x] 출시 초기 MVP 운영 목표(RTO, RPO, 월 비용 상한, 재검토 트리거)와 개발/운영 완전 분리 기준, 백업·복구 훈련·장애 대응 역할을 [ADR 0008](../../decisions/0008-prod-baseline.md)과 [설계](design.md)에 정리했다.
- [x] [Wiki 안내](../../wiki/Home.md)에 ADR 0008과 작업 문서 링크를 연결했다.
- [x] 로컬 문서 검사(`test_check_docs.py`, `check_docs.py`)와 `terraform fmt -check -recursive`를 통과했다.
- [ ] 프로젝트 오너가 제안 목표(RTO, RPO·PITR 여부, 월 비용 상한, 운영 계정·도메인 준비)를 최종 확정한다.
- [ ] 별도 승인 후 운영 환경 생성 후속 이슈로 연계한다.

## 발견과 결정

- 2026-12-31 · 개발 환경은 `t4g.micro` 기준 AWS 월 약 $15.77(`t4g.small` 시 약 $23.36) 수준이며, 로컬 1 GiB VM 실험에서 0.2 vCPU 제한 시 가용 메모리가 약 107 MiB까지 내려간 기록이 있다. 개발 CloudWatch/SNS 경보(#30)의 실환경 적용·장애 시험과 비밀값 교체·호스트 교체 복구는 아직 미검증 상태다.
- 측정 전 인스턴스 수나 다중 AZ HA 구성을 고정하지 않고, 단일 서버 최소 구성 기준의 현실적 RTO(계획 5분 / 앱 30분 / 호스트 2시간 / DB 4시간), RPO(기본 24시간, PITR 도입 시 15분 이내), 월 비용 상한(AWS $30 이하, 외부 DB 포함 총 $60 이하)을 제안값으로 제시했다.
- 개발 환경의 한시적 MFA 생략 예외([ADR 0002](../../decisions/0002-seoul-dev.md), [ADR 0003](../../decisions/0003-state-storage.md))와 무료 공유 하위 도메인([ADR 0006](../../decisions/0006-edge.md))은 운영 환경에서 금지하고, 별도 AWS 계정·자체 소유 도메인·별도 Supabase 프로젝트·분리된 상태/IAM/SSM/모니터링을 필수 분리 기준으로 명시했다.

## 검증 결과와 한계

- `python3 -B scripts/test_check_docs.py`: 6건 통과.
- `python3 -B scripts/check_docs.py`: 문서 제목·경로, 저장소 내부 링크, ADR·Wiki 생성(`ADR-0008`, `Records`, `Home`) 및 실행 환경 대조 통과.
- `terraform fmt -check -recursive` 및 `git diff --check`: 통과.
- 실제 AWS 호출, Terraform `plan`/`apply`, 운영 계정·DB·도메인 생성과 Wiki 게시는 수행하지 않았다.

## 회고

운영 기준을 코드 작성 전에 ADR로 고정하면, 이후 운영 계정·상태 버킷·서버·DB 이슈를 분리해 진행할 때 개발용 예외(MFA 생략, 무료 공유 도메인, 공유 계정)가 운영으로 섞이는 실수를 막을 수 있다. 프로젝트 오너의 최종 수치 확정 뒤 이 계획의 미완료 항목을 갱신하고 운영 생성 이슈를 연다.
