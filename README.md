# app_choa

`https://choa.info` 를 호출하여 표시하는 Flutter 기반 Android / iOS 크로스플랫폼 WebView 웹앱 브라우저입니다.

## 주요 기능

- **내장 WebView 브라우저**: 앱 실행 시 `https://choa.info` 를 자동으로 로드하며 JavaScript를 지원합니다.
- **당겨서 새로고침 (Pull-to-Refresh)**: 페이지 최상단에서 아래로 당기면 `RefreshProgressIndicator`와 함께 현재 페이지를 새로고침합니다.
- **브라우저 네비게이션 바**: 뒤로, 앞으로, 홈(`choa.info`), 새로고침, 외부 브라우저 열기 버튼을 제공합니다.
- **실시간 로딩 표시**: 상단 진행률 바(`LinearProgressIndicator`)와 현재 페이지 제목/도메인(HTTPS 보안 아이콘 포함)을 표시합니다.
- **Android 뒤로 가기 지원**: 웹페이지 히스토리가 있으면 이전 페이지로 이동하고, 첫 페이지에서는 2초 내 두 번 눌러 앱을 종료합니다.
- **외부 스킴 처리**: `tel:`, `mailto:` 등 비-HTTP(S) 링크는 OS 기본 앱으로 안전하게 연결합니다.
- **오프라인 / 오류 화면**: 페이지 로드 실패 시 오류 안내 및 `다시 시도` / `홈으로` 버튼을 제공합니다.
- **시스템 테마 지원**: 기기 설정에 맞춰 라이트/다크 Material 3 테마를 자동 적용합니다.

## 프로젝트 구조

```text
app_choa/
├── lib/
│   ├── main.dart                         # 앱 진입점 및 테마 설정
│   ├── config/
│   │   └── app_config.dart               # choa.info 기본 URL 및 상수
│   ├── screens/
│   │   └── choa_browser_screen.dart      # WebView 브라우저 메인 화면
│   └── widgets/
│       ├── browser_bottom_bar.dart       # 하단 브라우저 네비게이션 툴바
│       ├── pull_to_refresh_container.dart # WebView 당겨서 새로고침 래퍼
│       └── web_error_view.dart           # 로드 오류 대체 화면
├── deploy/
│   └── app-choa-release.apk              # 빌드된 Android 릴리즈 APK
├── test/
│   └── widget_test.dart                  # 위젯 및 설정 테스트
├── android/                              # Android 네이티브 설정 (INTERNET 권한 포함)
├── ios/                                  # iOS 네이티브 설정 (Info.plist)
└── pubspec.yaml
```

## 실행 및 빌드 방법

### 사전 요구사항

- Flutter SDK (3.x 이상)
- Android Studio / Android SDK (Android 빌드 시)
- Xcode & CocoaPods (iOS 빌드 시, macOS 필요)

### 의존성 설치 및 실행

```bash
flutter pub get
flutter run
```

### 정적 분석 및 테스트

```bash
flutter analyze
flutter test
```

### Android APK 빌드

```bash
flutter build apk --release
```

### iOS 빌드 (macOS)

```bash
flutter build ios --release
```
