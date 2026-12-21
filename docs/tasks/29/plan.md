# 개발 ECR과 OIDC 배포 권한 실환경 검증

상태: 완료 · 갱신: 2026-12-21

## 완료 조건

[명세](spec.md)의 조건을 현재 develop의 IaC, 승인된 환경의 읽기 전용 조회 및 이전 배포와 대조한다.

## 진행 상황

- [x] 원격, 브랜치, 시작 HEAD 및 원격 develop 일치와 이슈 범위를 확인했다.
- [x] 최신 CI와 실제 HTTPS revision, ECR 이미지 보존을 대조했다.
- [x] 역할 신뢰 정책, 인스턴스, 배포 문서와 허용·거부 시뮬레이션을 실행했다.
- [x] 검증 결과, 미검증 범위와 저장소 검사 결과를 기록했다.

## 검증 기준

2026-12-21 16시대 KST에 서울(ap-northeast-2) dev 환경을 조회했다. 시작 HEAD와 원격 develop은 모두 `4705e1764eea0aa02ec67be9da2859669f6a8f1f`이며, 종료 전에도 원격 develop을 재확인했다. 승인된 기존 공유 계정의 프로필에 대해 `sts get-caller-identity`의 Account와 기존 계정 기록을 대조한 뒤 일치할 때만 대상 리소스를 조회했다.

