# 여행 계획 중계 서버 (TRP1110A04)

AI 비서(도구 호출이 되는 비서, ChatGPT 맞춤 GPT Actions, 단축어 등)가 여행 JSON을 보내면, 사용자가 앱을 열 때 미리보기로 가져오는 Cloudflare Worker입니다. 복사·붙여넣기 없이 계획이 도착합니다.

## 동작
- 앱이 기기에서 연동 키(무작위 32바이트, base64url 43자)를 만들어 키체인에만 둡니다.
- AI가 `POST /plan`으로 JSON을 보냅니다. 헤더 `Authorization: Bearer <키>`, 본문은 앱의 여행 JSON 형식(`format: "bokki-trip"`, `version: 1`) 그대로입니다. 최대 64KB.
- 앱은 앱을 열 때 `GET /plan`으로 확인하고, 처음 보는 내용이면 미리보기를 띄웁니다. 사용자가 반영하면 `DELETE /plan`으로 지웁니다. 지운 뒤 잠깐 캐시가 같은 값을 돌려줘도 앱은 내용 해시로 걸러 다시 띄우지 않습니다.
- 서버는 키를 SHA-256으로만 저장하고(원래 키는 저장하지 않음), 값은 그 키로만 풀리게 암호화하며, 계획은 3일 뒤 자동으로 지웁니다. 키마다 마지막 계획 하나만 둡니다. IP·요청을 기록하지 않습니다.

| 요청 | 응답 |
|---|---|
| `POST /plan` | 201 저장, 400 JSON 아님, 401 키 없음·형식 틀림, 413 64KB 초과, 422 여행 형식 아님 |
| `GET /plan` | 200 계획 JSON, 204 없음 |
| `DELETE /plan` | 204 |

## 배포 (대표님이 하는 일)
1. 이 폴더에서:
   ```sh
   npx wrangler login
   npx wrangler kv namespace create PLANS
   ```
2. 나온 KV `id`를 `wrangler.toml`의 `REPLACE_WITH_KV_NAMESPACE_ID` 자리에 넣고 `npx wrangler deploy`.
3. 배포 주소의 호스트 이름만(예: `taption-trip-relay.<계정>.workers.dev` 또는 연결한 도메인) 앱 빌드 설정 `TRIP_RELAY_HOST`(`TaptionPlan/AppSecrets.local.xcconfig`)에 넣습니다. 비어 있으면 앱은 이 기능을 숨깁니다.
4. Cloudflare 대시보드에서 이 Worker에 속도 제한 규칙을 둡니다(예: IP당 분당 30회). 무료 KV는 하루 쓰기 1,000건이라, 남용되면 쓰기가 막힙니다.

## `/public/*` 속도 제한은 Cloudflare 규칙으로 (S3, CRV1120A01)

`/public/announcements`와 `/public/assets/*`는 인증·Worker 속도 제한 없이 R2를 그대로 읽어 준다(앱이 로그인 없이 받는 공용 파일). 시즌 팩 `.bpack`(최대 8MB)이나 큰 모델 파일을 한 IP가 반복해서 받으면 R2 이그레스를 쓸 수 있다. Worker 안에 한도를 두면 이어받기(`Range`)가 조각마다 한도에 걸려 끊기므로, **Worker 코드는 그대로 두고 Cloudflare 대시보드의 속도 제한 규칙으로 막는다**(대표 몫).

- 대상: 경로가 `/public/assets/` 로 시작하는 요청.
- 권장 시작값: IP당 1분에 60회(시즌 팩 하나는 조각 몇 개로 끝나고, 앱은 하루 몇 번만 받는다). 넘으면 429·10분 차단. 값은 Cloudflare 요금제 한도에 맞춰 조정한다.
- `/public/announcements`는 작고 엣지 캐시되므로 규칙에서 뺀다.
- 규칙을 만든 뒤 이어받기가 되는지 `curl -s -o /dev/null -D - -H "Range: bytes=0-99" https://<서버>/public/assets/<키>`가 `206`인지 확인한다.

## 확인할 것
- 무료 한도(Workers 요청, KV 읽기·쓰기)는 Cloudflare 요금 문서에서 배포 전에 다시 확인하세요.
- 여행 일정이 서버에 최대 3일 머무르므로 개인정보 처리방침(PRIVACY.md)과 App Store 개인정보 항목에 반영해야 합니다.

## 테스트
```sh
npm test
```

연동 규격(주소·인증·JSON 스키마·샘플)은 [docs/TRIP_RELAY_API.md](../../docs/TRIP_RELAY_API.md)를 보세요.

## AI 비서 하루 기록·명령(AIR1110A01·TRP1110A07)

| 요청 | 누가 | 응답 |
|---|---|---|
| `POST /activity` | 앱 | 201 저장(하루마다 `act:<해시>:<날짜>`, 보관 1·7·30일), 422 형식·보관 기간·날 수(1~7) 틀림 |
| `GET /activity[?date=YYYY-MM-DD]` | AI | 200 그날 또는 최근 7일 `{"days":[…]}`, 204 없음 |
| `DELETE /activity` | 앱 | 204 이 키의 모든 날(KV `list` 접두어로 찾음) |
| `POST /command` | AI | 201 큐에 넣음(`addMemo`·`addSchedule`·`updateActivity`, 일반 명령 100개, 최초 조회 전 같은 연결만 교체, 7일), 409 앱이 이미 가져간 id(`id_used`), 422 형식 틀림 |
| `GET /command` · `DELETE /command[?ids=a,b]` | 앱 | 200 `{"commands":[…]}`·204 |
| `POST /command/result` · `GET /command/result` | 앱 · AI | 201 · 200 `{"results":[…]}`·204 |

쓰기(`POST`)는 모두 `POST_LIMIT`을 받습니다(SEC1124A01부터 본문 없는 `/tasks/claim`·`/session/end`·`/setup`·표본 올리기도. 카카오·버스 중계는 `KAKAO_LIMIT`, `/mcp`는 쓰기 도구만). 규격·샘플은 [docs/ACTIVITY_RELAY_API.md](../../docs/ACTIVITY_RELAY_API.md).

## 저장 암호화(SEC1110A01)

v2: 값은 사용자 DEK(주인 키에서 HKDF info `dek`로 정해지고 저장하지 않음)로 AES-256-GCM 암호화합니다(`{"v":2,"iv","ct"}`, KV 이름을 AAD로 사용). 범위 키마다 `dek:<해시>`에 DEK를 그 키의 HKDF(info `wrap`) 키로 감싸 두고, 범위·만료·주인 해시를 AAD로 묶습니다. v1(`{"v":1,…}`, 연동 키 HKDF info `storage`)은 주인 키로만 읽고 다음 쓰기에서 v2가 됩니다. 범위 키를 처음 등록하면 그 이름의 v1 값을 v2로 다시 잠급니다. 주인이 못 푸는 값은 지우고 204, 범위 키가 못 푸는 값은 지우지 않고 204입니다. 암호화 전 `/plan` 평문은 한 번 읽어 주며, 이 예외는 2026-11-14 뒤 지웁니다.

## 범위 키·한도·MCP·OpenAPI(AIR1110A02·CLN1110A01)

| 요청 | 범위 | 내용 |
|---|---|---|
| `POST`·`GET`·`DELETE /keys` | 주인 | 읽기·쓰기 키 등록(수명 365일 이내 또는 `expiresAt: null` 만료 없음)·목록(`id` = 해시 앞 8자)·폐기. 폐기·만료 키는 401 |
| `GET /activity/summary?range=week\|month[&end=]` | 읽기 | 저장된 날의 분류별 분·기록 분·걸음·계획 수 합계 |
| `POST /command` | 쓰기 | 새 동작 `hideRecord`·`mergeRecords`·`updateRecordTime`·`updateSchedule`·`deleteSchedule`·`updateMemo`·`deleteMemo`. 주인 이름마다 24시간 100개(429), 받은 시각은 큐 값에 함께 적어 명령당 KV 쓰기 1번 |
| `POST /mcp` | 읽기(도구마다) | 원격 MCP(JSON-RPC 2.0, `2025-06-18`, `initialize`·`tools/list`·`tools/call`, SSE 없음) |
| `GET /openapi.json` | 없음 | GPT Actions용 OpenAPI 3.1 |

(SEC1110A02부터 등록되지 않은 키는 401입니다. 아래 참고.) 코드는 `src/index.js`(경로·범위표), `keys.js`, `store.js`, `validate.js`, `crypto.js`, `mcp.js`, `openapi.js`로 나뉩니다. 시험은 `test/*.test.mjs`. 자세한 규격은 [docs/ACTIVITY_RELAY_API.md](../../docs/ACTIVITY_RELAY_API.md) 6~10장.

## 푸시(APNs, PSH1114A06)

AI(주인 키가 아닌 키)가 명령을 넣거나, 일을 끝내거나, 규칙을 바꾸면 앱을 깨웁니다. 푸시에는 종류(`k`: `cmd`·`q`·`task`·`rules`)만 싣고 사용자 글은 싣지 않습니다. 질문·승인과 `needsUser` 결과만 보이는 알림(`PUSH_AI_QUESTION`·`PUSH_AI_NEEDS_YOU`, 문구는 앱 `Localizable`)이고 나머지는 조용한 푸시입니다. 조용한 것은 종류마다 간격(명령·규칙 2분, 일 60초)과 하루 60번, 보이는 것은 하루 20번까지입니다. 앱의 5분 확인이 예비라 푸시가 안 가도 틀리는 것은 없습니다.

- `POST /push/token {token, env: sandbox|production, build?}`·`DELETE /push/token`: 주인 키만. 토큰은 DEK로 잠가 주인 DO에 둡니다. APNs가 410·`Unregistered`·`BadDeviceToken`을 주면 지우고, 「모두 끊기」·PIN 초기화 때도 지웁니다.
- 비밀값 세 개가 모두 있어야 보냅니다. 하나라도 없으면 조용히 건너뜁니다(배포 순서 자유).

```sh
npx wrangler secret put APNS_KEY_P8 --config wrangler.local.toml    # .p8 파일 내용 전체(-----BEGIN PRIVATE KEY----- 포함)
npx wrangler secret put APNS_KEY_ID --config wrangler.local.toml    # 키 ID
npx wrangler secret put APNS_TEAM_ID --config wrangler.local.toml   # 팀 ID
```

번들 ID가 `com.taption.plan`이 아니면 `APNS_TOPIC`을 따로 둡니다. 키 값은 저장소·로그·채팅에 남기지 않습니다.

## 카카오 검색 중계(REV1110A03)

`GET /kakao/keyword?query=…&x=…&y=…&sort=…&radius=…&size=…` → 카카오 로컬 키워드 검색을 대신 부릅니다. 카카오 REST 키는 서버용이라 앱에 넣지 않고 Worker 비밀값으로만 둡니다(IP당 1분 60번). SEC1110A02부터 등록한 검색 키(설치마다) 또는 주인 키만 받고, 키마다 하루 500번입니다.

```sh
npx wrangler secret put KAKAO_REST_API_KEY --config wrangler.local.toml
```

비밀값이 없으면 `503`을 돌려주고, 앱은 Apple 검색만 씁니다.

## 고속도로 영업소·통행료 중계(TGT1118A01)

한국도로공사 고속도로 공공데이터 포털(data.ex.co.kr) OpenAPI를 대신 부릅니다. 사용자 좌표는 받지 않습니다. 앱이 영업소 목록을 통째로 받아 기기에서 지난 영업소를 알아내고, 요금은 영업소 코드와 차종만 보냅니다. 검색 키로 부르고 카카오와 같은 하루 한도를 씁니다.

