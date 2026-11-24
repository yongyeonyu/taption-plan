---
id: 20261124-0945-bokki-ai-server-usage-quota-budget
created_at: 2026-11-24T09:45+09:00
status: done
finished_at: 2026-11-24T12:10+09:00
commit: 79f3a3e7
title: 서버 AI 사용량 한도(무료 28일 주 5회·유료 주 100회/평생 5,200회)·월 $50 예산 차단·온디바이스/서버 라우팅 경계·외부 AI 연결 Pro 전용
from: 비야
request_id: QTA1124A01
basis: 대표 직접 지시 (2026-11-24 09:20~09:43 출근길 통화) — 「카드로 새지 않게 막는 스위치」, 「한도에 닿으면 서버 호출을 끊고 온디바이스 모델로 넘기게요」에 「그거 넣어라」 · 「유료 사용자의 주당 이 한도를 표시해야 하는 것도 지시서에 넣어라」 · 「무료 사용자는 주 5회를 한 다음에 한 달 동안만 쓰게 해주지 뭐」 · 「주 5회, 그래, 주 5회로 가자」 · 「온디바이스에는 정해진 명령만, 어려운 건 서버」 승인 · 「외부 AI 연결도 유료 모델만 가능하고, 무료 모델은 불가능이야」 · 베타 예외(2026-11-24 09:47~09:49 통화) — 「베타 테스터는 이거 되게 해줘야 되는데」 → 「베타 테스터는 그냥 프로로 열리게 해줘, 그냥. 일단 지금 어차피 베타 빌드니까」 · 서버 검색 스위치(2026-11-24 09:53 통화) — 「어, 넣어주고. 그리고 설명을 해줘야 돼. 그 서버를 쓰면 뭐가 더 좋은지」 · 무료·유료 서비스 분리(2026-11-24 09:55 통화) — 「그냥 무료로 사용자의 서비스 자체를 나눈다는 거지」 · 저장소(2026-11-24 09:57 통화) — 「몽고 DB를 일단 기본으로 해가지고 유료 사용자만 그 서버 검색 활성화 가능하게 해주자고, 무료는 안 돼」 · 저장소 정정(2026-11-24 10:00경 통화) — 「아니면, 야, 이렇게 하자. 그냥 클라우드 플레어 그 DB. 그 무료를 일단 하고, 몽고 DB는 나중에 결정하자. 일단.」 → 10:05경 재확정으로 대체 · 저장소 재확정(2026-11-24 10:05경 통화) — 「그러면 일단 몽고 DB를 기본으로 넣자. 그러면 그 두 개를. 그러면 깔끔한 거 아니야?」
---

# 서버 AI 사용량 한도·평생 상한·월 예산 차단·라우팅 경계

## 개정 이력

- 2026-11-24 09:47 대표님 지시 — 베타 테스터 외부 AI 연결 예외 추가
- 2026-11-24 09:49 대표님 확정 — 베타 테스터는 외부 AI 연결만이 아니라 **Pro와 동일하게** 연다(주 100회·연결 UI·평생 상한 미적용, 4-4)
- 2026-11-24 09:53 대표님 지시 — **서버 의미 검색 스위치**(기본 OFF)와 사용자 설명 문구 추가(18절)
- 2026-11-24 09:55 대표님 확정 — 서버 의미 검색은 **유료·베타 전용**, 무료는 기기 안 검색만(서버 저장 0). 원가 근거 추가(18절)
- 2026-11-24 09:57 대표님 확정 — 저장소 기본은 **MongoDB Atlas**(M0 시작), Vectorize는 대안. Atlas 결제수단(카드) 등록 여부는 **대표님 확인 대기**(18-5) → **같은 날 10:00경 정정, 다시 10:05경 재확정으로 대체(아래 두 줄)**
- 2026-11-24 10:00경 대표님 정정 — 「아니면, 야, 이렇게 하자. 그냥 클라우드 플레어 그 DB. 그 무료를 일단 하고, 몽고 DB는 나중에 결정하자. 일단.」 → 구현 기준 저장소는 **Cloudflare(Vectorize) 무료 티어**로 되돌리고, Atlas(결제수단·유료 클러스터·M0·벡터 이관)는 **'나중 결정'으로 범위에서 뺀다**(18-1·18-5·18-6). → **같은 날 10:05경 재확정으로 대체(아래 줄)**
- 2026-11-24 10:05경 대표님 재확정(최종) — 「그러면 일단 몽고 DB를 기본으로 넣자. 그러면 그 두 개를. 그러면 깔끔한 거 아니야?」 → 구현 기준 저장소를 **MongoDB Atlas 무료 M0**로 되돌린다(Atlas = 벡터 저장·검색, Voyage AI = 임베딩, 같은 회사 두 서비스로 묶음). **M0는 결제수단 없이 무료**라 지금 카드가 필요 없고, **카드는 $500 크레딧·유료 클러스터(M10급) 전환 때만** 필요하다 — 그건 **나중 결정(지금 범위 아님)**(18-1·18-5·18-6)

- **작성**: 2026-11-24 09:45 (Asia/Seoul)
- **무엇을 하는가**: 앱의 서버 기본 AI(Bedrock Nova Lite)에 **쿼터**를 넣고, **일회성 Pro 구매 1건당 평생 누적 상한**을 걸고, **월 지출 임계에서 계정 전체 서버 AI를 자동으로 끊는 서킷 브레이커**를 둡니다. 함께 **무엇을 기기에서 처리하고 무엇만 서버로 보낼지의 경계**를 정하고, **외부 AI 연결을 구매자 전용으로 잠급니다**. 한도에 닿으면 앱은 **온디바이스 AI로 조용히 내려가고**, 사용자에게는 "기기에서 무료로 계속 됩니다"만 알립니다.
- **왜 지금**: 앱의 Pro는 **원타임 구매**입니다. 사용자가 늘면 매달 나가는 서버 원가만 늘고 새 매출은 없습니다. 지금 구조는 Pro 월 100회 상한뿐이고(`ai-core.js` `pro_monthly: 100`), **총량 상한도, 계정 전체 지출 차단도, 화면 표시도, 무료와 유료의 접근 경계도 없습니다.** 대표님 걱정 그대로입니다 — "사람이 몇 명 안 되면 상관없는데".
- **어디에 합류하는가**: 이 문서는 **`AIG1122A01` Step 1(D1·ID·쿼터·락)과 Step 2(서버 AI 두뇌 묶음)에 합류**하는 확장입니다. 그 구현을 대체하지 않고, 이미 있는 `limitsFor`·`quotaView`·`chargeQuota`·`429 quota_exceeded`·`GET /ai/quota`를 고쳐 씁니다. Pro 구매 확인(`PRO1123A01`)도 그대로 쓰고 구매 시점에 평생 카운터를 새로 시작하는 것만 더합니다.
- **이 문서는 코드를 쓰지 않습니다.** 비야는 지시서만 올리고, 구현·시험·커밋은 클로드 코드가 `AGENTS.md`·`pickle-bridge/README.md` 규약대로 합니다.

---

## 0. 범위

**만드는 것**

1. **쿼터**: 무료 = 등록 후 **28일 동안 주 5회**(7일 창), 유료 = **주 100회**(7일 창) + **평생 5,200회**.
2. **7일 창 카운터와 평생 카운터**를 D1 `user_ai_quotas`에 더하고, 성공한 응답만 한 번의 조건부 UPDATE로 센다(지금 `chargeQuota` 방식 그대로).
3. **체험 종료·한도 소진·예산 차단** 모두 `fallback: "on_device"`로 응답하고, 앱은 오류 팝업 없이 기기 AI로 내려간다.
4. **월 지출 서킷 브레이커**: D1에 월별 추정 지출을 누적하고, 임계(`spend_month_cap_usd`, 기본 **$50**)에 닿으면 계정 전체 서버 AI를 자동 차단 + 대표님 알림.
5. **라우팅 경계**: 정해진 구조화 명령은 기기, 자유 대화·여행·장문·전체 데이터 질의만 서버. **요청 종류로만** 결정하고 실패 시 서버로 자동 승격하지 않는다(5절).
6. **접근 잠금**: 외부 AI 연결(커넥터·`/mcp`)은 **Pro 전용**. 무료는 서버 AI 체험 28일 뒤 기기 AI + 로컬 기능만(4절). **베타 기기는 구매 없이 Pro와 같은 권한**을 받는다 — 주 100회·외부 AI 연결·평생 상한 없음(4-4).
7. **화면 표시**: 유료 `남은 횟수 / 100`, 무료 `남은 횟수 / 5` + 남은 체험 일수. 20% 이하 주의, 0이면 폴백 안내. 평생 잔여는 설정 한 곳에만.
8. **응답 규격**: AI 응답에 `quota: {limit, used, remaining, resetAt, scope}`를 싣고, D1을 단일 진실로 둔다.
9. **제공자 교체 어댑터**: Bedrock 호출부를 어댑터 한 곳으로 분리해 모델·공급자를 갈아 끼울 수 있게만 한다(**실제 전환은 하지 않는다**).
10. **서버 의미 검색**: **유료·베타 전용**. 구현 기준 저장소는 **MongoDB Atlas 무료 M0 클러스터**(조직 `BOKKIYAW`, 벡터 인덱스, 1,024차원). 스위치 ON/OFF(**기본 OFF**), 켜면 기기별로 격리된 임베딩만 서버에 저장되고 끄면 지운다. **무료는 이 기능이 없다** — 기기 안 검색만 하고 서버에 벡터를 저장하지 않는다(18절). **Cloudflare Vectorize는 대안·백업 경로로만** 적고 자동 전환·이중 쓰기는 만들지 않는다(18-6).

**만들지 않는 것**

- 새 요금제·새 상품·가격 결정(App Store Connect, 대표 몫).
- **요금 청구**: 이 한도는 사용량 카운터일 뿐이고, **카드 자동 청구는 어떤 경우에도 일어나면 안 된다**. AWS 예산 알림·결제수단·계정 설정은 대표님 승인 없이 건드리지 않는다.
- 서버 배포·D1 마이그레이션 적용·시크릿 입력(대표 몫).
- 다른 공급자로의 실제 전환(Cloudflare Workers AI·Google·Groq·자체 GPU) — 어댑터 자리만 만든다.
- 이미 있는 「AI 현황 · 학습」 탭·`/ai/admin/usage`를 없애거나 합치는 일.
- **새 유료 인프라 가입·유료 플랜 전환** — **Atlas 유료 클러스터(M10급) 생성·$500 크레딧 사용·결제수단 등록**은 대표님 몫이고, 한도에 닿았을 때의 **나중 단계**다. Cloudflare Workers 유료 플랜(월 $5) 전환도 하지 않는다. 지금 만드는 것은 **Atlas 무료 M0 안에서만** — M0는 **결제수단 없이 무료**라 지금 카드가 필요 없다(18-5).

---

## 1. 확정 값 (대표님 직접, 2026-11-24 09:20~09:43 통화)

| 항목 | 확정 값 | 비고 |
| --- | --- | --- |
| 서버 기본 AI 모델 | AWS Bedrock `us.amazon.nova-lite-v1:0` | 지금 운영 중인 기본 모델 |
| 입력 단가 | **$0.00006 / 1K 토큰** | 대표님 콘솔 실측 |
| 출력 단가 | **$0.00024 / 1K 토큰** | 대표님 콘솔 실측 |
| 호출 1회 | **9,500 입력 + 500 출력 = 10,000 토큰 = $0.00069** | 맥락이 통째로 들어가 약 1만 토큰 |
| **무료 쿼터** | **등록 후 28일 동안 주 5회**(7일 창), 체험 중 최대 20회 | 28일이 지나면 서버 AI·외부 AI 모두 잠금 |
| **유료(Pro 원타임) 쿼터** | **주 100회**(7일 창), **평생 누적 5,200회** | 5,200회 = 1년치 주 100회 |
| **베타 기기 쿼터**(테스터 3대 + 대표 1대, 총 4대) | **주 100회**(7일 창), **평생 상한 없음** | 구매 아님·판매 지표에서 무료. 체험 28일·주 5회 적용 안 함(4-4) |
| **월 지출 차단** | **$50** (운영 레버로 조정) | 넘으면 계정 전체 서버 AI 정지 |
| **외부 AI 연결** | **유료 전용**(베타 기기는 Pro 동등, 4-4) | 무료는 등록·접근·호출 모두 차단 |
| 보유 크레딧 | $1,100 (FOUNDERS $1,000 + Free Tier $100) | 계정 식별자는 이 문서에 쓰지 않는다 |
| 무료 1인 최대 원가 | **20회 × $0.00069 = $0.0138 (약 1.4센트)** | |
| 유료 1인 최대 원가 | **5,200회 × $0.00069 = $3.588 (약 $3.6)** | |

- **무료는 총량 상한 변수를 따로 두지 않는다.** 체험 기간(`FREE_TRIAL_DAYS = 28`)과 주 한도(`FREE_WEEKLY_LIMIT = 5`) 둘로만 관리하고, 28일 ÷ 7일 × 5회 = **최대 20회**가 자동으로 나온다.
- 단가·토큰 수는 **2026-11-24 콘솔 실측값**이다. 나중에 모델이나 단가가 바뀌면 `src/ai-pricing.js` 한 곳만 고친다(12절). 이 문서의 값과 코드·콘솔이 다르면 **콘솔 실측이 먼저**다.

---

## 2. 지금 저장소 상태 (2026-11-24 09:4x, `origin/main` `dfe9d839` 기준 — 착수 때 다시 확인)

