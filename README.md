# app_choa (choa.info 통합 앱 · Galaxy S24 Edition)

`https://choa.info` 공용 계정(PostgreSQL SSO)으로 로그인한 뒤, 최상단 서비스 메뉴(**홈 · Stock · Fin · Doc**)에서 각 GCP VM의 화면을 한 앱 안에서 전환하는 **하이브리드 Flutter 모바일 앱**입니다.

## 주요 기능

- **통합 로그인 & 공용 세션 공유** (`https://choa.info/api/login`, `GET /api/me`, `POST /api/logout`)
  - `choa.info`로 로그인해 발급된 `CHOA_SESSION_TOKEN` 쿠키를 **네이티브 Stock API(`stock.choa.info`)**와 **인앱 WebView(`Domain=.choa.info`)** 양쪽에 공유합니다.
  - 최근 로그인 아이디 자동 채움, 비밀번호 보기/숨기기, DB 콜드스타트 안내, 401 만료 자동 복구를 지원합니다.
- **최상단 서비스 스위처 (`MainShellScreen`)**
  - **`홈` (`HomeTab` — `choa.info`)**: 로그인 직후 표시되는 네이티브 포털 허브(실시간 Stock 자산 요약, 각 VM 바로가기, Stock 빠른 메뉴).
  - **`Stock` (`stock.choa.info` — 네이티브 5탭)**: 기존 Galaxy S24 네이티브 5탭 UI(`내 잔고` · `관심 종목` · `미국 ETF` · `차트` · `실시간 호가`)를 그대로 유지합니다.
  - **`Fin` (`ServiceWebViewTab` — `fin.choa.info`)**: `fin-web`을 공용 세션 쿠키로 자동 인증해 인앱 WebView(`?embed=1`)로 표시합니다.
  - **`Doc` (`ServiceWebViewTab` — `doc.choa.info`)**: `doc-web`을 공용 세션 쿠키로 자동 인증해 인앱 WebView(`?embed=1`)로 표시합니다.
- **Stock 네이티브 5탭 상세**
  - **내 잔고 (`PortfolioTab`)**: 미국 주식 + 달러 총 자산, 원화 환산액, 평가손익/수익률, 30초 LIVE 갱신.
  - **관심 종목 (`WatchlistTab`)**: 실시간 종목 검색, 즐겨찾기, 보유종목 가져오기, 텔레그램 급등락 알림(`±5% · ±10%`).
  - **미국 ETF (`EtfTab`)**: 지수·테마/종목 ETF 배율별 필터 및 구성 종목·섹터 상세 바텀시트.
  - **네이티브 캔들 차트 (`ChartTab` & `CandlestickChart`)**: 120Hz `CustomPainter` 캔들스틱/거래량 차트, 즐겨찾기 칩, AAPL 텔레그램 알림.
  - **실시간 호가 (`OrderbookTab`)**: 토스 WebSocket→SSE 중계 + 1초 갱신, 5호가/10호가 전환, 가운데 가격·등락률 표시, 실시간 체결.
- **계정 · 테마 설정 시트**: 라이트 / 다크 / 시스템 테마 전환(WebView 테마 자동 동기화) 및 통합 로그아웃.

## 프로젝트 구조

```text
app_choa/
├── lib/
│   ├── main.dart                         # 앱 진입점, 세션 복원, 테마 관리
│   ├── config/app_config.dart            # choa/stock/fin/doc 멀티 VM URL 및 쿠키 설정
│   ├── theme/app_theme.dart              # S24 Material 3 라이트/다크 테마 & 한국 주식 색상
│   ├── utils/formatters.dart             # USD/KRW, 수익률, 수량, 시간 포매터
│   ├── models/choa_models.dart           # 백엔드 REST/SSE API DTO 모델
│   ├── services/choa_api_client.dart     # choa.info 인증 + stock.choa.info REST/SSE 클라이언트
│   ├── widgets/
│   │   ├── candlestick_chart.dart        # 120Hz 네이티브 캔들+거래량 차트
│   │   └── common_widgets.dart           # LIVE 배지, 즐겨찾기, ETF 배지, 프로필 시트
│   └── screens/
│       ├── login_screen.dart             # choa.info 통합 네이티브 로그인 화면
│       ├── main_shell_screen.dart        # 상단 홈/Stock/Fin/Doc 스위처 + Stock 5탭 셸
│       ├── home_tab.dart                 # choa.info 네이티브 메인 허브
│       ├── service_webview_tab.dart      # Fin/Doc 공용 SSO 인앱 WebView
│       ├── portfolio_tab.dart            # 내 잔고
│       ├── watchlist_tab.dart            # 관심 종목 & 급등락 알림
│       ├── etf_tab.dart                  # 미국 ETF & 상세 바텀시트
│       ├── chart_tab.dart                # 캔들 차트 & AAPL 알림
│       └── orderbook_tab.dart            # 토스 WebSocket/SSE 실시간 호가 & 체결
├── deploy/
│   └── app-choa-release.apk              # 빌드된 Android 릴리즈 APK
└── test/widget_test.dart                 # 통합 로그인 · 홈/Stock/Fin/Doc · 5탭 위젯 테스트
```

## 빌드 및 테스트

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