- `GET /ex/units` → 영업소 위치(`openapi/locationinfo/locationinfoUnit`)의 모든 쪽을 모아 `{ units: [{ code, name, route, routeNo, lat, lng }], count }`. 코드는 앞뒤 공백을 지우고 같은 코드는 하나만 둡니다. `xValue`가 경도, `yValue`가 위도입니다. 7일 캐시(한 쪽이라도 실패하면 502, 캐시 안 함).
- `GET /ex/fare?from=<출발 영업소 코드>&to=<도착 영업소 코드>&car=<1~8, 기본 1>` → 영업소간 통행요금(`openapi/toll/bhoinstIntoTollList`, 요청 `dprtrTolofCd`·`arrvTolofCd`)의 `{ from, to, car, fares: [{ from, fromName, to, toName, operator, normal, distanceKm }] }`. `normal`은 `nrmlKnd<car>Amt`(정상요금), 거리는 2·4·6차로 합계 거리의 합입니다. 본선(개방식) 영업소는 출발과 도착을 같은 코드로 묻습니다. 1일 캐시.
- 명세: data.ex.co.kr `openapi/basicinfo/openApiInfoM?apiId=0123`(영업소 위치)·`apiId=0620`(영업소간 통행요금). 공공데이터포털 `15111644`가 이 링크로 이어집니다.

키는 data.ex.co.kr에 가입해 「OpenAPI 활용」에서 인증키를 받아 넣습니다(공공데이터포털 키와 다릅니다).

```sh
npx wrangler secret put EX_API_KEY --config wrangler.local.toml
```

비밀값이 없으면 두 경로 모두 `503 {"error":"ex_key_missing"}`을 돌려주고, 앱은 지금의 같은 길 통행료만 씁니다.

## 국내 공항 무료 항공편 조회(FLT1119A01)

공공데이터포털(data.go.kr)의 인천국제공항공사·한국공항공사 OpenAPI를 대신 부릅니다. 값은 한 모양으로 맞춥니다. 사용자의 항공편·예약번호·이름·전화번호는 받지도 저장하지도 않고, 받는 것은 공항 코드·날짜·방향·편명 같은 공개 값뿐입니다. 검색 키로 부르고 카카오와 같은 IP별 하루 한도를 씁니다.

```
GET /flights/schedule?airport=ICN&date=YYYY-MM-DD&direction=dep|arr[&flight=AB123][&airline=AB]
GET /flights/status?airport=ICN&date=YYYY-MM-DD&direction=dep|arr[&flight=AB123]
```

- 응답 `{ airport, date, direction, source: "season"|"status", updatedAt, flights: [{ flight, airline, origin, destination, time, dayOffset, terminal, gate, codeshare, master, season, validFrom, validTo, status }] }`. `schedule`은 정기 스케줄(요일·유효 기간을 그 날짜에 맞춰 거릅니다), `status`는 당일 운항현황이고 `status` 칸에 `{ state: ontime|delayed|departed|arrived|cancelled, scheduled, expected, delayMinutes, terminal, gate, baggage }`가 들어갑니다. 앱은 운항현황이 없으면 「정기 스케줄 기준」이라고 표시합니다.
- 당일 운항현황은 인천만 연결합니다. 다른 공항은 `{ available: false, flights: [] }`입니다. 운항현황 날짜는 D-3~D+6만 받고 밖이면 `422 date_out_of_range`입니다.
- 오류: 인자 틀림 `400 bad_query`, 비밀값 없음 `503 {"error":"flight_key_missing"}`(그 소스만), 상류 실패 `502 {"error":"upstream_failed"}`(상류 원문·키는 돌려주지 않음), 하루 예산 소진 `429 flight_daily_limit` + `Retry-After`.
- 캐시(`caches.default`): 정기 스케줄 7일, 당일 운항현황 90초. 편명·항공사 필터는 응답에서만 적용해 같은 캐시를 씁니다. 응답의 `updatedAt`을 앱이 보여 줍니다.
- 호출 예산: 상류를 부를 때마다 서버 전체 하루 예산을 1씩 세고(Durable Object `global:flights`) 캐시가 맞으면 세지 않습니다. 기본 400회, 환경 변수 `FLIGHT_DAILY_CALLS`로 조정합니다(개발계정 일 500회 안의 안전선).

**국내선 시각 필드(FLT1120A01).** 행에 선택 필드 셋이 더해졌습니다: `departureTime`(출발 공항 현지 `HH:mm`)·`arrivalTime`(도착 공항 현지 `HH:mm`)·`durationMinutes`(두 공항이 모두 한국이고 두 시각이 모두 있을 때만, 자정을 넘기면 +1440). `dep` 행의 `time`은 출발, `arr` 행의 `time`은 도착이며 출발·도착 칸 이름은 `FIELD.depTime`·`FIELD.arrTime`이다(키를 받은 뒤 probe로 확인). 상류에 없으면 `null`이고 앱은 짝 행 또는 거리 어림으로 되돌아갑니다. 정기 스케줄 캐시는 30분(`SCHEDULE_TTL`)입니다. 당일 운항현황(`/flights/status`)은 지금처럼 인천만이고 국내 공항은 `available:false`입니다(나중에 넓히면 `available:true`·`source:"status"`만 주면 앱이 「실시간」으로 표시). **2026-11-21 00:33 KST production 배포 완료**(대표가 채팅에서 승인, 직전 배포 버전 `e3391acd…`(11-19 16:25) → 새 버전 `d0a000d8…`). 키(`KAC_API_KEY`·`ICN_API_KEY`) 등록은 대표 몫이라 키가 없으면 `503 flight_key_missing`입니다.

**상류에서 확인한 것과 못 한 것(2026-11-20).** 공공데이터포털 상세 페이지로 확인한 것: 정기운항편 서비스 `apis.data.go.kr/B551177/StatusOfPaxFltSched`, 도착 조회 `getPaxFltSchedArrivalsDeOdp`, 요청 변수 `serviceKey`·`pageNo`·`numOfRows`·`type`·`airport`(인천 오는 편의 출발 공항)·`lang`, 개발계정 일 500회, 오류 코드 22(일 한도)·23(초당 한도). **응답 칸 이름은 그 페이지에 비어 있어 확인하지 못했습니다.** 그래서 `src/flights.js`의 `FIELD`에 후보 이름(대소문자 무시)을 두고 읽습니다. 출발 조회 이름, 당일 운항현황(`StatusOfPassengerFlightsOdp`), 한국공항공사 주소는 같은 계열을 따른 추정입니다. 키를 받은 뒤 아래 점검을 한 번 돌려, 없는 칸이 나오면 `FIELD`·`SOURCES`만 고칩니다.

```sh
ICN_API_KEY=<키> node scripts/flights-probe.mjs icnSchedule dep
ICN_API_KEY=<키> node scripts/flights-probe.mjs icnStatus dep
KAC_API_KEY=<키> node scripts/flights-probe.mjs kacSchedule dep GMP
```

점검 스크립트는 키를 출력하지 않고 값도 보여 주지 않습니다(칸 이름·줄 수·결과 코드·기대하는 칸이 있는지만).

### 배포 (대표님이 하는 일 — 아직 안 했습니다)

공공데이터포털에서 두 API 활용 신청으로 키를 받아 넣고 배포합니다. 키가 없는 소스는 503이 되고 앱은 「직접 입력 + 편명으로 검색」으로 넘어갑니다.

```sh
cd server/trip-relay
npx wrangler secret put ICN_API_KEY --config wrangler.local.toml
npx wrangler secret put KAC_API_KEY --config wrangler.local.toml
npx wrangler deploy --config wrangler.local.toml
```

## 앱 안 AI 대화 — AWS Bedrock (AI1121A01)

앱(주인 키)이 대화를 보내면 Bedrock Runtime `Converse`로 넘기고, 답과 **확인할 명령 후보**를 돌려줍니다. 명령은 큐(`/command`)에 넣지 않습니다. 앱이 화면에서 사용자가 고르고 「반영」을 눌러야 들어갑니다. SDK 없이 Web Crypto로 SigV4 서명합니다(`src/bedrock.js`, AWS 공개 시험 벡터로 확인).

```
POST /ai/converse   (Authorization: Bearer <주인 키>)
{ "messages": [{ "role": "user"|"assistant", "text": "..." }], "context": { "today": "YYYY-MM-DD", "timeZone": "+09:00", "language": "ko", "region": "시군구", "trip": { "id", "title" }, "categories": [{ "id", "name" }] }, "maxTokens": 1024 }
→ 200 { "reply": "...", "commands": [bokki-command…], "trip"?: bokki-trip, "dropped": 0, "redacted": ["coordinates"|"cardNumber"|"idNumber"], "truncated": false, "usage": { "inputTokens", "outputTokens" } }
```

- 명령은 새로 더하기만: `addSchedule`·`addMemo`·`addExpense`·`addTripStop`·`addGoal`·`addTrip`. 서버가 id를 새로 붙이고 `validate.js`로 다시 검사해 틀린 것은 버립니다(`dropped`). 모델이 낸 좌표 칸은 지우고, 일정의 장소 이름은 메모 글(`장소: …`)로 옮깁니다. 여행 초안의 좌표·지도 주소도 지웁니다.
- 개인정보(AGENTS.md 4절): 보내기 전에 좌표·카드번호(Luhn)·주민번호를 지우고, 맥락은 위 칸만 받습니다(위도·경도·일기 칸은 이름이 무엇이든 버립니다). 앱도 보내기 전에 한 번 지웁니다.
- 0원 방어: 한 사람 하루 30회(`AI_USER_DAILY_CALLS`), 서버 전체 하루 300회(`AI_GLOBAL_DAILY_CALLS`), 한 사람 하루 토큰 예약 60,000(`AI_USER_DAILY_TOKENS`, 부르기 전에 「답 상한 + 입력 글자/2 + 600」을 뺌), 답 상한 1,024토큰(`AI_MAX_TOKENS`, 최대 4,096). 넘으면 Bedrock을 부르기 전에 `429 daily_ai_limit`·`daily_ai_server_limit`·`daily_ai_token_limit` + `Retry-After`.
- 오류: 비밀값 없음 `503 ai_unavailable`, 형식 틀림 `400`, Bedrock 거절 `502 upstream_denied`, Bedrock 혼잡 `429 upstream_throttled`. 상류 본문·키는 돌려주지도 기록하지도 않습니다.
- 비밀값(관리 페이지에서 반영 예정): `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_REGION`(없으면 `us-east-1`), `AWS_BEDROCK_MODEL_ID`(없으면 `us.amazon.nova-lite-v1:0`). 임시 자격 증명이면 `AWS_SESSION_TOKEN`도 받습니다.

## 복희 AI 2단 구조 — Step 1: 쿼터·16자리 ID·선점 락 (AIG1122A01)

설계서 `pickle-bridge/inbox/20261122-0030-bokki-ai-two-tier-architecture.md` 3·5·10·11절의 서버 바탕. 코드는 `src/ai-core.js`, D1 `migrations/0004_ai_core.sql`.

- **표**: `user_ai_quotas`(usr_·플랜·현지 날짜별 사용량), `merchant_rules`, `ai_feedback_logs`, `ai_learning_events`(봉인 본문만), `system_ai_config`(운영 레버), `agent_tokens`(에이전트 신원, 토큰 원문 없음), `ai_tasks`(선점·완료 잠금). 좌표·글 원문·주인 키 원문은 두지 않는다.
- **ID**: `usr_`·`agt_`·`req_` + 혼동 문자(0 O 1 l I)를 뺀 57자 중 16자. 내장 AI는 `agt_BokkiHouseAgent2`.
- **쿼터**: QTA1124A01로 바뀌었다(아래 「서버 AI 한도·예산」 절). 옛 하루/월 계약(Free 웰컴 하루 15회, Pro 월 100회)은 더 쓰지 않는다.
- **작업 선점**: `UPDATE ai_tasks SET status='claimed' … WHERE req_id=? AND status IN (…)` 한 번. 외부 에이전트가 있으면 `pending_external`로 기다리고 `fallback_minutes`(기본 10분, 0/3/10/30) 뒤 내장 AI가 맡는다. 끝내기는 맡은 AI + `version` 일치만, 끝난 것은 사용자가 다시 요청할 때만 다시 연다.
- **라우트**: `GET /ai/quota?tz=`(주인 키), `GET/POST/DELETE /ai/agents`(주인 키). 운영자 토큰(`CLASSIFIER_ADMIN_TOKEN`): `GET/PUT /ai/admin/config`, `POST /ai/admin/plan {userId, plan}`, `GET /ai/admin/usage`.
- **아직 아님**: 기존 `/tasks`·`/command`(Durable Object 큐)는 그대로이고 `ai_tasks`와는 Step 2 게이트웨이에서 잇는다. Pro 판정은 운영자 수동(`plan_source = manual`)뿐이고 App Store 구매 확인은 앱 구매 화면과 함께 붙인다. 그때까지 `byo_agent_requires_pro`는 꺼 둔다(지금 연결해 쓰는 사용자를 끊지 않게).
- **배포**: `npx wrangler d1 migrations apply taption-trip-relay --remote --config wrangler.local.toml` 뒤 `npx wrangler deploy --config wrangler.local.toml`(대표 확인 사안).

