# 개발 VPC와 EC2, 고정 IP 및 SSM 접속 구성

[이슈 #7](https://github.com/roomaround/roomaround-iac/issues/7) · [상위 이슈](https://github.com/roomaround/roomaround-be/issues/66)

## 인수 조건

- VPC, 퍼블릭 서브넷, 인터넷 경로, 보안 그룹과 고정 IP를 구성한다. 외부 인바운드는 웹 포트로 제한하고 SSH와 앱 포트는 닫는다.
- 암호화한 볼륨, IMDSv2, 최소 권한 인스턴스 역할, SSM 및 Docker Compose 부팅 구성을 코드로 관리한다.
- 재부팅 후 SSM 접속, 컨테이너 실행과 외부 통신을 검증한다. 교체 및 중지 시 데이터와 비용 영향을 기록한다.
- Terraform 형식, 검증과 모의 테스트를 실행하고 실제 plan, 적용 여부와 동작 확인을 구분해 기록한다.

실제 계정 변경과 유료 리소스 생성, 외부 배포는 이번 사전 검증에 포함하지 않는다.