- [원 IaC PR #17](https://github.com/roomaround/roomaround-iac/pull/17)의 develop 병합 [Verify](https://github.com/roomaround/roomaround-iac/actions/runs/50642173269)와 현행 develop의 [Verify](https://github.com/roomaround/roomaround-iac/actions/runs/50746532373)가 모두 성공했다.
- [백엔드 PR #77](https://github.com/roomaround/roomaround-be/pull/77)의 병합 [Verify](https://github.com/roomaround/roomaround-be/actions/runs/50648295495)는 성공했으며 당시 배포 세 작업은 생략됐다. 이후 [첫 실제 배포](https://github.com/roomaround/roomaround-be/actions/runs/50652429360)의 Verify, DB 검사, 이미지 게시와 배포 작업은 모두 성공했다.
- 아래 최신·직전 CI에서도 verify, migrate, publish, deploy 작업 각각의 성공과 OIDC 자격 증명 설정, ARM64 이미지 게시, 배포 요청 및 revision 검사 단계의 성공을 확인했다. 최신 CI 커밋은 조회 종료 시점에도 백엔드 원격 develop과 일치했다.

| 배포 | 백엔드 커밋 | CI | ECR SHA 태그 |
| --- | --- | --- | --- |
| 현재 | `163eb38af67ca9c43efe06286bcfc889a0283fdc` | [Verify](https://github.com/roomaround/roomaround-be/actions/runs/50746549975) 성공 | 존재 |
| 직전 정상 | `1483c40058a0124e6117f7d6d363eba5e8c833d8` | [Verify](https://github.com/roomaround/roomaround-be/actions/runs/50742816422) 성공 | 존재 |
| 첫 정상 | `33edd6cd4f9eea28bdd24340951b8e197a72248c` | [Verify](https://github.com/roomaround/roomaround-be/actions/runs/50652429360) 성공 | 존재 |

## ECR과 실제 응답

- `describe-repositories`와 `get-lifecycle-policy`로 `roomaround-dev-api`의 동일 계정·리전, `IMMUTABLE` 및 예외 없음, push 시각 기준 미태그 이미지 7일 만료 규칙 한 개를 확인했다. [이미지 IaC](../../../modules/dev-delivery/images.tf)와 일치하며 저장소 정책은 없었다.
- `describe-images`에서 표의 세 커밋 태그가 유효한 이미지 다이제스트에 연결되어 있고 현재와 직전 정상 이미지의 다이제스트가 서로 다름을 확인했다. 실제 태그 덮어쓰기 요청이나 만료 실행은 수행하지 않았다. [ECR 태그 불변성](https://docs.aws.amazon.com/AmazonECR/latest/userguide/image-tag-mutability.html) 및 [수명 주기 규칙](https://docs.aws.amazon.com/AmazonECR/latest/userguide/lifecycle_policy_parameters.html)을 따른다.
- [백엔드 배포 검증 코드](https://github.com/roomaround/roomaround-be/blob/163eb38af67ca9c43efe06286bcfc889a0283fdc/scripts/release.py)와 같은 보호 경로 `GET /api/v1/members/me`를 인증 정보 없이 공개 HTTPS로 호출했다. 기본 인증서 검증이 성공했고 HTTP 401, 최신 CI와 같은 `X-Roomaround-Revision`, 양수의 배포 완료 헤더를 확인했다. revision과 ECR 태그의 일치를 확인했으며 실행 중인 컨테이너의 실제 다이제스트를 직접 조사하지 않았다.

## 역할과 SSM 구성

- `get-role`, `list-role-policies`, `list-attached-role-policies`, `get-role-policy`로 publish, deploy, migrate, api 네 역할의 신뢰와 인라인 정책 전체를 [OIDC](../../../modules/dev-delivery/identity.tf), [이미지](../../../modules/dev-delivery/images.tf), [배포](../../../modules/dev-delivery/deploy.tf), [실행 설정](../../../modules/dev-delivery/runtime.tf), [호스트](../../../access/host.tf) IaC와 대조했다. 정책 내용이 일치했고 연결된 관리형 정책과 권한 경계는 없었다.
- publish, deploy, migrate의 신뢰는 각각 GitHub OIDC 공급자와 `sts:AssumeRoleWithWebIdentity` 한 개를 허용했다. `StringEquals`의 STS 수신자(`sts.amazonaws.com`), 소유자·저장소 숫자 ID를 포함한 subject, 저장소 ID, `refs/heads/develop`, 해당 역할의 `.github/workflows/{역할}-dev.yml@refs/heads/develop`이 GitHub 저장소 메타데이터와 IaC에 정확히 일치했다. 다른 저장소·브랜치·PR subject·워크플로는 이 동등 조건을 충족하지 못한다. 실제 부정 STS 요청은 실행하지 않았다.
- [백엔드 Verify](https://github.com/roomaround/roomaround-be/blob/163eb38af67ca9c43efe06286bcfc889a0283fdc/.github/workflows/verify.yml)와 세 재사용 워크플로에서 develop push 및 배포 활성화 조건, 역할별 OIDC 권한 부여와 서울 리전 사용을 확인했다.
- `describe-instances`의 Name, Project, Environment, ManagedBy 네 태그가 일치하는 EC2 한 대는 실행 중이며 전용 프로필을 사용했다. `get-instance-profile`의 연결 역할은 api 하나이고 신뢰 주체는 EC2 서비스였다. `describe-instance-information`에서 해당 관리 노드의 Online과 SSM Agent 요구 버전(3.3.2746.0 이상)을 확인했다.
- `describe-document`, `get-document`, `describe-document-permission`으로 `roomaround-dev-release`의 소유 계정, 활성 Command 문서, 기본·최신 버전 일치 및 외부 공유 없음과 기본 문서 내용을 확인했다. 배포 IaC와 일치하는 schema 2.2, ImageDigest 형식 검증, ENV_VAR 보간, 고정 배포 실행 파일과 600초 제한을 사용했다.

## IAM 권한 시뮬레이션

실제 역할에 연결된 정책을 `iam simulate-principal-policy`로 검사했다. 범위 밖 저장소·인스턴스는 합성 식별자를 시뮬레이션 입력으로 사용했다. 태그와 인스턴스 출처 조건도 입력으로 제공했다. 아래 결과는 40개 시나리오, 75개 작업별 결정의 첫 검사 결과다. 허용 기대 15건 중 14건이 allowed, 거부 기대 60건 모두 implicitDeny였다. 나머지 허용 기대 1건은 implicitDeny였다.

| 역할 | 허용 확인 | 거부 확인 |
| --- | --- | --- |
| publish | ECR 토큰, 지정 ECR 레이어 업로드 및 이미지 게시·조회 | 다른 ECR의 동일 작업, 이미지·저장소 삭제, 수명 주기·태그 불변·저장소 정책 변경, 배포 문서·인스턴스 명령, 앱·이행 설정 조회 |
| deploy | 지정 문서와 태그 일치 인스턴스의 SendCommand 각각 | 프로젝트 불일치, 환경 불일치, 태그 없음, 태그가 같은 다른 합성 인스턴스, AWS-RunShellScript, 문서 갱신·삭제, ECR 토큰·게시·조회와 앱·이행 설정 조회 |
| migrate | 이행 설정 GetParameter | 앱 설정 조회, ECR 토큰·게시·조회, 배포 문서·인스턴스 명령 |
| api | ECR 토큰, 지정 ECR 레이어 및 이미지 읽기 | 다른 ECR 읽기, 레이어 업로드·이미지 게시·삭제, 배포 문서·인스턴스 명령, 이행 설정 조회, 다른 인스턴스 또는 출처 조건 없는 앱 설정 조회 |

네 역할 모두 앱 설정의 PutParameter, DeleteParameter, GetParameterHistory가 거부됐다. 저장소와 배포 권한의 허용·거부 결정은 모두 기대와 일치했다. SendCommand는 문서와 대상 인스턴스 각각에 대해 평가했으며 실제 명령을 실행하지 않았다.

api의 지정 인스턴스 출처를 입력한 앱 설정 GetParameter 허용 사례가 기대와 달리 거부됐다. 인라인 정책과 지정 인스턴스 값의 일치를 확인했고, 해당 실제 정책만 사용한 `simulate-custom-policy`에서도 같은 결과였다. 출처 조건 키의 대소문자 및 컨텍스트 값 유형을 바꿔 재검사해도 거부됐다. 진단용 합성 정책에서 조건 키만 다른 키로 바꾸거나 조건을 제거했을 때에는 허용됐다. 조건 키의 시뮬레이션 평가 차이가 의심되지만 원인은 확정할 수 없다. [#9의 실제 호스트 조회 기록](../9/plan.md)과 이번 정상 배포 증거는 별도로 유지한다. 현재 호스트 세션으로 설정 조회를 재현하는 것은 추후 승인 범위다.

## 로컬 검사와 남은 검증

- Terraform 1.14.1의 `fmt -check -recursive`, 세 루트의 `init -backend=false -input=false -lockfile=readonly`, `validate`, `test` 통과. 모의 테스트 36건(앱 22, bootstrap 5, access 9), `python3 -B scripts/test_init_state.py` 10건이 통과했다. 고정 의존성을 사용한 `scripts/test_check_docs.py` 6건과 `scripts/check_docs.py` 문서·Wiki 생성 검사도 통과했다.
- 실제 태그 충돌, 이미지 만료, 외부 PR·잘못된 OIDC 조건의 STS 거절, SSM 명령과 호스트 설정 조회 재실행은 범위 밖이다. 공유 OIDC 공급자 자체도 재조회하지 않았다. 역할 신뢰의 공급자와 수신자 일치 및 기존 실제 CI의 역할 전환 성공을 확인했다. [IAM 시뮬레이터](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)는 실제 서비스 요청을 실행하지 않으며 역할 신뢰, 리소스 기반 정책과 실세션 등의 모든 평가 경로를 재현할 수 없다.
- 실제 실패 복구는 [백엔드 #26의 후속 검증](https://github.com/roomaround/roomaround-be/blob/163eb38af67ca9c43efe06286bcfc889a0283fdc/docs/tasks/26/plan.md)과 [원 IaC #8](../8/plan.md)에 남아 있다. 별도 승인 후 호환 스키마의 이전 다이제스트로 복구되고 HTTPS revision이 직전 정상 커밋과 일치하는지 검증해야 한다. 현재 확인한 이미지 존재는 복구 가능성의 전제 조건이다.

## 회고

실시간 HTTPS revision, 이미지 존재, CI 작업 성공 및 정책 시뮬레이션을 각각 증거로 남긴다. 읽기 전용 범위의 검사는 완료했으며 호스트 설정 조회의 허용 시뮬레이션 불일치와 실패 복구는 별도 검증이 필요하다. 계정·리소스 식별자, 정책 원문, 비밀값과 상태를 작업 기록에 포함하지 않았으며 실제 AWS 변경, 배포, DNS 및 DB 변경은 수행하지 않았다.