## 서버 AI 한도·예산·외부 AI 잠금·베타 (QTA1124A01)

브리지 `20261124-0945-bokki-ai-server-usage-quota-budget.md`. 코드 `src/ai-core.js`(한도·레버·예산·베타), `src/ai-gate.js`(관문), `src/ai-pricing.js`(단가), `src/ai-providers/`(공급자 어댑터), `src/search-store.js`(서버 의미 검색 경계). D1 `migrations/0007_ai_quota_week_lifetime.sql`.

- **한도(고정 7일 창)**: 창은 그 사용자의 첫 호출 시각부터 7일이고, 창이 끝난 뒤 첫 호출에서 새 창이 시작된다(이동 창이 아니다). epoch 밀리초라 시간대와 무관하다.
  - 무료: 등록 후 28일 체험 동안 주 5회. 29일째부터 서버 AI는 잠긴다(`403 pro_required` · `code:"trial_expired"`, 모델·카운터 0회). 체험이 끝난 무료 사용자의 서버 AI 비용은 사실상 0이다. 무료 사용분은 평생 수에 세지 않는다.
  - 유료(원타임): 주 100회(`pro_weekly`) + 구매 1건당 평생 5,200회(`pro_lifetime`). 같은 구매 참조(`originalTransactionId`의 해시)로 다시 확인해도 그대로, 새 구매 참조면 평생·주 수를 0부터. 환불이면 plan만 free(평생 수·참조 유지).
  - 베타: `beta_access = 1`이면 plan과 무관하게 Pro와 같은 주 100회, 체험 축·평생 축 없음. 판매 기록(plan·plan_source·pro_ref)은 건드리지 않는다.
  - 성공한 응답만 조건부 UPDATE 한 번으로 센다(2차 왕복은 다시 세지 않음). `/ai/converse`도 같은 관문·같은 행에서 차감한다.
- **관문 순서**(`/ai/command`·`/ai/converse`): 체험 종료 → 월 예산 → 주/평생 남은 수 → 분당 6회(주인 키마다) → 동시 1건 락 → 모델 → 성공 시 차감·지출·사유 카운트 → 락 해제.
- **`/ai/command` 처리 시간**(AIT1126A01): 모델·장소 찾기를 28초 안에 끝낸다(`AI_COMMAND_DEADLINE_MS`로 바꿈, 앱 대기는 35초). 남은 시간을 공급자 수로 나눠 쓰고, 넘기면 504 `ai_timeout` + `fallback:"on_device"`. 앱이 먼저 끊어도 `waitUntil`로 마무리해 락을 푼다. 명령 없이 메모를 남길지 묻기만 한 답에는 사용자 말로 `addMemo`를 붙여 확인(`confirm`)하게 한다.
- **응답**: `GET /ai/quota`(no-store, 읽기만) = `{format:"bokki-ai-quota", version:2, userId, plan, beta?, timeZone, serverAi, reason?, scope:"week"|"lifetime", limit, used, remaining, resetAt, lifetime:{used,limit,remaining}, trial:{endsAt,daysLeft}|null, welcome:null, daily, monthly, fallback?}` — `daily`·`monthly`는 옛 앱 호환(이번 주·평생).
  `429 quota_exceeded {scope, fallback:"on_device", resetAt, quota}` · `403 pro_required {code:"trial_expired"}` · `503 budget_paused` · `429 rate_limited {retryAfter}` + `Retry-After`. 모두 `fallback:"on_device"`.
- **월 예산**: 성공한 호출의 실제 토큰 × `ai-pricing.js` 단가를 µ$로 사용자 행과 `system_ai_config.spend_month`(UTC 달)에 쌓는다. 단가표에 없는 모델은 0으로 채우지 않고 「확인 불가」 회수로만 센다. 임계 = min(`spend_month_cap_usd` 기본 $50, `credit_remaining_usd` − `credit_floor_usd`). 넘으면 두 길 모두 503, 그 달 한 번 `console.warn`과 `/ai/admin/usage`의 `spend.line`으로 알린다. 해제는 대표가 레버를 올리거나 다음 달.
- **외부 AI 연결(MCP·AI 키·OAuth)**: `byo_agent_requires_pro` 기본 켬 → Pro·베타만. 무료는 `/ai/agents` POST·`/mcp`·`/mcp/<키>`·AI 키 REST가 `403 pro_required`, `GET /ai/agents`는 빈 목록. `agent_tokens` 행은 지우지 않는다.
- **라우팅 감사**: 앱이 `/ai/command`·`/ai/converse` 본문에 `route:{decided:"server", reason}`을 실으면 사유별 하루 수를 센다(모르는 사유는 `other`). 기기 처리·차단 수는 `/usage/report`의 `aiRoutes:[{route:"on_device"|"server_blocked", reason, count}]`(최대 20, upsert)로 `device_ai_route_daily`에 둔다.
- **운영자 라우트**: `GET/PUT /ai/admin/config`(새 레버 `pro_weekly`·`pro_lifetime`·`spend_month_cap_usd`·`credit_remaining_usd`·`credit_floor_usd`·`beta_end_at`·`beta_notice_days`, 그리고 참·거짓 `azure_fallback`), `GET /ai/admin/usage`(spend·routes·beta·freeWithAgents), `GET /ai/admin/beta`, `POST /ai/admin/beta {userId|ownerHash(앞 8~64자), on}`. `beta_end_at` 7일 전부터 베타 기기에 조용한 푸시(`k:"beta_end"`)를 기기당 한 번 보낸다(베타를 자동으로 끄지는 않는다).
- **공급자 순서**: 변수 `AI_PROVIDER_ORDER`(기본 `bedrock,azure`). `workers-ai`는 자리만 있다.
- **Azure 폴백(CRD1128A02)**: 레버 `azure_fallback` 기본 **꺼짐** — Azure 지출은 단가표에 없어 월 정지선에 잡히지 않는다(대표 결정 2026-11-28: 단가를 넣기 전까지 끔). 꺼져 있으면 Bedrock이 실패해도 Azure를 부르지 않고, 자격 증명이 Azure뿐이면 `503 ai_unavailable`+`fallback:"on_device"`다. 켜기: `PUT /ai/admin/config {azure_fallback:true}`. 운영자 연결 확인(`ai-ping.js`)은 이 레버와 상관없이 Azure를 한 번 부른다.
- **개입 강도·절약 모드(CRD1128A01 2-1)**: 레버 `server_ai_mode`(`auto` 기본·`normal`·`saver`·`on_device`), `guard_warn_ratio`(0.5~0.95, 기본 0.8), `guard_saver_ratio`(0.8~1.0, 기본 0.95), `spend_day_cap_usd`(0~1,000 또는 null, 기본 null). `auto`는 이번 달 지출이 임계의 95%를 넘으면 절약: 명령은 장소 도구 왕복 없이 답 800토큰, 대화도 800토큰 이하, 맡긴 일 대신 처리는 모델을 부르지 않고 일을 남긴다(`blocked:"budget_saver"`). 사용자 주 한도는 그대로. 절약은 저장하지 않는 계산값이라 달(UTC)이 바뀌면 풀린다. `normal`은 절약 없음, `saver`는 늘 절약, `on_device`와 하루 상한(UTC 날, `spend_month` 행의 `day`·`dayMicros`)은 월 정지와 같은 `503 budget_paused`이고 그 달 정지 알림 표시는 남기지 않는다. $50 월 정지선은 어느 모드에서도 그대로다. `GET /ai/admin/usage`의 `spend`와 `/admin/credits-status`의 `ai`에 `level`·`mode`·`pauseReason`·`dayUsd`·`dayCapUsd`. 옛 코드는 모르는 키를 무시해 되돌려도 깨지지 않는다.
- **서버 의미 검색**: `/search/index`(POST·DELETE)·`/search/query`·`/search/embed`·`/search/rerank`는 Pro·베타만. 저장소는 MongoDB Atlas M0. `ATLAS_URI`가 없으면 `503 search_unavailable`(연결은 ATS1208A01, 위 절). 묶을 이름: 비밀값 `ATLAS_URI`, 변수 `ATLAS_DB`·`ATLAS_COLLECTION`·`ATLAS_VECTOR_INDEX`.
- **배포 순서(대표 확인 사안)**: 지금 무료로 연결해 쓰는 사용자를 한꺼번에 끊지 않게 ① `PUT /ai/admin/config {byo_agent_requires_pro:false}` ② `npx wrangler d1 migrations apply taption-trip-relay --remote --config wrangler.local.toml`(0007) ③ `npx wrangler deploy --config wrangler.local.toml` ④ 베타 사용자 `POST /ai/admin/beta` ⑤ `PUT /ai/admin/config {byo_agent_requires_pro:true}`. 마이그레이션 전에 배포하면 새 칸이 없어 서버 AI 요청이 실패한다(②를 ③보다 먼저). **2026-11-24 15시대 ①~③ production 완료**(대표 객관식 「지금 순서대로 배포」): ①은 옛 서버가 새 레버를 몰라 D1 `system_ai_config`에 `false`를 직접 넣었고, 0005·0006·0007 적용, 직전 버전 `e52f0efd…`(11-23) → `5f8bfeaa…`. ④ 베타 사용자를 정하지 않아 ⑤ 레버는 꺼 둔 채(외부 AI 연결은 지금 모두에게 열림). 대표 결정(2026-11-24 객관식): 베타 기간 동안 꺼 둠, 유료 출시 때 켠다. 같은 날 SEC1124A01·ASR1124A01(`DELETE /account/data`) 배포 `5f8bfeaa…` → `d14efb91…`.

## 서버 의미 검색 저장소 연결 — MongoDB Atlas M0 (ATS1208A01)

브리지 `20261208-0957-atlas-search-store-connect.md`. 코드 `src/search-store.js`(머리말에 비용 경계·M0 어림), 시험 `test/atlas-store.test.mjs`.

