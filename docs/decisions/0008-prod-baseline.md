# ADR 0008 · 운영 환경은 측정 기반 최소 구성으로 시작하고 개발과 완전히 분리한다

2026-12-31 · 기준 제안, 사용자 확정 및 운영 생성 승인 전 · [인프라 #12](https://github.com/roomaround/roomaround-iac/issues/12)

## 배경과 개발 서버 실측 요약

출시 전 운영 환경을 설계하려면 먼저 현재 서울 개발 서버의 실측치와 한계를 확인해야 한다. 개발 환경은 [ADR 0002](https://github.com/roomaround/roomaround-iac/wiki/ADR-0002)에 따라 ARM64 `t4g.micro`(2 vCPU, 1 GiB 메모리, Standard CPU 크레딧), 암호화 gp3 20 GiB, 고정 IPv4(EIP) 1개, Caddy 단일 HTTPS 종료, 서울 Supabase 세션 풀러(TLSv1.3)로 구성해 2026-12-21 첫 배포를 확인했다.

- **로컬 1 GiB ARM64 VM 측정**([#5 설계](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/5/design.md)): 게스트 인식 메모리 944 MiB(swap 없음), 앱 컨테이너 512 MiB·JVM 최대 힙 256 MiB 제한에서 동시 4요청 3,000건이 모두 성공했다. Spring 기동은 1.92~2.11초, 앱 메모리 최고치는 280~289 MiB, 게스트 가용 메모리는 145~167 MiB였다. 0.2 vCPU로 제한하면 기동이 70.09초로 늘고 게스트 가용 메모리가 일시적으로 약 107 MiB까지 내려갔다.
- **월 비용 추정**([#5 설계](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/5/design.md), [#11 설계](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/11/design.md), [#30 설계](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/30/design.md)): 2026-12-20~21 서울 공개 단가(무료 한도·할인·세금 제외) 기준 `t4g.micro` 730시간($7.59) + EIP·gp3 20 GiB($5.47) + CloudWatch 사용자 지표 3개·경보 4개·분당 발행·로그 1 GB 수집/7일 보존(약 $2.50) + ECR 2 GB 저장($0.20)을 합하면 AWS 기준 월 약 $15.77다. `t4g.small` 전환 시 약 $23.36 수준이다. 외부 DB(Supabase), DNS, SNS 발송, 인터넷 송신(월 100 GB 무료 초과분)은 별도다.
- **현재 한계와 미검증 영역**([#7 계획](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/7/plan.md), [#9 계획](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/9/plan.md), [#10 계획](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/10/plan.md), [#30 계획](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/30/plan.md)):
  - 단일 가용 영역·단일 EC2 구조라 배포, 재기동, 인스턴스 크기 변경, 호스트·AZ 장애 시 API 전체가 중단된다.
  - 실제 장시간 트래픽 부하, CPU 크레딧 고갈, 실제 비밀값 교체·실패 복구, 인증서 자동 갱신과 호스트 교체 복구는 아직 실측하지 못했다.
  - 개발 CloudWatch 경보와 전용 SNS 알림은 코드와 실행 절차만 준비되었고 실환경 적용과 장애 시험은 승인 대기 중이다.
  - 개발용 무료 공유 하위 도메인은 Let’s Encrypt 발급 한도에 걸려 ZeroSSL로 대체 발급했으며, 만료·회수 위험이 있어 운영에 그대로 쓸 수 없다.

## 출시 초기 MVP 운영 목표 (제안 기준)

측정된 트래픽과 장애 기록 없이 인스턴스 수나 고가용성(HA) 구성을 미리 고정하지 않는다. 아래 수치는 출시 초기 MVP 기준의 **제안값**이며, 운영 환경 생성 전 프로젝트 오너가 최종 확정한다.

| 항목 | 제안 목표 | 근거와 전제 |
| --- | --- | --- |
| 계획된 배포·점검 중단 | 5분 이내 | 사전 공지 후 단일 서버 이미지·컨테이너 교체 기준 |
| 비계획 장애 RTO (앱·컨테이너) | 30분 이내 | 경보 수신 후 원인 확인 및 직전 호환 다이제스트 롤백 기준 |
| 비계획 장애 RTO (호스트·AZ) | 2시간 이내 | Terraform 재생성, EIP 재연결, 설정·이미지·TLS 복원 기준(단일 AZ 장애 지속 시 AWS 복구 시간에 종속) |
| 비계획 장애 RTO (DB) | 4시간 이내 | 운영 Supabase 백업/복구 지점 복원 및 앱 연결 검증 기준 |
| 데이터 손실 한도 (RPO · DB) | 기본 24시간 이내 / PITR 도입 시 15분 이내 | 일일 자동 백업은 최대 24시간, 유료 PITR 활성화 시 분 단위 복구 가능(비용과 데이터 중요도에 따라 최종 선택) |
| 데이터 손실 한도 (RPO · 인프라/설정) | 0 (변경 버전 보존) | Terraform 상태 S3 버전 관리, SSM SecureString 버전, ECR 태그 이미지 보존 |
| 월 비용 예산 상한 | AWS 월 $30 이하 / 외부 DB 포함 총 월 $60 이하 | `t4g.small`급 단일 서버 + 관측 + 예비비 기준. 측정 전 ALB·NAT Gateway·다중 AZ 고정 비용(월 $100+)을 피함 |

## 개발과 운영의 완전 분리 기준

`environment` 변수만 바꿔서는 환경이 분리되지 않는다. 운영 환경은 아래 여덟 경계를 개발과 완전히 분리한다.

| 경계 | 개발 (`dev`) | 운영 (`prod`) | 분리 원칙 |
| --- | --- | --- | --- |
| AWS 계정 | 기존 공유 계정 내 프로젝트 분리 | 운영 전용 별도 AWS 계정 | 실수·권한 오용·비용 혼입 차단. 별도 계정 없이 공유 계정에 운영 생성 금지 |
| 환경·Terraform 상태 | `dev/terraform.tfstate`, 전용 버킷·로컬 백업 | `prod/terraform.tfstate`, 운영 전용 버킷(`roomaround-prod-tfstate-{구분자}`)·로컬 백업 | `bootstrap`, `access`, 앱 루트별 별도 `TF_DATA_DIR`과 백엔드 키 사용, 기본 작업 공간만 사용 |
| IAM 역할·권한 경계 | `roomaround-dev-*`, 한시적 MFA 생략 예외 적용 | `roomaround-prod-*`, **MFA 필수·예외 금지** | [ADR 0002](https://github.com/roomaround/roomaround-iac/wiki/ADR-0002)·[ADR 0003](https://github.com/roomaround/roomaround-iac/wiki/ADR-0003)의 개발 MFA 생략 예외는 운영에 적용하지 않음. GitHub OIDC는 `main` 및 승인자 필수 `production` 환경으로 제한 |
| 데이터베이스 | 서울 개발 Supabase 프로젝트 | 서울 운영 전용 Supabase 프로젝트 | 개발·운영 간 DB 공유 및 교차 접속 금지. 앱 계정(DML 전용)과 이행 계정(DDL 전용), 전용 CA 분리 |
| 자격 증명·SSM 경로 | `/roomaround/dev/{api,migrate}/config` | `/roomaround/prod/{api,migrate}/config` | 개발 비밀값·DB 암호·Apple 저장 키(`apple.key`)·토큰 서명 키 재사용 금지 |
| 도메인·TLS | 무료 공유 하위 도메인 | 자체 소유 운영 전용 도메인 | 무료 공유 도메인의 발급 한도·회수 위험 제거. DNS·인증서 볼륨·소셜 로그인 콜백 목록 완전 분리 |
| 모니터링·로그 | `Roomaround/Dev`, `/roomaround/dev/events`, `roomaround-dev-ops` | `Roomaround/Prod`, `/roomaround/prod/events`, `roomaround-prod-ops` | 경보·로그·SNS 주제 및 수신 구독 분리. 운영 로그 보존 기간은 최소 14~30일 검토 |
| 비용 알림 | 공유 계정의 `Project=roomaround` 월 $0 초과 알림 | 운영 계정 전용 AWS Budgets(월 $0 초과 + 상한 80%·100% 실제/예측 경보) | 운영 지출을 독립 집계하고 상한 초과 조짐을 월중에 감지 |

## 백업, 복구 훈련과 장애 대응 역할

- **백업 기준**:
  - **운영 DB**: 일일 자동 백업(또는 PITR 활성화 시 연속 백업)을 유지하고, 스키마 이행 직전 복구 지점을 확인한다. DB 자동 역이행은 수행하지 않는다.
  - **인프라 상태와 비밀**: 앱 원격 상태는 S3 버전 관리를 유지하고 자동 만료를 두지 않는다. `bootstrap`/`access` 로컬 상태와 Caddy TLS 인증서 볼륨(`/data`, `/config`)은 변경 직후 저장소 밖 암호화 경로에 백업한다.
  - **배포 아티팩트**: [ADR 0004](https://github.com/roomaround/roomaround-iac/wiki/ADR-0004)에 따라 태그가 붙은 커밋 이미지를 ECR에 보존하고 무태그 이미지만 만료한다.
- **복구 훈련 주기**:
  - **출시 전 1회**: 운영 환경 생성 승인 후 초기 검증 단계에서 DB 백업 복원, 직전 이미지 롤백, 호스트 교체·TLS 복원을 리허설하고 실제 소요 시간을 기록한다.
  - **출시 후 분기 1회(3개월마다)**: 격리 대상에서 DB 백업 복원 무결성, 롤백 절차, 비상 연락망과 만료된 권한을 점검한다.
  - **주요 변경 시 수시**: 스키마 대변경, AMI·인스턴스 타입 교체, 도메인·인증서 변경 전 복구 절차를 사전 확인한다.
- **장애 대응 담당 역할**(공개 저장소에는 역할만 적고 개인 연락처는 비공개 운영 문서로 관리한다):
  - **1차 대응자(서비스 운영)**: 경보 수신, 1차 분류(호스트·컨테이너·DB·외부 인증), 직전 정상 다이제스트 롤백 실행.
  - **인프라·계정 관리자**: AWS 계정·IAM·Terraform 상태 복구, EC2 재생성 및 EIP 재연결, 경보·비용 설정 관리.
  - **DB·비밀 관리 담당**: Supabase 백업·PITR 복원, 스키마 보정 판단, SSM SecureString 비밀값 교체·복구.
  - **의사결정·승인자(프로젝트 오너)**: 운영 환경 생성 승인, RTO/RPO·예산 상한 변경, 장애 시 데이터 복구 범위와 공지 최종 승인.
  - 소규모 초기 팀에서는 한 명이 복수 역할을 겸임할 수 있으나, 역할별 권한 경계와 승인 기록은 분리하고 비상 대리인을 비공개로 지정한다.

## 대가와 재검토 조건

단일 서버 기반 최소 구성으로 시작하면 초기 고정 비용을 낮추고 운영 복잡도를 줄일 수 있지만, 배포·호스트·단일 AZ 장애 시 수 분에서 수 시간의 API 중단을 감수해야 한다. 또한 운영 전용 AWS 계정과 자체 도메인, 필요 시 유료 DB 플랜 준비에 사전 작업이 필요하다.

다음 조건 중 하나라도 발생하면 운영 구성(인스턴스 사양·수량, 무중단 배포, DB 등급, 비용 상한)을 재검토한다.

1. 정상 운영 또는 부하 시험에서 OOM이 1회 이상 발생하거나 가용 메모리 128 MiB 미만이 5분 이상 지속될 때(메모리 누수·설정 오류 배제 후).
2. CPU 크레딧 고갈이나 기동·응답 지연이 반복되어 목표 응답 시간 또는 배포 대기 한도를 넘길 때.
3. 배포 중 수 분의 중단이 서비스 요구상 허용되지 않거나 월간 99.5% 이상의 가용성 목표가 필요할 때(ALB·다중 인스턴스 또는 오케스트레이션 검토).
4. DB 일일 백업(RPO 24시간)으로 감당할 수 없는 데이터 중요도·쓰기량에 도달하거나 동시 연결 한계에 근접할 때(Supabase PITR·상위 플랜 또는 관리형 RDS 검토).
5. 월 운영 비용이 예산 상한의 80%를 2개월 연속 초과하거나 로그 수집·인터넷 송신(월 100 GB 무료 한도)이 급증할 때.
6. 감사 로그 장기 보관, 전용 KMS 키, WAF/앞단 프록시 같은 보안·규정 요구가 생길 때.

## 운영 환경 생성 원칙

이 ADR은 운영 목표와 분리·복구 기준만 결정한다. 실제 운영 AWS 계정 연결, 상태 버킷·IAM 역할·네트워크·서버·DB·도메인 생성은 사용자 최종 기준 확정과 별도 실행 승인을 받은 뒤 후속 이슈에서 진행한다. 세부 검토와 미확정 항목은 [설계 문서](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/12/design.md)와 [진행 계획](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/12/plan.md)을 따른다.
