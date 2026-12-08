---
id: 20261208-2132-apps-in-toss-bokki-plan
created_at: 2026-12-08T21:32:00+09:00
status: blocked
title: BOKKI Plan 앱인토스(Apps in Toss) 1호 미니앱 — MVP 범위·WebView SDK 3.x 구조·결제/정산/심사 준비
from: 비야
request_id: TOS1208A01
basis: 대표 직접 지시(2026-12-08 "BOKKI Plan을 앱인토스 1호 미니앱으로 준비") + 대표 지시(2026-12-08 "가격 정책은 애플과 동일"). 공식 문서 조사는 비야(2026-12-08).
---

## 0. 이 문서의 성격

- **설계·지시서다.** 코드는 이 문서를 읽은 세션이 `## 11. 작업 순서`대로 만든다. 다만 **콘솔 등록, mTLS 인증서 발급·업로드, 사업자·정산 정보 입력, 인앱 상품 등록, 검수 요청·출시, 프로덕션 배포, 결제 활성화, 가격 확정**은 지시서에 적혀 있어도 실행하지 않고 「대표 확인 필요」로 회신한다(브리지 README 6절, `AGENTS.md` 7절). 이 문서는 그 승인을 대신하지 않는다.
- 여기 적은 앱인토스·토스 API 사실은 **2026-12-08에 공식 문서에서 읽은 것**이다. 읽지 못했거나 문서에 없던 것은 `## 14. 확인하지 못한 것`에 따로 적었다. 추정을 사실처럼 쓰지 않는다.
- 저장소가 공개이므로 **개인사업자 상호·사업자등록번호·실명·연락처·계정·실제 요청 도메인·인증서·키·실제 좌표**는 적지 않는다(`AGENTS.md` 8절). 사업자 관련 값은 콘솔에 대표가 직접 넣는다.

---

## 1. 확인한 공식 사실 (2026-12-08 조사)

### 1-1. 플랫폼·계정

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 콘솔 가입 조건 | **만 19세 이상** + 본인 명의로 로그인된 토스 앱 | `guide/operation/console-workspace` 1절 |
| 워크스페이스 | **사업자당 1개**. 제작자 이름은 공백 포함 10자 이내(한글·영문·숫자) | 같은 문서 2절 |
| 미니앱 사용 연령 | **지금 앱인토스는 만 19세 이상 사용자에게만 제공**한다. 「사용 연령」 항목이 고정값 | 같은 문서 5-1 「사용 연령」 |
| 토스앱 QR 테스트 조건 | 토스 앱 로그인 + 워크스페이스 멤버 + **만 19세 이상** | 같은 문서 5-1 「토스앱 테스트하기」 |
| 앱 유형 | 게임 / **비게임**. BOKKI Plan은 비게임(여행·가계부) | 같은 문서 4절 |

> 대표가 콘솔 신청을 마쳤다는 것은 대표 전언이다. 콘솔 상태는 로그인 없이 확인할 수 없어 이 문서에서 검증하지 않았다.

### 1-2. SDK — WebView SDK 3.x (Granite 런타임)

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 두 SDK | WebView SDK / React Native SDK, 둘 다 공통 런타임 레이어 **`Granite`** 사용 | `documentation/integration/getting-started` |
| 패키지 | `@apps-in-toss/web-framework`. npm 최신 **3.12.2**(2026-12-07 게시) | npm 패키지 페이지 |
| 설정 파일 | SDK 3.x는 **`apps-in-toss.config.ts`**(2.x의 `granite.config.ts`를 대체) | `documentation/integration/sdk-3.x` |
| 2.x → 3.x 이름 변경 | `webViewProps`→`webView`, `outdir`→`webBundleDir`, `brand.displayName`·`brand.icon` 삭제, `web.commands` 삭제(빌드·개발 서버는 `package.json` 스크립트) | 같은 문서 |
| 3.x 되돌림 | 3.x 번들을 출시하면 **2.x로 롤백 불가**. QR 테스트를 충분히 한 뒤 출시 | 같은 문서 「유의사항 1」 |
| 서비스 Origin | 3.1.0 이상: `*.apps.tossmini.com`(실서비스)·`*.private-apps.tossmini.com`(QR 테스트). 3.0.0~3.0.x: `*.web.tossmini.com`·`*.private-web.tossmini.com`. 섞일 수 있으면 **네 도메인 모두** CORS 허용 목록에 등록 | 같은 문서 「유의사항 2」 |
| 테스트 환경 | 3.x는 샌드박스 앱 없이 로컬 브라우저(AIT Devtools, API mock)로 확인. 실제 동작은 콘솔 QR로 토스 앱에서 확인 | 같은 문서 「유의사항 3」 |
| API 형태 | 3.0부터 **도메인 객체** 중심(`Device.getLocation`, `TossAuth.login`, `TossPay.authorize`, `User.getAnonymousKey`, `IAP`, `Storage`, `TossAds` 등). 2.x 개별 함수는 deprecated지만 동작 | `documentation/sdk/v3` |
| 도메인 멤버의 실패 | 지원하지 않는 토스 앱 버전에서 `UNSUPPORTED_APP_VERSION`·`UNSUPPORTED_OS_VERSION` 코드를 가진 **에러를 던진다**(2.x 함수는 `undefined`·`'ERROR'` 반환). `error.code`로 분기 | 같은 문서 |
| TDS(토스 디자인 시스템) | `@toss/tds-mobile` + `@toss/tds-mobile-ait` + `@emotion/react@^11` + `react@^18`·`react-dom@^18` 설치로 TDS 컴포넌트 사용 | `ai-vibe-coding/tutorials/webview` 3절 |

### 1-3. 사용자 식별 — 익명 키 우선, 토스 로그인은 선택

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 권장 경로 | **`User.getAnonymousKey()`** — 로그인 화면·서버 연동·동의 절차 없이 미니앱 사용자 식별키 `{ type:'HASH', hash }` 획득. 토스앱 5.232.0 이상 | `documentation/common/authentication/hash-key` |
| 키의 성질 | 미니앱별 고유, 같은 미니앱 안에서 같은 사용자는 **앱 삭제·기기 변경에도 같은 값**. 미니앱이 다르면 다른 값 | 같은 문서 |
| 서버 전달 | `x-anon-key` 헤더로 서버 API에 전달(프로모션·스마트 발송·토스페이 등). 서버는 「익명 사용자 식별 키 검증하기 API」로 유효성 확인 | 같은 문서 |
| 토스 로그인 | `TossAuth.login()`(= `appLogin`)이 **인가 코드(10분·1회용)** 만 준다. 토큰 교환·사용자 정보 조회는 **서버에서만** | `documentation/common/authentication/toss-login` |
| 토스 로그인 서버 | `POST /api-partner/v1/apps-in-toss/user/oauth2/generate-token` → AccessToken(1시간)·RefreshToken(14일). `GET .../login-me` → `userKey`(앱 단위) + 개인정보(암호화, `AAD`·복호화 키 필요) | 같은 문서 / `api/toss-login` |
| 로그인 제약 | 비게임 가이드: **토스 로그인이 아닌 자사 로그인·기타 로그인 방식은 제공하지 않는다** | `checklist/app-nongame` 「토스 로그인」 |