- **어떻게 붙였나**: 공식 `mongodb` 드라이버(`nodejs_compat`). Atlas Data API(HTTPS)는 종료돼 쓸 수 없다. Worker는 요청끼리 연결을 나눠 쓰지 못해 요청마다 연결을 열고 닫는다(요청당 약 0.3초 더, Cloudflare 문서 기준). 라우트(`/search/index`·`/search/query`)와 어댑터 경계는 그대로다. 드라이버는 `ATLAS_URI`가 있을 때만 읽는다.
- **`ATLAS_URI`가 없으면** 지금과 똑같이 `503 search_unavailable`이다(다른 길로 새지 않는다).
- **저장하는 것**: 벡터와 `owner_hash`·`doc_id`·`kind`·`day`·`updated_at`뿐. 원문·제목·장소 이름·좌표·검색어는 받지도 두지도 않는다.
- **문서 수 상한**: 전체 20,000건, 사용자당 3,000건. 넘으면 새 색인을 거절하고 `507 search_storage_full {scope:"user"|"total"}`을 준다(이미 있는 문서 덮기는 된다). 유료로 넘어가지 않고 멈춘다.
- **M0 어림(추정)**: 1024차원 벡터 문서 1건 ≈ 14KB + 인덱스 몫 → 넉넉히 20KB, 512MB에 약 25,000건. 사용자 1명이 하루 8건이면 1년 약 2,900건(약 58MB) → M0로는 「8명이 1년」쯤. 그 이상은 유료 클러스터로 옮길지 대표가 정한다(이 일 밖). 실제 크기는 Atlas 콘솔 Logical Size로 확인한다.
- **돈이 언제 나가나**: M0는 0원이라 크레딧($500, 약 2027-11-20까지)이 줄지 않는다. 크레딧과 Voyage 무료 2억 토큰은 유료 사용·등급 올리기를 덮을 때만 줄고, 다 닳으면 카드로 넘어간다. 등급을 올리는 변경은 대표 결정 없이는 하지 않는다. 잔량은 콘솔에서 읽은 값만 쓰고 코드가 짐작하지 않는다(운영 대시보드에는 손으로 적는 항목).
- **진단**: `ATLAS_URI`를 넣은 뒤에도 503이면 응답 `reason`과 로그 `{search:"unavailable", reason}`에 원인이 남는다 — `connect_failed`(연결 실패)·`auth_denied`(권한 거부)·`index_missing`(벡터 인덱스 없음). URI가 없을 때(`uri_missing`)는 예전 응답 그대로다. 접속 문자열·호스트 이름은 로그·응답에 쓰지 않는다.
- **Atlas 콘솔에서 한 번 할 일(대표 또는 비야)**: M0 클러스터, DB 사용자 1명(그 DB만 읽기·쓰기, 강한 비밀번호), DB `bokki`·컬렉션 `search_docs`, Atlas Vector Search 인덱스 `bokki_search_vector`(path `vector`, numDimensions 1024, similarity cosine, filter `owner_hash`), 네트워크 접근 `0.0.0.0/0`(Worker는 고정 IP가 없다 — 그래서 사용자 권한을 그 DB로 좁히고 비밀번호를 강하게 둔다). 이름을 다르게 만들었으면 `wrangler.local.toml`의 `ATLAS_DB`·`ATLAS_COLLECTION`·`ATLAS_VECTOR_INDEX`를 맞춘다.
- **배포할 때(대표 몫)**: `npm install` → `npx wrangler secret put ATLAS_URI --config wrangler.local.toml` → `wrangler.local.toml`에 세 변수 → 배포. 묶음 크기는 gzip 약 463KB(무료 한도 3MB).

## 세션 실행층 — 여행 계획·자유 대화만 (AGT1208A01)

브리지 `20261208-0935-cloudflare-agents-runtime.md`. 코드 `src/agent-core.js`(순수 부분·도구·무료 한도 계산), `src/agent-session.js`(Durable Object), `src/worker.js`(배포 진입점), 시험 `test/agent-session.test.mjs`.

- **무엇이 세션으로 가나**: `/ai/command` 본문의 `route.reason`이 `travel`·`freeform`일 때만. 지출·메모·일정·분류·짧은 요약·파싱과 그 밖의 사유, 2차 왕복(`followUp`)은 지금 길 그대로다. 요청 종류로만 정하고, 실패했다고 다른 길로 올리지 않는다. `AGENT_SESSION` 바인딩이 없는 배포는 세션 없이 지금 길로 돈다.
- **경계**: 세션·대화 상태는 DO, 기록·영구 데이터는 지금 저장소 그대로. DO에는 사용자 열쇠로 봉인한 대화 줄(최대 12줄, 줄마다 500자)과 만료 시각만 둔다. 하루 기록·도구 결과·열쇠는 넣지 않는다. 마지막 요청 30분 뒤 알람이 지운다. 기존 `/mcp`(외부 AI가 읽고 쓰는 길)와 겹치지 않는다.
- **루프**: 모델 → 도구 → 답을 요청 안에서 최대 4번 돈다(28초 상한은 그대로). DO는 Agents SDK의 `Lifecycle.install(this)`로 붙였고 상태·판 번호·만료 알람을 맡는다. 루프를 요청 안에 둔 까닭은 사용자 열쇠가 요청에만 있고 앱이 같은 응답으로 답을 받기 때문이다.
- **도구 3개**: `get_day_records`(저장된 하루 기록, 좌표·주소 칸 제외), `search_city_pack`(지금 Algolia → TourAPI → 카카오 길), `draft_schedule`(일정 초안 검사, 요청마다 3개까지). 실패하면 한 번만 다시 해 보고, 그래도 실패하면 응답에 `partial:true`·`toolFailures:[{tool,error,tries}]`를 싣는다.
- **앱 계약**: 요청에 선택 칸 `sessionId`(`ses-` + 16진수 32자, 없으면 새 세션 — 같은 `reqId`는 언제나 같은 세션). 응답에 `session:{id,turns,resumed,saved,expiresInSeconds?,error?}`와 쓴 도구 `tools[]`가 더해진다. 나머지 칸은 그대로다. 모양이 틀린 `sessionId`는 `400 bad_session_id`.
- **무료 한도(추정)**: 세션 요청 1건 = DO 요청 2회 + 알람 0~1회. 서버 전체 하루 상한 500건이 모두 세션이어도 DO 요청 약 1,500회/일(무료 100,000회의 1.5%), 깨어 있는 시간 약 3.2GB-s/일(무료 13,000GB-s의 0.03%), 저장은 세션마다 20KB 미만·30분 뒤 삭제. 실제 값은 배포 뒤 Cloudflare 대시보드에서 확인한다.
- **배포할 때(대표 몫)**: 패키지가 생겼으므로 `npm install` 먼저. `wrangler.local.toml`에 `wrangler.toml`과 같은 네 가지를 옮긴다 — `main = "src/worker.js"`, `compatibility_flags = ["nodejs_compat"]`, `AGENT_SESSION` 바인딩, 마이그레이션 `v4-agent-session`. 그 뒤 `npx wrangler deploy --config wrangler.local.toml`. `nodejs_compat`는 Worker 전체에 걸리는 플래그라 배포 뒤 기존 경로도 한 번 확인한다.

## 복희 AI 2단 구조 — Step 2: 서버 AI 단일 관문 `/ai/command` (AIG1122A01)

코드 `src/ai-gateway.js`(관문)·`src/ai-models.js`(Bedrock → Azure, Azure는 `azure_fallback`을 켠 때만). 설계서 1·2·9·12절 B.

- **요청**(주인 키): `{format:"bokki-ai-command", version:1, reqId:"req_…", text, turns?:[최근 3턴], context?:{today, timeZone, tz, language, region, placeName, recent:[{start,end,kind,mode,placeName,title}], schedule:[{start,end,title}], memos:[{time,text}], trip, categories}}`.
- **위치는 장소 이름만**(대표 결정 2026-11-22): 좌표 칸은 어디에 있어도 옮기지 않고, 글 속 좌표·카드번호·주민번호는 지운다. 서버는 문맥을 저장하지 않는다(앱이 매번 보냄).
- **흐름**: 쿼터 확인(넘으면 `429 quota_exceeded`+`fallback:"on_device"`) → `ai_tasks`에 `req_`로 한 번만(끝난 reqId는 409 `status:"done"`, 실패한 내 reqId는 다시 열어 처리, 처리 중이면 409 `status:"in_progress"` — 앱 오프라인 큐가 같은 reqId로 다시 보낸다) → Bedrock(실패 시, `azure_fallback`을 켰으면 Azure) → 필요하면 `search_places` 도구(Algolia → TourAPI → 카카오, 카카오는 서버 전체 하루 30건, 좌표 미반환, 한 요청에 두 번까지) → `bokki_reply`.
- **확신도 3단계**: 확신 0.85 이상이고 바꿀 것이 하나면 `execution:"auto"`, 모호·여러 개·`needsConfirm`·여행 가안이면 `"confirm"`+`confirmText`(앱이 [확인]/[수정] 칩), 바꿀 것이 없으면 `"none"`. 만들기만(add*) 되고 고치기·지우기는 이 길로 오지 않는다. SEC1124A01: `auto`는 `AUTO_ACTIONS`(add* 6개)에만 붙고, 모델이 낸 명령 중 버려진 것(`dropped`>0, 예: 지우기)이 있으면 남은 더하기도 `confirm`.
- **여행 가안**: 다일 여행은 `draft:{is_draft:true, trip:{bokki-trip, is_draft:true, items[].is_draft:true}}`. 확정 안 된 항공은 `[가안] 김포 → 도쿄` 같은 블록.
- **끊긴 요청 다시 받기**(REV1126A02, 대표 결정 2026-11-26): 성공한 답은 사용자 DEK로 봉인해 `reply:<해시>` DO에 10분 두고 알람으로 지운다. 그 안에 같은 `reqId`가 다시 오면 모델·횟수·분당 한도 없이 같은 답을 준다.
- **차감**: 성공한 응답만 1회. 상류 실패·키 없음은 차감 없이 `fallback:"on_device"`.
- **비밀**: 기존 `AWS_*`, 선택 `AZURE_OPENAI_ENDPOINT`·`AZURE_OPENAI_API_KEY`·`AZURE_OPENAI_DEPLOYMENT`, 장소 도구 `ALGOLIA_APP_ID`·`ALGOLIA_SEARCH_KEY`·`TOUR_API_KEY`·`KAKAO_REST_API_KEY`(있는 것만 씀). 서버 전체 하루 상한 `AI_COMMAND_GLOBAL_DAILY`(기본 500).

## 복희 AI 2단 구조 — Step 5: 암호화 학습 루프·가맹점 규칙 (AIG1122A01)

코드 `src/ai-learning.js`. 설계서 4·10절 C.

- **학습 기록**: `/ai/command` 요청에 `consent.learning:true`가 있을 때만, 그리고 비밀 `AI_LEARNING_KEY`(32자 이상)가 있을 때만 `ai_learning_events`에 남긴다. 남기는 것은 말의 모양(숫자는 `#`), 의도·확신도·실행 단계, 지출이면 가게 이름(숫자 가림)·분류뿐이고 일정 제목·메모 글·금액·사용자 번호는 남기지 않는다(`user_hash`는 HMAC). 내용은 HKDF→AES-GCM으로 봉인하고 AAD에 요청 번호를 묶는다. 키가 없으면 아무것도 남기지 않고 답은 그대로 준다.
- **오답 노트**: `POST /ai/feedback`(주인 키, `consent.learning` 없으면 403) — `{taskType, aiOutput, corrected}`에서 가게 이름(숫자 가림)·분류·이동 수단, 노선(`line` 20자, 이동 수단 교정), 음성 실패의 들은 말·다시 한 말(`text`, 숫자 가림 80자, `taskType:"voice_retry"`)만 `ai_feedback_logs`에 칸마다 AES-GCM 봉인(AAD `ai-feedback|user_hash|created_at|칸`)해 둔다. `AI_LEARNING_KEY`가 없으면 202로 받기만 하고 남기지 않는다(평문 저장 없음).
- **가맹점 규칙**: 운영자 토큰 `GET/POST /ai/admin/rules`(POST는 후보로만 넣고 이미 승인된 규칙은 덮어쓰지 않음, `hits:[{pattern, hits}]`로 야간 배치가 센 적중 수를 더해 공개 순서에 씀), `POST /ai/admin/rules/status {pattern, status: candidate|active|retired}`. 앱 1단은 `GET /ai/rules`(주인 키)로 **승인된** 규칙만 받는다.
- **내보내기·통계**: `GET /ai/admin/learning?limit=&eventsAfter=때:req_…&feedbackAfter=때:seq`(봉인된 채로, (때, 번호) 복합 커서라 같은 밀리초 줄도 빠지지 않음, 옛 `since=`도 받음), `GET /ai/admin/stats`(7일 처리량·학습 기록·오답 노트·규칙 수, 주 단위 사용량 `usage[].week·lifetime`, 4주 추이 `trend[{from, feedback, events, builtIn, external}]`, 지출 속도 `burn{perDayUsd, projectedMonthUsd, creditLeftUsd, creditDaysLeft}`, 1단 규칙 승격 비율 `promotion`).
- **적극도 레버**: `ai_config.auto_confidence`(기본 0.85, 0.5~0.99) — 이 확신도 이상이면 `execution:"auto"`. 값을 낮춰도 auto는 새로 더하기에만(SEC1124A01).
- **야간 학습**은 서버가 아니라 운영자 맥에서 돈다: `node tools/admin-console/ai-learning-nightly.mjs [--dry-run]` 또는 운영 페이지 [AI 현황 · 학습]. 같은 `AI_LEARNING_KEY`로 풀어 모은 뒤 `claude -p`에게 규칙 후보만 묻고 후보로 올린다. 승인은 사람이 한다.