| 곳 | 지금 있는 것 | 이번에 볼 점 |
| --- | --- | --- |
| `server/trip-relay/src/ai-core.js:43` `AI_CONFIG_DEFAULTS` | `free_welcome_days: 7`, `free_welcome_daily: 15`, `free_daily: 5`, `free_monthly: 30`, `pro_monthly: 100`, `pro_daily: 0`, `byo_agent_requires_pro: false` | 무료 옛 2단·Pro 월 100은 **대표 결정으로 폐기**. `byo_agent_requires_pro`는 **true로** 바꾼다(4절) |
| `ai-core.js:155` `limitsFor` | free 웰컴/일/월, pro 일/월 | **주 단위 + 평생**으로 바꾼다. **베타 판정(4-4)도 이 함수 안에서만** 한다. 반환 모양이 바뀌므로 `quotaView`·`chargeQuota`·`quotaExceeded`를 함께 고친다 |
| `ai-core.js:165` `quotaView` | `daily`·`monthly`·`remaining`(min)·`resetAt`(다음 현지 자정) | `quota: {limit, used, remaining, resetAt, scope:"week"}` + `lifetime` + `trial`로. **옛 필드는 앱 호환을 위해 한동안 남긴다** |
| `ai-core.js:190` `chargeQuota` | 조건부 UPDATE 한 번으로 일/월 카운터 증가, 성공 시에만 호출 | 같은 방식으로 **주 카운터·창 시작·평생 카운터·지출**을 한 UPDATE에 넣는다 |
| `ai-core.js:206` `quotaExceeded` | `429 {error:"quota_exceeded", fallback:"on_device", plan, resetAt, daily, monthly}` | `quota` 블록·`scope`를 더한다. 앱이 읽는 최상위 `resetAt`은 유지 |
| `ai-core.js:317` `quotaRoute` | `GET /ai/quota?tz=` | 앱 위젯이 읽을 곳. **지금 앱은 이 경로를 부르지 않는다** → 앱이 새로 부른다 |
| `ai-core.js:330` `appStorePlanRoute` | 서명 거래 검증 후 `plan='pro'`, 환불 시 `plan='free'` | **구매 1건당 평생 카운터 시작**(7-5) |
| `ai-core.js:220` `registerAgent` | `row.plan !== "pro" && config.byo_agent_requires_pro` → `pro_required` | 레버 기본값을 true로. **판정은 `hasProAccess(row)`(베타 포함)로** 바꾸고 캡도 같이(4-1) |
| `server/trip-relay/src/ai-gateway.js:462` | `quotaView` 확인 → `remaining === 0`이면 `quotaExceeded` | 여기에 **체험 종료(403)·예산 차단(503)·분당·동시 락**을 같은 자리에 넣는다 |
| `ai-gateway.js:486` | `global:ai-command` 하루 전체 상한(DO) | 유지. 그 앞에 사용자 분당 상한·동시 1건 락(10-4) |
| `ai-gateway.js:534` | 성공한 응답만 `chargeQuota`, 2차 왕복은 세지 않음 | 그대로. 지출 누적도 같은 시점 |
| `ai-gateway.js:540` | 응답에 `quota: quotaView(...)` | 새 모양으로 |
| `server/trip-relay/src/assist.js:272` `converseRoute` (`POST /ai/converse`) | **D1 쿼터를 보지 않는다.** DO 사용자 하루 `ai-converse`·토큰 상한만(279~286) | **같은 모델을 부르는 두 번째 길**이다. 같은 관문을 태운다(7-4) |
| `server/trip-relay/src/index.js:515` `"/mcp"` · `:673` `MCP_KEY_PATH`(`/mcp/<연결 키>`) | 키 범위(`scope`)로만 검사한다. **플랜을 보지 않는다** | **플랜 검사**를 더한다 — `hasProAccess`(베타 포함, 4-1·4-4) |
| `server/trip-relay/src/state.js:496` `claim`/`release` | `lock:<이름>` 시각 + `LIMITS.lockMs`(1분, `state.js:37`) | 만료가 이미 60초라 **그대로 쓴다**(새 인자·새 메서드 없음). AI 이름으로만 건다 |
| `state.js:509` `countDaily` | 하루 수, 한도 검사 | 분 단위 버킷 `countMinute`을 더한다(10-4) |
| `server/trip-relay/migrations/` | `0001`~`0006` | 새 파일 **`0007_ai_quota_week_lifetime.sql`**(주·평생·지출 + **`beta_access`** 열, 6절). 착수 때 번호가 이미 쓰였으면 다음 번호 |
| `TaptionPlan/.../AssistantCommandGateway.swift:165` `Quota` | `{remaining, resetAt, plan}` | `limit`·`used`·`scope`·`lifetime`·`trialEndsAt`를 더한다(9-4) |
| 같은 파일 `:207` `Failure`, `:363` `decode` | `429 quota_exceeded → .quotaExceeded`, `503 → .unavailable`, **`401·403 → .notConnected`** | **403을 `.notConnected`로 보면 "연결이 끊겼다"고 잘못 알린다.** `.proRequired`를 새로 만들고 기기 폴백으로(9-1) |
| `TaptionPlan/UI/MapHomeAIMiniChat.swift:591` `send()` / `:804` `offerMemo` / `:915` 문구 | 서버 실패 시 `fallsBackOnDevice`면 메모로 내려간다 | 체험 종료·한도 소진 문구를 여기서 조용히 말한다(결제 유도 팝업 금지) |
| `TaptionPlan/UI/AssistantSettingsView.swift:26` · `AssistantProviderListSection` | 외부 AI 연결 목록이 **무료에게도 그대로 보인다** | 무료: 숨기거나 「구매 후 사용 가능」(4절) |
| `AppleModelEnvironment.swift` · `Packages/.../AppleModelRouter.swift` · `AITaskQueue.swift` | Apple 모델 3단계 길 | 폴백이 내려갈 곳. **새 폴백 체계를 만들지 말고 이 길을 쓴다** |

---

## 3. 쿼터 설계 (확정)

### 3-1. 값

| 티어 | 주 한도 | 평생 상한 | 체험 | 서버 원가 상한 |
| --- | --- | --- | --- | --- |
| **무료** | **5회 / 7일 창** | 없음(기간으로만 제한) | **등록 후 28일** | **$0.0138** (최대 20회) |
| **유료(Pro 원타임)** | **100회 / 7일 창** | **5,200회** | 없음 | **$3.588** |
| **베타 기기**(4대, 4-4) | **100회 / 7일 창** | **없음** — 구매 1건 기준 축이라 미적용 | 없음 | **$0.069/주** (100회) |

- 무료 체험은 `user_ai_quotas.created_at`(첫 등록) + `FREE_TRIAL_DAYS × 1일`이 끝이다. **28일이 지나면 서버 AI와 외부 AI는 잠기고, 앱의 나머지 기능과 온디바이스 AI는 그대로 동작한다.** 이 경계를 흐리지 않는다(4절 표).
- 유료의 평생 5,200회는 **구매 1건당**이다. 구매 확인 1건에 5,200회가 붙고, **환불로 `plan`이 free로 돌아가도 `lifetime_count`는 지우지 않는다**(다시 사면 새 구매로 새로 시작 — 7-5).
- **베타 기기**는 구매 기록 없이 `pro_weekly`(기본 100)를 쓰고 평생 축은 세지 않는다(4-4).
- 무료 사용분은 `lifetime_count`에 **세지 않는다**. 그래야 나중에 Pro를 사면 5,200회가 온전히 남는다.

### 3-2. 7일 창 — "롤링"이라고 쓰지 않는다

- 구현은 **첫 호출 기준 7일 고정 창**이다: `week_started_at`에 창 시작을 적고, `now >= week_started_at + 7일`이면 그 호출에서 창을 0으로 되돌린다(새 창 시작 = 지금).
- **진짜 미끄러지는(sliding) 창이 아니다.** 호출별 기록(`ai_call_log`)을 남겨야 하는데, 요청마다 D1 행이 하나씩 늘어 무료 한도(D1 쓰기 80,000/일, `KV_DAILY_WRITE_BUDGET`)를 갉아먹는다. **비용을 아끼려고 고정 창을 골랐고, 이 사실을 회신·문서·앱 설명에 그대로 적는다.** 화면·응답·주석에 "롤링"이라는 말을 쓰지 않는다.
- 고정 창의 대가: 창 경계에서 짧은 시간에 두 창 몫이 몰릴 수 있다(예: 6일째 100회 + 7일째 100회). 그래서 **분당 6회 상한과 동시 1건 락**(10-4)을 함께 둔다. 이걸로 사용자 체감은 "주 100회"로 충분하다.
- 창 시작·리셋 시각은 **epoch 밀리초**로만 다룬다(여행·시간대 변경으로 창을 되돌리는 꼼수를 막는다). 화면에는 `resetAt`(ISO)만 보여 준다.
- 시각 계산은 새로 만들지 말고 `ai-core.js`의 `localClock`·`DAY_MS` 규칙을 따른다.

### 3-3. 차감 규칙 (지금 원칙 유지)

- **성공한 응답만 1회 차감**한다. 서버 오류·상류 429·거절은 세지 않는다.
- **2차 왕복(기록 질문 후속)은 1차에서 이미 셌으므로 세지 않는다**(`ai-gateway.js:534`의 `if (!followUp)`).
- 한 요청이 도구 호출을 여러 번 돌아도(`toolRounds`) **1회**다.
- 동시에 두 요청이 와서 한도 1회가 남았으면 **조건부 UPDATE로 한 건만 성공**한다(지금 `chargeQuota`가 `changes === 1`로 판정하는 방식 그대로).

---

## 4. 접근 잠금 범위 (확정 — 이 표가 계약이다)

| 기능 | **무료** | **유료(Pro 원타임)** | **베타 테스터** |
| --- | --- | --- | --- |
| **서버 AI**(기본 AI: `/ai/command`·`/ai/converse`) | **체험 28일 동안 주 5회**. 28일 뒤 **403 `pro_required`(사유 `trial_expired`)** | **주 100회**, **평생 5,200회** | **주 100회**(유료와 같다). 체험 28일·주 5회를 적용하지 않고 **평생 상한도 없다**\* |
| **외부 AI 연결**(내 커넥터 연결·`/mcp`·`/mcp/<연결 키>`·`/ai/agents`) | **불가.** 연결 UI 숨김 또는 「구매 후 사용 가능」 표시. 등록·접근·호출 모두 **403 `pro_required`** | 평생. `pro_max_agents`(기본 5)까지 동시 연결 | **유료와 같다.** 등록·접근·호출·연결 UI가 모두 열린다 |
| **온디바이스 AI**(Apple Foundation Models → PCC → 규칙 기반) | **무제한·무료** | **무제한·무료** | **무제한·무료** |
| **서버 의미 검색**(18절) | **없음.** 기기 안 검색만. 서버 벡터(Atlas)·원문 저장 **0행**. 스위치도 보이지 않는다 | **제공.** 스위치 기본 OFF, 켜면 기기별 격리 임베딩만 **Atlas(M0)**에 저장, 끄면 삭제 | **유료와 같다**(스위치) |
| **로컬 기능**(기록·가계부·지도·말풍선·검색·통계·메모) | **무제한·무료. 체험 종료 뒤에도 그대로** | 무제한·무료 | 무제한·무료 |

\* **베타 테스터 = 구매 없는 Pro 동등 권한.** 평생 누적 상한(5,200회)은 구매 1건(`pro_ref`)에 붙는 축이라 구매가 없는 베타에는 적용하지 않는다(구매 기반 카운터와 베타 권한의 분리, 4-4).

**베타 기기도 쿼터·월 $50 서킷 브레이커·분당 6회 락은 그대로 적용된다** — 예외는 잠금 해제일 뿐, 사용량 무제한이 아니다(4-4·10절).

### 4-1. 서버 구현

- `AI_CONFIG_DEFAULTS.byo_agent_requires_pro`를 **`false` → `true`**로 바꾼다(대표 결정 2026-11-24). 그러면 `registerAgent`(`ai-core.js:220`)가 이미 `pro_required`를 돌려준다. 판정은 `row.plan` 직접 비교 대신 **`hasProAccess(row)`**(= `plan === "pro" || beta_access === 1`, 4-4)로 바꾸고, 동시 연결 캡도 `pro_max_agents`를 쓴다.
- **`/mcp`·`/mcp/<연결 키>`에도 플랜 검사를 더한다.** 지금은 키 범위(`scope`)만 본다(`index.js:515`·`:673`). `ctx.master`로 `ensureUser`를 불러 **`hasProAccess(row)`**인지 확인하고(4-4), 아니면 `403 {error:"pro_required", code:"pro_required", message:"외부 AI 연결은 구매 후 사용할 수 있어요."}`. **도구를 하나도 실행하지 않고** 끝낸다.
  - 검사는 **키 검증(401) 뒤, 도구 실행 앞**에 둔다. 프레임워크 초기화(`initialize`)까지는 허용해도 되지만, **도구 나열·호출은 막는다**.
  - 매 요청 D1을 새로 읽지 않게 `ctx` 안(요청 수명)에 한 번만 읽어 재사용한다. 실패(캐시 없음)면 **막는 쪽**으로 판단한다(열어 두는 쪽으로 실패하지 않는다).
- `POST /ai/agents`는 레버로 이미 막히지만, **`GET /ai/agents`도 무료에겐 빈 목록**을 돌려준다(연결 이름·개수 노출 금지).
- **이미 연결해 쓰던 Free 사용자의 커넥터 행은 지우지 않는다**(`agent_tokens` 보존). 호출만 403이 된다. 되돌리면 그대로 다시 동작한다.
- 회신에 **지금 Free인데 에이전트가 연결된 사용자 수**(개수만, 식별자 없이)를 적어 주세요. 대표님이 누가 영향을 받는지 알아야 한다.

### 4-2. 11-22 확정안에서 폐기한 것 (이력으로만 남긴다)

- **폐기(2026-11-24 대표님 지시)**: "무료도 외부 에이전트를 연결할 수 있고, 외부 에이전트가 10분 무응답이면 내장 AI가 폴백한다"는 11-22 안. 무료는 외부 에이전트를 연결할 수 없으므로 **무료에 대한 10분 폴백 자체가 의미가 없다**.
- 코드에서 지울 것은 **없다**: `fallback_minutes`·`external_first`는 **Pro 사용자의 외부 에이전트 작업**에 계속 쓰인다(대표 결정 2026-11-22). 무료 쪽 안내 문구·문서에서만 "무료도 연결 가능"을 지운다.
- 지시서 본문·주석·앱 문구·`test.md` 어디에도 "무료 외부 에이전트"를 남기지 않는다. 남겨야 하는 곳은 이 절(폐기 이력)뿐이다.

### 4-3. 앱

- `AssistantProviderListSection`·`AssistantConnectionsSection`(`AssistantSettingsView.swift:21~23`): 플랜이 `free`면
  - 커넥터 목록·연결 단추를 **그리지 않고**, 같은 자리에 잠금 행 하나: `외부 AI 연결은 구매 후 사용할 수 있어요` / `External AI connections need the purchase`.
  - **연결 키 발급·주소 복사·`/mcp` 주소 보여 주기**도 하지 않는다(주소를 복사해 밖에서 붙이면 서버가 403을 주지만, 애초에 보여 주지 않는 편이 정직하다).
  - 플랜을 모르는 상태(서버 값 없음)면 **연결 UI를 그리지 않는다**(모르는 채로 열어 주지 않는다).
- 잠금 문구에는 **가격·구매 단추를 넣지 않는다**. 앱이 이미 파는 화면(StoreKit)이 따로 있다.
- **베타 기기는 서버가 `plan: "pro"`로 내려 주므로 별도 분기가 없다**(4-4). 앱이 `beta_access`·베타 여부를 스스로 판정하지 않고, 받은 `plan`만 따른다.

### 4-4. 베타 예외 (beta access) — 2026-11-24 09:49 대표님 확정

**대표님 원문(2026-11-24 09:49 통화)**: 「베타 테스터는 그냥 프로로 열리게 해줘, 그냥. 일단 지금 어차피 베타 빌드니까」

**무엇이 열리나**

- 대상은 지금 TestFlight 베타에 올라간 기기 **3대 + 대표님 기기 1대, 총 4대**다. 베타 기기는 **구매 없이 Pro와 같은 권한**을 가진다: 서버 AI **주 100회**, 외부 AI 연결(`/mcp`·`/mcp/<연결 키>`·`/ai/agents`)과 연결 UI, 위젯 `남은 횟수 / 100`까지 유료와 같다.
- 무료 체험(등록 후 28일·주 5회)은 **베타 기기에 적용하지 않는다**. 베타 응답의 `trial`은 `null`이고, 28일이 지나도 `trial_expired`로 잠기지 않는다(플래그가 켜져 있는 동안).
- **평생 누적 5,200회 상한은 베타에 적용하지 않는다.** 평생 축은 **구매 1건(`pro_ref`)에 붙는 카운터**라서, 구매가 없는 베타 기기에는 그 축 자체가 없다(구매 기반 카운터와 베타 권한의 분리). 베타에 걸리는 것은 **주 100회 + 월 $50 서킷 브레이커 + 분당 6회·동시 1건 락**뿐이다. 즉 잠금 해제일 뿐 사용량 무제한이 아니다(10절 그대로).

**판매 정책과의 분리**

