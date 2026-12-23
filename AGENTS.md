# `choa.info` 프로젝트 공통 에이전트 규칙 (모든 채팅 공유)

이 프로젝트(`choa-info`, `stock-choa-info`, `fin-choa-info`, `doc-choa-info`, `work-choa-info`, `me-choa-info`, `app_choa`)의 모든 대화 세션은 아래 규칙을 반드시 따른다.

## 1. 기본은 GitHub 푸시 필수
- 코드 수정 및 로컬 테스트(빌드/린트/단위 테스트)가 완료되면, 다른 채팅 세션에서도 최신 코드를 즉시 이어받아 작업할 수 있도록 **기본적으로 `origin/main`에 커밋 및 푸시**한다.
- 푸시 전 `git fetch origin && git pull --rebase origin main`으로 다른 채팅에서 푸시한 최신 커밋과 충돌 없이 동기화한다.

## 2. 배포 정책 (웹 자동 순차 배포 / 앱 수동 배포)
### 1) 웹 6개 저장소 (자동 순차 배포)
- 대상: `choa-info`, `stock-choa-info`, `fin-choa-info`, `doc-choa-info`, `work-choa-info`, `me-choa-info`
- 각 저장소의 `.github/workflows/deploy.yml`은 **`push: branches: [main]` + `workflow_dispatch`** 트리거로 동작하며, `main`에 푸시되면 자동으로 운영 VM에 배포된다 (`AGENTS.md`, `README.md`, `docs/**` 변경은 제외).
- 모든 워크플로우는 저장소별 고유 `concurrency.group`과 **`cancel-in-progress: false`** 로 설정되어 있으므로, 배포 중 추가 커밋이 발생해도 진행 중인 배포를 중단하지 않고 **순차적으로 안전하게 배포**한다.
- 신규 서버 파일(예: `server/*.mjs`)을 추가할 때는 반드시 해당 저장소의 `.github/workflows/deploy.yml` 내 검증/복사(`scp`, `cp`) 목록에도 함께 추가한다.

### 2) Android 앱(`app_choa`) 배포 (수동 요청 시에만)
- 사용자가 명시적으로 "앱 배포해줘" 등 배포를 요청할 때만 릴리스 APK 빌드 및 Drive 업로드를 진행한다.
- 절차:
  1. 고정 서명 키(`choa-release.jks`, `key.properties`) 존재 확인 후 서명 지문(`4f44de7b419ac644e6219284a8ea56bf14b3b4a599f14bc8a753d05d1516d209`) 검증.
  2. `pubspec.yaml`(`version: x.y.z+build`)과 `lib/config/app_config.dart`(`appVersion`, `appBuildNumber`) 버전 동시 증가.
  3. `flutter clean && flutter pub get && flutter analyze && flutter test && flutter build apk --release` 실행.
  4. **APK 3곳 모두 동기화**:
     - GitHub: `app_choa/deploy/app-choa-release.apk` 커밋 및 푸시
     - Google Drive 프로젝트 폴더: `42. app_choa/deploy/app-choa-release.apk` (ID: `1V_60P4Mb9NX72w8u4fRs436zQLAwEq5h`)
     - Google Drive 루트: `app-choa-release.apk` (ID: `1UO8kSUy2Bthqgq-eLjKqAWXYWDvcGnte`)

## 3. 공통 안전 및 품질 규칙
- **토스 Open API 토큰 1개 제한**: 개발 VM(Devbox)에서 `POST /oauth2/token`을 절대 호출하지 않는다 (운영 `stock-web` 토큰 즉시 만료).
- **비밀값 보호**: API 키, DB 비밀번호, SSH 키, 서명 키 비밀번호는 절대 채팅이나 로그에 출력하지 않는다.
- **PostgreSQL 코멘트**: 신규 테이블이나 컬럼을 추가할 때 반드시 `COMMENT ON TABLE / COLUMN`을 함께 작성한다.
- **상세 핸드오프 문서**: Google Drive `40. Project/CHOA_PROJECT_HANDOFF.md` (`11Kmhu6KDmUJFWqLO67b5FKrYB2dybqAG`) 참고.
