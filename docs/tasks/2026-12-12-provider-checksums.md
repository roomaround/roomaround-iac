# macOS에서는 통과한 Terraform 검증이 Linux CI에서 실패한 이유

2026-12-12 · 해결 · AWS 공급자 잠금 파일

## 문제와 완료 조건

Terraform 1.14.1과 AWS 공급자 6.75.0을 사용했다. Apple Silicon Mac에서 초기화와 검증을 마쳤지만 [첫 Linux CI](https://github.com/roomaround/roomaround-iac/actions/runs/48983239828)는 초기화 다음 단계인 `terraform validate`에서 실패했다. 설치된 공급자와 잠금 파일의 체크섬이 일치하지 않았다.

## 대안과 판단

초기 잠금 파일에는 배포 압축 파일의 `zh:` 값들과 macOS ARM용 `h1:` 값 하나가 있었다. CI에서 잠금 파일을 다시 쓰게 하면 저장소에 Linux용 해시가 빠졌다는 사실을 놓치기 쉽다. 읽기 전용 검증을 유지하면서 개발자가 지원할 플랫폼을 명시했다.

## 변경과 검증

[공급자 갱신 절차](../operations.md)에 따라 macOS ARM·Intel, Linux AMD64, Windows AMD64를 대상으로 `terraform providers lock`을 실행했다. 버전 변경 없이 [세 개의 해시를 추가했다](https://github.com/roomaround/roomaround-iac/commit/68b628a).

```sh
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
terraform test
```

같은 읽기 전용 설정에서 [Linux CI 재검증](https://github.com/roomaround/roomaround-iac/actions/runs/48983369973)이 통과했다. 로컬에서도 모의 테스트 세 건이 통과했다. Windows와 Intel Mac은 배포본 체크섬만 확인했다. 실제 AWS 계정 접근이나 배포는 검증 범위에 포함하지 않았다.

[ADR 0001](../decisions/0001-validation.md)
