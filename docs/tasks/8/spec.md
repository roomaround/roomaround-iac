# ECR 저장소와 GitHub Actions 배포 권한 분리

[이슈 #8](https://github.com/roomaround/roomaround-iac/issues/8) · [상위 이슈](https://github.com/roomaround/roomaround-be/issues/66)

## 인수 조건

- ECR에 커밋별 이미지 태그와 보존 규칙을 적용하고 최근 정상 버전으로 되돌릴 수 있도록 한다.
- GitHub OIDC의 저장소, 브랜치 또는 보호된 환경과 수신자를 제한한다. 이미지 게시, 서버 배포, Terraform 변경 권한을 분리한다.
- 개발 인스턴스의 읽기 범위와 배포 대상 제한을 검증한다. 외부 PR과 무관한 브랜치에는 쓰기 권한이 없어야 한다.
- Terraform 형식, 검증과 모의 테스트를 실행하고 실제 plan, 적용 여부와 동작 확인을 구분해 기록한다.

실제 계정 변경과 유료 리소스 생성, 외부 배포는 이번 사전 검증에 포함하지 않는다.
