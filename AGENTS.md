# `choa.info` 프로젝트 공통 에이전트 규칙 (모든 채팅 공유)

이 프로젝트(`choa-info`, `stock-choa-info`, `fin-choa-info`, `doc-choa-info`, `work-choa-info`, `me-choa-info`, `app_choa`)의 모든 대화 세션은 아래 규칙을 반드시 따른다.

## 1. 기본은 GitHub 푸시 필수
- 코드 수정 및 로컬 테스트(빌드/린트/단위 테스트)가 완료되면, 다른 채팅 세션에서도 최신 코드를 즉시 이어받아 작업할 수 있도록 **기본적으로 `origin/main`에 커밋 및 푸시**한다.
- 푸시 전 `git fetch origin && git pull --rebase origin main`으로 다른 채팅에서 푸시한 최신 커밋과 충돌 없이 동기화한다.

## 2. 배포 정책 (웹·앱 모두 자동 순차 배포)
### 1) 웹 6개 저장소 (자동 순차 배포)
- 대상: `choa-info`, `stock-choa-info`, `fin-choa-info`, `doc-choa-info`, `work-choa-info`, `me-choa-info`
- 각 저장소의 `.github/workflows/deploy.yml`은 **`push: branches: [main]` + `workflow_dispatch`** 트리거로 동작하며, `main`에 푸시되면 자동으로 운영 VM에 배포된다 (`AGENTS.md`, `README.md`, `docs/**` 변경은 제외).
- 모든 워크플로우는 저장소별 고유 `concurrency.group`과 **`cancel-in-progress: false`** 로 설정되어 있으므로, 배포 중 추가 커밋이 발생해도 진행 중인 배포를 중단하지 않고 **순차적으로 안전하게 배포**한다.
- 신규 서버 파일(예: `server/*.mjs`)을 추가할 때는 반드시 해당 저장소의 `.github/workflows/deploy.yml` 내 검증/복사(`scp`, `cp`) 목록에도 함께 추가한다.

### 2) Android 앱(`app_choa`) (자동 순차 배포)
- `.github/workflows/deploy-apk.yml`이 **`push: branches: [main]` + `workflow_dispatch`** 트리거로 동작한다 (`deploy/**`, `AGENTS.md`, `README.md`, `docs/**`, `**/*.md` 변경은 제외).
- `concurrency.group: deploy-app-choa`, **`cancel-in-progress: false`** 로 연속 푸시 시에도 진행 중인 빌드를 끊지 않고 **순차적으로 빌드·배포**한다.
- GitHub Secrets(`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_PROPERTIES_BASE64`)에서 고정 서명 키를 복원해 서명 지문(`4f44de7b419ac644e6219284a8ea56bf14b3b4a599f14bc8a753d05d1516d209`)을 검증하고, 버전 자동 증가(`pubspec.yaml` + `lib/config/app_config.dart`) → `flutter analyze` → `flutter test` → `flutter build apk --release` → `deploy/app-choa-release.apk` 자동 커밋/푸시(`[skip ci]`)까지 수행한다.
- Google Drive 2곳(`1V_60P4Mb9NX72w8u4fRs436zQLAwEq5h`, `1UO8kSUy2Bthqgq-eLjKqAWXYWDvcGnte`) 자동 업로드는 GitHub Secrets(`GDRIVE_OAUTH_CLIENT_ID`, `GDRIVE_OAUTH_CLIENT_SECRET`, `GDRIVE_OAUTH_REFRESH_TOKEN`) 등록 시 자동으로 함께 실행된다.

## 3. 공통 안전 및 품질 규칙
- **토스 Open API 토큰 1개 제한**: 개발 VM(Devbox)에서 `POST /oauth2/token`을 절대 호출하지 않는다 (운영 `stock-web` 토큰 즉시 만료).
- **비밀값 보호**: API 키, DB 비밀번호, SSH 키, 서명 키 비밀번호는 절대 채팅이나 로그에 출력하지 않는다.
- **PostgreSQL 코멘트**: 신규 테이블이나 컬럼을 추가할 때 반드시 `COMMENT ON TABLE / COLUMN`을 함께 작성한다.
- **상세 핸드오프 문서**: Google Drive `40. Project/CHOA_PROJECT_HANDOFF.md` (`11Kmhu6KDmUJFWqLO67b5FKrYB2dybqAG`) 참고.
