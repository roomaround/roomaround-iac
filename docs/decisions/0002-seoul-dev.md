# ADR 0002 · 서울 개발 서버는 ARM64 micro 한 대로 시작한다

2026-12-20 · 기술 기준 채택, 적용 전 · [인프라 #5](https://github.com/roomaround/roomaround-iac/issues/5)

## 배경과 선택

모바일 연동에는 고정 HTTPS 주소가 필요하다. 개발 중에는 서버 한 대의 장애와 배포 중단을 허용한다. 서울의 단일 가용 영역, 퍼블릭 서브넷 하나에 EIP 하나와 암호화한 gp3 20 GiB를 붙인 t4g.micro를 우선 사용한다. DB는 기존 서울 Supabase를 유지한다. ECS, ALB, NAT Gateway와 Redis는 도입을 보류한다.

t4g.micro와 t3.micro는 모두 2 vCPU, 1 GiB다. [서울 요금과 ARM64 검증](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/5/design.md)에서 같은 시간 사용 시 ARM64가 월 약 1.90달러 저렴했다. x86 전용 의존성이 생기면 t3.micro용 AMI와 이미지로 새 서버를 검증한다. 메모리가 부족하면 같은 ARM64의 t4g.small로 늘린다.

## 서비스 경계

- 외부에서 허용할 포트는 Caddy의 TCP 80과 443이다. SSH, Spring 포트와 관리 경로는 열지 않는다. 기존 랜딩 도메인은 Cloudflare 네임서버를 쓴다. [#10](https://github.com/roomaround/roomaround-iac/issues/10)에서 관리 권한과 개발용 이름을 확인한 뒤 DNS 전용 A 레코드를 우선 검토한다. 프록시를 추가하면 전달 헤더의 신뢰 범위를 다시 검증한다.
- GitHub Actions에서 검증한 커밋을 한 번 빌드하고 ECR에 게시한다. SSM을 통해 다이제스트로 내려받아 Docker Compose로 실행한다. 호스트 빌드와 신구 JVM 동시 실행은 피한다. 이행과 서버는 순차 실행하며 서버에는 앱 계정만 전달한다.
- 앱 컨테이너 한도 512 MiB, JVM 힙 최대 256 MiB에서 시작한다. OS, 컨테이너 런타임, Caddy, SSM과 CloudWatch의 여유를 함께 측정한다. [CPU 크레딧은 Standard](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-standard-mode.html)로 명시한다. 잔액이 떨어지면 기동과 응답이 느려질 수 있다. 앱 기동 후 첫 health 성공까지 대기 한도는 180초로 시험하고 크레딧 잔액이 낮은 실제 서버에서 재측정한다. 프로세스가 종료되면 즉시 실패로 처리한다.

## 공유 계정에서의 권한과 비용 통제

기존 AWS 계정 안에 방방곳곳 전용 VPC, 서버와 EIP를 둔다. 다른 프로젝트의 역할, 비밀 경로, 네트워크와 상태를 사용하지 않는다. 전용 임시 자격 증명 프로필로 접근하고 상태 버킷과 키, IAM 역할, 파라미터 경로와 ECR 저장소를 분리한다. 같은 계정에서는 계정 번호 검증만으로 다른 프로젝트 변경을 막을 수 없다. 역할의 리소스 범위를 제한하고 허용된 프로젝트 밖의 변경이 거부되는지 확인한다.

1. 실제 접근 전에 계정 소유자가 대상 계정, 작업 역할, 상태 버킷 소유자와 비용 알림 수신자를 비공개로 확인한다. 작업자는 MFA를 거친 연동 로그인과 [임시 자격 증명](https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html)을 사용한다. 장기 액세스 키나 SSH 키를 배포하지 않는다. [ADR 0003](https://github.com/roomaround/roomaround-iac/wiki/ADR-0003)의 개발 상태 관리 역할 두 개에는 별도의 예외를 둔다.
2. 명시한 프로필에서 STS 호출자의 계정과 역할을 승인 목록에 대조한다. 백엔드 초기화 전에 상태 계정, 버킷 소유자, dev 키와 전용 초기화 디렉터리를 확인한다. 공급자의 허용 계정, dev 환경과 서울 리전을 별도로 확인한다. 누락·불일치 또는 소유권이 불분명한 기존 상태가 있으면 중단한다. [상태와 변경 절차](https://github.com/roomaround/roomaround-iac/blob/develop/docs/operations.md)를 따른다.
3. 조회·계획과 승인 후 적용 역할을 분리한다. 공개 PR에는 AWS 권한을 주지 않는다. 계정에 같은 GitHub OIDC 제공자가 있으면 발급자와 수신자를 검증한 뒤 읽기 전용으로 참조한다. 공유 제공자를 이 상태에서 생성·변경·삭제하지 않는다. 방방곳곳 역할의 신뢰 정책은 수신자와 저장소의 develop 또는 보호 환경으로 제한한다. ECR 게시와 지정 서버의 승인된 SSM 문서 실행을 분리한다. 어느 쪽에도 인프라 변경이나 임의 셸 권한을 주지 않는다.
4. 호스트에는 IMDSv2를 강제하고 컨테이너의 메타데이터 접근을 차단한다. 호스트 역할은 ECR 읽기, SSM 관리, 필요한 앱 설정 읽기와 관측 전송으로 한정한다. 이행 비밀은 별도 실행 역할만 읽는다. 비밀 관리 담당자가 Parameter Store의 환경별 SecureString을 등록·교체하고 복구를 확인한다. 값은 Terraform과 로그에 남기지 않는다.

### 월 첫 비용 알림

매월 방방곳곳의 실제 비용이 0 USD를 초과하면 권한·비밀 관리 담당자에게 이메일을 보낸다. [알림 조건](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_Notification.html)은 `ACTUAL`, `ABSOLUTE_VALUE`, `GREATER_THAN`, 임계값 `0`이다. 크레딧과 환불로 사용료가 가려지지 않도록 비용 포함 기준을 설정한다. 자동 중지는 하지 않는다.

- 먼저 메일 수신 주소를 비공개로 확인하고 계정 단위 변경 승인을 받는다. [비용 할당 태그](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/activating-tags.html) 목록에 `Project`가 없으면 승인된 비과금 리소스에 먼저 태그를 붙인다. 키가 목록에 나타나기까지 최대 24시간 걸릴 수 있다.
- `Project`를 활성화하고 비용 데이터 갱신을 확인한 뒤 첫 유료 작업을 시작한다. 활성화 후 보고서 반영에도 최대 24시간이 걸릴 수 있다. 활성화 전 비용이 자동으로 분류된다고 가정하지 않는다. [리소스 태그 필터](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-create-filters.html)로 `Project=roomaround`에 한정한다. 기존 서비스 지출로 먼저 발송되는 계정 전체 알림은 사용하지 않는다.
- [AWS Budgets의 실제 비용 알림](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-best-practices.html)은 이 기준에서 한 달에 한 번만 발송되며 청구 데이터 반영이 늦을 수 있다. 태그 미지원 항목과 미분류 비용은 누락될 수 있다. 생성 전 태그 적용 계획을 대조하고 첫 청구 이후 비용 분류와 메일 수신을 확인한다. [#11](https://github.com/roomaround/roomaround-iac/issues/11)의 비용 알림 준비는 첫 유료 작업보다 앞당긴다.

## 장애와 재검토

- 서버 장애 시 API 전체가 중단된다. EC2 상태와 SSM 연결, 메모리·디스크, 컨테이너와 DB 연결 순으로 확인한다. 앱 장애는 재시작 후 내부 health와 외부 HTTPS를 확인한다. 배포 실패 시 현재 스키마와 호환되는 직전 정상 다이제스트만 복원한다. 호환되지 않으면 쓰기를 멈추고 보정 또는 승인된 백업 복구를 검토한다. DB 자동 역이행은 하지 않는다.
- 호스트를 잃으면 Terraform으로 재생성하고 EIP를 재연결한다. Caddy 인증서 데이터는 앱 재배포 중 보존하고 호스트 교체 시 복구 또는 재발급을 확인한다. 설정과 이미지를 다시 받아 같은 검사를 수행한다. 단일 가용 영역 장애 중에는 복구가 지연될 수 있다.
- 정상적인 연동 부하에서 OOM이 한 번이라도 발생하거나 가용 메모리 128 MiB 미만이 5분 지속되면 원인을 점검한다. 누수·잘못된 제한을 배제해도 재현되면 증설한다. CPU 크레딧 고갈과 기동·응답 지연이 반복되면 CPU 기준 성능도 재검토한다.
- [#7](https://github.com/roomaround/roomaround-iac/issues/7)에서 dev 인스턴스 타입을 입력으로 분리한다. t4g.micro에서 t4g.small로 변경할 때 [정지·재기동](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/change-instance-type-of-ebs-backed-instance.html)과 추가 비용을 승인받는다. plan에서 교체나 볼륨 삭제가 보이면 중단한다. 적용 뒤 EIP, SSM, Compose와 두 경로의 응답을 확인한다. 무중단 요구가 생기면 단일 서버 결정을 재검토한다.

## 개발 서버 최초 구성 예외

2026-12-21 · [한시적 실행 권한](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/21/design.md)을 사용한다. 지정한 개발 작업자 한 명에 한해 MFA 조건 없이 최대 4시간의 작업 창을 두고, 조회와 생성 역할을 분리한다. 운영 환경에는 적용하지 않는다. 첫 구성은 비용 태그 활성화와 알림 설정을 확인한 뒤 별도 승인으로 청구 보고서 확인 전에 시작했다. 반영 전 비용은 태그 기반 알림에서 빠질 수 있다.