- 베타는 **구매가 아니다**. `plan`·`plan_source`·`pro_ref`를 바꾸지 않고(`plan`은 계속 `free`, 구매 이력 없음), 구매 전환 지표에서도 무료로 집계된다.
- `lifetime_count`는 건드리지 않는다(0 그대로). 베타 기기가 나중에 실제로 구매하면 그때 7-5의 새 구매 절차가 5,200회를 새로 시작한다.
- **플래그를 끄면 다음 요청부터 즉시** 원래 무료 정책으로 돌아간다: 등록 28일 이내면 주 5회·남은 체험 일수, 28일이 지났으면 **403 `pro_required`(`trial_expired`)**. 별도 정리 작업·데이터 삭제가 없고, 연결해 둔 `agent_tokens` 행도 지우지 않는다(4-1 그대로 — 다시 켜면 그대로 동작한다).
- 베타 종료 예고: `system_ai_config`에 **`beta_end_at`**(epoch ms)·**`beta_notice_days`**(기본 7)를 두고, 종료 `beta_notice_days`일 전에 기존 푸시 길(`apns.js` `notify`, 종류만 `k: "beta_end"`)로 기기당 한 번 알린다. 문구는 베타가 끝나고 무료 정책으로 돌아간다는 사실만 담고 **결제·구매 유도 문구를 넣지 않는다**(9절 원칙). 이미 알린 기기는 `user_ai_quotas.beta_notice_sent`(YYYY-MM-DD)로 다시 보내지 않는다.

**한 곳에서만 갈린다**

- 베타 판정은 `limitsFor`(7-2) **한 곳**에서 끝낸다. 게이트·`/mcp`·`registerAgent`·위젯이 각자 베타 분기를 만들지 않는다.
- 접근 판정은 헬퍼 하나로 통일한다: **`hasProAccess(row)` = `row.plan === "pro" || row.beta_access === 1`**. `/mcp` 플랜 검사(4-1), `registerAgent`(4-1), 동시 연결 캡(`pro_max_agents`), 앱에 내려가는 `plan`이 모두 이 헬퍼를 쓴다.
- 앱에 내려가는 모양: 베타 기기는 `plan: "pro"`, `beta: true`, `trial: null`, `lifetime: {used: null, limit: null, remaining: null}`, `limit: 100`. 앱은 `plan`만 보고 유료와 같은 길(연결 UI·위젯 `/100`)을 그리고, **`lifetime.limit`이 `null`이면 평생 잔여 줄을 그리지 않는다**(9-3). 앱이 스스로 베타를 판정하지 않는다.

**식별과 목록 채우기 (구현안 — 공개 저장소에 사람 정보를 두지 않는다)**

- 저장은 **기기(주인) 키 해시**인 기존 `owner_hash`(SHA-256)와 그것으로 만든 불투명 ID뿐이다. **이메일·실명·전화·TestFlight 계정·기기 이름은 문서·코드·D1·로그 어디에도 넣지 않는다.**
- `user_ai_quotas`에 열 하나를 더한다: **`beta_access INTEGER NOT NULL DEFAULT 0`**(6절 0007). 요청 경로에서 이미 읽는 행이라 **D1 왕복이 늘지 않는다**(16절).
- 채우는 방법 두 가지 중 하나를 고른다(둘 다 구현안이며, 문서·저장소에는 목록을 두지 않는다):
  1. **(권장) 관리자 API**: 이미 있는 운영자 토큰 경로(`CLASSIFIER_ADMIN_TOKEN`)에 `POST /ai/admin/beta {ownerHash, on}`을 더해 해시 한 줄을 켜고 끈다. 기기는 자기 `owner_hash`(또는 앞 8자)만 알려 주고, 대표님이 켠다. 켠 시각만 `beta_updated_at`에 남긴다.
  2. **(대안) TestFlight 베타 빌드 플래그**: 베타 빌드에만 들어가는 빌드 설정값을 앱이 사용자 등록(`ensureUser`) 때 실어 보내고, 서버는 운영 레버 **`beta_enrollment_open`**이 `true`일 때만 받는다. 빌드 하나로 4대가 한 번에 열려 손이 적지만, **출시 빌드에 플래그가 남지 않게 릴리스 설정에서 빼는 것**과 **레버를 닫는 것**을 배포 점검 목록에 넣는다.
- **배포 순서 주의**: **`beta_access` 플래그(0007 컬럼 + `hasProAccess`)가 들어간 서버·빌드가 먼저 배포된 뒤에** `/mcp` 플랜 검사(4-1)를 켠다. 순서가 뒤집히면 지금 연결해 쓰는 테스터 기기가 곧바로 403으로 끊긴다.

---

## 5. AI 요청 라우팅 경계 (대표 승인: "온디바이스에는 정해진 명령만, 어려운 건 서버")

### 5-1. 규칙 (요청 **종류**로만 정한다)

| 요청 종류 | 처리 | 사유 코드 |
| --- | --- | --- |
| 지출·수입 기록 | **온디바이스** | `expense` |
| 말풍선 요청·변경 | **온디바이스** | `bubble` |
| 일정·할 일 추가/수정 | **온디바이스** | `plan` |
| 활동 분류·이동수단 교정 | **온디바이스**(가맹점·패턴 사전 먼저) | `classify` |
| 짧은 요약(하루·구간) | **온디바이스** | `short_summary` |
| 알림·문자 파싱 | **온디바이스** | `parse` |
| 문맥 보정(지명·가맹점명) | **온디바이스** | `normalize` |
| 자유 대화·잡담·설명 요청 | **서버** | `freeform` |
| 여행 계획·다단계 추론 | **서버** | `travel` |
| 장문 맥락 요약(여러 날·여러 기록) | **서버** | `long_context` |
| 앱 전체 데이터를 가로지르는 질의 | **서버**(기기에서 찾아 숫자·최대 10건만 보냄) | `cross_app` |

- 순서는 **Apple Foundation Models(기기) → PrivateCloudComputeLanguageModel(PCC) → 규칙 기반**이다. **PCC는 지금 꺼져 있다**(`AppleModelEnvironment.isPrivateCloudComputeEnabled = false`, 대표 결정 2026-11-18 — entitlement 승인 전). 이 순서는 "켜지면 이 자리"라는 뜻이고, **이번에 PCC 스위치를 켜지 않는다.**
- 라우터는 **모델을 부르지 않고 판단만** 한다(지금 `AppleModelRouter`의 성격 그대로). 판단 자리는 앱의 얇은 층 한 곳으로 모으고, 미니 채팅 안에 두 번째 판단을 만들지 않는다.

### 5-2. 품질 근거 — 실패해도 서버로 승격하지 않는다

- 기기 모델은 **30억 파라미터급**이라 **한국어 유창성과 장문 추론이 Nova Lite보다 명확히 떨어진다**. 이것은 **우리가 잰 값이 아니라 모델 등급에 근거한 판단**이며, 그렇게 표기한다(측정값처럼 쓰지 않는다).
- 그런데도 실패 시 서버로 올리지 않는 이유: 올리면 **무료·체험 종료 기기에서 한도가 조용히 새고, 그 새는 양은 사용자가 볼 수 없다**. 대표님 지시("카드로 새지 않게 막는 스위치")와 정면으로 어긋난다.
- 그래서 **기기에서 실패하면 기기 안에서 끝낸다**: 규칙 기반 문장, 메모 저장 제안(`offerMemo`), 또는 "이건 기기에서 못 해요" 안내. **자동 승격 코드를 만들지 않는다.**
- 사용자가 **직접** "서버 AI로 물어보기"를 누르는 길은 있어도 된다(그때는 한도가 보이고 차감된다). 자동으로 넘어가는 길은 없다.

### 5-3. 측정 — 서버로 새는 요청을 나중에 감사할 수 있게

- **서버로 온 요청**: 앱이 `/ai/command` 본문에 `route: { decided: "server", reason: "<위 사유 코드>" }`를 실어 보내고, 서버는 **받은 사유별로** DO 카운터(`countDaily("ai-route:"+reason)`)에 1씩 센다. 모르는 사유 코드는 `other`로 묶는다.
- **기기에서 끝난 요청**: 기기가 하루 한 번 숫자만 보고한다(`POST /usage/report`, `API1124A01` 형식 그대로). 새 표 `device_ai_route_daily`(8절 마이그레이션)에 `owner_hash`·날짜·`route`(`on_device`/`server_blocked`)·`reason`·횟수.
  - **내용·문장·좌표를 보내지 않는다.** 숫자와 사유 코드뿐.
- 감사 화면: 콘솔 「AI 현황 · 학습」 탭에 한 줄 — `지난 7일: 기기 N건 / 서버 M건 / 차단된 서버 요청 K건(사유별)`. **이 숫자가 "무료가 서버로 새는지"를 판정하는 근거**다. 새 탭을 만들지 않는다.
- **차단된 서버 요청**(체험 종료 후 `freeform`·`travel` 등이 서버로 온 경우)은 **반드시 세어 둔다** — 앱 버그로 라우팅이 뚫렸는지 여기서 드러난다.

### 5-4. 체험 종료 안내는 정직하게

- 체험 종료 뒤 무료 사용자가 서버 전용 요청을 하면: `403 pro_required (trial_expired)` + **기기에서 할 수 있는 대체 동작 제안**을 함께 보여 준다.
  - 문구(한국어): `기기 AI는 계속 무료예요. 복잡한 대화와 여행 계획은 구매 후 쓸 수 있어요.`
  - 영어: `On-device AI stays free. Longer conversations and trip planning come with the purchase.`
  - 그 아래 **구체적인 대체 동작 칩**: `지출 기록` · `일정 추가` · `오늘 요약`(기기에서 되는 것만). "기기에서 해 드릴 수 있는 건 이거예요"로 읽히게.
- **못 하는 것을 할 수 있는 척하지 않는다.** "무료로 다 됩니다" 같은 문구·심사 문구·상품 설명 어디에도 쓰지 않는다.

---

## 6. D1 스키마 `migrations/0007_ai_quota_week_lifetime.sql`

```sql
-- QTA1124A01: 서버 AI 주 한도·평생 상한·월 지출 누적·라우팅 감사. 사용자 식별자는 기존 owner_hash 규칙 그대로.
ALTER TABLE user_ai_quotas ADD COLUMN week_started_at INTEGER NOT NULL DEFAULT 0;  -- 7일 창 시작(epoch ms). 0이면 아직 창 없음
ALTER TABLE user_ai_quotas ADD COLUMN week_count     INTEGER NOT NULL DEFAULT 0;  -- 이번 창에서 성공한 서버 AI 호출 수
ALTER TABLE user_ai_quotas ADD COLUMN lifetime_count INTEGER NOT NULL DEFAULT 0;  -- Pro 구매 1건당 누적(무료는 세지 않음)
ALTER TABLE user_ai_quotas ADD COLUMN pro_ref        TEXT;                        -- 마지막으로 인정한 구매 참조(거래 ID의 SHA-256 앞 32자)
ALTER TABLE user_ai_quotas ADD COLUMN spend_key      TEXT NOT NULL DEFAULT '';    -- 지출을 센 달(YYYY-MM, UTC)
ALTER TABLE user_ai_quotas ADD COLUMN spend_micros   INTEGER NOT NULL DEFAULT 0;  -- 그 달 추정 지출(마이크로달러)
ALTER TABLE user_ai_quotas ADD COLUMN beta_access    INTEGER NOT NULL DEFAULT 0;  -- 1이면 베타 기간 Pro 동등 권한(구매 아님, 4-4)
ALTER TABLE user_ai_quotas ADD COLUMN beta_updated_at INTEGER;                    -- 베타 플래그를 마지막으로 바꾼 시각(사람 정보 없이)
ALTER TABLE user_ai_quotas ADD COLUMN beta_notice_sent TEXT NOT NULL DEFAULT '';  -- 베타 종료 예고를 보낸 날(YYYY-MM-DD). 기기당 한 번
CREATE INDEX IF NOT EXISTS user_ai_quotas_week ON user_ai_quotas (week_started_at);

-- 기기가 하루 한 번 보고하는 라우팅 횟수(숫자만). 문장·내용·좌표는 두지 않는다.
CREATE TABLE IF NOT EXISTS device_ai_route_daily (
  owner_hash TEXT NOT NULL,
  day        TEXT NOT NULL,                 -- YYYY-MM-DD(기기 현지)
  route      TEXT NOT NULL CHECK (route IN ('on_device','server_blocked')),
  reason     TEXT NOT NULL,                 -- expense·bubble·plan·classify·short_summary·parse·normalize·freeform·travel·long_context·cross_app·other
  count      INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (owner_hash, day, route, reason)
);
CREATE INDEX IF NOT EXISTS device_ai_route_daily_day ON device_ai_route_daily (day, route, reason);
```

- **마이크로달러(µ$)를 쓴다.** 호출 1회 $0.00069 = **690 µ$**, $50 = **50,000,000 µ$**. 정수라 `REAL` 오차가 없다.
- `pro_ref`에는 **거래 ID 원문을 쓰지 않는다.** `SHA-256("pro|" + transactionId)` 앞 32자.
- `spend_key`는 UTC 월(`YYYY-MM`). 사용자 시간대를 따라가면 월 경계가 흔들려 지출이 두 달에 걸친다.
- **옛 컬럼(`day_key`·`daily_cloud_count`·`month_key`·`monthly_cloud_count`)은 지우지 않는다.** 지난 값·되돌리기 여지를 남기고 코드에서만 쓰지 않는다.
- `0005`·`0006`은 다른 지시서(`VYG1124A01`·`API1124A01`) 몫이다. **번호를 가로채지 않는다.**

---

## 7. 서버 구현 (`server/trip-relay`)

### 7-1. 상수와 운영 레버

`src/ai-core.js` 맨 위:

```js
export const DAY_MS = 86_400_000;
export const WEEK_MS = 7 * DAY_MS;
export const FREE_TRIAL_DAYS = 28;        // 대표 결정 2026-11-24: 등록 후 28일
export const FREE_WEEKLY_LIMIT = 5;       // 대표 결정 2026-11-24: 무료 주 5회
export const PRO_WEEKLY_LIMIT = 100;      // 대표 결정 2026-11-24
export const PRO_LIFETIME_LIMIT = 5200;   // 52주 × 100회 = 1년치
export const SPEND_MONTH_CAP_USD = 50;    // 대표 결정 2026-11-24: 월 $50에서 정지
```

`AI_CONFIG_DEFAULTS`에 **레버 세 개**를 더한다(배포 없이 콘솔에서 바꾸는 값, 11-22 확정 방식과 같다):

| 키 | 기본값 | 범위 | 뜻 |
| --- | --- | --- | --- |
| `pro_weekly` | `100` | 0~1,000 | 유료 주 한도 |
| `pro_lifetime` | `5200` | 0~100,000 | 유료 평생 상한 |
| `spend_month_cap_usd` | `50` | 0~100,000 | 월 지출 정지선(달러) |
| `beta_end_at` | `0` | 0~4,000,000,000,000 | 베타 종료 시각(epoch ms). 0이면 종료 예고 없음(4-4) |
| `beta_notice_days` | `7` | 0~60 | 종료 며칠 전에 알릴지(4-4) |
| `beta_enrollment_open` | `false` | true/false | 베타 빌드 플래그 수용 여부 — 4-4 방법 2를 골랐을 때만 쓴다 |

- `free_weekly`는 **레버로 두지 않는다**(대표 결정값 5를 상수로 고정). 무료 체험을 조이거나 늘릴 때는 `FREE_TRIAL_DAYS`·`FREE_WEEKLY_LIMIT` 두 상수를 고친다.
- 옛 키(`free_welcome_days`·`free_welcome_daily`·`free_daily`·`free_monthly`·`pro_monthly`·`pro_daily`)는 **지우지 않고** 남기되 `limitsFor`가 더 이상 읽지 않는다. 각 줄 위에 `// QTA1124A01: 대표 결정 2026-11-24로 쓰지 않는다(주 단위로 통일). 지우지 않는 이유: 콘솔에 저장된 값·되돌리기 여지.` 주석.

