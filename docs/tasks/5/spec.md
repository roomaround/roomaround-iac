# 서울 개발 서버의 선택 기준

[인프라 #5](https://github.com/roomaround/roomaround-iac/issues/5) · [개발 서버 준비와 첫 배포](https://github.com/roomaround/roomaround-be/issues/66)

## 인수 조건

1. 같은 가동 시간과 저장 용량으로 서울 Linux 온디맨드의 t4g.micro와 t3.micro를 비교한다. t4g.small 증설 비용, 고정 IP, 로그와 전송량의 영향, 월 알림 기준을 구분한다.
2. 서버가 ARM64에서 기동하고 DB를 포함한 health 요청에 응답하는지 확인한다. 1 GiB에서 확인한 부하와 미검증 조건을 나누고 메모리 부족과 아키텍처 비호환 시의 대안을 정한다.
3. 작업자, 자동 배포, 앱과 이행 작업의 권한 경계를 정한다. 계정이나 상태 대상이 다르면 중단한다. 계정과 권한·키 소유자, 비용 알림 수신자, 도메인 확보 여부는 비공개로 확인하고 공개 기록에는 확인 상태만 남긴다.
4. 단일 서버 중단과 복구, 증설 조건을 ADR과 Wiki에서 찾을 수 있고 문서 생성 및 기존 Terraform 모의 검사가 통과한다.

## 제외 범위

AWS 리소스 생성과 권한 변경, 실제 plan과 적용, 공유 DB 변경, DNS 변경과 배포는 수행하지 않는다. 서버 이미지 구현은 [백엔드 #23](https://github.com/roomaround/roomaround-be/issues/23), 인스턴스 설정은 [인프라 #7](https://github.com/roomaround/roomaround-iac/issues/7)에서 다룬다.