## 복희 AI 2단 구조 — 외부 AI 우선, 기다림 뒤 내장 AI 폴백 (AIG1126A01)

코드 `src/ai-fallback.js`. 대표 결정 2026-11-26: 서버 AI에 동의한 Pro(베타 포함)만, 외부 AI가 `fallback_minutes`(기본 10분, `external_first`가 꺼져 있으면 바로) 안에 맡지 않은 일만, 모델을 부른 일은 성공한 것만 주 한도에서 1회씩 차감.

- **잠금**(REV1126A02, 대표 결정 2026-11-26): 대화와 따로 `ai-fallback` 잠금을 쓴다(각 동시 1건, 분당 6회와 주 한도는 같이 센다).
- **처리 시간**(REV1126A02): 모델 일을 모두 28초 안에 끝낸다(`AI_FALLBACK_DEADLINE_MS`). 시간이 모자라면 남은 일은 횟수를 올리지 않고 돌려둔다. 앱이 먼저 끊어도 `waitUntil`로 마무리한다. 낸 명령이 모두 버려진 일은 차감하지 않는다.
- **학습 동의 철회**(REV1126A02): 앱이 `POST /tasks/learning-off`(주인 키)를 부르면 이미 올라온 일의 학습 표시를 지운다.
- **왜 앱이 부르나**: `/tasks`의 일은 주인 키에서 나온 DEK로 봉인되어 있어 서버 cron은 풀 수 없다. 그래서 앱(주인 키)이 켜질 때·백그라운드 새로 고침 때 `POST /ai/tasks/fallback`을 부른다.
- **요청**(주인 키): `{format:"bokki-ai-fallback", version:1, consent:{serverAI:true, learning?}, tz?}`. `consent.serverAI`가 없으면 403 `no_consent`, Pro가 아니면 403 `pro_required`.
- **맡는 일**: 연결을 고르지 않은(`target` 없음) 대기 중인 일 가운데 마지막으로 바뀐 지 기다림이 지난 것, 한 번에 10개·모델 일 3개까지. 결제 문자·영수증(이미 넣은 항목을 고치는 `context.entryId`는 외부 AI 몫)과 알림은 모델(`bokki_task` 도구, 결제·영수증은 `addExpense`, 알림은 `addSchedule`·`addMemo`만), 노선 확인은 모델 없이(후보 하나면 바로 `setTravelMode`, 2~4개면 `askUser`로 묻고, 답이 오면 고른 노선으로 `setTravelMode`). 요금 확인 등 나머지는 외부 AI 몫으로 둔다.
- **같은 길**: 결과 명령은 외부 AI와 같은 명령 큐에 `keyId:"builtin"`·`source:"built_in_ai"`·`taskId`로 들어가고, 일은 같은 DO 규칙(`taskClaimIds` → `taskFinish`)으로 끝난다. 그 사이 외부 AI가 가져간 일은 빠진다. 앱은 서버 AI 동의가 있을 때만 `builtin` 명령을 받는다.
- **관문**: 모델 일이 있으면 `/ai/command`와 같은 관문(월 예산·주/평생 한도·분당·동시 1건)을 한 번 연다. 막히면 모델 일은 대기로 남기고 `blocked` 사유를 돌려주며, 노선 일은 그대로 한다. 모델 실패·명령이 모두 버려진 응답은 차감하지 않고 일을 대기로 되돌린다.
- **운영 기록**: 내장 AI가 끝낸 일은 `ai_tasks`에 `bg_<종류>`·`built_in_ai`로, 외부 AI가 `/tasks/result`로 끝낸 일은 `bg_<종류>`·`external_agent`로 센다. 앱이 일을 올릴 때 `learn:true`를 붙인(학습 동의) 일만 비식별 패턴(종류·끝난 상태·명령 수, 글 없음)을 `ai_learning_events`에 봉인한다.
- **물은 일**: AI가 `askUser`로 물은 일은 원래 글·맥락을 따로 두었다가 답이 오면 되살린다(답 뒤에 맡는 AI가 무엇을 고칠지 알게).
- **응답**: `{format:"bokki-ai-fallback-result", version:1, handled:[{id, kind, status: done|failed|asked, commands}], waiting, blocked?, quota?}`.

## 등록·PIN·Durable Object·OAuth (SEC1110A02·AIR1110A03)

- `POST /register`: 앱이 만든 키만 등록(서로 다른 글자 20개 미만은 422). 등록하지 않은 키는 모든 경로에서 401.
- `POST /pin/reset`(REV1110A06): PIN을 잊었을 때 주인 키로만. PIN·잠금을 지우고 모든 연결 키·OAuth 연결·대기 코드를 끊는다. 주인마다 하루 3번.
- `POST /pin`·`GET /pin`(`{"set","locked","retryAfter"?,"lockedUntil"}`): `{"pin"}`(바꿀 때 `currentPin`도). 서버가 HMAC-SHA256(비밀 `PIN_PEPPER`, salt‖PIN)으로 검증값을 만들어 DEK로 잠가 둔다(SEC1110A03). `POST /keys`에 `"pin"` 필요, 15분에 5번 틀리면 15분 잠금(423). 비밀이 없으면 503.
- `setBubble`(BUB1110A01): 보이기만 하는 화랑이 말풍선. 80자(링크 빼고), https 링크 3개, 24시간 48개(명령 100개와 따로). 글은 허용 문법 하나로만 받는다(규격 4.2).
- 모든 429에 `Retry-After`와 본문 `retryAfter`.
- Durable Object `UserState`(`src/state.js`, SQLite 저장소): 주인마다 키 목록·영구 폐기 표시·명령 큐·24시간 한도·PIN 시도·요청 예산(주인 키 1분 120·하루 2,000, 연결들은 따로 함께 1분 120·하루 2,000이고 연결마다 1분 60·하루 1,000)·KV 쓰기 하루 600·카카오 하루 500·하루 기록 이름표(62줄까지). 같은 클래스를 `ip:<해시>`(IP마다 하루 등록·검색 수), `code:<해시>`(연결 코드), `global:<이름>`(서버 전체 하루 수)에도 쓴다. 요청은 인스턴스 안에서 차례로 처리합니다.
- 메타데이터 암호화: 감싼 기록 v3(범위·만료·주인이 암호문 안), 하루 기록 이름은 HMAC(날짜가 보이지 않음).
- MCP: 바꾸는 도구 `destructiveHint: true`, 사용자 글은 `{"untrusted_user_text": …}`로 감쌈. 새 동작(목표·여행·수면·안전한 설정).
- OAuth 2.1(`src/oauth.js`): `/.well-known/oauth-protected-resource`, `/.well-known/oauth-authorization-server`, `POST /oauth/register`, `/oauth/authorize`(연결 코드 + PIN + CSRF + CSP), `POST /oauth/token`(PKCE S256, access 8시간, refresh는 하루에 한 번 바뀜), 앱용 `POST /oauth/code`(기록은 KV가 아니라 DO).
- KV 쓰기 아끼기(REV1110A06): 같은 내용의 하루는 다시 쓰지 않고, `/oauth/register`는 IP당 하루 10·전체 200, 새 등록은 IP당 하루 20·전체 500, 서버 전체 쓰기는 `KV_DAILY_WRITE_BUDGET`(기본 900)에서 멈춰 429를 준다.
- 시험: `npm test`(가짜 KV와 진짜 `UserState`를 메모리 저장소 위에서 돌리는 가짜 DO, `test/fakes.mjs`).

규격 전체는 [docs/ACTIVITY_RELAY_API.md](../../docs/ACTIVITY_RELAY_API.md) 12~16장.

### 배포 (대표님이 하는 일)

배포 전에 알아 둘 것:

1. **되돌릴 수 없음**: `[[migrations]] new_sqlite_classes = ["UserState"]`는 처음 배포할 때 한 번 적용됩니다. 이전 Worker 버전으로 롤백해도 DO 클래스·저장소는 남고, 이전 코드는 DO를 모르므로 그 사이 DO에 들어간 명령·키 목록·PIN은 보이지 않습니다. 또 v3 감싼 기록·HMAC 이름·DO 큐로 옮긴 자료는 이전 코드가 읽지 못합니다. 롤백이 필요하면 앱 쪽에서 키를 다시 만들고 기록을 다시 올려야 합니다. 클래스 이름을 바꾸거나 지울 때는 `renamed_classes`·`deleted_classes` migration이 따로 필요합니다(지우면 그 저장소도 지워짐).
2. **빌드 305 이하 앱**: 등록이 필요해 `/plan` 중계가 앱을 업데이트할 때까지 멈춥니다(대표 결정). 앱 새 빌드를 먼저 TestFlight에 올리고, 서버는 그 빌드가 퍼진 뒤(또는 동시에) 배포하는 순서를 권합니다.
3. **PIN 비밀(필수)**: 배포 전에 `npx wrangler secret put PIN_PEPPER --config wrangler.local.toml`을 실행하고 무작위 32바이트 이상 값(예: `openssl rand -base64 48`의 출력)을 붙여 넣습니다. 없으면 PIN 확인이 모두 `503 pin_check_unavailable`입니다. 값을 바꾸거나 잃으면 모든 사용자의 PIN이 맞지 않게 됩니다. 저장소·로그·채팅에 남기지 마세요.
4. **무료 한도**: KV 하루 쓰기 1,000·지우기 1,000·목록 1,000, DO 요청 하루 10만·행 쓰기 10만. 요청마다 DO 예산 한 줄을 씁니다. OAuth 연결은 refresh마다(8시간에 한 번 쓸 때) KV 쓰기 1번, 하루에 한 번 refresh 토큰이 바뀔 때 2번입니다. 서버 전체 KV 쓰기는 `wrangler.toml`의 `KV_DAILY_WRITE_BUDGET`(기본 900)에서 멈추므로, 쓰는 사람이 늘면 유료 요금제로 바꾸고 이 값을 올려야 합니다.

배포 순서(`server/trip-relay`에서):

```sh
npx wrangler secret put PIN_PEPPER --config wrangler.local.toml   # 처음 한 번, 무작위 32바이트 이상
npm test                                              # 75개 통과 확인
npx wrangler deploy --dry-run --config wrangler.local.toml --outdir /tmp/relay-dry   # 바인딩 확인: USER_STATE, PLANS, POST_LIMIT(20/60s), KAKAO_LIMIT, REQUEST_LIMIT
npx wrangler deploy --config wrangler.local.toml      # migration v1-user-state가 함께 적용됨
npx wrangler deployments list --config wrangler.local.toml
curl -s https://<중계 서버 주소>/.well-known/oauth-authorization-server   # 200
curl -s -o /dev/null -w '%{http_code}\n' https://<중계 서버 주소>/plan -H "Authorization: Bearer $(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=')"   # 401
```

`wrangler.toml`(공개용, KV id 자리표시)과 `wrangler.local.toml`(실제 KV id·도메인) 모두에 `USER_STATE` 바인딩과 migration, `REQUEST_LIMIT`이 들어 있습니다. 비밀값: `KAKAO_REST_API_KEY`(그대로), `PIN_PEPPER`(새로).

## 저장소를 KV에서 D1로 (D1R1119A01)

