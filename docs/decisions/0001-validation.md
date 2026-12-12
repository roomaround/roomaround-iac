# ADR 0001 · 공개 PR에서 AWS 접근 없이 검증한다

2026-12-12 · 채택

## 배경

리소스가 정해지기 전부터 실행 가능한 검증 환경이 필요하다. 외부 PR이 변경할 수 있는 코드에 클라우드 권한을 제공하면 실제 인프라에 영향을 줄 수 있다.

## 결정

Terraform 루트 하나에서 AWS 공급자와 입력값을 정의한다. 실제 계정 번호는 기본값으로 두지 않는다. GitHub Actions는 읽기 권한으로 포맷, 백엔드 없는 초기화, 구성 검증과 모의 테스트만 수행한다. 액션은 커밋으로 고정하고 공급자 잠금 파일을 추적한다.

## 대가와 재검토 조건

모의 테스트는 AWS의 실제 권한, 서비스 할당량과 기존 인프라의 변경을 확인할 수 없다. 실제 리소스를 도입할 때 신뢰할 수 있는 실행 경로에서만 환경별 역할과 원격 상태를 사용하도록 설계한다.

[Terraform 공급자 모의 테스트](https://developer.hashicorp.com/terraform/language/tests/mocking)와 [GitHub Actions 보안 가이드](https://docs.github.com/en/actions/reference/security/secure-use)를 참고했다.