### 7-2. `limitsFor`·`quotaView`·`chargeQuota` 새 모양

`limitsFor(row, config, now)` 반환:

```js
// 유료
{ plan: "pro", serverAi: true, scope: "week",
  weekly: config.pro_weekly, lifetime: config.pro_lifetime,
  trial: null, resetAt: <창 끝 ISO> }
// 무료 · 체험 중
{ plan: "free", serverAi: true, scope: "week",
  weekly: FREE_WEEKLY_LIMIT, lifetime: null,
  trial: { endsAt: <ISO>, daysLeft: <0~28> }, resetAt: <창 끝 ISO> }
// 무료 · 체험 끝
{ plan: "free", serverAi: false, reason: "trial_expired", scope: "week",
  weekly: 0, lifetime: null, trial: { endsAt: <ISO>, daysLeft: 0 }, resetAt: null }
// 베타 기기 · 구매 없음 (4-4)
{ plan: "pro", beta: true, serverAi: true, scope: "week",
  weekly: config.pro_weekly, lifetime: null,
  trial: null, resetAt: <창 끝 ISO> }
```

- 무료 체험 판정: `now >= row.created_at + FREE_TRIAL_DAYS * DAY_MS`.
- 창 판정: `const windowEnd = row.week_started_at ? row.week_started_at + WEEK_MS : now + WEEK_MS;` → `now >= windowEnd`면 이번 호출에서 새 창(`week_started_at = now`, `week_count = 0`).
- `daysLeft = Math.max(0, Math.ceil((created_at + 28일 - now) / DAY_MS))`.
- **베타 판정**: `row.beta_access === 1`이면 플랜·체험과 무관하게 위 베타 모양을 돌려준다. 판매 기록(`row.plan`·`plan_source`·`pro_ref`)은 **그대로 두고 반환값의 `plan`만 `"pro"`**로 둔다. `hasProAccess(row) = row.plan === "pro" || row.beta_access === 1`을 `ai-core.js`에서 export해 `/mcp`·`registerAgent`가 같이 쓴다(4-4).

`quotaView(row, config, now)` 반환(응답 규격은 8절):

```js
{ format: "bokki-ai-quota", version: 2, userId, plan, timeZone,
  scope: "week",
  limit, used, remaining, resetAt,
  lifetime: { used, limit, remaining },     // 무료는 limit·remaining 이 null
  trial: { endsAt, daysLeft } | null,
  ...(exhausted ? { fallback: "on_device" } : {}) }
```

- `version`을 1 → **2**로 올린다(나중에 옛 앱을 구분할 수 있게).
- **베타 기기**는 `beta: true`를 더하고 `trial: null`·`lifetime: {used: null, limit: null, remaining: null}`로 내보낸다(4-4). 옛 앱 호환 `daily`에는 유료와 같이 `{used: weekUsed, limit: 100}`이 들어간다.
- **옛 앱 호환**: 최상위 `resetAt`(ISO)과 `daily`·`monthly`를 **당분간 함께 내보낸다**. `daily`에는 `{used: weekUsed, limit: weekly}`, `monthly`에는 `{used: lifetimeUsed, limit: lifetimeLimit}`를 넣어 옛 앱이 "0회 남음"으로 잘못 읽지 않게 한다. 정리는 앱의 새 빌드가 올라간 뒤 대표가 정한다.

`chargeQuota(db, row, config, now, spendMicros)` — **한 번의 조건부 UPDATE**:

```sql
UPDATE user_ai_quotas SET
  week_count      = (CASE WHEN week_started_at + ?1 > ?2 THEN week_count ELSE 0 END) + 1,
  week_started_at = (CASE WHEN week_started_at + ?1 > ?2 THEN week_started_at ELSE ?2 END),
  lifetime_count  = lifetime_count + (CASE WHEN ?3 = 1 THEN 1 ELSE 0 END),
  spend_micros    = (CASE WHEN spend_key = ?4 THEN spend_micros ELSE 0 END) + ?5,
  spend_key       = ?4
WHERE user_id = ?6
  AND (CASE WHEN week_started_at + ?1 > ?2 THEN week_count ELSE 0 END) < ?7
  AND (CASE WHEN ?3 = 1 THEN lifetime_count + 1 ELSE 0 END) <= ?8
```

- `?1 = WEEK_MS`, `?2 = now`, `?3 = limits.lifetime ? 1 : 0`(베타·무료는 0 — 평생 축 없음), `?4 = UTC 월 키`, `?5 = 추정 지출 µ$`, `?7 = weekly`, `?8 = pro_lifetime`(무료·베타는 `1_000_000_000`).
- 지출은 **성공 뒤 실제 토큰**으로 누적한다. 실패한 호출은 지출도 세지 않는다(상류가 429·오류를 내면 과금이 없다). 다만 **도구 왕복 중 실패한 앞선 왕복의 토큰은 이미 나갔다**: 그 경우 `usage` 누적값을 그대로 지출에 넣는다.
- `changes !== 1`이면 한도에 걸린 것 → 429.

### 7-3. `POST /ai/command` 관문 순서 (지금 `ai-gateway.js:450~470` 자리)

앞 단계에서 걸리면 **모델을 부르지 않고, DO 카운터도 쓰지 않고, `ai_tasks` 행도 만들지 않는다**(비용 0).

1. `RELAY_DB` 없음 → 503 `unavailable` (그대로)
2. 본문 검사 (그대로)
3. 공급자 없음 → 503 `ai_unavailable` (그대로)
4. `ensureUser` · `readConfig`
5. **체험 종료**: `limits.serverAi === false` → `403 {error:"pro_required", code:"trial_expired", fallback:"on_device", plan:"free"}`. **2차 왕복(`followUp`)에도 똑같이** 적용하고, `releaseFollowUp`을 거친 뒤 응답한다. 이때 **차단 카운터**(5-3의 `server_blocked`)를 사유와 함께 센다. 베타 기기는 `serverAi: true`라 이 단계를 지나지 않는다(4-4).
6. **예산 차단**: 이번 달 지출 ≥ 유효 임계(10절) → `503 {error:"budget_paused", code:"budget_paused", fallback:"on_device"}`
7. **주·평생 한도**: `remaining === 0` → `429`(지금 `quotaExceeded` 자리)
8. **분당 상한·동시 락**(10-4) → `429 {error:"rate_limited", retryAfter, fallback:"on_device"}`
9. 그대로: `followUp` 확인 → `createTask`/`claimTask` → `global:ai-command` → 모델 → 성공 시 `chargeQuota` → 응답(`route.reason` 카운터 포함)

### 7-4. `POST /ai/converse` 도 같은 관문을 탄다 (이번에 발견한 구멍)

- 지금 `converseRoute`(`assist.js:272`)는 **D1 쿼터를 보지 않는다.** DO의 하루 호출 수·토큰 상한만 있어서 **주 한도·체험·평생 상한을 우회하는 두 번째 길**이다.
- `converseRoute`에도 **7-3의 5·6·7·8단계와 같은 검사**를 넣는다(`ensureUser`·`readConfig`를 먼저). 성공 뒤 같은 `chargeQuota`.
- **두 길이 서로 다른 숫자를 말하면 안 된다.** `GET /ai/quota`·두 응답의 `quota` 블록이 모두 같은 `user_ai_quotas` 행에서 나온다.
- 앱에서 `POST /ai/converse`를 쓰는 화면 목록을 회신에 적어 주세요(이 문서는 그 화면들을 하나하나 확인하지 않았다).

### 7-5. 구매 확인에서 평생 카운터 시작 (`appStorePlanRoute`)

- 서명 검증을 통과한 **새 구매 참조**가 오면 `plan='pro'`, `plan_source='app_store'`, `pro_ref=<해시>`를 쓰고 **`lifetime_count = 0`, `week_count = 0`, `week_started_at = 0`**으로 되돌린다(구매 1건 = 5,200회 새로).
- **같은 `pro_ref`가 다시 오면**(앱 시작 때마다 재검증) **아무것도 되돌리지 않는다.** 이게 없으면 앱을 열 때마다 평생 한도가 리셋된다.
- **환불** → `plan='free'`, `pro_ref`는 그대로, `lifetime_count`도 유지. 다시 사면 새 참조라 리셋된다.
- 구매 참조 해시는 `SHA-256("pro|" + transactionId)` 앞 32자. **거래 ID 원문·영수증은 D1·응답·로그 어디에도 남기지 않는다.**
- **베타 기기는 이 경로를 타지 않는다.** 구매가 없으므로 `pro_ref`를 만들지 않고 `lifetime_count`도 0 그대로다(4-4). 베타 기기가 실제로 구매하면 그때 이 절차가 5,200회를 새로 시작한다.

### 7-6. `GET /ai/quota` (앱 위젯의 출처)

- 지금 모양을 7-2의 `quotaView` v2로 바꾼다. `?tz=`는 그대로.
- **부르는 것만으로 카운터가 늘지 않는다**(읽기 전용).
- `Cache-Control: no-store`.

### 7-7. `POST /usage/report` 확장 (라우팅 감사)

- 지금 허용 `api`: `algolia_search`, `google_map_load`(`API1124A01`). 여기에 **`ai_route` 항목**을 더하되, `items`의 `api` 이름을 늘리는 대신 **별도 필드**를 쓴다:

```json
{ "format": "bokki-usage-report", "version": 1, "day": "2026-11-24",
  "items": [{ "api": "algolia_search", "count": 12 }],
  "aiRoutes": [{ "route": "on_device", "reason": "expense", "count": 14 },
               { "route": "server_blocked", "reason": "travel", "count": 2 }] }
```

- `aiRoutes`는 최대 20개, `count` 정수 0~1,000,000,000, `reason`은 5-1의 코드 + `other`, 밖의 값은 `422`. 표는 `device_ai_route_daily`(6절) **upsert**.
- **문장·내용·좌표를 받지 않는다.** 숫자와 코드뿐. `API1124A01`의 "숫자만" 원칙 그대로.

---

## 8. 응답 규격 — `quota`

성공 응답(`POST /ai/command`, `POST /ai/converse`, `GET /ai/quota`)에 싣는 모양:

```json
"quota": {
  "scope": "week",
  "limit": 100,
  "used": 12,
  "remaining": 88,
  "resetAt": "2026-12-01T09:12:00.000Z",
  "plan": "pro",
  "lifetime": { "used": 12, "limit": 5200, "remaining": 5188 },
  "trial": null
}
```

```json
"quota": {
  "scope": "week",
  "limit": 5,
  "used": 2,
  "remaining": 3,
  "resetAt": "2026-11-27T09:12:00.000Z",
  "plan": "free",
  "lifetime": { "used": null, "limit": null, "remaining": null },
  "trial": { "endsAt": "2026-12-18T00:00:00.000Z", "daysLeft": 24 }
}
```

- **베타 기기(4-4)**: 위 유료 예시에 `beta: true`가 붙고 `trial`은 `null`, `lifetime`은 `{used: null, limit: null, remaining: null}`이다. 앱은 `plan: "pro"`로 유료와 같은 길을 그리고 평생 줄만 그리지 않는다(9-3).
- **D1이 단일 진실**이다. 앱은 화면의 숫자를 서버 응답으로만 갱신하고 스스로 세지 않는다(오프라인이면 마지막 응답값 + "마지막 확인" 시각만).
- `GET /app`에는 넣지 않는다. 그 경로는 **앱이 올린 자기 상태를 그대로 돌려주는 곳**(`store.js:140`)이라 서버 상태를 섞으면 앱 문서와 서버 값이 한 응답에 뒤섞인다. 앱이 상태를 읽는 곳은 `GET /ai/quota` 하나로 둔다.
- `remaining`이 `null`인 경우는 없다(세 경우 모두 주 한도가 있다). `lifetime`은 무료·베타에서 `null` 묶음이다.

**상태 코드 표**

| 상황 | 코드 | 본문 | 앱 동작 |
| --- | --- | --- | --- |
| 체험 28일 종료 | **403** | `{error:"pro_required", code:"trial_expired", fallback:"on_device"}` | 조용히 기기 AI로, 5-4 문구 + 대체 동작 칩 |
| 주 한도 소진 | **429** | `{error:"quota_exceeded", scope:"week", resetAt, quota:{…}, fallback:"on_device"}` | 조용히 기기 AI로, "이번 주 서버 AI는 다 썼어요. OO(요일)에 다시 열려요. 기기에서는 계속 무료입니다" |
| 평생 상한 소진 | **429** | `{error:"quota_exceeded", scope:"lifetime", quota:{…}, fallback:"on_device"}` | 위와 같되 리셋 날짜 없이 "구매하신 서버 AI를 다 썼어요. 기기에서는 계속 무료입니다" |
| 월 예산 정지 | **503** | `{error:"budget_paused", code:"budget_paused", fallback:"on_device"}` | 같은 조용한 폴백. **서버 사정을 사용자에게 설명하지 않는다** |
| 분당 초과 | **429** | `{error:"rate_limited", retryAfter, fallback:"on_device"}` | 잠시 뒤 다시(지금 `.limited` 경로) |
| 무료의 외부 AI 접근 | **403** | `{error:"pro_required", code:"pro_required"}` | 앱이 애초에 UI를 열지 않으므로 보통 오지 않는다. 오면 조용히 닫는다 |

- **결제·업그레이드 유도 팝업을 띄우지 않는다.** 대표님 지시는 "한도에 닿으면 서버 호출을 끊고 온디바이스로 넘기는 스위치"다. 화면에 남는 것은 **한 줄 안내와 위젯의 남은 횟수**뿐이다.
- 403은 지금 앱이 `.notConnected`("AI 연결이 끊겼어요")로 읽는다. **그대로 두면 거짓 안내가 된다** — 9-1과 반드시 함께 한다.

---

## 9. 앱 — 폴백과 화면 표시

### 9-1. 폴백 (오류 아님, 정상 경로)

- `AssistantCommandGateway.Failure`에 **`.proRequired(reason: String?)`** 를 더한다(사유: `trial_expired`·`pro_required`). `decode`의 `case 401, 403`을 나눠 **403 + `error == "pro_required"`는 `.proRequired`**, 나머지 403은 지금처럼.
- `.proRequired`의 `fallsBackOnDevice`는 **true**. `.rejected`·`.duplicate`처럼 오류로 취급하지 않는다.
- `429 quota_exceeded`의 `scope`를 읽어 `lifetime`이면 리셋 날짜 없는 문구.
- 폴백이 내려갈 곳은 **지금 있는 Apple 모델 3단계 길**(`AppleModelRouter` · `AppleModelEnvironment` · `AITaskQueue`)이다. **새 폴백 체계·새 큐를 만들지 않는다.**
- 폴백에서도 못 하는 입력은 지금처럼 `offerMemo`(`MapHomeAIMiniChat.swift:804`)로 메모 저장을 제안한다.
- 문구(한국어·영어, `MapHomeLanguage.text` 규칙):
  - 체험 종료: `"기기 AI는 계속 무료예요. 복잡한 대화와 여행 계획은 구매 후 쓸 수 있어요."` / `"On-device AI stays free. Longer conversations and trip planning come with the purchase."`
  - 주 한도 소진: `"이번 주 서버 AI는 다 썼어요. 기기에서 무료로 계속 됩니다."` / `"You've used this week's server AI. It continues free on this device."`
  - 평생 소진: `"구매하신 서버 AI를 다 썼어요. 기기에서 무료로 계속 됩니다."` / `"You've used all the server AI included with your purchase. It continues free on this device."`