값 저장소가 Cloudflare KV(`PLANS`)에서 D1(`RELAY_DB`, 데이터베이스 `taption-trip-relay`)로 바뀝니다. 코드는 `env.PLANS.get/put/delete/list`를 그대로 부르고, `RELAY_DB`가 있으면 `src/d1kv.js`가 그 호출을 D1(표 `kv_entries`)로 처리합니다. 암호화(AES-GCM)는 그대로입니다. 위 「무료 한도」의 KV 하루 쓰기 1,000 설명은 D1 전환 뒤에는 D1 하루 10만 행 쓰기로 읽습니다.

- **쓰기·삭제는 D1에만**: 옛 KV에는 쓰지 않습니다.
- **읽기는 D1 먼저, 없으면 옛 KV**: 옛 KV 값을 읽으면 남은 TTL 그대로 D1로 복사합니다(Lazy Migration). 옛 KV 바인딩이 없어도 동작합니다.
- **삭제 표식**: 옛 KV에 같은 키가 남아 있을 때만 D1에 「삭제됨」 행을 두어 되살아나지 않게 합니다(만료는 옛 항목과 같게).
- **list**: D1 결과와 옛 KV의 아직 옮기지 않은 키를 합쳐 이름순으로 돌려주고, cursor는 「마지막으로 준 이름」입니다. 옛 KV는 접두어 아래를 끝까지 읽으므로 옛 KV에 키가 많으면 읽기가 늘어납니다(이관 뒤 바인딩을 떼면 사라짐).
- **쓰기 예산**: D1 무료 하루 10만 행 쓰기에 맞춰 서버 전체 `KV_DAILY_WRITE_BUDGET` 80000, 주인별 하루 5000으로 올렸습니다(변수 이름의 KV는 옛 이름 그대로).

### D1 배포 (대표님이 하는 일)

`wrangler.toml`(공개)에는 `database_id = "REPLACE_WITH_D1_DATABASE_ID"` 자리표시만 있고, 실제 id는 git에 없는 `wrangler.local.toml`의 같은 `[[d1_databases]]` 블록에 넣습니다(KV id를 넣던 방식 그대로).

```sh
npx wrangler d1 create taption-trip-relay                # 출력되는 database_id를 wrangler.local.toml의 [[d1_databases]]에 넣는다
npx wrangler d1 migrations apply taption-trip-relay --remote --config wrangler.local.toml
npm test
npx wrangler deploy --config wrangler.local.toml
```

**옛 KV 바인딩 제거(D1R1119A02, 2026-11-19)**: 기다리지 않고 `scripts/kv-to-d1.mjs`로 옛 KV에 남은 키 133개를 D1로 일괄 복사(`INSERT OR IGNORE`라 D1의 새 값·삭제 표식은 안 덮음, 값은 출력하지 않음)한 뒤, 모든 키가 D1에 있음을 확인하고 두 toml에서 `[[kv_namespaces]] PLANS` 블록을 지웠다. `wrangler.local.toml`을 새로 만들 때는 KV 블록 없이 `[[d1_databases]]`만 둔다. 이 스크립트는 옛 KV가 다시 필요한 때(되돌리기)에만 쓴다.

```sh
node scripts/kv-to-d1.mjs --config wrangler.local.toml --out /tmp/kv-to-d1.sql          # SQL만 만든다(읽기만)
node scripts/kv-to-d1.mjs --config wrangler.local.toml --out /tmp/kv-to-d1.sql --apply  # D1에도 적용
```

## 공용 공지·정적 데이터 (R2PUB1119A01)

모두에게 같은 공지·POI 팩·온디바이스 모델을 R2 버킷(`PUBLIC_BUCKET`, `taption-trip-public`)에서 **읽기 전용**으로 줍니다. 인증·CORS·속도 제한은 없고(앱은 네이티브), `route()`에서 공용 표 바로 뒤, `USER_STATE` 확인 앞에서 가로챕니다(`src/public.js`). Worker에는 R2 `put`/`delete` 호출이 없고, 주인 키·AI 키·OAuth 토큰은 이 길에서 읽지 않으며, R2 자격 증명은 비밀값으로도 두지 않습니다(바인딩만).

| 경로 | 응답 |
| --- | --- |
| `GET /public/announcements` | 버킷 `announcements/latest.json`을 **고치지 않고** 그대로. 200 + `etag` + `cache-control: public, max-age=300`. 바인딩·파일이 없거나 JSON이 깨졌거나 `items`가 배열이 아니면 항상 200 `{"version":0,"items":[]}` + `no-store`. `If-None-Match`가 맞으면 304 |
| `GET /public/assets/<접두어>/<파일…>` | 접두어는 `announcements`·`packs`·`models`만. 없으면 404, 200은 `etag`·`accept-ranges: bytes`·`content-type`, `Range`는 206 + `content-range`, 잘못된 범위는 416, `If-None-Match`는 304. `announcements/`는 `max-age=300`, 나머지는 `max-age=86400` |
| 그 밖의 메서드 | 405 + `allow: GET`(HEAD 포함) |

키 모양: 각 칸은 `^[A-Za-z0-9][A-Za-z0-9._-]*$`, 8칸·200자 이하. `%`·공백·역슬래시·빈 칸(`//`)·`.`으로 시작하는 칸은 정규화하지 않고 **400**으로 거부합니다. 그래서 올리는 파일 이름도 영문·숫자·`.`·`_`·`-`만 씁니다. `..`·`%2e%2e` 칸은 URL 해석기가 먼저 걷어내므로 허용 접두어 밖이 되어 404입니다. 파일 이름 없이 `/public/assets/packs/`만 오면 404입니다. 엣지 캐시(`caches.default`)가 있으면 공지 200 응답만 `max-age`만큼 캐시하고, 없으면(시험·로컬) 그냥 R2로 갑니다.

### 공지 JSON 스키마 초안

`version`은 올릴 때마다 1씩 올리는 정수(`0`은 서버가 주는 「아직 없음」). 서버는 아래 시각·빌드 조건으로 거르지 않습니다 — 거르는 일은 앱 몫입니다. 예: `test/fixtures/public-announcements.json`.

| 필드 | 필수 | 형식·한도 | 뜻 |
| --- | --- | --- | --- |
| `version` | 필수 | 1 이상 정수 | 공지 묶음의 판 |
| `items` | 필수 | 배열, 최대 50개 | 공지 목록 |
| `items[].id` | 필수 | `[a-z0-9][a-z0-9._-]{0,63}` | 바뀌지 않는 식별자(앱의 「읽음」 표시) |
| `items[].title` | 필수 | 1~100자 평문 | 제목 |
| `items[].body` | 필수 | 1~2000자 평문(HTML·마크다운 금지) | 본문 |
| `items[].kind` | 필수 | `info`·`update`·`warning`·`critical` | 표시 분류, 이 순서가 곧 심각도 |
| `items[].startsAt` | 선택 | ISO 8601(오프셋 포함) | 이때부터 보임. 없으면 즉시 |
| `items[].expiresAt` | 선택 | ISO 8601 또는 `null` | 이때부터 안 보임. 없으면 계속 |
| `items[].minBuild` | 선택 | 정수 | 이 빌드 미만 앱에는 안 보임 |
| `items[].maxBuild` | 선택 | 정수 또는 `null` | 이 빌드 초과 앱에는 안 보임 |
| `items[].link` | 선택 | `https://`, 300자 이내 | 「자세히」로 열 주소 |
| `items[].titleByLang`·`bodyByLang` | 선택 | `{"en": "…", "ja": "…"}` | 다른 언어. 없으면 `title`·`body`(기본 한국어) |

공지를 올리거나 바꾸거나 내릴 때는 아래 명령을 손으로 치는 대신 `scripts/announce.mjs`(BRG1119A01)를 씁니다: 지금 올라간 공지에 합치고(`version`은 +1) 스키마를 검사해 미리보기를 보여 주며, `--upload`를 붙여야만 R2에 올립니다(`--remote` 자동). 예: `node scripts/announce.mjs --host <앱이 쓰는 중계 서버 주소> --title "점검 안내" --body "…" --kind warning --upload`. 비야의 공지 게시 요청 절차는 `pickle-bridge/README.md` 10절.

### R2 배포·업로드 (최초 설정 절차)

```sh
npx wrangler r2 bucket create taption-trip-public
# wrangler.local.toml의 [[d1_databases]] 아래에 wrangler.toml과 같은 [[r2_buckets]] PUBLIC_BUCKET 블록을 넣는다
npm test
npx wrangler deploy --config wrangler.local.toml
```

업로드는 이 CLI뿐입니다(공용 버킷에 쓰는 길은 이것 하나, 앱 키로는 읽기만). **Wrangler v4부터 `wrangler r2 object`는 `--remote` 없이는 로컬 시뮬레이터에만 쓰므로**, 올린 것처럼 보여도 실제 버킷에는 없습니다. 반드시 `--remote`를 붙입니다.

```sh
npx wrangler r2 object put taption-trip-public/announcements/latest.json \
  --file ./announcements.json --content-type application/json \
  --cache-control "public, max-age=300" --remote --config wrangler.local.toml
```

POI 팩·모델도 같은 방식(`packs/…`, `models/…`). 배포 뒤 확인: `curl -s -o /dev/null -w '%{http_code}\n' <앱이 쓰는 중계 서버 주소>/public/announcements`가 200, `-H 'If-None-Match: <받은 ETag>'`로 304, 없는 파일은 404.

무료 한도(2026-11-19 Cloudflare 문서 기준): R2 저장 10GB·월, Class A(쓰기·목록) 월 100만, Class B(읽기) 월 1,000만, 나가기 전송료 무료. Worker 요청은 무료 계정 하루 10만 건에 함께 세어지므로 공지는 엣지 캐시로 R2 읽기를 줄입니다. 유료 전환은 대표 결정 없이 하지 않습니다. iOS 연동(언제·얼마나 자주 부르는지, `kind`별 표시, 읽음 표시)은 이번 범위가 아니며 별도 후속 요청입니다.

## D1 정리 cron (CLN1124A01, 리뷰 S7)

`wrangler.toml` `[triggers] crons = ["17 18 * * *"]`(UTC 18:17 = 한국 03:17)에 `scheduled` → `src/cleanup.js`가 돕니다. 이미 약속·코드에 있는 보관 기간만 쓰고, 만료 전 행은 지우지 않습니다.

| 표 | 지우는 것 |
| --- | --- |
| `kv_entries` | `expires_at`이 지난 행(읽기에서 이미 「없음」). 옛 KV(`PLANS`)가 묶여 있으면 만료된 삭제 표식만 |
| `misclass_samples` · `unknown_merchants` | 1년 지난 행(각 모듈 `retentionMs`) |
| `device_usage_daily` · `device_ai_route_daily` | 35일 지난 날(`REPORT_LIMITS.keepDays`) |
| `ai_tasks` | 마지막으로 바뀐 지 30일 지난 줄(`AI_TASK_KEEP_DAYS`). 선점이 살아 있는 줄은 남김 |

- 지우지 않는 표: `voyage_usage`(누적 토큰 상한의 근거), `user_ai_quotas`·`merchant_rules`·`agent_tokens`·`system_ai_config`, `ai_learning_events`·`ai_feedback_logs`(보관 기간 미정 — 대표 결정 전).
- 한 번에 묶어서: `DELETE … WHERE rowid IN (SELECT rowid … LIMIT 500)`, 표당 2,000행·전체 6,000행까지. 남은 것은 다음 날 이어서. 이 삭제는 `KV_DAILY_WRITE_BUDGET`에 세지 않습니다(무료 하루 10만 행 쓰기 가운데 예산 8만 밖의 여유 안).
- 배포는 `--config wrangler.local.toml`이라 **그 파일에도 같은 `[triggers]` 블록**을 넣어야 cron이 걸립니다.

## 오분류 교정 표본 모으기 (CLS1119A01)

