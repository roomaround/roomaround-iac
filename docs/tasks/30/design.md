# 서울 dev 관측 리소스의 적용 경계와 검증 절차

[명세](spec.md) · [진행 기록](plan.md) · [기존 신호 설계](../11/design.md)

## 현재 구성과 관측 신호

총괄이 서울 dev에서 CloudWatch 경보 0개, 로그 그룹 0개, 전용 SNS 주제 0개를 확인했다. 이 작업에서는 AWS 호출을 하지 않고 아래 소스 및 해당 확인 결과를 기준으로 준비했다. 호스트의 신호 정책도 최초 적용 전이며 앱 상태에 등록된 적이 없음을 총괄이 확인했다.

[수집기](../../../scripts/signals.py)와 [서비스](../../../monitoring/roomaround-signals.service), [타이머](../../../monitoring/roomaround-signals.timer)를 그대로 사용한다. 1분마다 5초에 표준 해상도 사용자 지표 세 개를 한 번의 호출로 발행한다. 차원은 없다. 단일 서버를 전제로 하며 서버를 늘리거나 교체하면 별도 검토한다. EC2 기본 상태 지표는 AWS가 수집하고 해당 인스턴스 ID 차원을 사용한다.

| 지표 | 입력 | ALARM 조건 |
| --- | --- | --- |
| `AWS/EC2` / `StatusCheckFailed` | AWS 상태 검사 | 60초 Maximum > 0, 2개 기간 |
| `Roomaround/Dev` / `MemoryAvailableMiB` | `/proc/meminfo`의 MemAvailable을 MiB로 환산 | 60초 Minimum < 128, 5개 기간 |
| `Roomaround/Dev` / `DiskUsedPercent` | 루트 파일시스템의 사용 비율 | 60초 Maximum ≥ 85, 5개 기간 |
| `Roomaround/Dev` / `ContainerFailed` | API 실행 및 health 상태, 승인된 ECR 다이제스트 형식, Caddy 실행 | 60초 Maximum > 0, 3개 기간 |

모든 경보는 누락 지표를 breaching으로 취급한다. 실제 평가에는 CloudWatch의 추가 조회 구간과 기존 데이터가 영향을 주므로 표에 적힌 기간만으로 전이 시각을 보장할 수 없다. 최초 경보 생성 또는 수집 누락으로 ALARM이 발생할 수 있다. [누락 지표 평가](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)를 참조한다.

로그는 `/roomaround/dev/events`의 `api` 한 스트림에 직전 1분의 Caddy 기록 최대 200건과 컨테이너 상태 한 건을 전송하고 7일 보존한다. 요청 ID, 응답 코드, 이미지 다이제스트와 상태만 저장한다. 정상 무요청이면 상태 한 건은 남고, 로그 조회나 AWS 호출 실패는 systemd 서비스 실패로 드러난다. 지표 발행 성공 후 로그 발행이 실패할 수도 있으므로 경보 OK와 로그 수집 성공을 따로 확인한다. `PutLogEvents`는 시퀀스 토큰을 더 이상 요구하지 않는다. [PutLogEvents](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutLogEvents.html)를 참조한다.

## 권한과 수신 경계