- **어떤 경우에도 앱 기본 기능(기록·지도·가계부·일정·메모·검색)과 온디바이스 AI는 잠기지 않는다.** 서버 AI만 잠긴다. 이 경계를 회신과 `test.md` 실기기 목록에 한 줄로 적는다.

### 9-2. 남은 주간 한도 위젯 (대표 직접 지시: "유료 사용자의 주당 이 한도를 표시")

**위치 두 곳 — 같은 값을 보여 준다.**

1. **미니 채팅 하단 입력줄 근처**: 입력 바 위 한 줄, 오른쪽 정렬, 작은 글씨. 지금 입력 바 구성(`[🎤 말하기] · [메시지 입력…]`)을 바꾸지 않고 **그 위에 한 줄만** 더한다.
2. **설정 → AI 연결 → 「AI가 할 수 있는 일」 섹션 위**: `Section` 하나(`서버 AI 사용량`)를 더한다. 위젯 + 9-3의 평생 잔여 + 남은 체험 일수.

**표시 내용**

| 티어 | 문구(한국어) | 문구(영어) |
| --- | --- | --- |
| 유료 | `이번 주 서버 AI 88 / 100 남음` | `88 of 100 server AI left this week` |
| 베타(4-4) | `이번 주 서버 AI 88 / 100 남음` | `88 of 100 server AI left this week` |
| 무료(체험 중) | `이번 주 서버 AI 3 / 5 남음 · 체험 24일 남음` | `3 of 5 server AI left this week · 24 days of trial left` |
| 무료(체험 종료) | `서버 AI 체험 종료 · 기기에서 계속 무료` | `Server AI trial ended · still free on this device` |

- 숫자 형식은 **`남은 횟수 / 한도`**로 고정한다(대표 지시). 문구·글꼴·색은 기존 앱 UI 컴포넌트(`TaptionType`, `.secondary`, `tpSurface`) 규칙을 따르고 **새 디자인 체계를 만들지 않는다**.
- **주의 시점**: 남은 횟수가 한도의 **20% 이하**일 때(유료 `remaining ≤ 20`, 무료 `remaining ≤ 1`) 색과 문구를 가볍게 바꾼다(예: `.secondary` → 주의 색, 끝에 `곧 다 써요`). **색만으로 구분하지 않고 글자도 바꾼다**(접근성).
- **0회**: `이번 주 서버 AI는 다 썼어요. 기기에서 무료로 계속 됩니다` + `resetAt`을 요일·시각으로. 위젯을 숨기지 않고 0으로 남겨 **다음 창이 언제 열리는지** 보이게 한다.
- **남은 체험 7일 이하**: 위젯에 `체험 7일 남음`을 덧붙인다(주의 색까지 올리지 않는다 — 서버 AI만 잠기는 일이다).
- **서버 값이 없을 때**(오프라인·첫 실행): 위젯을 숨긴다. `0 / 100`처럼 **모르는 값을 0으로 그리지 않는다**. 마지막 값이 있으면 그 값 + `마지막 확인` 시각만.
- 값을 새로 받는 시점: 미니 채팅을 열 때, 설정의 AI 화면을 열 때, 서버 AI 응답을 받았을 때(응답의 `quota`), 앱이 전면으로 돌아올 때 **한 번**. **폴링을 만들지 않는다.**

### 9-3. 평생 잔여는 설정 한 곳에만

- 설정의 `서버 AI 사용량` 섹션에만, 위 위젯 아래 작은 글씨로: `평생 남은 서버 AI 5,188회` / `5,188 server AI uses left in total`. **`lifetime.limit`이 `null`이면(무료·베타 기기) 이 줄을 그리지 않는다**.
- **미니 채팅·홈·배지 등 상시 노출되는 곳에는 쓰지 않는다.** 매일 보는 숫자는 주간 남은 횟수뿐이다.
- 평생 잔여가 20% 이하일 때도 **색·경고를 올리지 않는다**(구매한 것을 다 쓴 사실은 알리되 재구매 압박으로 읽히지 않게).

### 9-4. `Quota` 구조체 확장

`AssistantCommandGateway.Quota`(`:165`)를 다음으로 넓힌다(기존 필드 유지 — 옛 서버 응답도 읽혀야 한다):

```swift
public struct Quota: Equatable, Sendable {
    public var remaining: Int?
    public var resetAt: String?
    public var plan: String
    public var limit: Int?          // 주 한도
    public var used: Int?
    public var scope: String?       // "week" | "lifetime"
    public var lifetimeUsed: Int?
    public var lifetimeLimit: Int?
    public var trialEndsAt: String?
    public var trialDaysLeft: Int?
}
```

- `decode`의 `quota(_:)`가 `lifetime`·`trial` 하위 객체를 읽는다. 없는 필드는 `nil`(옛 서버·옛 캐시 응답).
- 이 구조체를 그대로 위젯에 넘겨 **앱이 따로 세지 않게** 한다.

### 9-5. 외부 AI 연결 UI (4-3과 같은 지시)

- 무료: 연결 목록·단추·주소를 그리지 않고 잠금 행 하나. 플랜을 모르면 그리지 않는다.
- 유료: 지금 그대로.

---

## 10. 월 지출 서킷 브레이커 (일회성 상한과 별개로 계정 전체를 지킨다)

### 10-1. 지출 누적

- 성공한 호출마다 `spend_micros += 입력토큰 × 입력단가 + 출력토큰 × 출력단가`(µ$ 반올림).
- 단가표는 **`src/ai-pricing.js` 한 파일**에 둔다(지금 단가표가 없다 — `ai-models.js`는 토큰만 돌려준다):

```js
// QTA1124A01: 서버 AI 단가(1K 토큰당 USD). 대표님 콘솔 실측 2026-11-24.
export const AI_PRICING = {
  "us.amazon.nova-lite-v1:0": { inputPer1k: 0.00006, outputPer1k: 0.00024 },
};
// 모르는 모델은 null → 지출을 세지 않고 "확인 불가 N회"로만 남긴다(0으로 채우지 않는다).
export function estimateMicros(model, usage) { … }
```

- 모델 ID가 표에 없으면 **0으로 채우지 않고** `spend_unknown_calls`를 세기만 한다(콘솔에 "확인 불가 N회"). 추측 단가 금지 — 저장소의 기존 원칙(`api-limits.js`)과 같다.
- Azure 경로로 갈 때 단가가 없으면 같은 규칙.

### 10-2. 차단과 알림

- 유효 임계 = `min(spend_month_cap_usd, credit_remaining_usd - credit_floor_usd)` 중 **알 수 있는 값**. 크레딧 잔여를 모르면 `spend_month_cap_usd`만 쓴다.
- 이번 달 `spend_micros/1e6 >= 임계`이면 7-3의 6단계에서 **503 `budget_paused`**. 판정은 **요청 경로에서 이미 읽는 행 하나**로 끝낸다(새 D1 왕복 금지).
- 차단에 들어간 그 순간 **대표님께 한 번 알린다**: 기존 푸시 길(`apns.js` `notify`)로 종류만 실은 알림(`k: "ai_budget"`) + `GET /ai/admin/usage`·콘솔 「AI 현황 · 학습」 탭에 한 줄(`이번 달 서버 AI 지출 $50.02 · 정지됨 · 대표 확인 필요`). **같은 달에 두 번 보내지 않는다**(`system_ai_config`의 `spend_paused_notified: "<YYYY-MM>"`).
- 앱이 모르는 푸시 종류는 무시하므로 앱에 새 화면을 만들지 않아도 깨지지 않는다. 앱 문구가 필요하면 회신에 "필요"라고 적어 주세요(이 문서는 요구하지 않는다).
- **해제는 대표님 손**: 콘솔에서 `spend_month_cap_usd`를 올리거나 `credit_remaining_usd`를 채우거나, 다음 달이 되면 자동 해제(월 키가 바뀌면 지출 0). **자동으로 임계를 올리는 코드를 넣지 않는다.**

### 10-3. 크레딧 잔여 레버

- AWS 크레딧 잔액은 API로 읽으려면 Cost Explorer 권한·호출 비용이 든다(이번 범위 밖). 그래서 **콘솔에서 대표님이 숫자를 넣는 레버**로 둔다: `credit_remaining_usd`(모르면 비움), `credit_floor_usd`(기본 50).
- 이 값이 없으면 월 $50 상한만으로 동작한다. **크레딧을 확인하지 않은 채 "크레딧이 얼마 남았다"고 응답·화면·문서에 쓰지 않는다.**

### 10-4. 요청 폭주 방어

- **기기별 분당 6회**: `state.js`에 `countMinute(s, { name, limit, now })`을 더한다(`countDaily`와 같은 모양, 분 버킷만). AI 두 라우트에서 `countMinute({name:"ai-cmd", limit:6})` → 넘으면 `429 rate_limited`. **상류를 부르기 전에** 센다.
- **동시 1건 락**: 기존 `claim`/`release`(`state.js:496`)를 **AI 전용 이름**으로 쓴다. `LIMITS.lockMs`가 이미 1분(`state.js:37`)이라 **그대로 60초 락**이다 — 새 인자·새 메서드를 만들지 않는다. 못 잡으면 `429 {error:"rate_limited", retryAfter: 5}`.
- 락은 **반드시 `finally`에서 푼다**(상류 오류·타임아웃에도 남지 않게). 만료 60초라 프로세스가 죽어도 스스로 풀린다.
- `global:ai-command` 하루 전체 상한(`AI_COMMAND_GLOBAL_DAILY`)은 **그대로 둔다** — 지출 차단과 별개의 마지막 방벽이다.

---

## 11. 비용 계산 (최종 — 이 표가 이 지시서의 근거다)

호출 1회 = 10,000 토큰 = **$0.00069**(입력 9,500 × $0.00006/1K + 출력 500 × $0.00024/1K).

| 항목 | 계산 | 값 |
| --- | --- | --- |
| 호출 1회 | 9,500 × $0.00006/1K + 500 × $0.00024/1K | **$0.00069** |
| 유료 1주(100회) | 100 × $0.00069 = 100만 토큰 | **$0.069** |
| 유료 1인 평생(5,200회) | 5,200 × $0.00069 = 5,200만 토큰 | **$3.588 ≈ $3.6** |
| 무료 1주(5회) | 5 × $0.00069 = 5만 토큰 | **$0.0035** |
| 무료 1인 최대(28일 = 4창 × 5회 = 20회) | 20 × $0.00069 | **$0.0138 ≈ 1.4센트** |
| 무료 활성 1,000명 전원이 꽉 채움 | 1,000 × $0.0138 | **$13.8 (약 $14)** |
| 유료 1,000명 전원이 평생 꽉 채움 | 1,000 × $3.588 | **$3,588** |
| 보유 크레딧으로 감당되는 유료 사용자 | $1,100 ÷ $3.588 | **약 306명분** |
| 월 $50에서 몇 번 부를 수 있나 | $50 ÷ $0.00069 | **약 72,400회** |
| 월 $50 ≈ 유료 몇 명(주 100 꽉) | 72,400 ÷ 433회/월 | **약 167명** |

- **무료가 사실상 0인 이유**: 무료 1인 최대 $0.0138는 유료 1인 평생 $3.6의 **0.4%**이고, 무료 1,000명이 전부 꽉 채워도 **약 $14**다. 크레딧 $1,100에서 차지하는 비중이 1.3%다. 그래서 **무료는 총량 상한 없이 체험 기간으로만 제한**한다. 이 한 줄을 회신·문서에 그대로 남긴다.
- **일회성 구매의 위험은 유료 쪽에만 있다**: 주 100회만 걸면 사용자가 늘수록 매달 원가가 나가는데 매출은 첫 달뿐이다. **평생 5,200회를 걸면 "구매자 수 × $3.6"이 판매 시점에 이미 확정**되어, 판매 가격이 $3.6보다 높은 한 어떤 규모에서도 서버 원가가 매출을 앞지르지 않는다. 크레딧 $1,100은 그 상한 안에서 약 306명분의 여유다.
- **판매 가격은 이 문서가 정하지 않는다**(App Store Connect, 대표 몫). 위 문장은 "가격이 $3.6보다 높으면"이라는 조건 위에서만 참이다 — 가격을 확정값처럼 쓰지 않는다.

---

## 12. 제공자 교체 어댑터 (지금은 구조만)

- `src/ai-models.js`의 `providers(env)` → `callModel(list, …)`가 이미 **"부를 순서 목록"** 구조다. 여기에 **모델만 갈아 끼우는 자리**를 더한다:
  - `src/ai-providers/index.js`: `{ id, label, configured(env), call(request, options) }` 목록. 지금은 `bedrock`·`azure`만 `configured`가 참이 될 수 있고, **`workers-ai`는 어댑터 파일만 두고 `configured`가 항상 false**.
  - 선택은 env `AI_PROVIDER_ORDER`(예: `bedrock,azure`)로만. **값이 없으면 지금과 똑같이 bedrock → azure.**
  - 호출부(`ai-gateway.js`·`assist.js`)는 **`callModel` 하나만** 부른다(지금 그대로). 공급자 이름을 라우트에서 직접 다루지 않는다.
- 폴백 후보와 대략의 단가(지금 값, **배포 시점에 재실측**):

| 후보 | 이점 | 지금 알아 둔 값 |
| --- | --- | --- |
| ① Cloudflare Workers AI | 중계가 이미 Cloudflare 위 — 키·배포 추가 없음 | 호출당 약 $0.0002 수준(모델별, 배포 시 재실측) |
| ② Google AI Studio 무료 티어 / Groq 무료 티어 | 무료 한도 안에서 원가 0 | 한도·정책이 자주 바뀜 — 쓸 때 재확인 |
| ③ 자체 GPU(KakaoCloud Rocket Launcher) | 시간당 과금, 토큰비 0 | 시간당 648원, 월 24시간 기준 약 47만원 |
| ④ 대표님 맥미니 로컬 모델 | 토큰비 0 | 상시 켜 둘 수 없어 서버 대체 불가 |

- **지금 실제 전환은 하지 않는다.** 어댑터 자리와 "모델만 바꾸면 되는" 경계만 만든다. 전환은 대표님 결정 사항이다.

---

## 13. 판매·심사 고지 문구 (App Store)

- 상품 설명·인앱 구매 화면·심사 메모에 **숫자와 경계를 정확히** 쓴다.

| 곳 | 문구(한국어) | 문구(영어) |
| --- | --- | --- |
| 상품 설명 | `무료는 한 달간 매주 서버 AI 5회, 구매자는 매주 100회(평생 5,200회)입니다. 외부 AI 연결은 구매자 전용입니다.` | `Free includes 5 server AI requests a week for one month. The purchase includes 100 a week, 5,200 in total, and external AI connections.` |
| 체험 안내 | `체험은 설치 후 28일간이며, 끝나도 기기 안 AI와 모든 기본 기능(기록·가계부·지도·일정)은 계속 무료입니다.` | `The trial lasts 28 days after install. On-device AI and every basic feature stay free after it ends.` |
| 심사 메모 | `서버 AI는 체험 28일(주 5회)·구매 시 주 100회/평생 5,200회입니다. 한도에 닿으면 앱이 기기 안 모델로 자동 전환되어 기능이 멈추지 않습니다. 외부 AI 연결은 구매자 전용이며, 무료에서는 연결 화면이 열리지 않습니다.` | `Server AI is limited to 5/week for a 28-day trial and 100/week (5,200 lifetime) after purchase. At the limit the app falls back to the on-device model, so nothing stops working. External AI connections are purchase-only; the connection screen does not open on the free tier.` |