앱의 「분류 개선 데이터 수집」(MSC1119A01)을 켠 사용자가 **「보내기」를 눌렀을 때만** 올리는 비식별 표본을 D1 표 `misclass_samples`에 쌓습니다(마이그레이션 `migrations/0002_misclass_samples.sql`). 앱의 「서버로 보내기」(MSC1119B01)가 이 경로를 부르고, 모인 표본은 `scripts/classifier-report.mjs`로 맥에서 집계합니다(아래). 코드는 `src/classifier.js`.

| 경로 | 누가 | 응답 |
| --- | --- | --- |
| `POST /classifier-samples` | 주인 키 | 본문 `{"format":"bokki-misclassification","version":1,"ruleVersion":"…","samples":[1~200개]}`, **1MB까지**. `201` `{"ok":true,"accepted":n,"duplicates":n,"rejected":n}`. 같은 `id`는 무시, 허용 목록에 안 맞는 표본은 그 표본만 `rejected`. `422` 형식·건수 틀림, `413` 1MB 초과, `429 classifier_daily_limit` 하루 2,000건 초과(24시간 창, `retry-after: 3600`) |
| `DELETE /classifier-samples` | 주인 키 | `200` `{"ok":true,"deleted":n}` 내가 올린 표본을 모두 지운다 |
| `GET /classifier-samples/admin?since=<seq>&limit=<1~500>` | 운영자 토큰 | `200` `{"format","version","samples":[{"seq":n,…표본}],"next":seq}`. `CLASSIFIER_ADMIN_TOKEN`(32자 이상 비밀값)이 없으면 `503`, 틀리면 `401`. 주인·받은 시각은 내주지 않는다 |

- **허용 목록 검사**: 표본은 앱 형식의 열쇠(15개, 특징 9개)와 일치해야 하고, 문자열은 짧은 영문 코드 모양(`^[a-z][A-Za-z0-9_-]{0,31}$` 등)만 받습니다. 한글·공백·긴 글·모르는 열쇠·범위 밖 숫자는 거부합니다. 그래서 좌표·이름·제목이 실수로 들어와도 저장되지 않습니다.
- **저장**: `owner`는 주인 키 유래 해시(하루 한도·「내 표본 지우기」용)로 표본 안에 없고, 받은 시각(`received_at`)은 보관 기간과 하루 한도에만 씁니다.
- **보관 1년**(대표 결정 2026-11-19): 올릴 때마다 1년이 지난 표본을 지우고, 하루 한 번 cron(위 「D1 정리 cron」)도 같은 기준으로 지웁니다.
- **한도**(대표 결정 2026-11-19): 한 번 200건·1MB, 하루 2,000건(주인별).

### 맥에서 표본 집계 (MSC1119B02)

```sh
CLASSIFIER_ADMIN_TOKEN=… node scripts/classifier-report.mjs --host <중계 서버 주소> [--rule-version classifier-v1r4] [--min-count 5] [--json] [--save 표본.json]
node scripts/classifier-report.mjs --token-file <토큰 파일> --host <주소>   # 토큰을 셸 기록에 남기지 않으려면
node scripts/classifier-report.mjs --input 표본.json                       # 받아 둔 표본으로 다시 집계(서버를 부르지 않음)
```

`GET /classifier-samples/admin`을 500건씩 끝까지 읽어(읽기만 합니다) 「자동 분류 → 사용자 분류」 쌍별로 건수·시간대·요일·움직임·속도·확신도를 집계하고, 같은 쌍이 `--min-count`건(기본 5) 이상 반복된 것을 규칙 고칠 후보로 문장으로 요약합니다(예: 확신도 high인데 틀림 → 점수 구간 재보정, 직접 만든 분류 반복 → 새 상세 분류, 이동수단 경계 속도 점검). 토큰은 환경변수나 `--token-file`로만 받고 출력·로그에 쓰지 않으며, 서버 주소도 인자로만 받습니다. `--save`는 표본 원본을 파일로 남기므로 저장소 밖에 둡니다. 시험은 `test/classifier-report.test.mjs`.

### 배포 (0002 최초 설정 절차 — 운영 서버는 0008까지 적용됨)

```sh
npx wrangler d1 migrations apply taption-trip-relay --remote --config wrangler.local.toml   # 0002 적용
npx wrangler secret put CLASSIFIER_ADMIN_TOKEN --config wrangler.local.toml                  # 32자 이상 임의 문자열(학습용 읽기)
npm test
npx wrangler deploy --config wrangler.local.toml
```

마이그레이션 없이 배포하면 표가 없어 `POST`가 `500`입니다. 순서를 지켜 주세요. 앱 빌드 354는 이 경로를 아직 부르지 않으므로 서버만 배포해도 사용자에게 달라지는 것은 없습니다. 「서버로 보내기」가 든 앱 빌드가 나가려면 이 배포가 먼저여야 합니다(없으면 앱이 500을 받아 「서버가 받지 못했어요」를 보입니다).

## 여행 공유 방(TSH1114A26)

`/share/rooms`(방 만들기, 앱 등록 키)와 `/share/rooms/<방 id>/…`(입장·따라잡기·쓰기·잠금·공지 확인·WebSocket, 방의 참여 토큰). 방마다 Durable Object `ShareRoom` 하나이고 기기가 암호화한 덩어리만 둡니다. 규약 전체는 [docs/TRIP_SHARE_PROTOCOL.md](../../docs/TRIP_SHARE_PROTOCOL.md).

배포하려면 `wrangler.local.toml`에도 `wrangler.toml` 끝의 `SHARE_ROOM` 바인딩과 migration `v2-share-room`을 더합니다. 없으면 `/share/…`만 503이고 나머지는 그대로입니다. 새 비밀값은 없습니다.

배포 뒤 확인: 앱 새 빌드로 실행 → 「AI 연결」에서 PIN 설정 → 연결 키 만들기 → claude.ai 사용자 지정 커넥터에 `https://<중계 서버 주소>/mcp` 추가 → 앱의 연결 코드와 PIN으로 승인 → 「AI 연결」에 Claude가 연결됨으로 보이는지.

## 공통 규칙 (SRL1116A01)

운영자가 서명한 규칙 묶음을 모든 앱이 받아 쓰고, 동의한 사용자의 기기가 거른 후보를 모아 대표가 검토한다. 설계와 배포 순서는 `docs/AI_SERVER_PLAN.md`.

- 앱: `GET /shared/rules?since=<판>`(등록된 검색·주 키, 같으면 304), `POST /shared/candidates`(주 키, 동의한 사용자만).
- 운영자: `GET /shared/admin/bundle`, `GET /shared/admin/candidates?min=2`, `DELETE /shared/admin/candidates?fps=a,b`, `POST /shared/admin/publish {payload, signature}`. `Authorization: Bearer <SHARED_RULES_ADMIN_TOKEN>`. 보통은 `scripts/shared-rules/admin.mjs`로 쓴다.
- 비밀값(둘 다 없으면 관리 길은 503): `npx wrangler secret put SHARED_RULES_PUBLIC_KEY`(Ed25519 공개 키 base64), `npx wrangler secret put SHARED_RULES_ADMIN_TOKEN`(32자 이상). 서명 개인 키는 서버에 두지 않는다.
- 저장: Durable Object 인스턴스 `shared:rules`(묶음 하나·후보 지문별 한 줄, 누가 올렸는지는 적지 않음)와 사용자 인스턴스의 `sharedSent`(올린 지문) 및 하루 수.

## 의미 검색 — Voyage AI 임베딩·리랭크 (VYG1124A01)

앱이 「의미 검색」 스위치를 켠 사용자에 한해 부르는 길입니다. 상류는 MongoDB Atlas의 Voyage 엔드포인트(`ai.mongodb.com/v1/embeddings`·`/v1/rerank`) 두 개뿐이고, 글과 벡터는 서버 어디에도 남기지 않습니다(D1에는 날짜·모델·종류별 토큰 수만).

| 요청 | 범위 | 응답 |
| --- | --- | --- |
| `POST /search/embed` `{texts:[1~128개], inputType?: "query"\|"document"}` | 주인 | `200 {format:"bokki-embed", version:1, model, dim, vectors:[[…]\|null], skipped, tokens, limits:{rpm,tpm,batch}}`. 저하: `200 {vectors:null, reason, retryAfter?, cap?}`. `422` 빈 배열·129개·글 2,000자·합계 20,000자 초과, `503 unavailable` 키나 D1 없음 |
| `POST /search/rerank` `{query, documents:[1~50개], topK?: 1~50(기본 10)}` | 주인 | `200 {format:"bokki-rerank", version:1, model, scores:[{index, score}], skipped, tokens, limits}`(점수 높은 순, `index`는 받은 `documents`의 자리). 저하: `200 {scores:null, reason}` |

- **거르기**: 좌표 쌍·다섯 자리 이상 숫자·끊어 쓴 카드·계좌(9자리 이상)·이메일·전화 꼴이 든 글은 상류로 보내지 않고 그 자리를 `null`로 둡니다(`skipped`에 셈). 질문이 걸리면 리랭크는 `reason:"filtered"`로 저하합니다.
- **저하**: 429·5xx·8초 타임아웃은 한 번만 다시 부르고(`Retry-After`를 따르되 10초를 넘으면 기다리지 않음), 그래도 안 되면 `reason: rate_limited | upstream`으로 답합니다. 502를 주지 않습니다. `reason: token_cap`(`cap: daily|total` — 하루 상한은 임베딩만, 누적 상한은 임베딩·리랭크 모델마다 따로 세고 닿은 쪽만 멈춤), `accounting_unavailable`(표가 없음 — 마이그레이션 전).
- **env**: 비밀 `VOYAGE_API_KEY`. 선택 `VOYAGE_EMBED_MODEL`(기본 `voyage-4-lite`)·`VOYAGE_RERANK_MODEL`(기본 `rerank-3-lite`)·`VOYAGE_RPM`(3)·`VOYAGE_TPM`(10000)·`VOYAGE_DAILY_TOKEN_CAP`(1,000,000)·`VOYAGE_TOTAL_TOKEN_CAP`(150,000,000, 임베딩 모델 누적)·`VOYAGE_RERANK_TOTAL_TOKEN_CAP`(150,000,000, 리랭크 모델 누적)·`VOYAGE_INPUT_TYPE=off`(상류가 `input_type`을 거절할 때). 기본 숫자는 `src/api-limits.js` 한 곳에 있습니다.
- `/openapi.json`에는 넣지 않습니다(AI가 부르는 경로만 담는 문서이고, 이 길은 앱 주인 키 전용).

## 공용 검색 프록시 — Algolia (ALG1124A01)

| 요청 | 범위 | 응답 |
| --- | --- | --- |
| `GET /search/public?q=<1~60자>&city=<슬러그>&kind=place\|city&limit=<1~20, 기본 10>` | 검색 | `200 {format:"bokki-search", version:1, hits:[…], total, source:"algolia", degraded:false}`. 키 없음·상류 실패는 `200 {hits:[], total:0, source:"local", degraded:true, notice:"algolia_not_configured"\|"algolia_failed"}`. `422` 입력 틀림, `429 algolia_search_daily_limit` |
| `POST /search/admin/public {city, version}` | 운영자 토큰 | R2 `packs/trip/<도시>/<판>/index.json` → 색인 `trip_public_v1`(도시 문서 1건) + 설정 적용 + 같은 도시의 옛 판 삭제 |

- 서버가 `ALGOLIA_SEARCH_KEY`로 `trip_packs_v1`·`trip_public_v1`을 한 번에 찾고(팩 항목이 도시 문서보다 앞), 상류를 부르기 전에 `global:algolia-search`(env `ALGOLIA_SEARCH_DAILY`, 기본 5,000)에서 1을 뺍니다. 기존 `/search/packs/key`(발급 3,000/일)는 그대로입니다.
- 응답 칸은 허용 목록뿐입니다(`index`·`objectID`·`kind`·`city`·`version`·`name`·`nameKo`·`category`·`area`·`tags`·`hours`·`priceHint`·`photo`·`lat`·`lng`·`source`·`checkedAt`, 도시 문서는 `country`·`categories`·`count`·`generatedAt`). 주소·전화·메모·출처 주소는 없습니다.
- 새 시크릿은 없습니다(관리 키는 `ALGOLIA_WRITE_KEY` 하나). 색인 순서: 팩 업로드 → `/search/admin/settings` → `/search/admin/index` → `/search/admin/public`(`node tools/admin-console/search-index.mjs <도시>:<판> public:<도시>:<판>`).

