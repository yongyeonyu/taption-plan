# BOKKI Plan 미니앱 (앱인토스) — TOS1208A01

브리지 `20261208-2132-apps-in-toss-bokki-plan.md`의 P1~P5 클라이언트. iOS 프로젝트·CI와 따로 도는 웹 번들이다(Vite + React 18 + 앱인토스 WebView SDK 3.12.2 + TDS).

## 화면

| 경로 | 화면 | 자료 |
| --- | --- | --- |
| `#/trips` | 여행 목록(예정·지난 여행, D-day) | 이 기기 사본 + 서버가 받아 둔 여행(`GET /plan`) |
| `#/trips/:id` | 여행 상세(일자별 타임라인, 읽기 전용) | 이 기기 사본 |
| `#/trips/new` | AI 일정 초안(한 문장 → 초안 확인 → 저장) | `POST /ai/command`, `route.reason = travel` |
| `#/trips/:id/ledger` | 여행 가계부(지출·합계·예산·N빵·CSV) | 이 기기에만 저장(1안) |

## 지키는 것

- 로그인 화면·자동 바텀시트 없음. 서버 사용자 인증은 `User.createAnonymousKeyAuthCode()`로 일회용 코드를 발급한다(`src/sdk.ts`, SDK 3.6.0 이상). 실패해도 화면은 뜨고 안내만 한다.
- 서버 호출은 `src/api/relay.ts` 한 곳을 지난다. HTTPS만, 쿠키 없음. `POST /mini/session`에 일회용 코드만 보내 서버가 교환을 마치면 세션 토큰을 받는다. `/plan`, `/ai/command` 호출의 `Authorization: Bearer` 헤더로 토큰을 전달한다. 세션 토큰은 메모리에서만 만료 전까지 재사용하며 코드는 저장하거나 재사용하지 않는다. 401은 해당 세션을 무효화하고 다음 사용자 요청에서 새 코드를 받는다. 좌표·카드번호·주민번호 모양이 든 본문은 보내지 않는다. 자동 재시도 없음.
- 자체 뒤로가기 버튼·자사 로고·iframe·외부 이동 없음. CSR 번들만(SSR 없음). 라이트 모드만.
- 서버 주소는 `VITE_RELAY_BASE`(`.env.local`)로만 받는다. 저장소에 적지 않는다. 비우면 서버 없이 이 기기 자료만으로 뜬다.

## 명령

```sh
npm install
npm test          # vitest
npm run typecheck
npm run dev       # 로컬 브라우저
npm run build     # vite build && ait build → bokki-plan.ait
```

## 아직 없는 것

- P5 중계 서버의 mTLS 인증서 연결·운영 CORS와 토스 앱 실제 왕복 검증. 클라이언트와 서버 모의 시험은 운영 인증의 증거가 아니다.
- 인앱 결제(P6), 콘솔 등록·QR 테스트·검수(P7~P9, 대표 몫).
- TDS는 공급자와 `Button`만 썼다. 입력칸·목록은 기본 요소에 스타일을 입혔다(TDS 부품으로 바꾸는 일은 QR 테스트 때 함께).

### P5 서버 설정과 검증 범위

- 서버는 `TOSS_AIT_CERT` mTLS 바인딩과 `TOSS_AIT_API_ORIGIN` HTTPS 원점을 사용한다. 허용할 웹 원점만 `TOSS_MINI_ORIGINS`에 쉼표로 구분한다. 경로와 끝 슬래시는 넣지 않는다.
- `TOSS_MINI_OWNER_SECRET`은 32자 이상의 장기 서버 비밀값이다. 사용자별 저장소 연결에 사용하므로 교체 시 기존 여행을 이어 받을 이관 계획이 필요하다. 클라이언트 빌드에 넣지 않는다.
- 한 번만 쓸 수 있는 인증 코드를 서버에서 교환한다. 세션은 메모리에만 보관하며 10분 뒤 만료된다. 미니앱은 여행 조회와 AI 여행 초안 요청만 지원한다. iOS 계정과 자동으로 연결하지 않는다.
- 로컬 모의 시험은 실제 계정·인증서·QR 검증과 구분한다. 운영 설정과 배포는 대표가 직접 진행한다.