- **"무제한"이라는 말을 쓰지 않는다.** 유료도 주 100회·평생 5,200회다.
- **결제를 유도하는 표현("지금 구매", "업그레이드")을 한도 안내 문구에 넣지 않는다.** 심사에서도 이 경계가 분명해야 한다.
- 무료 사용자가 못 하는 것(자유 대화·여행 계획·외부 AI)을 **할 수 있는 것처럼 쓰지 않는다**(5-4).

---

## 14. 프라이버시·공개 저장소

- 이 저장소는 **공개**다(`AGENTS.md` 8절). 이 문서·코드·시험·주석에 **실명·전화번호·메일·계정 ID·AWS 계정번호·실제 도메인·실제 좌표·실제 집/동네 이름**을 쓰지 않는다. 금액·토큰 수치는 써도 된다.
- 새로 저장하는 것은 **숫자**뿐이다: 주 카운터·평생 카운터·지출 µ$·구매 참조 해시·라우팅 사유별 횟수·베타 플래그(0/1). **대화 내용·좌표·장소 이름은 새 표에 넣지 않는다.**
- **베타 목록도 해시뿐**이다(`owner_hash` 하나). TestFlight 계정·메일·기기 이름은 D1에도 저장소에도 두지 않는다(4-4). 베타 플래그는 사용량 카운터와 같은 행의 열 하나라 `PRIVACY.md`에 새 수집 항목을 만들 필요가 없다.
- `PRIVACY.md`를 고쳐야 하는지 판단해 회신에 한 줄로 적어 주세요(이번 판단: 사용량 횟수·추정 지출·라우팅 횟수는 이미 있는 사용량 카운터의 확장이라 개인정보 수집 항목을 늘리지 않는다 — 근거와 함께). **단, 18절의 서버 의미 검색은 새 수집 항목**이다 — 처리방침·App Store 영양정보에 **무료는 서버(Atlas)에 저장하지 않는다**, **유료·베타는 사용자가 스위치를 켰을 때만 임베딩·최소 메타데이터를 Atlas에 저장하고 스위치를 끄면 즉시 삭제한다**를 나눠 적는다.
- 이 한도는 **요금 청구가 아니다**. 카드에 청구되는 경로를 만들지 않고, AWS 예산 알림·결제수단·계정 설정은 대표님 승인 없이 건드리지 않는다.

---

## 15. 시험

**서버 (`cd server/trip-relay && npm test`)**

1. **무료 체험 중**: 등록 0·14·27일에 5회까지 200, 6번째는 `429 quota_exceeded`·`scope:"week"`·`fallback:"on_device"`. `quota.limit == 5`.
2. **7일 창**: `week_started_at`을 8일 전으로 두면 다음 호출이 0부터 다시 센다(`remaining == 4`). 창 경계 전후로 몰아 부르면 두 창 합계가 10을 넘지 않는다.
3. **무료 체험 종료**: 등록 29일째 → `403 {error:"pro_required", code:"trial_expired"}`. **모델 호출 0회·DO 카운터 0회·`ai_tasks` 행 0개**임을 가짜 상류로 확인.
4. **무료는 `lifetime_count`가 늘지 않는다.** Pro로 바꾸면 평생 잔여가 5,200 그대로.
5. **유료**: 100회까지 200, 101번째 429. 평생 5,200회를 다 쓰면 `scope:"lifetime"`으로 429.
6. **평생 리셋**: 같은 `pro_ref` 재검증 → 그대로. 새 `pro_ref` → `lifetime_count 0`.
7. **동시성**: 남은 1회에서 요청 2건 동시 → 한 건만 200, 다른 한 건 429, `lifetime_count`가 2가 되지 않는다.
8. **성공만 센다**: 상류 429·5xx·타임아웃 → 카운터·지출 증가 0.
9. **2차 왕복**: 후속 질문은 주 카운터를 한 번 더 올리지 않는다.
10. **`/ai/converse`**: 같은 체험 종료·주 한도·예산 차단을 받는다. 두 라우트가 **같은 `quota` 숫자**를 돌려준다.
11. **예산 차단**: `spend_micros`를 임계 위로 두면 두 라우트 모두 `503 budget_paused`, 모델 호출 0회. 같은 달 두 번째 요청에서 알림이 두 번 가지 않는다.
12. **지출 계산**: 9,500/500 토큰 → `spend_micros == 690`. 단가표에 없는 모델 → 지출 0이 아니라 `spend_unknown_calls` 증가.
13. **분당 6회**: 7번째가 `429 rate_limited`. **동시 락**: 두 번째가 락을 못 잡으면 429, 끝난 뒤 락이 풀려 있다.
14. **`GET /ai/quota`**: 카운터를 올리지 않는다. 옛 앱 호환 필드(`resetAt`·`daily`·`monthly`)가 함께 있다.
15. **외부 AI 잠금**: Free로 `/ai/agents` POST → 403 `pro_required`. Free로 `/mcp` 도구 호출 → **403, 도구 실행 0회**(가짜 키). Pro로는 지금과 같이 동작. `byo_agent_requires_pro` 기본값이 true인지 확인.
16. **라우팅 기록**: `route.reason`이 오면 DO 카운터에 사유별로 1 증가, 모르는 사유는 `other`. `POST /usage/report`의 `aiRoutes`가 `device_ai_route_daily`에 upsert되고, 잘못된 `route`/`reason`은 422. 응답·표에 문장이 없다.
17. **응답에 개인정보·거래 ID·영수증이 없다**(grep으로 확인).

**앱 (`TaptionPlanTests` + 패키지 시험)**

18. `decode`: 200 응답의 `quota.lifetime`·`quota.trial`을 읽는다. `limit` 없던 옛 응답도 깨지지 않는다.
19. `decode`: `403 + error:"pro_required"` → **`.notConnected`가 아니라 `.proRequired`**, `fallsBackOnDevice == true`.
20. `429 quota_exceeded`의 `scope:"lifetime"`이면 리셋 날짜 없는 문구.
21. 위젯: 유료 `88 / 100`, 무료 `3 / 5 · 체험 24일`, 남은 20% 이하에서 글자가 바뀐다(색만 아님), 서버 값 없으면 숨긴다(**`0 / 100`을 그리지 않는다**).
22. 평생 잔여 줄은 유료일 때만, 설정 화면에만 있다.
23. 라우터: 5-1 표의 요청 종류마다 `on_device`/`server`가 정해지고, **기기 실패 시에도 `server`로 승격되지 않는다**(실패를 넣어 확인).
24. 무료: 외부 AI 연결 UI가 그려지지 않고 잠금 행만 있다. 플랜을 모르면 그리지 않는다.
25. 문구는 `MapHomeLanguage.text(한국어, 영어)`로 넣고, `UIText.xcstrings`에 넣어야 하는 문구는 기존 다국어 규칙을 따른다 — **l10n 시험 실패 0**.

**베타 기기 (4-4, 2026-11-24 09:49 확정)**

- **B1 권한**: `plan = 'free'`·`beta_access = 1` 행으로 주 100회까지 200, 101번째 429(`scope:"week"`). 등록 29일째에도 `403 trial_expired`가 **아니다**. `beta_access = 0`으로 되돌리면 같은 기기·같은 등록일에서 28일이 지난 경우 곧바로 `403 trial_expired`.
- **B2 외부 AI**: 베타로 `/mcp` 도구 호출 200·도구 실행 정상, `/ai/agents` POST 200. 플래그를 끄면 다음 요청부터 **403 `pro_required`, 도구 실행 0회**. `agent_tokens` 행은 지워지지 않는다(다시 켜면 그대로 동작).
- **B3 판매 기록 불변**: 베타 호출을 여러 번 해도 `lifetime_count == 0`, `plan == 'free'`, `plan_source`·`pro_ref` 변화 없음. 같은 기기가 뒤에 새 구매를 하면 그때 `lifetime_count`가 5,200에서 시작한다.
- **B4 응답·화면**: `quota`가 `plan:"pro"`·`beta:true`·`limit:100`·`trial:null`·`lifetime.limit:null`. 앱이 평생 줄을 그리지 않고 위젯은 `남은 / 100`을 그린다.
- **B5 한도는 그대로**: 베타에도 `503 budget_paused`(지출 임계 위)·`429 rate_limited`(분당 7번째)·동시 1건 락이 적용된다.
- **B6 종료 예고**: `beta_end_at`을 7일 앞으로 두면 푸시가 **기기당 한 번** 나가고, 같은 날 다시 돌려도 두 번 가지 않는다. 문구에 가격·구매 유도가 없다.
- **B7 익명성**: 시험 데이터·로그·응답에 이메일·이름·전화·기기 이름이 없다(grep 확인). 베타 판정에 쓰는 것은 `owner_hash`와 `beta_access`뿐이다.

**서버 의미 검색 — 유료·베타 전용 (18절)**

- **S1 무료**: 설정에 검색 스위치가 **없고**, `/search/index`·`/search/query`가 **403 `pro_required`**. Atlas(또는 어떤 서버 저장소)에도 이 소유자 문서가 **0건** — 몇 번을 질문해도 0건이다.
- **S2 유료·기본 OFF**: 새 구매 사용자가 스위치를 켜기 전까지 `/search/index` 호출 0회, 서버 문서 0건. 켠 뒤 기록 1건 색인 → Atlas 문서에 **벡터·문서 ID·날짜·종류·소유자 해시만** 있고 **원문 본문·좌표가 없다**.
- **S3 끄기 = 삭제**: `DELETE /search/index`가 **그 소유자 문서만** 지운다(다른 소유자 문서는 남는다). 끈 뒤 서버 검색 호출 0회, 앱은 기기 안 검색만 쓴다. 삭제 확인 전 스위치가 「꺼짐」으로 보이지 않는다.
- **S4 격리**: 두 소유자 해시의 문서가 서로의 검색 결과에 나오지 않는다.
- **S5 앱 흐름**: 유료 스위치 기본 OFF·켜기 확인 한 번(기본 켜짐 아님), 구매 후 첫 실행 카드는 **1회만** 뜨고 `나중에`를 누르면 다시 안 뜬다. 베타는 카드 없이 설정에서 켜고, 무료는 스위치·카드 둘 다 없다.
- **S6 문구**: 18-3의 한국어·영어 4줄이 `MapHomeLanguage.text`로 들어가고 l10n 실패 0. 무료 안내는 `기기 안 검색만` 하나뿐이고 문구에 가격·구매 유도가 없다.
- **S7 저장소·어댑터**: 구현체는 **`atlas` 하나**(Mongo 드라이버)이고, Atlas 연결 설정·자격 증명이 없거나 연결·쿼리가 실패하면 `/search/*`가 **503 `search_unavailable`**로 닫힌다(열어 두는 쪽으로 실패하지 않는다). 저장·조회는 **어댑터 한 곳**(`index`·`upsert`·`delete`·`query`)으로만 부르고 라우트·앱은 저장소를 직접 다루지 않는다. **저장소 자동 전환·이중 쓰기·전환 스위치가 코드에 없다.** Vectorize 호출 경로와 유료 클러스터·카드 등록을 전제로 한 값이 코드에 없다.
- **나중(지금 시험하지 않음)**: **Vectorize 백업 경로**로의 전환, **유료 클러스터(M10급)·결제수단 등록·벡터 이관** 시나리오는 대표님 승인 뒤(18-5)에 시험 항목으로 추가한다. 지금 시험 목록에 넣지 않는다.
- **S8 베타**: `beta_access = 1`·`plan = 'free'` 행으로 `/search/index` 200·검색 동작. 플래그를 끄면 다음 요청부터 403이고, 그 소유자의 서버 문서는 더 이상 생기지 않는다.

---

## 16. 하지 말 것

- **`GET /app`에 `quota`를 끼워 넣지 마세요.** 그 경로는 앱이 올린 자기 상태를 돌려주는 곳이다(8절).
- **403을 `.notConnected`로 두지 마세요.** 거짓 안내가 되고, 앱이 "연결이 끊겼다"며 재연결을 시킨다.
- **결제·업그레이드 팝업을 만들지 마세요.** 한도에 닿으면 조용히 기기로 내려간다.
- **기기 실패를 서버 호출로 자동 승격하지 마세요.** 라우팅은 요청 종류로만(5-2).
- **무료 쿼터를 총량 상한 컬럼/변수로 만들지 마세요.** `FREE_TRIAL_DAYS`·`FREE_WEEKLY_LIMIT` 둘로만.
- **무료에게 외부 AI 연결 UI·주소·키 발급을 열지 마세요.** 서버에서 403을 주는 것과 별개로 화면에서도 열지 않는다.
- **옛 컬럼·옛 응답 필드를 지우지 마세요.** 앱의 새 빌드가 올라간 뒤 대표가 정한다.
- **모르는 모델 단가를 추측해 채우지 마세요.** 지출 0이 아니라 "확인 불가"다.
- **크레딧 잔액을 확인하지 않고 "남은 크레딧"을 화면·문서에 쓰지 마세요.**
- **AWS 예산·결제수단·계정 설정을 건드리지 마세요**(대표 몫).
- **공급자를 실제로 바꾸지 마세요.** 어댑터 자리만.
- **요청 경로에 D1 왕복을 더 늘리지 마세요.** 한도·지출 판정은 이미 읽는 행 하나로 끝낸다.
- **`0005`·`0006` 마이그레이션 번호를 가로채지 마세요**(`VYG1124A01`·`API1124A01` 몫).
- **서버 배포·마이그레이션 적용·시크릿 입력·TestFlight를 하지 마세요**(대표 몫, `AGENTS.md` 10절).
- **`free_*`·`pro_monthly` 레버를 몰래 지우지 마세요.** 쓰지 않게만 하고 주석으로 남긴다.
- **PCC 스위치(`isPrivateCloudComputeEnabled`)를 켜지 마세요.** 대표 결정 2026-11-18 그대로 둔다.
- **베타 기기를 구매자로 만들지 마세요.** `plan`·`plan_source`·`pro_ref`를 쓰지 않고, 베타에 평생 5,200회 상한을 걸지 않는다(4-4). 베타 판정은 `hasProAccess` 한 곳으로만 한다.
- **베타 목록에 사람 정보를 넣지 마세요.** 해시(`owner_hash`)와 0/1 플래그뿐이다. TestFlight 계정·메일·기기 이름은 어디에도(4-4).
- **베타 플래그보다 `/mcp` 플랜 검사를 먼저 켜지 마세요.** 기존 테스터가 곧바로 403으로 끊긴다(4-4 배포 순서).
- **서버 검색 스위치를 기본 ON으로 두지 마세요.** 기본 OFF가 확정값이다(18-1).
- **끄기에서 서버 벡터를 남기지 마세요.** 끄기 = 삭제다(18-1).
- **임베딩에 좌표·원문 본문을 넣지 마세요.** 벡터와 최소 메타데이터(소유자 해시·종류·날짜·문서 ID)만(18-2).
- **이 스위치를 무료에게 열지 마세요.** 무료에게는 스위치·서버 저장·`/search/*` 접근을 모두 주지 않는다(18-1).
- **무료에 서버 검색 스위치나 안내를 그리지 마세요.** 무료 안내는 `기기 안 검색만` 하나다(18-1).
- **유료 클러스터(Atlas M10급)·$500 크레딧 사용·결제수단(카드) 등록을 지금 전제하지 마세요.** 지금 구현 기준은 **Atlas 무료 M0**이고, M0는 **카드 없이 무료**로 만든다. 유료 클러스터·카드 등록은 한도 도달 뒤 대표님 승인으로 가는 **나중 단계**다(18-5).
- **M0의 512MB·10만 건대를 확정 상한처럼 쓰지 마세요.** 계산값이며 메타데이터·인덱스 오버헤드는 배포 첫 달 실측으로 확인한다(18-5).
- **저장소를 자동 전환하지 마세요.** Atlas → Vectorize(백업) 전환은 **어댑터 한 곳 교체 + 기존 벡터 이관**으로만 하고, 전환 설정 스위치·이중 쓰기를 만들지 않는다(18-6).

