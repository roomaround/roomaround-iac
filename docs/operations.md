# 첫 리소스 도입 가이드

현재 자동화는 구성 검증까지 수행한다. 아래는 실제 리소스 변경을 시작할 때 사용할 절차다.

## 상태 저장소

1. 환경별 대상 계정과 상태를 보관할 계정을 정한다. 상태 버킷은 애플리케이션 리소스와 수명 주기가 다르므로 생성과 복구 절차를 별도로 기록한다.
2. S3 원격 상태를 사용할 때는 공개 접근 차단, 암호화, 버전 관리와 `use_lockfile = true`를 구성한다. 환경마다 상태 키와 권한을 분리한다.
3. 실제 값을 제외한 백엔드 선언을 코드에 추가한다. 초기화 시 환경별 설정을 외부에서 주입하고 인증에는 임시 자격 증명을 사용한다.
4. 환경마다 별도 작업 디렉터리나 `TF_DATA_DIR`을 사용한다. 기존 상태를 발견하면 원본과 대상의 소유자를 확인한 후 이전 여부를 판단한다.

## 변경 전후 확인

| 시점 | 확인할 사항 |
| --- | --- |
| plan 전 | AWS 호출 주체, 공급자의 허용 계정, 리전, 환경과 백엔드 키가 의도한 대상과 일치하는지 확인한다. |
| plan 검토 | 생성·변경·교체·삭제할 리소스 주소와 예상 비용, 중단 가능성, 복구 수단을 기록한다. |
| 적용 | 승인된 대상과 범위에서 검토한 plan을 사용한다. 코드나 상태가 바뀌면 plan을 다시 확인한다. |
| 적용 후 | 실제 리소스 상태와 영향을 받는 서비스의 동작을 확인한다. 데이터 손실 위험이 있으면 코드 되돌리기만으로 복구된다고 가정하지 않는다. |

계정 허용 목록은 AWS 공급자에만 적용된다. S3 백엔드가 어느 계정의 상태를 읽는지는 별도로 확인한다. 저장된 plan과 상태에는 민감한 값이 포함될 수 있으므로 공개 CI 아티팩트로 올리지 않는다.

## 공급자 갱신

버전 변경이 목적일 때만 `terraform init -backend=false -upgrade`를 실행한다. 공급자가 바뀌면 아래 명령으로 CI와 로컬 환경의 서명된 배포본을 확인하고 플랫폼별 체크섬을 기록한다. Linux 체크섬을 빠뜨리면 macOS에서 성공한 구성이 읽기 전용 잠금 파일을 사용하는 CI에서 실패할 수 있다.

```sh
terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64
```

잠금 파일의 공급자와 버전 차이를 확인하고 [검증 명령](../README.md)을 다시 실행한다.

[HashiCorp 스타일 가이드](https://developer.hashicorp.com/terraform/language/style), [S3 백엔드 설정](https://developer.hashicorp.com/terraform/language/backend/s3), [잠금 파일 관리](https://developer.hashicorp.com/terraform/language/files/dependency-lock)를 참고한다.
