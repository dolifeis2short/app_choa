# stock_app_choa (Choa Stock · Native Galaxy S24 Edition)

`https://stock.choa.info` 의 Spring Boot REST · SSE API와 직접 통신하는 **100% 네이티브 Flutter Android / iOS 앱**입니다. WebView 없이 로그인부터 내 잔고, 관심 종목, 미국 ETF, 캔들 차트, 실시간 호가, 텔레그램 알림까지 모든 화면과 버튼을 Galaxy S24 화면 비율과 한 손 조작에 맞춰 네이티브 UI로 구현했습니다.

## 주요 기능

- **네이티브 로그인 & 세션 유지** (`POST /api/login`, `GET /api/me`, `GET /api/main/profile`, `POST /api/logout`)
  - 서버 세션 쿠키(`CHOA_SESSION_TOKEN`)를 기기에 안전하게 저장해 앱 재실행 시 자동 로그인을 지원합니다.
  - 최근 로그인 아이디 자동 채움, 비밀번호 보기/숨기기, DB 콜드스타트 안내, 401 만료 자동 복구를 지원합니다.
- **내 잔고 (`PortfolioTab`)** (`GET /api/main/portfolio`)
  - 토스증권 미국 주식 + 달러 총 자산, 원화 환산액(환율 포함), 평가손익/수익률, USD·KRW 주문 가능 현금, 보유 미국 주식 목록을 제공합니다.
  - 30초 LIVE 자동 갱신 및 당겨서 새로고침(Pull-to-Refresh), 종목 탭 시 상세 차트 즉시 이동을 지원합니다.
- **관심 종목 (`WatchlistTab`)** (`GET/POST/DELETE /api/main/watchlist`, `POST /import-holdings`, `GET /api/main/stocks/search`, `/api/main/alerts/watchlist`)
  - 미국 종목 실시간 검색(300ms 디바운스) 및 빠른 검색 칩, 즐겨찾기(★) 토글, 토스 보유종목 일괄 가져오기, 30초 LIVE 자동 갱신을 지원합니다.
  - 텔레그램 급등·급락 알림(`±5% · ±10%`) ON/OFF, 테스트 전송, 오늘 발송 이력 초기화를 지원합니다.
- **미국 ETF (`EtfTab`)** (`GET /api/main/stocks/etfs`, `GET /api/main/stocks/etfs/{symbol}/detail`)
  - 지수·테마 ETF / 종목 ETF 1단 분류 및 4배 ~ -3배 · 그외 배율별 필터, 추천 키워드, 무한 더 보기 페이지네이션을 제공합니다.
  - 네이티브 바텀시트(`DraggableScrollableSheet`)로 운용사, 연 보수, 기초자산 차트 바로가기, 주요 구성 종목(비중 바 + 차트 이동), 섹터 비중을 표시합니다.
- **네이티브 캔들 차트 (`ChartTab` & `CandlestickChart`)** (`GET /api/main/stocks/{symbol}/chart`, `/api/main/alerts/apple`)
  - 120Hz 네이티브 `CustomPainter` 기반 캔들스틱 + 거래량 차트, 터치/드래그 크로스헤어 OHLCV 조회, 확대/축소/좌우 이동, 일봉(1D)/분봉(1M), 60/120/200봉 선택을 지원합니다.
  - `AAPL` 조회 시 텔레그램 시세 알림(ON/OFF, 1/5/15/60분 주기, 미국 장 시간 전용, 테스트 전송) 설정 카드를 제공합니다.
- **실시간 호가 (`OrderbookTab`)** (`GET /api/main/stocks/{symbol}/orderbook`, `GET /api/main/stocks/{symbol}/orderbook/stream`)
  - `stock.choa.info` 백엔드가 토스증권 Open API WebSocket(`wss://openapi-ws.tossinvest.com/ws/v1`, `orderbook:us` · `trade:us`)을 단일 공유 연결로 중계하여 SSE 스트림으로 실시간 전달합니다.
  - 매도/매수 호가 잔량 막대, 스프레드, 총 매도/매수 잔량 비율 바, 실시간 체결 내역, `차트` 탭과 종목 연동, 백그라운드/탭 비활성 시 자동 연결 해제를 지원합니다.
- **계정 · 테마 설정 시트**: 라이트 / 다크 / 시스템 테마 전환 및 로그아웃을 지원합니다.

## 프로젝트 구조

```text
app_choa/
├── lib/
│   ├── main.dart                         # 앱 진입점, 세션 복원, 테마 관리
│   ├── config/app_config.dart            # stock.choa.info API URL 및 폴링 주기
│   ├── theme/app_theme.dart              # S24 Material 3 라이트/다크 테마 & 한국 주식 색상
│   ├── utils/formatters.dart             # USD/KRW, 수익률, 수량, 시간 포매터
│   ├── models/choa_models.dart           # 백엔드 REST/SSE API DTO 모델
│   ├── services/choa_api_client.dart     # 쿠키 세션 기반 REST & SSE API 클라이언트
│   ├── widgets/
│   │   ├── candlestick_chart.dart        # 120Hz 네이티브 캔들+거래량 차트
│   │   └── common_widgets.dart           # LIVE 배지, 즐겨찾기, ETF 배지, 프로필 시트
│   └── screens/
│       ├── login_screen.dart             # 네이티브 로그인 화면
│       ├── main_shell_screen.dart        # 5탭 하단 네비게이션 셸
│       ├── portfolio_tab.dart            # 내 잔고
│       ├── watchlist_tab.dart            # 관심 종목 & 급등락 알림
│       ├── etf_tab.dart                  # 미국 ETF & 상세 바텀시트
│       ├── chart_tab.dart                # 캔들 차트 & AAPL 알림
│       └── orderbook_tab.dart            # 토스 WebSocket/SSE 실시간 호가 & 체결
├── deploy/
│   └── app-choa-release.apk              # 빌드된 Android 릴리즈 APK
└── test/widget_test.dart                 # 로그인 · 5탭 · 차트 · SSE 호가 위젯 테스트
```

## 빌드 및 테스트

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
