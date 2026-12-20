# 서울 개발 서버의 월 비용과 메모리 검증

[명세](spec.md) · [진행 기록](plan.md) · [ADR 0002](../../decisions/0002-seoul-dev.md)

## 730시간 가동 시 월 비용

2026-12-20 조회한 서울 리전 기준이다. 금액은 세전 USD이며 합산 후 센트 단위로 반올림했다. 할인, 크레딧과 무료 할당을 차감하지 않았다.

| 후보 | 아키텍처 | 메모리 | 시간당 EC2 | 월 EC2 | IP·디스크 포함 | 관측·이미지 예시 포함 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| t4g.micro | ARM64 | 1 GiB | 0.0104 | 7.59 | 13.07 | 15.03 |
| t3.micro | x86-64 | 1 GiB | 0.0130 | 9.49 | 14.96 | 16.93 |
| t4g.small | ARM64 | 2 GiB | 0.0208 | 15.18 | 20.66 | 22.63 |

- [EC2와 EBS 가격표](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/20261219005551/ap-northeast-2/index.csv)에서 OnDemand, Shared, Linux, RunInstances의 BoxUsage와 gp3 기본 성능을 사용했다. 20 GiB × 0.0912에 [공인 IPv4](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/20261214171413/ap-northeast-2/index.csv) 1개 × 730시간 × 0.005를 더했다. EC2를 정지해도 볼륨과 할당 중인 EIP에는 월 약 5.47달러가 남는다.
- [CloudWatch](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudWatch/20261217171758/ap-northeast-2/index.csv) 표준 로그 수집 1 GB × 0.76, 보존 7일에 평균 저장 0.25 GB-월 × 0.0314를 가정했다. 사용자 지표 2개 × 0.30, 표준 단일 지표 경보 4개 × 0.10, [ECR](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonECR/20261210175457/ap-northeast-2/index.csv) 일반 저장 2 GB-월 × 0.10을 포함했다. 수집량만 10 GB로 늘면 6.84달러가 더 든다. 실제 보존량과 지표 차원 수에 따라 달라진다.
- 인터넷 송신은 표에서 제외했다. [AWS 서비스·리전 합산 무료량](https://aws.amazon.com/ec2/pricing/on-demand/) 월 100 GB 소진 후 [서울 첫 10 TB 구간](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSDataTransfer/20261216201215/ap-northeast-2/index.csv)에서 추가 10 GB는 1.26달러다. 외부 DB 통신도 실제 과금 경로를 확인한다. S3 상태와 요청, 스냅샷, DNS, Supabase, CI와 알림 전송 등은 별도다.
- 세 사양은 2 vCPU다. [크레딧 표](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-credits-baseline-concepts.html)에서 micro는 vCPU당 기준 10%와 시간당 12크레딧, small은 20%와 24크레딧이다. 기본 Unlimited의 과금 대상 초과분은 Linux T4g 0.04, T3 0.05달러/vCPU-시간이다. Standard로 시작해 이 비용을 피한다.

## 1 GiB에서 확인한 범위

[백엔드 develop 스냅샷](https://github.com/roomaround/roomaround-be/tree/0fa56a6ca59a9af8db985cb520a62232e09b8c73)을 JDK 21로 빌드했다. 로컬 ARM64 Linux VM에 2 vCPU와 1 GiB를 할당했다. 게스트가 인식한 메모리는 944 MiB이고 swap은 없었다. containerd와 nerdctl로 Temurin 21.0.13.1 JRE, Caddy 2와 격리된 PostgreSQL 17을 같은 VM에서 실행했다. 세 이미지 모두 linux/arm64였다.

- 앱은 비루트로 실행했다. cgroup 512 MiB, `-Xms64m -Xmx256m -XX:+UseSerialGC -XX:ActiveProcessorCount=2 -XX:+ExitOnOutOfMemoryError`, Tomcat 스레드 최대 24·최소 여유 2, Hikari 최대 3·최소 유휴 0을 사용했다.
- 첫 실행에서 빈 DB에 V1~V5를 적용하고 다음 두 번은 같은 DB를 사용했다. 매번 Caddy를 통해 동시 작업자 4개로 DB health 980건과 합성 Google iOS 로그인 시도 발급 20건을 요청했다. 3,000건 모두 HTTP 200과 기대한 본문을 반환했다. 시도 60건이 저장됐고 세 번 모두 종료 신호 후 Tomcat과 연결 풀이 정상 종료됐다.
- Spring 기동은 2.108 / 1.921 / 1.936초였다. 각 요청 묶음 직후 앱의 cgroup `memory.peak`는 289 / 280 / 281 MiB, 게스트 가용 메모리는 167 / 152 / 145 MiB였다. 세 번 모두 `memory.events`의 oom과 oom_kill은 0이었다.
- 추가로 앱만 0.2 vCPU로 제한해 한 번 기동했다. Spring 기동은 70.089초였다. 0.4초마다 4건씩 약 120초 동안 health 1,140건과 발급 60건이 모두 성공했다. 앱 메모리 최고치는 약 300 MiB이고 OOM은 없었다. 게스트 가용 메모리의 표본 최솟값은 약 107 MiB였다.

## 판단과 한계

가벼운 개발 요청에는 micro를 먼저 시험할 근거가 있다. 호스트 가용 메모리가 일시적으로 128 MiB 아래로 내려갔으므로 장시간 안정성은 미확인이다. CPU 제한 실험은 기동 대기 시간이 민감한지 보는 용도다. Graviton2의 성능, 크레딧 변동이나 게스트 전체의 CPU 경합을 재현하지 않는다.

[백엔드 #23](https://github.com/roomaround/roomaround-be/issues/23)에서 실제 Docker Compose 이미지와 종료 동작을 확인한다. [인프라 #7](https://github.com/roomaround/roomaround-iac/issues/7)과 [#11](https://github.com/roomaround/roomaround-iac/issues/11)에서 외부 DB, SSM·CloudWatch 에이전트와 이미지 교체를 포함해 가용 메모리와 크레딧을 측정한다. 로컬 HTTP 실험은 TLS, 실제 소셜 로그인, 개발 DB 권한 분리나 배포 복구를 검증하지 않았다.
