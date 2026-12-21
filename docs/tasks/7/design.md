# 개발 VPC와 EC2, 고정 IP 및 SSM 접속 구성

[명세](spec.md) · [계획](plan.md)

별도 VPC의 퍼블릭 서브넷에 한 대만 배치한다. 인스턴스에는 자동 공인 주소를 할당하지 않고 재사용 가능한 EIP를 연결한다. 연결 전 부팅을 고려해 설치를 재시도한다. SSH 키와 인바운드는 두지 않고 SSM의 세션 채널만 허용한다. 호스트만 IMDSv2를 사용한다.

서울의 Amazon Linux 2023 ARM64 AMI를 ID로 고정한다. 기본은 t4g.micro이고 같은 아키텍처의 t4g.small로 바꿀 수 있다. 웹 외부 진입과 앱 배포는 분리한다.

## 적용 전 확인

- [상태 저장소 #6](https://github.com/roomaround/roomaround-iac/issues/6)의 실제 잠금과 복구 검증 및 develop 반영이 먼저다. 현재 실행 역할은 S3 전용 권한 경계 안에 있다. EC2 조회조차 허용되지 않으므로 이 역할에 포괄 권한을 붙이지 않는다. 인프라 변경용 권한과 경계, 적용 주체의 MFA를 별도 검토하고 승인받기 전에는 실제 plan과 적용을 하지 않는다.
- 기존 네트워크와 `10.64.0.0/24` 사용 범위, 서울 리전의 ARM64 제공 여부와 할당량을 확인한다. 서울 Amazon Linux 2023 표준 ARM64 AMI를 검증해 외부 입력 `dev_server.ami_id`로 고정한다. 기본값은 비활성이다. 최초 적용 후 입력을 제거하면 삭제 계획이 생기므로 항상 같은 설정을 전달한다.
- [Session Manager 최소 권한](https://docs.aws.amazon.com/systems-manager/latest/userguide/getting-started-create-iam-instance-profile.html)만 부여한다. 앱은 일반 bridge 네트워크에서만 실행한다. host 네트워크, 특권 모드, Docker 소켓 공유는 금지한다. IMDSv2의 응답 홉 제한은 1이다. 실제 앱에서 메타데이터를 읽을 수 없는지 확인한다.
- 웹 인바운드는 TCP 80과 443, 아웃바운드는 HTTPS 443과 외부 PostgreSQL 5432만 허용한다. DNS는 VPC 리졸버를 사용한다. 다른 DB 포트가 필요하면 먼저 정책을 검토한다. SSH 및 Spring 포트는 닫는다.

## 기동과 장애 확인

최초 생성 시 인스턴스와 서브넷 양쪽에서 공인 주소 자동 할당을 끈다. 고정 IP 연결 후에는 공급자가 인스턴스의 공인 주소를 자동 할당으로 읽어 교체를 계획할 수 있어 해당 속성만 변경 비교에서 제외한다. 배포 전후에 서브넷 자동 할당이 꺼져 있고 고정 IP의 연결 대상과 인스턴스의 실제 공인 주소가 일치하는지 확인한다. 고정 IP와 연결 리소스는 계속 Terraform으로 관리한다.

1. SSM의 관리 대상 상태와 세션 연결을 확인한다. `cloud-init status --wait`, `systemctl is-enabled docker amazon-ssm-agent`, `sudo docker info`, `sudo docker compose version`을 확인한다. [Compose 플러그인](https://docs.docker.com/compose/install/linux/#install-the-plugin-manually)은 호스트 공통 경로에 설치한다. 버전 변경 시 ARM64 릴리즈와 SHA-256을 함께 갱신한다.
2. 인스턴스에 EIP가 연결되어야 외부 패키지에 접근할 수 있다. 실패 시 라우팅과 보안 그룹, DNS, `/var/log/cloud-init-output.log`를 확인한다. 사용자 데이터는 재부팅만으로 다시 실행되지 않는다. 원인을 해결한 뒤 검토된 같은 [스크립트](../../../modules/dev-server/bootstrap.sh)를 SSM에서 관리자로 재실행한다.
3. 재부팅하고 같은 주소로 SSM 재연결, Docker 자동 시작, 외부 HTTPS와 DB 연결, 컨테이너 실행, 외부에서 SSH와 앱 포트 차단을 확인한다. 앱의 DB 계정과 비밀값은 부팅 스크립트에 넣지 않는다.

## 비용과 교체

[서울 요금](../5/design.md) 기준 월 730시간, 공인 IPv4 하나와 gp3 20 GiB 포함 시 micro는 약 13.07달러, small은 20.66달러다. 메모리 압박이 이어지면 `dev_server.instance_type`을 `t4g.small`로 바꾸고 유지보수 시간을 정한다. 크기 변경은 중지와 재시작이 필요하다. 정지해도 EIP와 EBS 비용이 발생하고 분리된 EIP도 유료다.

AMI나 사용자 데이터가 바뀌면 인스턴스가 교체되고 루트 볼륨의 데이터가 사라진다. 배포 권한을 먼저 분리하고 인증서와 복구에 필요한 파일을 백업한다. 새 인스턴스에 EIP를 다시 연결한 뒤 SSM과 복구를 검증하고 배포 대상을 바꾼다. 명시적인 삭제 승인 없이 EIP 삭제 방지를 해제하지 않는다.
