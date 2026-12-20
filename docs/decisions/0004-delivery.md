# ADR 0004 · 이미지 게시와 개발 서버 명령 실행을 별도 역할로 나눈다

2026-12-20 · 설계 채택, 적용 전 · [인프라 #8](https://github.com/roomaround/roomaround-iac/issues/8)

## 결정

기존 GitHub OIDC 공급자를 읽기 전용으로 사용한다. [GitHub 주체 형식](https://docs.github.com/en/actions/reference/security/oidc)과 [AWS의 조건 키](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_iam-condition-keys.html)에 맞춰 수신자, 소유자와 저장소의 고유 번호가 포함된 develop 주체, 저장소 ID, ref와 재사용 워크플로를 모두 대조한다. 저장소 이름이나 브랜치 패턴만으로 신뢰하지 않는다.

게시 역할은 ECR에 쓰고 호스트는 읽는다. 배포 역할은 지정 서버에 고정된 명령으로 이미지 다이제스트만 전달한다. Terraform과 IAM 변경 권한은 두 역할에서 분리한다. SSM 명령의 표준 출력에 다른 프로젝트의 정보가 포함될 수 있으므로 계정 전체의 명령 결과 조회 권한은 부여하지 않는다.

## 비용과 재검토

오래된 커밋도 정상 버전일 수 있다. 태그가 없는 이미지만 만료하고 태그가 있는 커밋은 보존한다. 보관 비용을 측정하고 정상 버전과 복구 대상의 보존 정책이 확정되면 오래된 커밋의 정리 방식을 재검토한다. [배포 계약과 검증](https://github.com/roomaround/roomaround-iac/blob/develop/docs/tasks/8/design.md)을 따른다.