> BOKKI Plan은 지금 **연동 키 + PIN**으로 서버에 붙는다. 그 화면을 미니앱에 그대로 내면 비게임 가이드의 「자사 로그인 금지」에 걸린다. 그래서 미니앱은 **익명 키로 시작**하는 것이 맞다(`## 5`).

### 1-4. 인앱 결제 (디지털 상품)

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 결제 주체 | 인앱 결제는 **앱마켓(애플/구글) 결제창**으로 이뤄진다. 수수료 = **앱마켓 15%**(현재, 매출에 따라 30% 가능) + **토스 5%**(CBT 기간 0%) | `guide/monetization/in-app-payment`, `guide/settlement` |
| 상품 유형 | 소모품 / **비소모품** / 자동 갱신 구독. 비게임 미니앱 상품 **최대 30개** | 같은 문서 「3) 인앱 상품 등록하기」 |
| 가격 입력 | **공급가(VAT 제외)** 를 넣으면 **판매가 = 공급가 + 부가세**가 자동 계산된다. 공급가는 **10원 단위**, 최소 400원 ~ 최대 1,400,000원. 판매가를 먼저 넣어 공급가를 역산하는 기능은 없다 | 같은 문서 「공급가·판매가」 |
| 상품 이미지 | 1024 × 1024px | 같은 문서 |
| 상품명 | 실제 제공 내용과 일치. 정해진 이용 기간이 있는데 「무제한」 표기 금지 | 같은 문서 |
| SDK 흐름 | `IAP.getProductItemList` → `IAP.createOneTimePurchaseOrder(sku, { options: { processProductGrant } })` → 콜백에서 지급 성공 시 `true` → `onEvent type:"success"` → cleanup 함수 호출 | 같은 문서 「정상 결제 흐름」 |
| 미결 주문 | `IAP.getPendingOrders` → `orderId`·`sku`로 재지급(중복 지급 방지) → `IAP.completeProductGrant`. 실패면 완료 처리하지 않고 남긴다 | 같은 문서 「미결 주문 복구 흐름」 |
| 완료·환불 확인 | `IAP.getCompletedOrRefundedOrders` | 같은 문서 |
| 서버 검증 | `POST /api-partner/v1/apps-in-toss/order/get-order-status` (mTLS, `pay-apps-in-toss-api.toss.im`). `x-toss-user-key` 또는 `x-anon-key`를 보내면 `purchaserMatched`(true/false/**null**)로 구매자 일치 확인. **null은 일치가 아니다** | 같은 문서 「구매자 검증하기」 |
| 환불 | 애플: **전적으로 애플이 판정**, 파트너는 승인·거절 불가(상태만 조회). 구글: 콘솔에서 승인·반려 | 같은 문서 「마켓별 환불 정책」 |
| 결제 알림 URL | 콘솔에서 상태 변경 알림을 받을 URL 등록 가능(선택 Basic Auth). 구독용 | 같은 문서 「4) 결제 알림 URL」 |
| 토스페이 | 실물·비디지털 결제용. 비게임 가이드: **토스페이 외 다른 결제 수단 금지**, 인앱 결제와 구분 | `checklist/app-nongame` |

### 1-5. 서버 API · mTLS

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 인증 | 파트너 서버 API는 **모두 mTLS 클라이언트 인증서**로 호출 주체(미니앱)를 식별. 헤더에 나타나지 않고 TLS 단계에서 끝난다 | `api` 「인증」 |
| 인증서 발급 | 콘솔 > 개발 > **mTLS 인증서** > 발급받기 → `mTLS_인증서_<발급일>.zip`(`*_public.crt`, `*_private.key`). 미니앱마다 발급, 여러 개 등록 가능, **출시 전에도 발급 가능** | `documentation/integration/server-api` |
| 인증서 관리 | 만료 전 재발급, 무중단 교체용으로 2개 이상 등록, 개인 키는 저장소에 올리지 않는다 | 같은 문서 |
| 방화벽(아웃바운드) | `apps-in-toss-api.toss.im`, `pay-apps-in-toss-api.toss.im` 의 **443** | 같은 문서 |
| 방화벽(인바운드) | 앱인토스 → 가맹점 콜백용 IP 목록이 안내된다. 우리 콜백을 Worker로 받으면 Worker는 IP 제한을 걸지 않으므로 이 목록에 걸리지 않는다 | 같은 문서 |
| 요청 한도 | 예: `generate-token`은 **앱당 분당 3,000회**. 그 밖 API도 문서별 한도가 있다 | `api/toss-login` |
| **Cloudflare Workers 아웃바운드 mTLS** | 지원된다. `npx wrangler mtls-certificate upload --cert … --key …` 로 인증서 업로드 → `[[mtls_certificates]]` 바인딩 → `env.<BINDING>.fetch()`가 클라이언트 인증서를 제시 | Cloudflare `workers/runtime-apis/bindings/mtls` |
| Worker mTLS 제약 | ① 대상이 **Cloudflare 프록시 존**이면 `520`. ② 업로드 명령은 **SSL and Certificates Edit** 권한 필요(대표 계정 권한). ③ 인증서 수명주기는 직접 관리 | 같은 문서 |

> **이 점이 설계를 가른다.** 기존 중계 Worker는 그대로 두고, 토스 API 호출만 mTLS 바인딩으로 보내면 된다. 별도 VM·프록시를 세울 필요가 없다(2차 확인 항목은 `## 14`).

### 1-6. 사업자 등록·정산

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 사업자 등록이 필요한 기능 | **토스 로그인, 인앱 결제, 토스페이, 프로모션, 비즈 월렛**. 인앱 광고만 예외(누적 예상수익 5,000원 미만이면 유예) | `guide/operation/register-business` |
| 불가 | **부가가치세 면세 사업자**는 등록 불가 | 같은 문서 |
| 업종 | **사업자등록증의 업종과 미니앱 서비스 업종이 같아야** 한다. 다르면 출시 제한 가능 | 같은 문서 |
| 개인사업자 서류 | 사업자등록증(+대리인이면 인감증명서·위임장·신분증). **대표자 본인이 직접 등록하면 사업자등록증 1장** | 같은 문서 |
| 검토 기간 | 사업자 정보 검토 **영업일 1~2일**, 정산 정보 검토 **평균 2~3영업일** | 같은 문서 / `guide/settlement` |
| 정산 정보 항목 | **사업자 정보 + 거래 계좌 사본 + 세금계산서 발행용 이메일**. **예금주명은 통장 사본과 한 글자도 다르면 안 된다** | `guide/faq` |
| 정산 단위 | 앱 단위가 아니라 **사업자 단위 합산** | `guide/settlement` |
| 일반과세자 정산 | **세금계산서 역발행 승인 방식만**. **팝빌 가입 + 사업자용 공동인증서 등록 필요**. 정발행은 지원하지 않는다 | 같은 문서 |
| 정산 일정(광고) | 익월 3영업일 역발행 → **익월 10일까지 승인** → 익월 말일 지급. 미승인은 이월, **2회 이상이면 미니앱 운영 중단 가능** | 같은 문서 |
| 정산 일정(인앱 결제) | 앱마켓이 토스에 정산금을 입금한 날로부터 **3영업일 내** 지급. 애플 수수료 부가세는 토스가 대신 세금계산서 발행, 토스 수수료 부가세는 선공제 | 같은 문서 |
| 이월 | 정산금 **5,000원 이하**는 이월(최초 이월 후 12개월이면 전액 지급) | 같은 문서 |
| 사업자 유형 변경 | **정산 확정 이후에는 변경 불가**. 유형은 정산 당월 콘솔 값 기준 | 같은 문서 |

### 1-7. 출시 검수 (비게임)

| 항목 | 사실 | 근거 |
| --- | --- | --- |
| 검수 대상 | **서비스·기능·디자인·보안** | `guide/faq` |
| 기간 | 검토 **영업일 3~5일**(주말·공휴일 제외), 재검수도 3~5영업일. 반려 사유는 콘솔 안내 | 같은 문서 |
| 사전 조건 | 앱 번들 업로드 후 **토스앱 테스트 최소 1회**, 앱 정보 입력 완료 후 「검토 요청하기」 | `guide/operation/console-workspace` 5절 |
| 앱 번들 | `.ait`( = `ait build` 결과), **압축 해제 기준 100MB 이하**. 리소스는 빌드와 분리 관리 | 같은 문서 5-1 「앱 번들」 |
| 네비게이션 바 | **앱인토스 네비게이션 바 사용**, 자체 뒤로가기 버튼과 동시 노출 금지, 최초 화면에서 뒤로가기 = 미니앱 종료, 미니앱 기능 버튼은 최대 1개, 기본 로고·앱 이름은 제거 가능하나 **자사 로고 추가는 불가** | `checklist/app-nongame` |
| 보안 | 브릿지(SDK API) 과호출 금지, 재시도 횟수·간격 제어, `eval` 금지, **자사 사이트(토스 도메인 외부)로 이동하거나 그 콘텐츠를 렌더링하는 어떤 방식도 금지**(`window.location.replace`·자사 도메인 WebView/iframe 중첩 등), **iframe 금지(지도·유튜브 영상만 예외)**, **SSR 금지(CSR/SSG만)**, WebSocket은 `wss://`만, API는 HTTPS만, 로그인·결제 정보는 DB에 암호화 저장 | 같은 문서 |
| 동작 | 라이트 모드만, 인터랙션 2초 이상 지연 금지, 안드로이드 백버튼 처리, 지도 외 제스처 확대·축소 비활성, 권한은 동의 선행·거부해도 나머지 동작 | 같은 문서 |
| UX | **진입 즉시 로그인·알림 동의 바텀시트 자동 노출 금지**, 바텀시트로 행동 강제 금지, 링크·컴포넌트로 **자사 서비스 이동·자사 앱 설치 유도 금지**, 예상 못 한 전면 광고 금지 | 같은 문서 |
| 앱 정보 규격 | 로고 정사각 600×600 PNG(투명 배경·둥근 모서리·사람 얼굴 금지), 스크린샷 세로 636×1048 3장 이상 또는 가로 1504×741 1장 이상(선택), 주요 기능 딥링크 `intoss://{appName}/경로`, `appName`은 **한 번 등록하면 변경 불가** | `guide/operation/console-workspace` 5-2 |

---

## 2. 추천 MVP 범위 — 「토스 안에서 3분에 끝나는 것」만

미니앱은 **웹**이라 기기 센서·백그라운드 기록·위젯·Live Activity·워치가 없다. iOS 앱의 자동 기록(이동·통행료·걸음)을 미니앱으로 옮기는 설계는 처음부터 버린다. 대신 **토스 사용자가 앱 설치 없이 바로 쓰는 가치**가 큰 두 가지만 담는다.

### 2-1. 포함 (MVP 1호)

| 화면 | 내용 | 서버 |
| --- | --- | --- |
| **S1 여행 목록·상세** | 예정/지난 여행 카드, 일자별 타임라인(항공·숙소·장소·메모 블록), 여행 기간·D-day | `GET /plan`(수신분) + 미니앱 자체 저장 |
| **S2 AI 일정 초안** | 한 문장 입력("도쿄 3박4일, 야경이랑 라멘 중심") → 서버 AI가 여행 초안(`draft`) 반환 → 화면에서 확인·수정 → 저장 | `POST /ai/command` (`route.reason = travel`) |
| **S3 여행 가계부** | 지출 입력(금액·분류·메모·날짜), 여행별/일자별/분류별 합계, 예산 대비 잔액, N빵(인원 분담 시 1인 금액), CSV 내보내기 | 없음(로컬 저장) — `## 3` 참고 |

- 화면 수를 3개로 묶는 이유: 비게임 검수에서 「앱 내 기능」으로 소개한 것과 실제 화면이 1:1로 맞아야 반려가 없다.
- 진입 흐름: 목록 → 상세 → (초안 만들기 | 가계부). 로그인 화면 없음. 첫 진입에 바텀시트를 띄우지 않는다(익명 키로 조용히 시작).

### 2-2. 제외 (2차 이후)

| 제외 | 이유 |
| --- | --- |
| 동행 실시간 위치 공유 | **위치정보법 신고 전 어떤 형태로도 배포하지 않는다**(`AGENTS.md` 4절 좌표 예외 1). 미니앱은 웹이라 종단 암호화·백그라운드 갱신 구조도 그대로 못 쓴다 |
| 자동 이동·통행료·걸음 기록 | 웹에서 센서·백그라운드 수집 불가 |
| 위젯·Live Activity·워치·홈 화면 카드 | 플랫폼 밖 |
| 외부 AI 연결(MCP)·서버 의미 검색 | Pro 전용이고, 미니앱 MVP의 검수 표면을 넓히기만 한다 |
| 푸시 알림 | 미니앱은 앱인토스 **스마트 발송**을 따로 써야 한다(토스 API·mTLS·발송 비용 별건). MVP 제외 |
| 인앱 광고 | 매출 구조가 「원타임 구매」 하나라 광고는 별도 결정 |

### 2-3. 왜 이 범위가 1호로 맞나

1. 우리 차별점이 **서버 AI 일정 생성**과 **여행 가계부**에 모여 있고, 둘 다 토스 안에서 끝난다.
2. 좌표를 서버로 보내지 않는다(지도는 기기에서 그린다). `AGENTS.md` 4절 원칙을 미니앱에도 그대로 지킬 수 있다.
3. 결제는 **비소모품 1개**뿐이라 상품 심사·환불 표면이 가장 작다.
4. 검수에서 문제되는 「자사 사이트 렌더링·iframe·SSR」을 쓰지 않는 구조( CSR 번들 )로 만들 수 있다.

---

## 3. 기존 자산 재활용 / 신규 / mTLS 필요 구분

| 영역 | 지금 자산 | 미니앱에서 | mTLS |
| --- | --- | --- | --- |
| 여행 JSON 수신 | `POST/GET/DELETE /plan`(Bearer 연동 키, 64KB, 3일 보관) | **그대로 재사용**. 인증만 익명 키 세션으로 매핑 | 불필요 |
| 여행 형식 검증 | `validate.js`(`bokki-trip` v1) | 그대로 | 불필요 |
| 서버 AI 관문 | `POST /ai/command`(관문·D1 쿼터·Bedrock·장소 도구·세션 DO) | 그대로. `route:{decided:"server",reason:"travel"}` | 불필요 |
| AI 한도 조회 | `GET /ai/quota` | 그대로 | 불필요 |
| 장소 찾기 | Algolia → TourAPI → 카카오(`algolia.js`·`directions.js`) | 그대로(키는 서버 보관) | 불필요 |
| 항공·버스·통행료 | `flights.js`·`buses.js`·`expressway.js` | 2차. 서버 준비는 이미 됨 | 불필요 |
| 하루 기록 | `POST/GET /activity`(암호화 저장) | 여행 중 「오늘 기록」 정도만 2차 | 불필요 |
| **가계부 원장** | **서버에 없다.** 원장은 iOS 기기 SQLite가 정본 | **신규**. 1안: 미니앱 로컬(IndexedDB + `Storage`) + CSV 내보내기 / 2안: D1 신규 테이블(사용자 DEK 암호화) | 불필요 |
| 사용자 식별 | 연동 키 + PIN(iOS) | **신규**: 익명 키 → 서버 매핑(`## 5`) | **필요**(익명 키 검증 API) |
| Pro 판정 | `app-store.js`(StoreKit 2 JWS 검증) + D1 `pro_ref`·평생 카운터 | **신규 경로**: 토스 주문 번호 기준 `pro_ref`. 기존 JWS 경로는 iOS 앱 몫으로 유지 | **필요**(주문 상태 조회) |
| (선택) 토스 로그인 | 없음 | 2차 | **필요**(generate-token·login-me) |
| 푸시 | APNs | 2차(스마트 발송) | 필요(그때) |
| 공용 공지·정적 팩 | `R2` 읽기 전용 `/public/*` | 그대로 | 불필요 |

- **원가·한도**: 미니앱 번들은 앱인토스가 호스팅하고 우리 Worker는 API 호출분만 받는다. 지금의 Cloudflare 무료 한도(D1·DO·KV·R2) 설계를 그대로 두고, **새 고정비 0원** 원칙을 지킨다. 서버 AI 원가는 유료 1인 상한 $3.588(주 100회·평생 5,200회) 그대로다.
- **주의**: 가계부 2안(D1 저장)을 고르면 「민감 정보는 암호화 저장」(비게임 가이드)과 `PRIVACY.md` 개정이 함께 필요하다. MVP는 **1안(로컬)** 을 권하고, 2안은 대표 결정 사항으로 남긴다.

---

## 4. WebView SDK 3.x 적용 구조

### 4-1. 저장소 배치 (iOS 프로젝트를 건드리지 않는다)

```
mini/                         ← 새 npm 프로젝트 (Vite + React 18 + TDS)
  apps-in-toss.config.ts
  package.json                (dev / build = vite build && ait build / deploy = ait deploy)
  src/
    main.tsx
    routes/                   trips, trip/:id, trip/:id/ledger, draft
    api/                      relay.ts (x-anon-key), plan.ts, ai.ts, iap.ts
    store/                    local.ts (IndexedDB + SDK Storage)
  dist/                       → ait build 가 만드는 .ait 의 원본
```

- Xcode 워크스페이스·CI(`.github`)·`TaptionPlanTests`는 손대지 않는다. 워크플로를 추가한다면 `mini/**`만 트리거한다.

### 4-2. 설정 (SDK 3.x)

```ts
// mini/apps-in-toss.config.ts
import { defineConfig } from '@apps-in-toss/web-framework/config';

export default defineConfig({
  appName: 'bokki-plan',        // 콘솔 등록값과 완전히 같아야 한다(한 번 등록하면 변경 불가)
  webView: {
    pullToRefreshEnabled: false, // 3.0.4부터 기본 false — 명시
    allowsInlineMediaPlayback: false,
  },
  permissions: [],              // 권한은 실제로 쓰는 것만. 위치는 S2 지도 확장 때
  webBundleDir: 'dist',
});
```

```json
// mini/package.json (scripts)
{ "scripts": { "dev": "vite dev", "build": "vite build && ait build", "deploy": "ait deploy" } }
```

### 4-3. 라우팅·딥링크

- 해시/히스토리 라우팅으로 `/trips`, `/trips/:id`, `/trips/:id/ledger` 를 둔다.
- 콘솔 「주요 기능」에는 최대 2개만 등록한다: `intoss://bokki-plan/trips`(여행), `intoss://bokki-plan/trips/new`(일정 초안). **주요 기능 URL이 열리지 않으면 반려**된다.
- 네비게이션 바는 앱인토스 것을 쓰고, **자체 뒤로가기 버튼을 만들지 않는다**(중복 노출 금지). 최초 화면에서 뒤로가기 = 미니앱 종료.

### 4-4. 서버 연동 경계

- **모든 통신은 HTTPS**. WebSocket은 쓰지 않는다(쓰면 `wss://`만).
- 인증: `x-anon-key: <User.getAnonymousKey().hash>` → 서버가 검증 후 owner 매핑(`## 5`). iOS 앱의 `Authorization: Bearer <연동 키>` 경로는 그대로 둔다(두 경로 병존).
- **CORS**: 서버 응답에 `Access-Control-Allow-Origin`으로 `https://*.apps.tossmini.com`, `https://*.private-apps.tossmini.com`, `https://*.web.tossmini.com`, `https://*.private-web.tossmini.com` 를 허용한다(3.0.x·3.1.0이 섞일 수 있음). `x-anon-key`를 허용 헤더에 넣고, 프리플라이트(`OPTIONS`)를 처리한다. 쿠키는 쓰지 않는다(자격 증명 모드 없음).
- **좌표**: 미니앱에서도 서버로 보내지 않는다. 지도는 기기에서 그린다. `AGENTS.md` 4절의 다섯 예외는 미니앱에 새로 넓히지 않는다.
- **자사 사이트 금지**: 중계 서버의 웹 페이지(있으면)를 iframe·WebView로 띄우지 않는다. 화면은 전부 이 번들 안에서 렌더한다. iframe은 **지도·유튜브 영상**만, 그것도 검수 정책 범위 안에서만.

### 4-5. 상태·오프라인

- 여행·일정은 서버가 정본, 미니앱은 읽기 캐시만 둔다(여행 JSON은 3일 뒤 서버에서 사라지므로 「반영」하면 로컬 사본을 남긴다).
- 가계부는 로컬 정본(1안). 기기 변경 시 옮기려면 CSV 내보내기·가져오기를 제공한다. **이 한계를 화면 문구로 정직하게 적는다**(「이 기기에 저장됩니다」).

---

## 5. 인증 구조 — 익명 키로 시작, 토스 로그인은 2차

### 5-1. MVP 경로 (권장)

1. 앱 시작 시 `User.getAnonymousKey()` → `hash` (실패는 `error.code`로 분기: `UNSUPPORTED_APP_VERSION`이면 「토스 앱을 업데이트해 주세요」).
2. `POST /mini/session`(신규, `x-anon-key`) → 서버가 **익명 키 검증 API(mTLS)** 로 유효성 확인 → `usr_`(16자, `ai-core.js` 규칙) 발급·매핑 → D1에 `anon_hash`(HMAC)만 저장. **anonKey 원문은 저장하지 않는다**(기존 `owner_hash` 규칙과 동일).
3. 이후 모든 요청에 `x-anon-key`를 붙이고, 서버는 매 요청 검증하지 않고 **검증 결과를 DO/KV에 10분 캐시**한다(토스 API 호출을 요청마다 늘리지 않기 위해).
4. 검증 실패·만료는 `401 anon_invalid` → 미니앱은 「다시 시도」 안내만. 로그인 화면을 띄우지 않는다.

### 5-2. iOS 앱과의 데이터 관계 — **대표 결정 필요**

| 안 | 내용 | 검수·위험 | 추천 |
| --- | --- | --- | --- |
| **A** | 미니앱은 익명 키 기준 **독립 사용자**로 시작. iOS 앱과 자동 연동 없음 | 자사 로그인이 없어 가장 안전 | ✅ |
| B | iOS 앱에서 「연결 코드」를 발급해 미니앱에서 입력 → 서버가 두 owner를 연결 | **자사 로그인으로 보일 위험** — 비게임 가이드 위반 소지 | ✕ |
| C | **토스 로그인** 사용 → 같은 토스 사용자로 iOS·미니앱 통합 | 사업자 등록(있음)·약관 화면 URL·인트로 서비스 설명 필요, `userKey`·개인정보(이름·전화·CI) 수집 → `PRIVACY.md` 개정 | 2차 |

- A로 시작하면 「iOS에서 산 Pro가 미니앱에 없다」는 문의가 올 수 있다. 그래서 `## 6-5`의 교차 구매 정책과 함께 **문구로 미리 밝힌다**.

---

## 6. 결제·가격 정책 — **Apple App Store와 동일**

> **대표 지시(2026-12-08): 「가격 정책은 애플과 동일」.** 미니앱 인앱 결제의 상품 구성·판매가·제공 범위를 App Store에 등록한 것과 같게 둔다. 별도 할인·묶음·구독 신설 없음.

### 6-1. 상품 매핑

| App Store (정본) | 앱인토스 인앱 상품 | 유형 |
| --- | --- | --- |
| `com.taption.plan.pro` — Pro 원타임 | 가칭 `bokki_plan_pro` (상품명에 「1회 구매·평생 이용」이 드러나게) | **비소모품 1개** |
| (없음) | 소모품·구독·광고 상품 등록하지 않음 | — |

- 무료 범위도 동일하게 유지한다: 서버 AI **등록 후 28일 동안 주 5회**, 이후 온디바이스·로컬 기능만. Pro는 **주 100회 + 평생 5,200회**, 외부 AI 연결·서버 의미 검색 포함(`ai-core.js`·`QTA1124A01`).
- 상품명·설명에 「무제한」 금지(인앱 결제 등록 규칙). 실제 수치(주 100회·평생 5,200회)를 그대로 쓴다.

### 6-2. 가격을 「같게」 넣는 방법 (여기서 틀리기 쉽다)

1. 앱인토스 콘솔은 **공급가(VAT 제외)** 를 10원 단위로 받고 **판매가를 자동 계산**한다. 판매가 = 공급가 + 부가세(10%).
2. Apple의 KRW 가격은 **부가세 포함 소비자가**다. 그래서 목표 판매가 `P`에 대해 **공급가 = P ÷ 1.1** 로 넣어야 판매가가 `P`가 된다.
3. Apple의 KRW 가격대는 대개 1,100원의 배수라 11로 나누어떨어진다. 다만 **모든 가격대가 그렇다고 단정하지 않는다** — `P ÷ 1.1`이 10원 단위로 딱 떨어지는지 계산해 보고, 떨어지지 않으면 콘솔이 계산한 판매가와 Apple 값의 차이(원 단위)를 회신에 적어 **대표에게 확인**한다.
4. 등록 후 콘솔 화면의 **판매가가 App Store Connect의 KRW 가격과 1원도 다르지 않은지** 대표가 확인한다. 다르면 비게임 가이드의 「주문 금액과 결제창 금액 일치」와 대표 지시를 동시에 어긴다.
5. **실제 금액은 이 문서에 적지 않는다.** App Store Connect의 현재 값이 정본이고, 그 값은 공개 저장소에 새로 적을 필요가 없다. 가격을 바꾸면 **Apple과 앱인토스 콘솔을 같은 날 같은 값으로** 바꾸고 `test.md`에 두 값과 날짜를 남긴다.

### 6-3. 지급(엔타이틀먼트) 흐름

1. `IAP.getProductItemList` → 상품 목록(SDK가 콘솔 값의 `sku`·이름·가격·이미지를 준다). 화면 가격은 **SDK 응답을 그대로** 쓴다(하드코딩 금지).
2. `IAP.createOneTimePurchaseOrder({ sku, options: { processProductGrant } })`.
3. `processProductGrant` 안에서 `orderId`·`sku`를 `POST /mini/iap/grant`(신규, `x-anon-key`)로 보낸다.
4. 서버: `get-order-status`(mTLS, `x-anon-key`)로 주문 상태 확인 → **`purchaserMatched === true`** 이고 상품이 `bokki_plan_pro`일 때만 지급 → `pro_ref = SHA-256("toss|" + orderId)`(기존 `pro_ref` 규칙 재사용)로 D1 plan을 Pro로 올린다. 같은 orderId 재처리는 **멱등**(이미 지급이면 성공 응답).
5. 지급 성공 시에만 `true`를 반환한다. 실패면 `false`로 남기고 `IAP.getPendingOrders` 복구 경로에서 다시 지급 → `IAP.completeProductGrant`.
6. 환불은 `get-order-status`·`IAP.getCompletedOrRefundedOrders`로만 반영한다. 애플은 파트너가 승인·거절할 수 없고, 환불되면 `plan`만 free로 되돌린다(평생·주 카운터는 유지 — 기존 규칙과 동일).

### 6-4. 하지 말 것

- 토스페이로 디지털 상품 판매(비게임 가이드 위반). 디지털은 인앱 결제만.
- 자동 갱신 구독 신설(현 방침은 원타임). 구독을 넣으려면 별도 대표 결정 + 결제 알림 URL·상태 처리 필요.
- iOS 앱 결제 참조와 미니앱 주문 참조를 **서버에서 임의로 합치기**(`## 6-5`).
- 할인·프로모션·번들(소모품 할인 기능은 쓰지 않는다).

### 6-5. 교차 구매 정책 — **대표 결정 필요**

| 안 | 내용 | 비고 |
| --- | --- | --- |
| **A** (추천) | iOS 앱 Pro와 미니앱 Pro를 **별개 구매**로 본다. 화면·상품 설명에 「앱과 미니앱의 구매는 서로 별개」를 한 줄로 밝힌다 | 심사·환불이 단순. 중복 결제 문의는 문구로 예방 |
| B | 서버에서 두 참조를 한 사람으로 묶는다 | 두 결제를 같은 사람으로 증명할 수단이 필요(토스 로그인 `userKey` 또는 자사 연결 코드 → `## 5-2` B·C와 같은 위험) |

---

## 7. mTLS·서버 연동 설계

### 7-1. mTLS가 필요한 호출

| 호출 | 용도 | 없으면 |
| --- | --- | --- |
| 익명 사용자 식별 키 검증 | `x-anon-key` 유효성 | 세션 발급 불가 → 미니앱 로그인 자체가 막힘 |
| `POST /api-partner/v1/apps-in-toss/order/get-order-status` | 주문 상태·구매자 일치 | Pro 지급 불가 |
| `POST .../user/oauth2/generate-token` (2차) | 토스 로그인 토큰 교환 | 2차 기능만 막힘 |
| `GET .../user/oauth2/login-me` (2차) | 사용자 정보(암호화) | 2차 기능만 막힘 |

### 7-2. Cloudflare Workers 적용 (새 서버 세우지 않는다)

```toml
# server/trip-relay/wrangler.toml (자리 표시 — certificate_id는 대표가 업로드 뒤 받은 값)
[[mtls_certificates]]
binding = "TOSS_AIT_CERT"
certificate_id = "REPLACE_WITH_TOSS_MTLS_CERT_ID"
```

```js
// src/toss-api.js (신규) — 모든 토스 파트너 API 호출은 이 한 곳을 지난다
export async function tossFetch(env, url, init = {}) {
  if (!env.TOSS_AIT_CERT) return null;          // 바인딩 없으면 기능만 닫는다(다른 경로는 그대로)
  return env.TOSS_AIT_CERT.fetch(url, {
    ...init,
    headers: { 'content-type': 'application/json', ...(init.headers || {}) },
  });
}
```

- 대표가 할 일: 콘솔 > 개발 > mTLS 인증서 > 발급받기 → zip 해제 → `npx wrangler mtls-certificate upload --cert <공개>.crt --key <개인>.key --name toss-ait` (**SSL and Certificates Edit 권한 필요**) → 출력된 `certificate_id`를 `wrangler.local.toml`에 넣고 배포.
- **개인 키·crt는 저장소·로그·채팅에 남기지 않는다.** zip은 저장소 밖에 둔다.
- 제약: 대상이 **Cloudflare 프록시 존이면 520**(토스 API는 우리 계정의 프록시 존이 아니므로 해당 없음). 인증서 만료 전 2개 등록으로 무중단 교체.
- 무료 플랜에서 mTLS 바인딩이 막히면(문서에 제한 표기 없음) 유료 전환 없이 **익명 키 검증만 서버 밖 1회 호출**로 대체하지 않는다 — 그때는 대표에게 보고하고 승인을 받는다(0원 원칙).

### 7-3. 실패 시 동작

- mTLS 없음·실패: `POST /mini/session` → `503 toss_unavailable` → 미니앱은 「잠시 뒤 다시」 안내. 이미 받은 로컬 캐시로 여행 조회는 계속.
- 주문 상태 조회 실패: 지급하지 않고 `false` → 미결 주문으로 남겨 복구 경로에서 재시도. **결제는 됐는데 지급이 안 된 상태를 만들지 않는다.**
- 토스 API 응답 원문·키는 로그·응답에 남기지 않는다(기존 `upstream_failed` 규칙과 동일).

---

## 8. 정산·사업자 준비 (전부 대표 손, 순서대로)

1. **콘솔 > 워크스페이스 > 내 정보 > 사업자 정보**: 개인사업자·**일반과세자**로 등록. 대표자 본인이 직접 등록하면 **사업자등록증 1장**. 검토 영업일 1~2일.
   - **업종 일치 확인**: 사업자등록증 업종에 소프트웨어 개발(응용 SW) 계열이 있어야 한다. 미디어콘텐츠창작·응용SW개발·광고대행이 등록돼 있으면 「응용 소프트웨어 개발 및 공급」으로 소명 가능. 검수에서 업종이 다르다고 반려되면 홈택스에서 업종 추가(정정신고)가 필요하다.
   - **부가세 면세 사업자는 등록 불가** — 일반과세자라 문제 없음.
2. **정산 정보**: 거래 계좌 사본 + **세금계산서 발행용 이메일**. **예금주명은 통장 사본과 한 글자도 다르지 않게.** 검토 평균 2~3영업일.
3. **팝빌 가입 + 사업자용 공동인증서 등록**: 일반과세자는 **역발행 승인만** 가능하고, 승인은 팝빌로 한다. 인증서가 없으면 **정산금이 다음 달로 이월**되고, 2회 이상 미승인이면 미니앱 운영이 중단될 수 있다.
4. **사업자 유형은 정산 확정 후 변경 불가** → 일반과세자를 먼저 확정한다.
5. 상호·사업자등록번호·계좌는 **이 저장소에 적지 않는다**. 콘솔·팝빌 입력은 대표가 직접 한다.

---

## 9. 비게임 검수 자체 점검표 (우리 앱 기준)

| # | 가이드 항목 | 우리 대응 | 담당 |
| --- | --- | --- | --- |
| 1 | 미니앱이 정상적으로 열린다 | `npm run build`로 만든 `.ait`를 콘솔 QR로 1회 이상 테스트 | 개발 |
| 2 | 「앱 내 기능」 소개와 실제 기능 일치 | 소개는 **S1~S3 세 개**만. 화면에 없는 기능을 소개하지 않는다 | 개발·대표 |
| 3 | 앱 스킴 진입·뒤로가기 정상 | `intoss://bokki-plan/trips`, `/trips/new` 두 개만 등록 | 개발 |
| 4 | 앱인토스 네비게이션 바 사용, 자체 뒤로가기와 중복 없음 | 자체 뒤로가기 버튼 제거 | 개발 |
| 5 | 최초 화면 뒤로가기 = 종료 | 라우트 스택 관리 | 개발 |
| 6 | 미니앱 기능 버튼 최대 1개 | 네비게이션 액세서리 쓰지 않음(0개) | 개발 |
| 7 | 사용자 식별키 확인·저장, 재접속 유지 | `User.getAnonymousKey` → `x-anon-key` → 서버 매핑 | 개발 |
| 8 | 브릿지 과호출·중복 호출 없음 | SDK 호출은 화면 진입당 1회, 재시도 3회·지수 백오프 | 개발 |
| 9 | `eval` 등 외부 코드 실행 없음 | 사용하지 않음 | 개발 |
| 10 | 자사 사이트 이동·렌더 금지 | 번들 안에서만 렌더, `location.replace` 미사용 | 개발 |
| 11 | iframe 금지(지도·유튜브만 예외) | iframe 미사용. 지도 확장 시 예외 범위 확인 | 개발 |
| 12 | SSR 금지(CSR/SSG만) | Vite CSR 빌드 | 개발 |
| 13 | WebSocket은 wss만 / API는 HTTPS | 쓰지 않음 / 전부 HTTPS | 개발 |
| 14 | 로그인·결제 정보 DB 암호화 | 주문 참조는 해시, anonKey는 HMAC, 결제 원문 미저장 | 개발 |
| 15 | 라이트 모드 | TDS 기본(라이트) 고정 | 개발 |
| 16 | 인터랙션 2초 이상 지연 없음 | 목록 20건 단위, 이미지 지연 로딩 | 개발 |
| 17 | 위치·알림 권한은 동의 선행, 거부해도 동작 | MVP는 권한 요청 없음 | 개발 |
| 18 | 진입 즉시 바텀시트 자동 노출 금지 | 로그인·알림 시트 없음(익명 키) | 개발 |
| 19 | 자사 서비스 이동·자사 앱 설치 유도 금지 | 「iOS 앱에서 계속하기」 같은 유도 버튼·문구 넣지 않는다 | 개발 |
| 20 | 광고 오인·강제 유도 없음 | 광고 없음 | — |
| 21 | 문구에 비속어·과장 없음 | 상품 설명은 실제 수치(주 100회·평생 5,200회)만 | 대표 |
| 22 | 개인정보: 좌표 미전송, 결제 정보 최소 | `AGENTS.md` 4절 그대로. 요청 본문 grep으로 확인 | 개발 |
| 23 | 개인정보 처리방침 링크 | `PRIVACY.md`에 미니앱 조항(토스 익명 키·주문 번호·mTLS 서버·로컬 저장) 추가 후 링크. **콘솔 등록 위치는 확인 필요**(`## 14`) | 대표·개발 |
| 24 | 앱 로고 600×600 PNG(배경 있음, 둥근 모서리·얼굴 금지) | 제작·업로드 | 대표 |
| 25 | 스크린샷 636×1048 세로 3장 이상 | S1~S3 화면 캡처 | 대표 |
| 26 | 앱 번들 100MB 이하(압축 해제) | 리소스 분리, 빌드 산출물 크기 확인 | 개발 |
| 27 | 검토 요청(영업일 3~5일) | 사업자·정산 승인 후 | 대표 |

> **만 19세**: 플랫폼이 만 19세 이상에게만 서비스한다(1-1). 앱 안에 연령 제한 화면을 따로 만들 필요는 없다. 다만 상품·설명에 미성년 대상 표현을 넣지 않는다.

---

## 10. 하지 말 것 (경계)

- 콘솔 등록·수정, **mTLS 인증서 발급·업로드**, 사업자·정산 정보 입력, 인앱 상품 등록, 검수 요청·출시, **프로덕션 배포**, 결제 활성화, 가격 확정·변경 — 지시서에 적혀 있어도 **대표 확인 없이 실행하지 않는다**.
- 인증서·개인 키·주문 원문·anonKey 원문을 저장소·로그·채팅·시험 출력에 남기지 않는다.
- **동행 위치 공유**를 미니앱에 어떤 형태로도 넣지 않는다(위치정보법 신고 전).
- iOS 앱의 로그인(PIN·연동 키) 화면을 미니앱으로 옮기지 않는다(비게임 가이드 「자사 로그인 금지」).
- 기존 중계 서버의 `Authorization: Bearer` 경로·응답 형식을 깨지 않는다. 미니앱은 **추가 경로**로 붙인다.
- 유료 Cloudflare 전환·새 과금을 만들지 않는다(0원 원칙). 막히면 회신으로 묻는다.

---

## 11. 작업 순서 (이 문서를 받은 세션)

| 단계 | 내용 | 확인 |
| --- | --- | --- |
| **P0** | 이 문서 검토, `## 5-2`·`## 6-5`·가계부 1안/2안 결정에 대한 대표 답을 기다린다(답이 없으면 A·A·1안으로 진행하고 회신에 적는다) | 회신에 선택안 명시 |
| **P1** | `mini/` 골격: SDK 3.x·TDS·Vite·라우터·TDS 레이아웃. `apps-in-toss.config.ts` `appName`은 콘솔 값과 일치(대표 확인) | `npm run build` → `.ait` 생성, 압축 해제 100MB 이하 |
| **P2** | S1 여행 목록·상세(읽기 전용): `GET /plan`·로컬 캐시. 빈 상태 문구 | devtools mock으로 목록·상세 렌더, 뒤로가기 정상 |
| **P3** | S2 AI 초안: `POST /ai/command` `route.reason=travel`, 초안 확인 UI, 저장 | 같은 `reqId` 재전송 시 중복 생성 없음 |
| **P4** | S3 여행 가계부(로컬): 입력·합계·N빵·CSV | 새로고침·재진입 후 유지, 좌표·카드번호 없음 |
| **P5** | 익명 키 세션: `POST /mini/session` + 검증 API(mTLS) + 캐시, 서버는 `anon_hash`만 저장 | 인증서 등록 뒤 staging에서 200, 실패 시 503 문구 |
| **P6** | 인앱 결제: 상품 목록·구매·지급·미결 복구·환불 반영. 서버 `/mini/iap/grant` 멱등 | devtools mock에서 성공·취소·미결 3경로 |
| **P7** | 콘솔 QR 테스트(대표), 스크린샷·로고·앱 정보 입력(대표) | 토스 앱에서 실행 |
| **P8** | 사업자·정산·상품 등록(대표), 판매가 = App Store 값 대조 | 콘솔 판매가 1원 단위 일치 |
| **P9** | 검수 요청 → 승인 → 출시(대표) | 콘솔 상태 |

- 검증은 각 단계에서 **실제로 돌린 것만** 통과로 적는다. `test.md`에 `TOS1208A01` 아래 절로 남기고, 돌리지 않은 것은 「확인 안 함」으로 적는다.

---

## 12. 확인 기준 (완료 판정)

1. `.ait` 생성·압축 해제 100MB 이하, `appName`이 콘솔 값과 일치.
2. 첫 진입에 로그인·알림 바텀시트가 자동으로 뜨지 않고, `User.getAnonymousKey` 실패 시에도 화면이 안내와 함께 뜬다.
3. 여행 목록·상세·AI 초안·가계부 4화면이 devtools mock과 토스 앱 QR에서 동작하고, 뒤로가기가 가이드대로다.
4. 미니앱 요청 본문에 좌표·카드번호·주민번호가 없음(시험 + 요청 로그 grep).
5. `POST /mini/session`이 `anon_hash`만 저장하고, 토스 검증 API를 **10분 캐시**해 요청마다 부르지 않는다.
6. IAP 3경로(성공·취소·미결 복구)와 서버 지급 멱등이 시험으로 증명된다.
7. 콘솔 판매가가 App Store Connect의 KRW 가격과 일치(대표 화면 확인).
8. mTLS 호출이 `env.TOSS_AIT_CERT.fetch` 한 곳을 지나고, 바인딩이 없으면 해당 기능만 503으로 닫힌다(다른 경로 무영향).

---

## 13. 참고 (2026-12-08에 읽은 공식 문서)

- SDK 3.x 마이그레이션 — `https://developers-apps-in-toss.toss.im/documentation/integration/sdk-3.x`
- SDK v3 차이·도메인 API — `https://developers-apps-in-toss.toss.im/documentation/sdk/v3`
- 시작하기(Granite 런타임) — `https://developers-apps-in-toss.toss.im/documentation/integration/getting-started`
- 기존 웹 프로젝트에 SDK 연동(TDS 설치) — `https://developers-apps-in-toss.toss.im/ai-vibe-coding/tutorials/webview`
- WebView 속성 — `https://developers-apps-in-toss.toss.im/documentation/integration/props`
- 사용자 식별키 발급 — `https://developers-apps-in-toss.toss.im/documentation/common/authentication/hash-key`
- 토스 로그인 — `https://developers-apps-in-toss.toss.im/documentation/common/authentication/toss-login`
- 파트너 API 인증·mTLS — `https://developers-apps-in-toss.toss.im/api` · `.../documentation/integration/server-api`
- 인앱 결제 — `https://developers-apps-in-toss.toss.im/guide/monetization/in-app-payment`
- 정산 — `https://developers-apps-in-toss.toss.im/guide/settlement`
- 사업자 등록 — `https://developers-apps-in-toss.toss.im/guide/operation/register-business`
- 미니앱 등록(앱 정보·규격) — `https://developers-apps-in-toss.toss.im/guide/operation/console-workspace`
- 비게임 출시 가이드(체크리스트) — `https://developers-apps-in-toss.toss.im/checklist/app-nongame`
- 자주 묻는 질문(검수 기간·수수료) — `https://developers-apps-in-toss.toss.im/guide/faq`
- npm 패키지 — `https://www.npmjs.com/package/@apps-in-toss/web-framework`
- Cloudflare Workers mTLS 바인딩 — `https://developers.cloudflare.com/workers/runtime-apis/bindings/mtls/`

---

## 14. 확인하지 못한 것 (추정으로 채우지 않았다)

1. **App Store Connect의 현재 Pro KRW 가격** — 로그인이 필요해 읽지 않았다. 그래서 이 문서에 금액을 적지 않았고, `## 6-2`의 공식으로 콘솔에서 대조하게 했다.
2. **앱인토스 콘솔의 대표 계정 상태**(신청 완료·워크스페이스·앱 등록 여부) — 로그인 없이 확인 불가. 대표 전언만 있다.
3. **비게임 검수에서 지도 JS SDK(iframe이 아닌 스크립트 로드) 허용 범위** — 가이드는 iframe 예외로 「지도」만 말한다. 지도 화면을 넣기 전에 콘솔 문의로 확정해야 한다.
4. **Workers 무료 플랜에서 mTLS 인증서 바인딩 사용 가능 여부** — 문서에 제한 표기가 없으나 업로드 시 확인 필요.
5. **개인정보 처리방침·이용약관을 콘솔 어디에 등록하는지** — 이번에 읽은 문서에서 항목을 찾지 못했다.
6. **토스 인앱 결제의 애플 정산 세부**(토스 경유 정산 구조) — 정산 문서에 적힌 수수료·지급 절차까지만 확인했다.
7. **앱인토스가 요구하는 최소 토스 앱 버전**(5.232.0 이상 사용자 비중) — 앱인토스 쪽 최소 지원 버전은 확인하지 못했다. SDK 함수별 최소 버전만 확인했다.

---

## 확인 기준 (이 지시서 자체)

- 위 `## 1`의 사실이 링크로 확인된다.
- `## 3`이 재활용·신규·mTLS를 빠짐없이 나눈다.
- `## 6-2`만 따라 하면 판매가가 Apple 값과 같아진다.
- `## 9`의 27개 항목이 화면·코드로 대응된다.
- `## 14`가 이 문서가 **모르는 것**을 숨기지 않는다.

## 클로드 코드 회신

- 처리: 일부 (P1~P4 끝, P5부터는 인증서·콘솔이 필요해 멈춤)
- 요청 ID: TOS1208A01
- 시작·끝: 2026-12-08 22:12 ~ 22:20 KST
- 커밋: 이 회신과 같은 푸시의 `TOS1208A01` 커밋
- 세션: 클라우드 세션(메인 개발 세션 아님), 브랜치 `claude/project-thread-3aihcl`. 대표 지시 2026-12-08 「브릿지 확인」.
- P0 선택안: 대표 답이 없어 지시서대로 **5-2 A(독립 사용자) · 6-5 A(별개 구매) · 가계부 1안(기기 저장)** 으로 진행했다.
- 바꾼 파일: `mini/`(새 폴더 전부), `test.md`. iOS 프로젝트·`.github`·`server/`는 손대지 않았다.
- 한 일: P1 골격(SDK 3.12.2, `apps-in-toss.config.ts`, 해시 라우팅, `.ait` 빌드) · P2 여행 목록·상세(읽기 전용, 이 기기 사본 + `GET /plan`) · P3 AI 초안(`POST /ai/command`, `route.reason=travel`, 같은 글은 같은 `reqId`) · P4 가계부(입력·합계·예산·N빵·CSV 내보내기/가져오기, 이 기기 저장). 설명은 `mini/README.md`.
- 검증: vitest 18건 통과, 타입 검사 통과, `.ait` 약 433KB 생성, 빌드 번들을 로컬 브라우저로 열어 네 화면과 새로고침 뒤 가계부 유지·뒤로가기 확인.
- 확인 안 함: AIT Devtools mock, 토스 앱 QR, 실제 서버 호출, `appName` 콘솔 일치, 안드로이드 백버튼, 토스 앱 안 CSV 저장(12절 3의 QR 부분과 5~8).
- 지시서와 다른 점: TDS는 공급자와 `Button`만 썼다(입력칸·목록은 기본 요소). `x-anon-key`를 서버가 아직 몰라 지금은 목록 받기·AI 초안이 실패 안내로 끝난다(P5가 들어가야 붙는다).
- 남은 것: P5 서버 `POST /mini/session`·CORS·검증 캐시(코드는 인증서 없이 먼저 짤 수 있고 바인딩이 없으면 503) · P6 인앱 결제 · P7~P9(대표 몫: 콘솔 `appName` 확인, mTLS 인증서 발급·업로드, 상품·사업자·정산, QR 테스트, 검수).
- 물음: 콘솔에 등록한 `appName`이 `bokki-plan`이 맞는지 알려 주세요(한 번 등록하면 바꿀 수 없어 설정 파일과 같아야 한다).