---

## 17. 확인 기준 (회신에 반드시 담을 것)

- 15절 시험의 **실제 통과·실패 수**(돌리지 않은 것은 「확인 안 함」). 서버 `npm test`, 앱 `TaptionPlanTests`, 패키지 시험을 나눠서.
- 바꾼 파일 목록(예상): `server/trip-relay/src/ai-core.js` · `src/ai-gateway.js` · `src/assist.js` · `src/ai-pricing.js`(새) · `src/ai-providers/`(새) · `src/state.js` · `src/mcp.js`/`src/index.js`(플랜 검사) · `migrations/0007_ai_quota_week_lifetime.sql`(새) · 관련 시험 · `server/trip-relay/README.md` · `AssistantCommandGateway.swift` · `MapHomeAIMiniChat.swift` · `AssistantSettingsView.swift` · 라우터(앱) · 새 위젯 뷰 · `UIText.xcstrings`/`Localizable.xcstrings`.
- **`/ai/converse`를 쓰는 앱 화면 목록**(7-4).
- **지금 Free인데 에이전트가 연결된 사용자 수**(4-1, 개수만).
- **옛 앱(지금 TestFlight 빌드)이 새 응답을 받았을 때** 어떻게 보이는지: `quota` v2 + 호환 필드로 "0회 남음"이 되지 않는지 실제로 확인한 결과.
- **배포 때 대표가 할 일**(하지 않음): `npx wrangler d1 migrations apply <DB> --remote --config wrangler.local.toml`(0007) → `npx wrangler deploy --config wrangler.local.toml`. 그리고 콘솔에서 넣을 레버 값(`credit_remaining_usd`·`credit_floor_usd`)과, 새 레버 세 개(`pro_weekly`·`pro_lifetime`·`spend_month_cap_usd`)가 「AI 현황 · 학습」 탭에 보이는지.
- **실기기 확인 항목**(`test.md` `## 실기기 확인 목록`에 표로): 위젯 두 위치, 20% 이하 문구, 0회 문구, 체험 종료 안내, 체험 종료 뒤에도 기본 기능·기기 AI가 도는지, 무료에서 연결 화면이 열리지 않는지.
- **베타 예외 확인(4-4)**: 베타 기기 1대에서 `/mcp` 도구 호출 200·위젯 `88 / 100`·평생 줄 없음, 플래그를 끄면 다음 요청부터 403. **배포 순서**(`beta_access` 컬럼 + `hasProAccess` 먼저 → `/mcp` 플랜 검사)를 지켰는지 한 줄로.
- **서버 의미 검색(18절) 확인**: 무료에 스위치가 없고 **무료 사용자 저장 0건**인지, 유료·베타 스위치 기본 OFF·켜기/끄기 삭제, **Atlas M0에서 동작하는지**, `PRIVACY.md`·영양정보에 넣은 두 경우(무료 미저장 / 유료·베타 저장·삭제) 문구, 구매 후 첫 실행 카드 1회, **Vectorize·유료 클러스터는 나중 결정(지금 범위 아님)**이라는 한 줄, 그리고 **배포 첫 달 Atlas 대시보드에서 읽은 저장 용량(MB)·문서 수·쿼리 지연 실측치**(18-5).
- **PRIVACY.md 판단 한 줄**, 그리고 판매·심사 문구(13절)를 App Store Connect에 넣을 때 대표가 쓸 최종 문장.
- **`test.md`에 `QTA1124A01` 한 줄 + 상세 + 검증 기록**(`AGENTS.md` 2절).

---

## 18. 서버 의미 검색 — 유료·베타 전용 (설정·저장·설명) — 2026-11-24 09:53~10:05 대표님 확정(최종)

**대표님 원문**

- 09:53: 「어, 넣어주고. 그리고 설명을 해줘야 돼. 그 서버를 쓰면 뭐가 더 좋은지」
- 09:55: 「그냥 무료로 사용자의 서비스 자체를 나눈다는 거지」 — 무료·유료의 **서비스 자체를 분리**한다.
- 09:57: 「몽고 DB를 일단 기본으로 해가지고 유료 사용자만 그 서버 검색 활성화 가능하게 해주자고, 무료는 안 돼」 → 10:00경 정정, 다시 **10:05경 재확정으로 최종 확정**
- 10:00경(정정): 「아니면, 야, 이렇게 하자. 그냥 클라우드 플레어 그 DB. 그 무료를 일단 하고, 몽고 DB는 나중에 결정하자. 일단.」 → **10:05경 재확정으로 대체**
- 10:05경(재확정·최종): 「그러면 일단 몽고 DB를 기본으로 넣자. 그러면 그 두 개를. 그러면 깔끔한 거 아니야?」 — MongoDB 회사의 두 서비스(**Atlas** = 벡터 저장·검색, **Voyage AI** = 임베딩)를 한 회사로 묶는 편이 깔끔하다는 판단으로 **Atlas 기본**이 최종 확정이다. 앞선 Cloudflare 서술을 대체한다.

### 18-1. 누가 쓰나 — 무료는 이 기능이 없다

- **무료**: 서버 의미 검색 **없음**. 기기 안 검색만. **서버(Atlas)에 벡터도 원문도 저장하지 않는다(저장 행 0)**. 그러므로 무료 화면에 **스위치를 그리지 않는다**(아예 없는 기능으로 취급). 무료 안내 문구는 `기기 안 검색만`으로 통일하고, 무료가 `/search/*`를 부르면 **403 `pro_required`**(4절 표).
- **유료(Pro 원타임)**: 서버 검색 **가능**. 설정의 `서버 AI 검색` 스위치로 켠다. **기본값 OFF** — 켜기 전에는 기기 안 검색만.
- **베타 테스터(4-4)**: 구매 없이 **유료와 동일**하게 이 스위치를 쓴다(Pro 동등 권한).
- **켜면**: 기기에서 만든 기록의 임베딩이 **MongoDB Atlas**(조직 `BOKKIYAW`의 무료 M0 클러스터, 벡터 인덱스 1,024차원)에 저장된다. **기기(사용자) 해시별로 격리**되어 다른 사람의 검색에 섞이지 않는다(`owner_hash` 필터).
- **끄면**: 그 기기(소유자) 문서를 **Atlas에서 삭제**하고 기기 안 검색으로만 동작한다. **끄기 = 삭제까지**이며 서버에 남기지 않는다. 삭제가 끝나기 전에 스위치가 「꺼짐」으로 보이지 않게 한다(끄는 중 표시 → 삭제 확인 뒤 꺼짐).
- 켤 때 한 번 확인: `서버에 검색용 벡터가 올라갑니다` + `켜기`/`취소`. **기본 켜기로 미리 체크해 두지 않는다.**
- **저장소 결정(2026-11-24 10:05경 재확정 — 최종)**: 구현 기준은 **MongoDB Atlas 무료 M0 클러스터**다(조직 `BOKKIYAW`, 벡터 인덱스, 1,024차원). 대표님이 MongoDB 회사의 두 서비스(**Atlas** = 벡터 저장·검색, **Voyage AI** = 임베딩)를 한 회사로 묶는 편이 깔끔하다고 보고 Atlas를 기본으로 되돌렸다. **Cloudflare Vectorize는 대안·백업 경로로만** 적고 **자동 전환·이중 쓰기·전환 스위치를 만들지 않는다**(바꿀 때는 어댑터 한 곳 교체 + 벡터 이관, 18-6). **M0는 결제수단 없이 무료(비용 0)**로 만들 수 있어 지금 시작에 카드가 필요 없다 — 카드가 필요한 것은 **$500 크레딧·유료 클러스터(M10급) 전환 때**이고 그건 **나중 결정(지금 범위 아님)**이다(18-5).

### 18-2. 무엇이 서버에 가고 무엇이 기기에 남나 (원칙 재확인)

- **원문(기록 본문·메모·장소 이름·좌표)은 기기에 둔다.** 서버(Atlas)에는 **임베딩 벡터와 최소 메타데이터**(소유자 해시·문서 종류·날짜 키·문서 ID)만 올린다. 검색 결과의 문장은 **기기가 자기 원문에서 다시 읽어** 보여 준다.
- **좌표는 임베딩 텍스트에 넣지 않는다**(`AGENTS.md` 4절 「좌표 예외」에 이 항목을 더하지 않는다).
- **이미 하루 기록의 일부가 중계 서버를 거치고 있다**(기록 동기화·AI 질의). 그래서 이 스위치가 만드는 것은 **새로운 종류의 노출이 아니라, 검색용 파생 벡터의 보관**이다. 이 한 줄을 사용자 설명·심사 메모·`PRIVACY.md`에 같이 적는다.
- 임베딩 공급자·키·무료 한도는 **`VYG1124A01`**(Voyage AI)을 따르고, 이 절은 **무엇을 저장하고 언제 지우는가**만 정한다. **공용** 검색(도시 팩·가이드)의 Algolia(`ALG1124A01`)와는 다른 축이다 — 이 스위치는 **개인 기록 검색**에만 건다.
- 개인정보처리방침·`PRIVACY.md`·App Store 영양정보(수집 항목)에 **나눠 적는다**: **무료는 서버(Atlas)에 저장하지 않는다**(기기 안 검색만), **유료·베타는 사용자가 스위치를 켰을 때만** 임베딩·최소 메타데이터를 Atlas에 저장하고 **스위치를 끄면 즉시 삭제**한다(14절).

### 18-3. 사용자에게 보여 줄 설명 (한국어 초안 — 그대로 앱에 쓸 수 있게)

스위치 아래 3~4줄. **유료·베타 화면에만** 이 문구를 쓰고, **무료는 스위치가 없으므로 이 문구를 쓰지 않는다**(무료 안내는 `기기 안 검색만` 한 줄).

1. `켜면 "지난달에 부산 갔을 때 어디 들렀지?"처럼 날짜나 단어가 기억나지 않아도 의미로 과거 기록을 찾아 줍니다.`
2. `AI가 과거 맥락을 함께 보므로 여행 계획과 요약이 훨씬 정확해집니다.`
3. `기록 원문은 기기에 있고, 서버에는 검색용 벡터만 올라갑니다.`
4. `끄면 기기 안 검색만 쓰고, 서버에 올린 벡터는 바로 지웁니다.`

영어 초안(같은 순서):

1. `Turn this on and you can find past records by meaning — even when you don't remember the date or the exact word.`
2. `The AI sees the past context too, so trip plans and summaries get much more accurate.`
3. `Your records stay on this device; only search vectors go to the server.`
4. `Turn it off to search on this device only — the vectors on the server are deleted right away.`

- 다듬는 규칙: 기존 UI 컴포넌트(`TaptionType`·`.secondary`·`tpSurface`)와 `MapHomeLanguage.text(한국어, 영어)` 규칙을 따르고 **새 디자인 체계를 만들지 않는다**. 다국어는 `UIText.xcstrings` 기존 규칙대로.
- **가격·구매 유도 문구를 넣지 않는다.** 이 스위치는 유료·베타의 설정이고, 무료에는 없다는 사실을 문구에서 흐리지 않는다(무료는 이 화면 자체가 없다).

### 18-4. 기본 OFF의 영향과 켜기 권유 (구현안)

- 기본 OFF면 의미 검색 품질이 낮아 **유료 가치가 약해진다**(구매자가 기기 안 검색만 쓰게 된다). 그래서 **유료 구매 후 첫 실행에서 한 번** 설명 카드를 띄워 켜도록 권유한다: 18-3의 3~4줄 + `켜기` / `나중에`.
  - **강제하지 않는다.** `나중에`를 누르면 그 사실을 기기에 기록하고(`server_search_prompted`=날짜) 다시 띄우지 않는다. 카드에 `설정에서 언제든 켤 수 있어요` 한 줄을 넣는다.
  - **베타 기기**는 같은 스위치·같은 설명을 쓰되 구매가 없으므로 이 카드를 띄우지 않고 설정에서 직접 켠다. **무료에는 카드도 스위치도 없다.**
- 비용: 임베딩 생성은 `VYG1124A01`의 **무료 200M 토큰** 안에서, 저장은 **Atlas 무료 M0(512MB)** 안에서 시작한다. **넘으면 대표 승인**이고, 이 단계에서 유료 클러스터 생성·카드 등록을 하지 않는다(M0는 카드 없이 무료 — 18-5·`AGENTS.md` 8절).

### 18-5. 원가와 한도 (계산값 — 실측은 배포 첫 달에 대시보드로 확인)

- **지금 고정비 0**: 시작 저장소는 **Atlas 무료 M0 클러스터(512MB)**이고, **M0는 결제수단 없이 무료(비용 0)**로 만든다. 그러므로 **Atlas 기본은 카드 없이 시작할 수 있다** — 카드가 필요한 것은 아래 **$500 크레딧·유료 클러스터(M10급) 전환 때**뿐이고, 그건 **나중 결정(지금 범위 아님)**이다. (앞선 09:57 기록의 '카드 등록 대기'는 이 구분이 흐려진 표기였고, 지금 전제 조건이 아니다.)
- **무료 인원은 원가 0**: 무료 사용자는 Atlas에 **아무것도 저장하지 않는다**(18-1). 무료가 몇 명으로 늘어도 저장·조회가 0이라 원가가 붙지 않는다.
- **M0에서 벡터 인덱스가 된다(확인)**: MongoDB 문서 기준 **무료 M0 클러스터도 Vector Search를 지원**하고, 무료 클러스터당 **Search·Vector 인덱스 합계 3개**까지, `numDimensions`는 8,192 이하를 받는다 → **1,024차원 인덱스 하나**로 시작한다(2026-11-24 문서 확인).
- **서버 원가는 유료·베타 인원에만 비례**: 서버 AI 호출 상한이 유료 1인 **$3.588**(5,200회, 11절)이고, 벡터 저장·조회는 그 안에 들어가는 몇 센트 수준이다. 원가 기준선은 11절 그대로다.
- **저장 한도(계산값)**: `voyage-4-lite` 기본 **1,024차원** float × 4바이트 = **1건 약 4KB**. 512MB ÷ 4KB = 약 13만 건이므로 **512MB ≈ 10만 건대**까지 들어간다(메타데이터·인덱스 오버헤드 제외). 메타데이터·인덱스 몫을 빼도 **유료 수백 명 규모**는 M0로 감당되는 계산이다(예: 100건/인 기준 계산 상한 약 1,300명).
- **실측은 배포 첫 달에**: 위 숫자는 문서 스펙에 이 문서의 차원(1,024)을 넣은 **계산값**이다. 메타데이터·인덱스 오버헤드, 실제 문서 분포, M0 처리량(IOPS·연결 수)은 **대시보드 사용량으로 확인해야 한다**. 배포 뒤 첫 달에 Atlas 대시보드의 **저장 용량(MB)·문서 수·쿼리 지연**을 숫자로 회신에 적는다.
- **한도에 닿았을 때의 순서(확정)**: ① **결제수단(카드) 등록** → ② 보유 **$500 크레딧(만료 2027-11-20)으로 유료 클러스터(M10급)** 생성 → ③ **기존 벡터 이관** → ④ 그래도 넘는 분은 **유료 수익 안에서 흡수**(유료 1인 상한 $3.588, 11절). **①②는 대표님 승인 뒤에** 하고, 이 문서는 카드 등록·클러스터 생성을 실행하지 않는다(16절·`AGENTS.md` 8절). **전환 판단은 늦어도 크레딧 만료 3개월 전(2027-08-20)을 넘기지 않는다** — 그때까지 쓰지 않으면 $500이 사라진다.
- **임베딩은 그대로(키·주소 변경 없음)**: Voyage AI `https://ai.mongodb.com/v1`의 **`voyage-4-lite`**(기본 1,024차원, 무료 200M 토큰, `VYG1124A01`). 저장소가 Atlas여도 **임베딩 키·주소가 바뀌지 않고 재임베딩도 필요 없다** — 같은 회사(MongoDB)의 두 서비스, **Atlas = 벡터 저장·검색 / Voyage AI = 임베딩**으로 묶이는 것이 이번 결정의 이유다.
- **Vectorize는 백업 경로(지금 범위 아님)**: 저장·조회는 Atlas만 구현하고 Vectorize는 대안·백업으로만 적는다. 자동 전환·이중 쓰기·전환 스위치는 만들지 않고, 옮길 때는 어댑터 한 곳 교체 + 벡터 이관으로만 한다(18-6).
- (참고) 임베딩 차원을 512·256으로 낮추면 저장 한도가 2~4배가 되지만, 벡터 인덱스 차원은 나중에 바꿀 수 없어 **인덱스를 새로 만들고 전체 재임베딩**해야 한다. 지금은 기본 1,024로 시작한다(실측 뒤 결정).