## 외부 API 사용량 (API1124A01)

| 요청 | 범위 | 응답 |
| --- | --- | --- |
| `GET /admin/api-usage` | 운영자 토큰 | `200 {format:"bokki-api-usage", version:1, day, fetchedAt, rows:[{id, label, provider, unit, source, used, limit, remaining, percent, status, configured, parts?, note, where}], counters:[{name, day, count, limit}], device}`. 읽기만 합니다. 토큰이 32자 미만이면 `503`, 틀리면 `401`. D1이 없어도 `200` |
| `POST /usage/report` `{format:"bokki-usage-report", version:1, day, items:[{api, count}]}` | 주인 | `204`. `api`는 `algolia_search`·`google_map_load`만, `items` 1~10개, `count` 0~10억 정수, `day`는 서버 기준 어제~내일(UTC, 기기 현지의 오늘·어제). 같은 날은 마지막 값으로 덮습니다. 35일 지난 내 줄은 지웁니다 |
| `GET /admin/credits-status` | 운영자 토큰 | `200 {format:"bokki-credits-status", version:1, fetchedAt, ai:{mode, effective, month, spendUsd, capUsd, percent, capSource, unknownCalls, today}, cards:[{service, title, status, flags, grants, estimate, remainingPercent, drift, forecast}], timeline, alerts}`. 크레딧 상태(CRD1128A01 1-3, `src/credits.js`). 우선순위 `blocked`>`expiring`(D-30, KST)>`saver`(95%)>`warn`(80%)>`ok`, 모르면 `unknown`·`null`. 표가 없으면(0008 전) 그 칸만 `null`. 처음 본 경고는 `credit_alerts`에 한 줄 |
| `PUT /admin/credits/grants` `{grants:[{id, service, label, kind, amount, unit, period, resetZone?, expiresOn?, verified, zeroLock?, zeroLockCheckedOn?, note?}]}` | 운영자 토큰 | `200 {ok, grants}` / `422 {errors:[{index, field}]}`. 최대 50줄, 있으면 고침. 크레딧 금액·만료일은 코드가 아니라 이 행에 둡니다 |
| `POST /admin/credits/snapshots` `{format:"bokki-credit-snapshots", version:1, items:[{grantId, metric, day, source:"provider"\|"manual", value, unit, observedAt}]}` | 운영자 토큰 | `204`. 최대 200줄, 등록된 크레딧만, `server` 출처 거절 |
| `GET /admin/credits/history?grantId=&days=90` | 운영자 토큰 | `200 {format:"bokki-credit-history", version:1, grantId, days, from, rows:[{day, metric, source, value, unit}], aiUsage:[{day, calls, failed, usd}]}`. 최대 400일 |
| `POST /admin/credits/alerts/ack` `{grantId, periodKey, level}` | 운영자 토큰 | `204`, 없으면 `404` |

- 한도 표는 `src/api-limits.js` 하나입니다(운영 콘솔도 이 파일을 읽습니다). 모르는 한도는 `null`입니다.
- 새 서버 전체 카운터(상류를 실제로 부를 때 1씩, 캐시 적중·검증 실패·키 없음은 세지 않음): `global:kakao`(`KAKAO_DAILY`, 기본 10,000)·`global:google-places`(`GOOGLE_PLACES_DAILY`, 기본 30 — 장소 하나에 2)·`global:tour`(`TOUR_DAILY`, 기본 1,000)·`global:ex`(`EX_DAILY`, 기본 없음 = 세기만)·`global:tago`(`TAGO_DAILY`, 기본 없음). 한도를 넘어 상류를 못 불렀으면 `429 <이름>_daily_limit`. 카운터를 저장하지 못하면 구글 Places만 부르지 않고 `503 google_places_counter_unavailable`(하드 캡, CRD1128A02), 나머지는 그대로 부릅니다.
- `percent`는 0~1 비율입니다(`>= 0.8` warn, `>= 1` full). `status`: `ok`·`warn`·`full`·`unknown`·`unconnected`·`absent`.
- **MongoDB Atlas 줄(API1124B01)**: `voyage` 바로 뒤. M0는 요청/일 쿼터가 없어 한도는 모두 `null`이고, `global:atlas-index`(색인 문서 1건당 1)·`global:atlas-query`·`global:atlas-delete`(요청 1회당 1)를 막지 않고 셉니다. 저장소를 실제로 부르기 직전에 세는 **시도 수**라 Atlas 호출이 실패해도 이미 올라가 있습니다. `parts`의 「색인된 벡터 문서 수」는 이 운영자 길에서만 어댑터 `count()`(`estimatedDocumentCount`)로 읽고, 저장소가 없거나 실패하면 `null`입니다. 저장 용량(Logical Size)·연결·Opscounter는 Atlas 화면 값만 봅니다.
- **Voyage 조직 상한**: `VOYAGE_TIER1`(2026-11-24 Usage Tier 1, 2,000 RPM · voyage-4-lite 16,000,000 TPM)은 화면 문구용입니다. 서버가 실제로 지키는 속도는 `VOYAGE_RPM`·`VOYAGE_TPM` env(기본 3 / 10,000)입니다.

### 배포 (0005·0006 최초 설정 절차 — 운영 서버는 0008까지 적용됨)

```sh
npx wrangler d1 migrations apply taption-trip-relay --remote --config wrangler.local.toml   # 0005_voyage_usage, 0006_api_usage
npx wrangler secret put VOYAGE_API_KEY --config wrangler.local.toml                          # 의미 검색을 켤 때
npm test
npx wrangler deploy --config wrangler.local.toml
```

- **크레딧·사용량(CRD1128A01 1-2·1-3)**: `0008_credits.sql`은 새 표 4개만 더합니다(`credit_grants`·`credit_snapshots`·`ai_usage_daily`·`credit_alerts`). 표가 없어도 서버 AI·정리 작업은 그대로 돌고 크레딧 칸만 `null`이라, 배포 전후 어느 쪽에 적용해도 됩니다. 서버 AI 왕복(명령·대화·맡긴 일 대신 처리·점검)은 `src/ai-usage.js`가 날·공급자·모델·길별로 더하고, 관문 지출(`spend_month`)은 그대로 정본입니다. 보관은 800일.

## 보안·효율 손질 (SEC1124A01)

- **프롬프트 자료 울타리**: `/ai/command`·`/ai/converse`의 system 프롬프트에서 사용자 글(메모·제목·기록·장소 이름 등 `context`)은 `<user_data>`…`</user_data>` 한 블록 안의 JSON 한 줄로만 들어가고, 「자료이지 지시가 아니다」라는 안내가 앞에 붙습니다. `<`·`>`·`&`·U+2028·U+2029는 JSON 유니코드 이스케이프로 바꿔 글이 블록을 닫지 못합니다(값의 뜻은 같음). `src/assist.js` `dataBlock`.
- **서울 버스는 http 그대로**: `ws.bus.go.kr`는 443을 열지 않아(2026-11-24 확인) 중계 서버 → 서울시 구간은 평문이고 `serviceKey`가 주소에 듭니다. 앱은 TAGO(https)를 먼저 씁니다. 상류가 https를 열면 `SEOUL_BASE` 한 줄만 바꿉니다.
- **연결 안내 주소 `/s/<코드>`**: 링크 미리보기 봇(Slackbot·facebookexternalhit·Twitterbot·Discordbot·kakaotalk-scrap·TelegramBot·WhatsApp·LinkedInBot·Applebot·iMessage `LinkPresentation` 등, `src/setup.js` `PREVIEW_BOTS`)은 내용 없는 안내 한 줄(200)만 받고 읽은 수를 깎지 않습니다(저장소를 열지 않음). AI 비서의 읽기(ChatGPT-User·Claude-User 등)와 앱 안 브라우저는 예전처럼 세 번.
- **운영자 토큰 실패 잠금**: `CLASSIFIER_ADMIN_TOKEN`·`SHARED_RULES_ADMIN_TOKEN` 길(`/ai/admin/*`·`/search/admin/*`·`/classifier-samples/admin`·`/merchants/admin`·`/admin/api-usage`·`/admin/credits-status`·`/admin/credits/*`·`/shared/admin/*`)에서 IP마다 15분 안에 5번 401이면 15분 동안 `429 admin_locked`(맞는 토큰도). 실패 수는 그 IP의 `ip:` DO(`failCheck`·`failAdd`)에 둡니다. 새 비밀값·바인딩 없음, 토큰 비교는 그대로 `sameText`. 서버 토큰이 없으면(503) DO를 부르지 않습니다.
- **ai_tasks**: `/ai/command`의 `claimTask`·`finishTask` UPDATE도 `user_id`를 조건에 넣습니다(외부 에이전트 길은 예전 그대로 `req_id`만).
- **한 번에 읽기**: `/activity/summary`와 `GET /activity`(최근 7일)는 날마다 읽지 않고 `vault.getMany` → D1 `SELECT … WHERE key IN (…)` 한 번(80개씩)으로 읽습니다. 옛 KV 이관·표식·만료 처리는 `get`과 같고 응답·저장 형식은 그대로입니다.
- 시험: `test/sec1124.test.mjs`. 운영 서버 배포 완료(SRV1214A02 기준 `930e20be`에 포함).

## 명령 id·일 끝내기·푸시 몫 (SEC1128A02~05)

- **처리한 명령 id**: 앱이 `GET /command`로 조회한 ID는 승인·결과 대기 중에도 교체할 수 없습니다(`409 id_used`). 개별 삭제한 ID와 조회 뒤 만료되거나 큐에서 밀려난 ID는 합쳐서 최근 1,000개까지 기억합니다. 조회 전 같은 연결의 교체와 대기열 전부 지우기(`ids` 없음)로 제거된 대기 명령의 재전송은 허용합니다.
- **일 끝내기**: `/tasks/result`·`complete_ai_task`는 그 일을 맡은(`/tasks/claim`) 연결만. 시간이 지나 대기로 돌아간 일은 아무도 새로 맡기 전까지 전에 맡은 연결의 늦은 결과를 받습니다. 나머지는 `409 not_claimer`.
- **푸시 몫**: APNs에 보내지 못하면(429 제외) 미리 센 하루 수와 최소 간격을 돌려놓습니다.
- **`/ai/command` 예외**: 답을 만들다 예외가 나면 작업을 실패로 닫고 `503 unavailable`(`fallback: on_device`). 같은 `reqId`를 바로 다시 보낼 수 있습니다.
- 시험: `test/sec1128.test.mjs`, `test/push.test.mjs`. 운영 서버 배포 완료(SRV1214A02 기준 `930e20be`에 포함).


### 개인 규칙 동기화 경로

- AI용 OpenAPI에는 `GET/POST/DELETE /rules`를 제공한다. 쓰기 연결은 자신의 규칙만 수정·삭제할 수 있다.
- `POST /rules/ops`의 `{baseVersion, strictVersion?, ops}`와 `POST /rules/ack`의 `{version, engine, skipped}`는 앱 주인 키 전용이므로 AI용 OpenAPI에는 노출하지 않는다.
- 현재 앱은 대기 중인 규칙 변경을 묶음으로 모두 보낸 뒤 최신 규칙을 다시 읽는다. `baseVersion` 불일치는 변경 적용 후 `stale:true`로 알린다. 새 클라이언트는 `strictVersion:true`와 현재 `baseVersion`을 함께 보내면 버전 불일치 시 변경 전에 `409 {error:"stale_version",version}`을 받을 수 있다. 이때 최신 규칙을 다시 읽고 충돌을 처리한 뒤 재시도한다. 기존 앱은 명시하지 않으므로 기존 동작을 유지한다.