- 앱 루트의 기존 `dev_alarm_topic_arn` 입력으로 관측을 활성화한다. 승인한 계정의 서울 `roomaround-dev-ops` 표준 SNS 주제만 가능하다. 계정 관리자는 `access`의 `monitoring_topic_enabled = true`로 주제와 정책을 먼저 관리하고, 주제 정책은 `cloudwatch.amazonaws.com`에 `sns:Publish`, 같은 계정의 `aws:SourceAccount`, 네 경보의 정확한 `aws:SourceArn`을 허용한다. 앱의 ALARM과 OK 동작은 계정 관리자가 확인한 ARN을 직접 참조한다. 전용 주제에는 삭제 방지를 적용하고 관측 역할의 작업 창과 독립적으로 유지한다. 앱의 로그 그룹·스트림에도 삭제 방지를 적용한다. Terraform은 이메일과 구독을 관리하지 않는다. [CloudWatch 알림과 주제 정책](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/Notify_Users_Alarm_Changes.html)을 참조한다.
- `access` 루트가 `monitoring_host_instance_id` 입력을 통해 기존 `roomaround-dev-api` 역할의 `publish-dev-signals` 인라인 정책을 관리한다. 정확한 인스턴스에서 발급한 EC2 자격 증명에 한해 서울 `Roomaround/Dev`의 `cloudwatch:PutMetricData`와 단일 스트림의 `logs:PutLogEvents`만 허용한다. 사용자 지표 API는 `Resource: *`에 네임스페이스를 조건으로 제한한다. IAM에서 지표 이름과 차원은 더 좁힐 수 없으므로 수집기 입력과 발행 지표 수를 확인한다. 로그 생성·조회, SNS 발행, 다른 역할 및 DB 접근 권한을 추가하지 않는다. 설정한 호스트 ID는 관측 작업 창의 만료와 독립적으로 보존한다. 최초 적용 전 정책이므로 앱 상태 이동은 필요 없으며 실제 상태에서 정책이 발견되면 중단한다. [CloudWatch 권한](https://docs.aws.amazon.com/service-authorization/latest/reference/list_cloudwatch.html), [로그 권한](https://docs.aws.amazon.com/service-authorization/latest/reference/list_logs.html), [EC2 자격 증명 출처 조건](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_condition-keys.html#condition-keys-ec2-sourceinstancearn)을 참조한다.
- `access`의 `monitoring_access.until`로 조회·적용 역할 `roomaround-dev-monitoring-plan`, `roomaround-dev-monitoring-apply`을 지정 사용자에게 최대 4시간 열 수 있다. 기존 `server_access` 입력을 보존하며 그 역할의 만료 시각과는 독립적이다. 초기 상태 구성 권한을 회수하고 전용 주제의 관리 입력을 활성화해야 한다. 수임과 모든 허용 문장에 같은 `DateLessThan`을 적용한다. 두 역할에 네트워크 생성, EC2 실행·수정, IAM 정책 작성·조회, SNS 쓰기, SSM 명령, 상태 접근 권한을 부여하지 않는다. 작업 후 관측 기한을 과거로 앞당겨 기존 세션까지 닫고 주제와 호스트 정책은 유지한다. 기존 프로젝트의 한시적 개발 역할과 동일한 사용자 예외를 사용하므로 사용자 자격 증명과 관리 권한 통제가 전제된다. [IAM 조건](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_elements_condition_operators.html), [기존 서버 접근](../21/design.md)을 참조한다.

| 역할 | 권한과 대상 |
| --- | --- |
| 조회 및 적용 공통 | 기존 서버의 EC2·네트워크 의존성 조회, 네 경보 조회·이력·태그, 지정 로그 그룹의 스트림과 태그 조회 및 `api` 스트림 이벤트 읽기, 지정 SNS 속성·태그·구독 목록 조회 |
| 조회 및 적용 공통의 범위 예외 | 서울의 `ec2:Describe` 계열 일부, `logs:DescribeLogGroups`, `cloudwatch:GetMetricStatistics`는 리소스 ARN 제한을 지원하지 않아 `*`를 사용한다. 지정 리전과 기한으로 제한하며 승인 관측 대상만 질의한다. 기존 EC2 인스턴스 속성 조회의 소유 태그 조건도 유지한다. |
| 적용 전용 | 정확한 4개 경보에 `PutMetricAlarm`, `TagResource`, 정확한 로그 그룹에 `CreateLogGroup`, `PutRetentionPolicy`, `TagResource`, 단일 스트림에 `CreateLogStream` |
| 계정 관리자 | 별도의 access 저장 plan으로 전용 SNS 주제와 정책, 일곱 한시 역할·정책 및 호스트 전용 인라인 정책을 검증·적용한다. 계정 관리 권한의 위임을 추가하지 않는다. |

적용 역할의 `cloudwatch:AlarmActions`는 모든 동작을 전용 SNS ARN으로 제한하고 값 누락도 거부한다. EC2 정지·종료나 SSM 자동 작업을 경보 동작으로 지정할 수 없다. 경보 수동 상태 변경, 구독, 직접 SNS 발행과 리소스 삭제도 적용 역할에 허용하지 않는다. `sns:CreateTopic`과 `sns:SetTopicAttributes`의 정책 내용을 IAM에서 직접 제한할 수 없고 외부 구독·발행 위임이 역할의 만료 후에도 남을 수 있으므로 주제 생성 및 정책 변경 권한은 계정 관리자에게만 둔다. `logs:PutRetentionPolicy`의 기간 값도 IAM에서 직접 제한할 수 없으므로 7일 보존을 승인한 앱 plan에서 확인한다. 동일 이름의 기존 주제를 찾아낸 경우 생성 호출이 같은 주제를 반환할 수 있으므로 중단한다. 주제 정책을 쓰기 전의 기본 정책과 새 경보 초기 상태에서도 발송이 일어나지 않도록 구독이 없는 상태에서 먼저 설정한다. [경보 동작 조건](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/iam-cw-condition-keys-alarm-actions.html), [SNS 권한](https://docs.aws.amazon.com/service-authorization/latest/reference/list_sns.html), [CreateTopic](https://docs.aws.amazon.com/sns/latest/api/API_CreateTopic.html)을 참조한다.

## 승인 후 실제 실행 순서

아래는 후속 승인용 범위다. 이번 작업에서 실행하지 않았다.

1. 총괄과 계정 관리자가 서울, dev, 승인 계정, 기존 서버 ID·역할·상태 키·AMI·인스턴스 타입·배포 입력 및 태그를 실제 값과 대조한다. 기존 access 로컬 상태와 앱 S3 상태, 별도 상태 프로필을 보존하고 작업을 직렬화한다. 전용 SNS 주제, 로그 그룹·스트림, 네 경보와 인라인 정책의 이름 충돌 여부 및 사용자 지표의 동일 네임스페이스 사용 여부를 조회한다. 이전 앱 주소에 SNS 주제가 등록된 상태 또는 기존 리소스나 다른 발행자가 발견되면 중단한다. 입력과 계획 파일은 비공개로 보관한다.
2. 계정 관리자는 `server_access`를 기존 승인 입력과 만료된 시각 그대로 유지하고 `monitoring_topic_enabled = true`와 `monitoring_access.until`의 UTC 종료 시각을 현재부터 4시간 이내로 지정한다. access 루트에서 관리자가 별도 plan을 저장하고 전용 SNS 주제 1개와 한시 역할·정책 7개, 합계 8개 생성만 확인한다. 주제 정책의 정확한 계정 및 네 경보 ARN을 확인하고 승인한 plan을 적용한 뒤 구독이 없는 상태와 주제 정책을 재확인한다. 기존 서버 정책의 기한 연장, 역할·프로필 변경이나 상태 권한 수정이 있으면 중단한다.

   | access 리소스 주소 | 기대 동작 |
   | --- | --- |
   | `aws_sns_topic.ops[0]` | 생성 1 (주제와 정책) |
   | `aws_iam_role.monitoring["plan"]`, `aws_iam_role.monitoring["apply"]` | 생성 2 |
   | `aws_iam_role_policy.read_server["monitoring-plan"]`, `aws_iam_role_policy.read_server["monitoring-apply"]` | 생성 2 |
   | `aws_iam_role_policy.read_monitoring["plan"]`, `aws_iam_role_policy.read_monitoring["apply"]` | 생성 2 |
   | `aws_iam_role_policy.write_monitoring[0]` | 생성 1 |

3. IAM 전파 이후 [기존 상태 초기화 절차](../../operations.md)대로 기존 키의 전용 `app existing`을 사용한다. 앱 루트의 `AWS_PROFILE`은 S3 상태용이고 공급자 프로필 `roomaround-dev-server`를 비공개 AWS 설정에서 관측 조회 역할에 연결한다. 공급자의 STS 호출자와 계정 허용 목록을 확인한다. 기존 `dev_server`, `dev_delivery` 입력을 그대로 유지하고 `dev_alarm_topic_arn`에 승인된 SNS ARN `arn:aws:sns:ap-northeast-2:<account>:roomaround-dev-ops`를 지정한다. 전용 실행 역할은 다른 앱 리소스의 전체 갱신 권한을 갖지 않으므로 이번에는 아래 주소와 `data.aws_caller_identity.current`만 대상으로 각각 검토할 저장 plan을 만든다. 대상 제한 계획이 전체 상태의 드리프트를 검증하지는 못하므로 병행 변경을 차단하고, 이후 포괄적 조회는 별도 승인된 읽기 역할로 확인한다.

   | 단계 | 앱 루트 리소스 주소 | 기대 동작 |
   | --- | --- | --- |
   | 기반 | `module.dev_server["dev"].aws_cloudwatch_log_group.events[0]` | 생성 1 |
   | 기반 | `module.dev_server["dev"].aws_cloudwatch_log_stream.api[0]` | 생성 1 |
   | 경보 | `module.dev_server["dev"].aws_cloudwatch_metric_alarm.dev["StatusCheckFailed"]` | 생성 1 |
   | 경보 | `module.dev_server["dev"].aws_cloudwatch_metric_alarm.dev["MemoryAvailableMiB"]` | 생성 1 |
   | 경보 | `module.dev_server["dev"].aws_cloudwatch_metric_alarm.dev["DiskUsedPercent"]` | 생성 1 |
   | 경보 | `module.dev_server["dev"].aws_cloudwatch_metric_alarm.dev["ContainerFailed"]` | 생성 1 |

   기반 2개와 경보 4개를 단계별로 계획한다. 경보 계획의 의존성에 기존 EC2, 네트워크와 AMI 데이터 조회가 포함될 수 있다. 생성 목록 외의 관리 리소스에 add/change/delete/replace가 있거나 계정·환경·권한이 다르면 중단한다. 계획과 달라진 상태 또는 코드가 있으면 다시 검토한다. 시간 창 내에 공급자 프로필만 적용 역할에 연결하고 STS를 재대조한 뒤 각 승인 plan을 적용한다. 첫 경보에서 서비스 연결 역할 같은 추가 IAM 권한을 요구하거나 공급자 조회가 권한 오류로 실패하면 중단하고 승인 범위를 다시 확인한다.
4. 기반 적용 뒤 계정 관리자는 별도 access plan에 검증된 기존 `monitoring_host_instance_id`를 추가한다. `aws_iam_role_policy.signals[0]` 생성 1만 예상하며 기존 role/profile, 세션과 배포 정책, 만료된 서버 권한을 수정하지 않는다. 정책의 정확한 인스턴스 ARN, 네임스페이스, 서울 리전과 스트림을 검토한 뒤 계정 관리자만 적용한다. 관측 적용 역할에 IAM 편집 권한을 열지 않는다.
5. 별도 호스트 작업 승인 후 [#11 설치 절차](../11/design.md)대로 수집 파일과 systemd 유닛을 root 소유로 설치한다. EC2 인스턴스 프로필의 자격 증명을 사용하는 AWS CLI v2, Docker, Python, 호스트 시각과 네트워크 접속을 확인한다. 개인 AWS 파일·환경 자격 증명을 두지 않는다. `systemctl daemon-reload`, `systemctl enable --now roomaround-signals.timer`와 timer의 실행 시각, `journalctl -u roomaround-signals.service`를 확인한다. API와 Caddy를 그대로 두고 최신 정상 지표와 로그의 상태 이벤트를 각각 확인한다. 승인한 경보 4개를 이어서 적용하고 정상 평가 후 모두 OK 상태인지 확인한다. 모든 경보가 정상이고 외부 구독자가 없는 것을 확인한 뒤 수신 절차를 진행한다.
6. 적용과 검증이 종료되면 계정 관리자가 관측 만료 시각을 과거로 앞당긴다. 새로운 수임 및 기존 세션의 권한 만료를 확인한다. `monitoring_topic_enabled = true`, `monitoring_host_instance_id`와 앱 입력은 유지한다. 관측 역할 폐기가 필요하면 별도 검토로 역할·정책만 제거할 수 있다. `dev_alarm_topic_arn`을 null로 되돌리는 방법은 삭제 계획을 만들므로 복구 수단으로 사용하지 않는다.

## 수신, 실제 장애와 복구 검증

- 승인한 수신 담당·주소·시간과 예산을 사전에 비공개로 결정한다. 관리 권한을 가진 담당자가 이 전용 주제에 `email` 구독만 만들고 수신자가 확인 링크를 눌러 승인하도록 한다. PendingConfirmation 상태에서는 알림 수신을 통과로 처리하지 않는다. 구독이 추가·확인된 뒤 정확한 주제와 승인된 수신 대상 수를 대조한다. 기존 비용 알림이나 기존 서비스 SNS는 그대로 보존한다. 구독·발송과 장애 시험은 별도 승인 후 수행한다. [SNS 이메일 구독](https://docs.aws.amazon.com/sns/latest/dg/sns-email-notifications.html)을 참조한다.
- 정상 기준은 최신 EC2 상태 0, 가용 메모리 128 MiB 이상, 디스크 사용률 85% 미만, ContainerFailed 0, 시스템 타이머 성공 및 같은 주기의 상태 로그다. 실제 요청 ID·응답 코드·다이제스트 연결은 비공개로 확인하고 공개 기록에는 시각과 결과 요약만 남긴다.
- 승인된 개발 중단 시간에 API 컨테이너만 중단하고 Caddy와 수집기는 실행 상태를 유지한다. 기존 이미지와 복구 가능 상태를 먼저 확인한다. 3개 기간에 걸친 실제 ContainerFailed 1 및 ALARM 상태 이력, 정확한 주제의 배달과 수신 시각을 확인한다. 전이 지연을 감안해 최근 지표와 이력을 조회한다. 정해진 시험 시간 안에 실패 신호 또는 수신이 없으면 즉시 복구한다. IMDS, 권한, 타이머, 주제 정책과 구독 상태부터 진단한다.
- 같은 컨테이너를 다시 시작하고 정상 health 및 승인된 API 경로의 응답, ContainerFailed 0의 연속 표본, ALARM에서 OK로 전환한 이력과 OK 수신을 확인한다. 호스트 정지, 디스크 채우기, OOM 유발, 새 이미지 배포와 DB 변경은 승인 범위를 벗어난다. 나머지 경보의 실제 평가 조건은 정상 지표 및 임계값 구성으로 확인하고, 장애 유발 시험을 하려면 별도 승인을 받는다. `SetAlarmState`는 실제 수집·평가를 증명하지 못하므로 사용하지 않는다.
- 경보가 반복되거나 수집에 장애가 생기면 지표와 로그 수집 성공을 따로 확인한다. 메모리 부족은 OOM 및 JVM, 디스크는 이미지·로그·루트 파일시스템, EC2 상태 실패는 인스턴스와 SSM 연결, 컨테이너는 상태 검사와 마지막 정상 버전을 확인한다. 장애 시험의 중단 조건에 도달하면 먼저 정상 컨테이너와 타이머를 회복한다. 복구가 실패하면 총괄에 보고하고 승인된 복구 절차를 따른다. 기존 리소스 삭제나 공유 상태 되돌리기는 별도 검토 사항이다.

## 서울 기준 비용

2026-12-21 공개 가격으로 비교했다. 서울 CloudWatch 가격표의 게시 시각은 2026-12-17 UTC, SNS는 2026-12-15 UTC다. 무료 한도는 공유 계정의 다른 사용량에 따라 소진될 수 있어 아래는 할인과 세금을 제외한 유료 단가 가정이다. [CloudWatch 서울 공개 가격](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudWatch/current/ap-northeast-2/index.json), [SNS 서울 공개 가격](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonSNS/current/ap-northeast-2/index.json)을 참조한다.

| 항목 | 30일 가정 | USD/월 |
| --- | --- | ---: |
| 사용자 지표 | 3 × $0.30, 차원 없음 | 0.90 |
| 표준 해상도 경보 | 4 × $0.10 | 0.40 |
| 지표 발행 API | 분당 1회, 43,200회 × $0.01/1,000 | 0.432 |
| Standard 로그 수집 | 1 GB × $0.76 | 0.76 |
| 보존 로그 | 7일 보존의 월평균 저장량 0.25 GB-month 가정 × $0.0314 | 0.00785 |
| 예상 합계 (SNS·추가 조회·전송 제외) |  | 약 2.50 |

1 GB 수집량은 추정치다. 분당 최근 200건까지 요청 로그와 상태 한 건을 받으므로 부하 및 실제 메시지 크기에 따라 달라지며 7일 보존은 수집 비용 상한을 의미하지 않는다. 2 GB 수집과 0.5 GB-month 저장일 때 같은 가정의 CloudWatch 비용은 약 $3.27이다. Logs Insights로 1 GB를 스캔하면 $0.0076이 추가된다. EC2 기본 상태 지표는 사용자 지표 수에 포함하지 않는다. AWS가 상세 모니터링이나 추가 로그 수집을 요구하는 구성으로 확대하지 않는다. [CloudWatch 과금](https://aws.amazon.com/cloudwatch/pricing/)을 참조한다.

SNS 표준 주제는 이 계산에서 고정 월 요금이 없다. 유료 요청 단가는 100만 건당 $0.50, 이메일 배달은 10만 건당 $2다. 메시지의 64 KB 단위 요청 및 수신자 수에 따라 변한다. 예를 들어 64 KB 이하 전이 100회와 수신자 한 명이면 발행 100건과 배달 100건의 유료 단가 합계 약 $0.00205이며 확인·관리 요청, 재시도와 전달 트래픽은 별도다. 무료 요청·이메일 범위와 기존 계정 사용량은 승인 직전 확인한다. [SNS 과금](https://aws.amazon.com/sns/pricing/)을 참조한다.

요금 발생 대상은 의도한 관측에 한한다. 기존 Project 비용 알림은 변경 없이 유지하며 최초 청구의 분류·비용과 실제 수신을 별도로 확인한다. 월 $0 초과 알림은 실시간 과금 감시나 비용 상한이 아니다. 1 GB 가정과 합의한 지출 한도에서 벗어나면 발행량과 쿼리를 확인하고 수집 일시 중단 또는 정책 조정은 별도 승인받는다.