### 18-6. 구현 위치와 어댑터 경계 (확정)

- 서버: **Atlas 컬렉션 하나**(`owner_hash`·`doc_id`·`kind`·`day`·`vector`·`updated_at`) + **Atlas 벡터 인덱스**(1,024차원, 조직 `BOKKIYAW`의 무료 M0 클러스터). 벡터 ID는 `owner_hash` + 문서 ID로 만들고, 소유자 해시·문서 종류·날짜 키를 함께 넣는다. 라우트 `POST /search/index`(문서 1건 upsert) · `DELETE /search/index`(그 소유자 문서 전부 삭제) · `POST /search/query`(상위 K). 응답에는 문서 ID·날짜·짧은 스니펫만(원문 본문은 기기에서 다시 읽는다).
- **모든 `/search/*`가 `hasProAccess(row)`(4-4)를 통과해야** 하고, 아니면 **403 `pro_required`** — 무료는 라우트 자체를 쓰지 않는다.
- **격리는 소유자 해시로**: 모든 문서에 `owner_hash`를 붙이고 조회 때 **항상 그 값으로 filter**한다(S4). 데이터·질의 양쪽에 `owner_hash` 조건을 걸고, Atlas 벡터 인덱스 정의에도 `owner_hash`를 **filter 필드**로 넣는다.
- **어댑터 경계(확정)**: 저장·조회는 **한 인터페이스**로 감싼다 — `index(doc)`, `upsert(doc)`, `delete(ownerHash)`, `query(ownerHash, vector, topK)`. 12절의 AI 모델 어댑터와는 다른 축이다.
  - 지금 구현체는 **`atlas` 하나**(Mongo 드라이버, `src/search-store.js` 같은 한 파일). 라우트·앱은 저장소를 직접 다루지 않고 어댑터만 부른다.
  - **Vectorize는 백업 경로로만** 적는다. 옮길 때는 **그 어댑터 한 곳 교체 + 기존 벡터 이관**으로만 하고, **자동 전환·전환 설정 스위치·이중 쓰기는 만들지 않는다** — 저장소가 둘로 갈리면 "끄기 = 삭제"(18-1)가 어긋난다.
  - 임베딩은 `voyage-4-lite`(1,024차원) 그대로라 **저장소를 바꾸어도 재임베딩이 필요 없다** — 이관은 벡터·메타데이터를 그대로 옮기는 작업이다.
  - **Atlas 접속 설정·자격 증명이 없거나, 연결·쿼리가 실패하면** `/search/*`는 **503 `search_unavailable`**로 닫는다(열어 두는 쪽으로 실패하지 않는다, S7).
- 앱: 스위치 상태는 **기기(UserDefaults)** 에 둔다(서버에 스위치 상태를 따로 저장하지 않는다). **무료에서는 설정 섹션 자체를 그리지 않는다**(4-3과 같은 원칙). 검색 진입은 한 곳에서 기기 검색/서버 검색으로 갈린다.
- 지금 검색 구조(기록 질문 2단 검색, `RQY1123A01`)의 **후보 고르기 자리만** 바꾼다. 「원본을 통째로 올리지 않는다」 원칙은 그대로다.

---

## 참고

- `server/trip-relay/src/ai-core.js` — `AI_CONFIG_DEFAULTS`(43) · `limitsFor`(155) · `quotaView`(165) · `chargeQuota`(190) · `quotaExceeded`(206) · `registerAgent`(220) · `quotaRoute`(317) · `appStorePlanRoute`(330).
- `server/trip-relay/src/ai-gateway.js` — `commandRoute`(440~) · 쿼터 확인(462~464) · `global:ai-command`(486) · `chargeQuota`(534) · 응답 `quota`(540).
- `server/trip-relay/src/assist.js` — `aiLimits`(30) · `converseRoute`(272~311, **D1 쿼터 없음**).
- `server/trip-relay/src/index.js` — `/mcp`(515) · `/mcp/<연결 키>`(673) · `/.well-known/oauth-protected-resource/mcp`(596).
- `server/trip-relay/src/mcp.js` — 도구 표·키 범위 검사(1~10줄 주석).
- `server/trip-relay/src/state.js` — `claim`/`release`(496) · `countDaily`(509) · `readDaily`(521) · `chargeBudget`(97).
- `server/trip-relay/src/ai-models.js` — `providers`(21) · `callModel`(117) · `usage` 반환(68·107).
- `server/trip-relay/migrations/0004_ai_core.sql` — `user_ai_quotas`(5~18) · `system_ai_config`(59).
- `server/trip-relay/src/apns.js` — `notify`(90) · 푸시에 종류만 싣는 규칙(1~3줄 주석).
- `Packages/TaptionAssistant/Sources/TaptionAssistantKit/AssistantCommandGateway.swift` — `Quota`(165) · `Failure`(207) · `decode`(363) · `quota(_:)`(396).
- `Packages/TaptionAssistant/Sources/TaptionAssistantKit/AppleModelRouter.swift` — Apple 모델 3단계 길(폴백이 내려갈 곳, `AppleModelTask` 종류).
- `TaptionPlan/UI/MapHomeAIMiniChat.swift` — `send()`(591) · `offerMemo`(804) · `quotaExceeded` 문구(915).
- `TaptionPlan/UI/AssistantSettingsView.swift`(21~28) — AI 연결·할 수 있는 일 섹션.
- 지시서 `AIG1122A01`(`pickle-bridge/inbox/20261122-0030-bokki-ai-two-tier-architecture.md`) — 2단 구조·Step 1 D1 쿼터·Step 2 서버 AI. 이 문서는 그 위에 얹는다(대체 아님). **그 3절의 "무료 첫 7일 일 15회 → 월 30회"와 "무료도 외부 에이전트(10분 폴백)"는 2026-11-24 대표 지시로 폐기**됐다(3·4-2절).
- 지시서 `PRO1123A01`(위 문서 3·5절 회신) — Pro 원타임 구매 확인. 평생 카운터 시작점이 여기다.
- 지시서 `API1124A01`(`pickle-bridge/inbox/20261124-0835-운영대시보드-전체API-사용량-리미트.md`) — `POST /usage/report`·`device_usage_daily`. **AI 공급자 줄은 그 표에 넣지 않기로** 했으므로 이 문서의 지출·차단·라우팅 상태는 「AI 현황 · 학습」 탭과 `GET /ai/admin/usage`에 붙인다.
- 지시서 `VYG1124A01`(`pickle-bridge/inbox/20261124-0815-VoyageAI-의미검색-연동.md`) — 임베딩·리랭킹 공급자·키·무료 한도. 18절은 그 위에 **스위치·저장 범위·삭제·설명 문구**만 얼는다.
- 지시서 `ALG1124A01`(`pickle-bridge/inbox/20261124-0830-Algolia-검색-연동.md`) — 공용 검색(도시 팩·가이드). 18절의 **개인 기록 검색과 다른 축**이다.
- 지시서 `RQY1123A01`(`pickle-bridge/inbox/20261123-1822-기록질문-기본AI-통합지시서.md`) — 기록 질문 2단 검색. 18절은 그 후보 고르기 자리만 바꾼다.
- `AGENTS.md` 4절(대표 결정)·5절(빌드·시험)·8절(공개 저장소·비밀)·10절(배포)·12절(브리지).

## 클로드 코드 회신

- 처리: 완료(코드·시험). 서버 배포·마이그레이션·베타 지정·시크릿은 대표 몫으로 남김.
- 요청 ID: QTA1124A01 (`test.md` 색인·실기기 확인 목록 3줄·검증 기록 2건)
- 커밋: ec8104ba(서버·앱 한도·잠금·베타·P1-5), 586e9ac6(하루 정리 cron·Atlas 줄), 79f3a3e7(기기 라우팅·서버 AI 검색 스위치)
- 시험(실제 값): 서버 `npm test` 484 통과·실패 0(`qta.test.mjs` 25건 포함), 콘솔 60 통과·실패 0, TaptionAssistant 32 통과, TaptionLedgerCore 5 통과, 앱 `TaptionPlanTests` 3,427 실행·26 건너뜀·실패 0. 실 D1·Bedrock·APNs·Atlas 호출과 화면 눈 확인은 확인 안 함.
- 바꾼 파일: 서버 `src/ai-gate.js`(새)·`ai-pricing.js`(새)·`ai-providers/`(새)·`search-store.js`(새)·`ai-core.js`·`assist.js`·`index.js`(`/mcp` 플랜 검사)·`cleanup.js`(새)·`migrations/0007_ai_quota_week_lifetime.sql`·시험·`README.md`·콘솔. 앱 `AssistantCommandGateway.swift`(Quota v2·`fetchQuota`·`AssistantQuotaStore`)·`AssistantConverse.swift`·`AssistantRequestRoute.swift`(새, 5-1 표)·`ServerAIQuotaLine.swift`(새, 위젯·설정 섹션·연결 잠금)·`MapHomeAIOnDevice.swift`(새, 기기 처리)·`MapHomeAIMiniChat.swift`·`AssistantSettingsView.swift`·`AssistantConverseView.swift`·`DeviceUsageReport.swift`(라우팅 수)·`ServerRecordSearch.swift`(새)·`ServerSearchSettingSection.swift`(새)·`UIText.xcstrings`.
- `/ai/converse`를 쓰는 앱 화면(7-4): 미니 채팅(`MapHomeAIMiniChat`), AI 대화 화면(`AssistantConverseView`), 메모 화면의 AI 묻기(`MapHomeView+Memos`). 셋 다 같은 관문·같은 실패 문구.
- 지금 Free인데 에이전트가 연결된 사용자 수(4-1): **확인 안 함** — 실 D1을 읽지 않았다. 배포 뒤 `GET /ai/admin/usage`의 `freeWithAgents`(개수만)로 읽을 수 있게 넣었다. 그래서 README 배포 순서 ①에서 잠금 레버를 먼저 끄고 ⑤에서 켜게 했다.
- 옛 앱(지금 TestFlight 379 이전)이 새 응답을 받을 때: 서버는 `daily`·`monthly`·`resetAt`·`remaining`을 계속 준다(시험으로 고정). 실제 옛 빌드로는 **확인 안 함**. 코드로 읽은 판단: 유료·베타·체험 중 무료는 「0회 남음」이 되지 않는다. 체험이 끝난 무료는 `limit 0·remaining 0`이라 옛 앱이 「오늘 쓸 수 있는 AI를 다 썼어요」로 보일 수 있다(기본 기능은 그대로). 새 빌드는 「서버 AI 체험 종료 · 기기에서 계속 무료」.
- 배포 때 대표가 할 일(하지 않음, README 순서 그대로): ① `PUT /ai/admin/config {byo_agent_requires_pro:false}` ② `npx wrangler d1 migrations apply taption-trip-relay --remote --config wrangler.local.toml`(0007) ③ `npx wrangler deploy --config wrangler.local.toml` ④ 베타 기기 `POST /ai/admin/beta` ⑤ `byo_agent_requires_pro:true`. `wrangler.local.toml`에 `[triggers] crons = ["17 18 * * *"]`(하루 정리). 콘솔 레버 `credit_remaining_usd`·`credit_floor_usd` 값 넣기, 새 레버 `pro_weekly`·`pro_lifetime`·`spend_month_cap_usd`가 「AI 현황 · 학습」 탭에 보이는지.
- 베타 예외(4-4): 배포 순서는 `beta_access` 칸(0007)과 `hasProAccess`가 먼저 들어가고, `/mcp` 플랜 검사는 ⑤ 레버로 마지막에 켠다 — 지켰다. 베타 기기에서 `/mcp` 200·`88 / 100`·평생 줄 없음·플래그 끄면 403은 서버 시험으로만 확인, 실기기는 확인 안 함.
- 정해진 명령의 기기 처리(대표 결정: 지금 켜기): 지출·일정·짧은 요약은 기기가 먼저 제안·답을 내고 「서버 AI로 물어보기」 칩을 붙인다. `pro_required` 뒤에는 대체 동작 칩. 하루 라우팅 수는 숫자만 `POST /usage/report`로.
- 서버 의미 검색(18절): 무료는 스위치가 없고 아무것도 보내지 않는다(시험). 유료·베타 스위치 기본 꺼짐. 켜면 지금은 리랭크만 한다(후보 짧은 글을 보내 순서만 받음, 서버 저장 0). 끄면 `DELETE /search/index`. Atlas 저장·색인기와 구매 후 첫 실행 카드(18-4)는 서버 저장소가 503으로 닫혀 있어 **아직 안 함**. Atlas M0 동작과 배포 첫 달 실측치(MB·문서 수·지연)는 확인 안 함. Vectorize·유료 클러스터는 나중 결정이고 지금 범위가 아니다.
- **대표 결정 필요(아침)**: 18-3 셋째 줄 「서버에는 검색용 벡터만 올라갑니다」는 지금 동작과 다르다(리랭크는 짧은 글을 보낸다, 저장은 안 함). 문구를 그대로 둘지, 「검색할 때 후보의 짧은 글이 순서를 매기러 서버를 거칩니다(저장 안 함)」로 바꿀지 정해 주세요. `PRIVACY.md`는 실제 동작대로 적었다.
- PRIVACY.md 판단: 아이콘 요청(P1-5)과 서버 AI 검색 문단을 더했다. 한도·라우팅은 숫자만 가므로 문구를 더하지 않았다.
- 판매·심사 문구(13절)를 App Store Connect에 넣을 최종 문장 제안: 「기기 AI는 무료로 계속 쓸 수 있습니다. 서버 AI는 무료 체험 28일 동안 주 5회, 구매 후 주 100회(총 5,200회)까지 쓸 수 있습니다.」
