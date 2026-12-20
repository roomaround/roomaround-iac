# ECR 저장소와 GitHub Actions 배포 권한 분리

[명세](spec.md) · [계획](plan.md)

공유 계정의 GitHub OIDC 공급자를 읽기 전용으로 조회한다. 이미지 게시, 서버 배포, 인스턴스 읽기와 Terraform 변경을 분리한다. OIDC 수신자, 변경 불가능한 저장소 ID를 포함한 develop 주체, 재사용 워크플로 경로를 함께 검사한다.

커밋 SHA 태그는 덮어쓰지 않는다. 이전 정상 버전이 밀려나지 않도록 태그 없는 이미지에만 만료를 적용한다. 배포 시 승인된 문서가 이미지 다이제스트 한 개만 받는다.

## 활성화 순서

1. [#6](https://github.com/roomaround/roomaround-iac/issues/6)의 원격 상태 검증과 develop 반영이 선행되어야 한다. 현재 S3 전용 역할의 경계로는 이 모듈을 적용할 수 없다. 별도 승인된 인프라 작업 권한을 먼저 검토한다. 실제 계정의 기존 저장소, 역할과 문서 이름 충돌도 확인한다.
2. 저장소 밖에서 `dev_delivery.owner_id`와 `repository_id`를 GitHub의 실제 숫자 ID로 지정한다. 먼저 `instance_id`를 생략하면 서버 조회와 호스트 읽기, 배포 명령 권한 없이 게시 구성만 준비된다. 입력 전체를 제거하면 삭제 계획이 발생하므로 유지한다.
3. [#7](https://github.com/roomaround/roomaround-iac/issues/7)의 인스턴스 프로필과 태그 확인 후 해당 서버 ID만 연결한다. 서버 교체나 유실 시에는 `instance_id`만 비워 기존 연결을 해제하고 새 서버 검증 후 다시 설정한다. ECR과 커밋 이력은 보존한다.
4. [백엔드 #26](https://github.com/roomaround/roomaround-be/issues/26)은 develop의 push 검증 후 같은 저장소의 `.github/workflows/publish-dev.yml`, `deploy-dev.yml`을 각각 재사용한다. PR, pull_request_target, 임의 ref checkout, 외부 입력으로 실행 경로를 바꾸는 작업에 OIDC 권한을 주지 않는다. 보호 환경을 붙이면 주체 형식이 바뀌므로 정책을 함께 재검토한다.

## 배포 계약과 실제 검증

- 게시 작업은 전체 커밋 SHA를 태그로 사용한다. 같은 태그에 다른 이미지 덮어쓰기는 거부된다. 태그 이름 규칙은 워크플로에서 검사한다. 릴리즈와 복구에 사용할 다이제스트를 각각 확인하고 기록한다. 미태그 이미지의 만료 기준은 태그 해제일이 아니라 push 후 7일이다.
- `roomaround-dev-release` 문서의 `ImageDigest`는 `sha256:` 뒤에 소문자 16진수 64자만 받는다. [SSM Agent 3.3.2746.0 이상](https://docs.aws.amazon.com/systems-manager/latest/userguide/documents-schemas-features.html)과 호스트의 관리자 소유 실행 파일 `/usr/local/sbin/roomaround-deploy`가 필요하다. 이 파일은 #26에서 설치하며 지정 ECR 경로를 고정하고 승인된 다이제스트로만 배포한다. 준비 전에는 명령을 호출하지 않는다.
- 배포 요청 수락은 성공을 뜻하지 않는다. #26에서 해당 릴리즈 버전과 HTTPS 상태를 대조하고 실패 시 호환 가능한 이전 다이제스트로 복구한다. 실제 검증 때 게시 역할의 명령 실행, 호스트의 이미지 쓰기, 타 서버 및 범용 셸 문서 실행, 무관한 브랜치와 PR의 역할 전환이 거부되는지 확인한다.
