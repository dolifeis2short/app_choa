# `choa.info` 프로젝트 공통 에이전트 규칙 (모든 채팅 공유)

이 프로젝트(`choa-info`, `stock-choa-info`, `fin-choa-info`, `doc-choa-info`, `app_choa`)의 모든 대화 세션은 아래 규칙을 반드시 따른다.

## 1. 기본은 GitHub 푸시 필수
- 코드 수정 및 로컬 테스트(빌드/린트/단위 테스트)가 완료되면, 다른 채팅 세션에서도 최신 코드를 즉시 이어받아 작업할 수 있도록 **기본적으로 `origin/main`에 커밋 및 푸시**한다.
- 푸시 전 `git fetch origin && git pull --rebase origin main`으로 다른 채팅에서 푸시한 최신 커밋과 충돌 없이 동기화한다.

## 2. 배포는 사용자가 직접 요청할 때만 진행 (자동 배포 금지)
- 사용자가 명시적으로 "배포해줘" 등 배포를 요청하지 않는 한 **운영 배포, GitHub Actions 배포 워크플로우 실행, 릴리스 APK 빌드 및 Drive 업로드를 절대 진행하지 않는다.**
- 4개 웹 저장소(`choa-info`, `stock-choa-info`, `fin-choa-info`, `doc-choa-info`)의 `.github/workflows/deploy.yml`은 **`workflow_dispatch` 전용(수동 배포)** 으로 유지한다 (`push: main` 트리거 추가 금지).

### 사용자가 배포를 직접 요청했을 때의 절차
1. **웹 서비스 배포** (`choa.info` / `stock.choa.info` / `fin.choa.info` / `doc.choa.info`):
   - `gh workflow run deploy.yml -R dolifeis2short/<repo>` 실행 후 `gh run watch`로 성공 및 헬스체크 확인.
2. **Android 앱(`app_choa`) 배포**:
   - 비공개 Drive 서명 키(`choa-release.jks`, `key.properties`) 존재 확인 후 서명 지문(`4f44de7b419ac644e6219284a8ea56bf14b3b4a599f14bc8a753d05d1516d209`) 검증.
   - `pubspec.yaml`(`version: x.y.z+build`)과 `lib/config/app_config.dart`(`appVersion`, `appBuildNumber`) 버전 동시 증가.
   - `flutter clean && flutter pub get && flutter analyze && flutter test && flutter build apk --release` 실행.
   - **APK 3곳 모두 동기화**:
     1. GitHub: `app_choa/deploy/app-choa-release.apk` 커밋 및 푸시
     2. Google Drive 프로젝트 폴더: `42. app_choa/deploy/app-choa-release.apk` (ID: `1V_60P4Mb9NX72w8u4fRs436zQLAwEq5h`)
     3. Google Drive 루트: `app-choa-release.apk` (ID: `1UO8kSUy2Bthqgq-eLjKqAWXYWDvcGnte`)

## 3. 공통 안전 및 품질 규칙
- **토스 Open API 토큰 1개 제한**: 개발 VM(Devbox)에서 `POST /oauth2/token`을 절대 호출하지 않는다 (운영 `stock-web` 토큰 즉시 만료).
- **비밀값 보호**: API 키, DB 비밀번호, SSH 키, 서명 키 비밀번호는 절대 채팅이나 로그에 출력하지 않는다.
- **PostgreSQL 코멘트**: 신규 테이블이나 컬럼을 추가할 때 반드시 `COMMENT ON TABLE / COLUMN`을 함께 작성한다.
- **상세 핸드오프 문서**: Google Drive `40. Project/CHOA_PROJECT_HANDOFF.md` (`11Kmhu6KDmUJFWqLO67b5FKrYB2dybqAG`) 참고.
