# 크레딧 & 사용량 모니터링 설계·구현 계획 (CRD1128A01)

작성 2026-11-28 · 상태: **설계만**(코드·배포·외부 콘솔 설정 변경 없음) · 기준 커밋 `ec095ab6`

지금 상태(2026-12-14): 1단계(1-1~1-5)는 코드·시험이 끝났고, 1-1~1-3은 운영 서버에 배포됨(D1 0008 적용, 버전 `0b99a691`, `test.md` SRV1214A01). 1-4 콘솔 「크레딧·사용량」 탭은 맥에서만 도는 도구라 배포가 없다(CRD1214A03). 2-1(절약 모드·`server_ai_mode`·일 상한)은 코드·시험까지 했고 배포 전이다(CRD1214A05). 남은 것: 콘솔에서 크레딧 행 입력(대표), 2-1 배포, 콘솔의 레버 칸, 2-2 스냅샷 cron, 2-3 공급자 동기화, 2-4 실측 제안·맥 알림.

대상: 중계 서버 `server/trip-relay`(Worker `taption-trip-relay`, D1)와 맥 전용 운영 페이지 `tools/admin-console`.

## 0. 표기

| 표시 | 뜻 |
|---|---|
| 확인(코드) | 이 저장소 코드·마이그레이션에서 읽음 |
| 확인(문서) | 공급자 공식 문서에서 읽음(2026-11-28) |
| 제시값 | 대표가 알려 준 값. 콘솔에서 대조하지 않음 |
| 미확인 | 근거를 못 찾음. 화면에 「미확인」으로 보인다 |

지시에 적힌 `docs/ai-travel-integration.md`는 이 저장소(모든 브랜치의 Git 기록 포함)와 `~/Documents`에서 찾지 못했다. 「11절 동적 운영 레버」는 `pickle-bridge/inbox/20261122-0030-bokki-ai-two-tier-architecture.md` 11절과 `src/ai-core.js`·`migrations/0004_ai_core.sql`을 근거로 삼았다. 그 문서가 따로 있으면 이 설계와 대조해야 한다.

## 1. 지금 있는 것 (확인(코드))

| 영역 | 지금 | 위치 |
|---|---|---|
| 월 서킷 브레이커 | 성공·실패 왕복의 토큰 × 단가를 µ$로 `system_ai_config.spend_month`(UTC 달)에 누적. 유효 임계 = min(`spend_month_cap_usd` 기본 50, `credit_remaining_usd − credit_floor_usd`). 닿으면 503 `budget_paused` + `fallback:"on_device"` | `ai-core.js`, `ai-gate.js` |
| 운영 레버 | `system_ai_config`. `GET/PUT /ai/admin/config`. `pro_weekly`·`pro_lifetime`·`spend_month_cap_usd`·`credit_*`·`fallback_minutes`·`external_first`·`auto_confidence` 등 | `ai-core.js` |
| 사용량 화면 | `GET /admin/api-usage`(읽기 전용, 한도 표 `api-limits.js`) → 콘솔 「API 사용량」 탭, 보이는 동안 60초마다 | `api-usage.js`, `usage-view.js` |
| 하루 카운터 | Durable Object `global:<이름>`, **UTC 자정 리셋, 오늘 값만 보관** | `state.js` |
| D1 사용량 | `voyage_usage`(일·모델·종류별 토큰), `user_ai_quotas.spend_*`, `device_usage_daily`·`device_ai_route_daily`(35일) | 마이그레이션 0004~0007 |
| 서버 AI 하루 상한 | `/ai/command`+맡긴 일 500(`AI_COMMAND_GLOBAL_DAILY`), `/ai/converse` 300(`AI_GLOBAL_DAILY_CALLS`) | `ai-gateway.js`, `ai-fallback.js`, `assist.js` |
| 장소 찾기 순서 | Algolia → TourAPI → 카카오(AI 도구). Google Places는 사진에만 씀 | `ai-gateway.js`, `index.js` |
| 정리 cron | UTC 18:17 하루 한 번 | `cleanup.js` |

없는 것: 크레딧·만료일 목록, Bedrock의 일별 호출 수·토큰 수, 월별 지출 이력, 공급자 실측값 저장, 80% 알림 기록, 만료 D-Day.

## 2. 설계 전에 알아야 할 구멍

G1·G2·G5는 1-1(CRD1128A02, 2026-11-28)에서 코드를 고쳤다. 서버 배포 전이며, 아래 표는 고치기 전 상태다.

| # | 문제 | 영향 | 해법(단계) |
|---|---|---|---|
| G1 | Azure는 단가표에 없어 지출 0 µ$, 「확인 불가」 횟수만 늘어남. 기본 순서가 `bedrock,azure`라 Bedrock 실패 때 자동으로 넘어감 | Azure 지출은 $50 정지선에 안 걸림(서버에 Azure 키가 있을 때만) | 단가를 넣기 전에는 자동 폴백에서 제외하는 레버(1) |
| G2 | Voyage 리랭크에는 토큰 상한 검사가 없음. 누적 상한 1.5억은 **임베딩+리랭크 합**을 임베딩 차단에만 씀 | 결제수단 등록(2026-11-24) 상태라 리랭크가 모델 무료 200M을 넘으면 과금 가능 | 모델별 합계와 리랭크 상한(1) |
| G3 | 합계 1.5억에서 임베딩이 멈추므로 「200M의 80%(1.6억)」 경고는 합산 기준으로 오지 않음 | 80% 경고 무의미 | 경고 기준을 **우리 상한**의 80%(1.2억)로, 200M 잔여율은 모델별로 표시(1) |
| G4 | Google Places 카운터는 UTC 자정 리셋, 구글 일 할당량은 태평양 시각 자정 리셋(확인(문서), Maps Platform 공통 설명) | 하루 경계가 7~8시간 어긋나 구글 기준으로 30을 넘을 수 있음. 최후 방어는 구글 콘솔 상한 | 카운터에 시간대 지정(2). 그전에는 화면에 기준 시각 표시(1) |
| G5 | `meteredFetch`는 카운터 저장이 실패하면 세지 않고 호출 | 「하드 캡」이 서버만으로는 보장되지 않음 | Google만 실패 시 막기(1) |
| G6 | `credit_remaining_usd` 기본 null | 크레딧 소진 기반 정지가 꺼져 있음 | 크레딧 등록·동기화 값 연결(2). 만료가 이른 $100과 $1,000 합산 필요 |
| G7 | `auto_confidence`(화면의 「적극도」)는 바로 반영 여부만 바꿈. **호출량·비용을 줄이지 않음** | 「개입 강도로 비중 조절」은 지금 불가 | 새 레버 `server_ai_mode`(5절) |

참고 계산(설계 가정 모델 왕복당 $0.00069): 하루 상한(명령 500 + 대화 300)을 30일 다 써도 요청당 왕복 1번이면 약 $17/월, 명령이 모두 3왕복이면 약 $37/월이다. 즉 이 가정에서는 $50 정지선보다 하루 상한이 먼저 닿는다(실제 토큰이 크면 달라진다). 또 **$100 Free Tier 크레딧(만료 2027-11-16)은 월 평균 약 $8.6 이상 써야 만료 전에 소진**된다. 크레딧 카드에는 「만료 전 소진 예상 / 남아 사라질 금액」을 함께 보인다.

## 3. 모니터링 대상 목록 (초기 등록값)

D-Day는 2026-11-28(KST) 기준. 금액·한도는 모두 제시값이며 「근거」 칸이 그 밖의 확인 상태다.

| id | 항목 | 크레딧·한도 | 만료(D-Day) | 근거 | 0원 과금 잠금 |
|---|---|---|---|---|---|
| `aws_activate` | AWS Activate | $1,000 | 2028-11-30 (D-733) | 지시서 문서에 금액 있음, 만료일 미확인 | 미확인(계정 플랜에 따라 다름, 콘솔 확인) |
| `aws_free_tier` | AWS Free Tier | $100 | 2027-11-16 (D-353) | 위와 같음 | 미확인 |
| `atlas` | MongoDB Atlas | $500 | 2027-11-20 (D-357) | 코드 note에 기록. 지금 M0(무료), 크레딧은 유료 전환 때만 | M0는 무료, 크레딧의 Voyage 적용 여부 미확인 |
| `voyage:<model>` | Voyage 모델별 | 200M 토큰, 일회성 | 만료 없음(미확인) | 200M 무료: 확인(문서, `voyage-4-lite`·`rerank-3-lite`) | **아니오**(결제수단 등록, 초과분 과금) |
| `algolia` | Algolia Grow 크레딧 | $10,000 | 2027-11-16 (D-353) | 지시서 문서: Grow 계열 전용·연장 불가, 2026-11-21에는 Free 플랜·사용 $0 | Free면 한도에서 막힘(문서 기록). Grow는 초과 과금 → 만료 전 Free 복귀 필요 |
| `posthog` | PostHog | $50,000 | 미확인 | 금액 제시값(저장소에 없음) | 예: 결제 한도 $0.00 잠금(대표 설정 2026-11-16, 「전 제품」 여부는 콘솔 확인) |
| `deepgram` | Deepgram | $200 | 미확인 | 연동 코드 없음 | 미확인 |
| `assemblyai` | AssemblyAI | $50 | 미확인 | 연동 코드 없음 | 잔액 0이면 API 제한(확인(문서), 자동 충전 꺼진 경우) |
| `elevenlabs` | ElevenLabs Creator | 월 글자 수(미확인) | 갱신일은 API 값 | 연동 코드 없음 | 초과 사용 설정 미확인 |
| `azure` | Azure 크레딧 | $200(옛 지시서에는 $200~$5,000) | 미확인 | 어댑터만 있음 | 미확인 |
| `google_places` | Places API (New) | 일 30건(장소 하나에 2건) | — | 확인(코드) + 콘솔 상한(코드 주석) | 콘솔 상한에 의존 |
| `tour` | TourAPI | 일 1,000건 | 활용기간 미확인 | 개발계정 1,000은 같은 기관의 다른 API 페이지에서만 확인 | 무료 |
| `kakao` | 카카오 길찾기 | 일 10,000건 | — | 확인(문서, 변경 가능). 카운터는 로컬·이미지와 합산 | 유료 설정 꺼짐 여부 미확인 |
| `cloudflare_writes` | D1 행 쓰기 | 일 80,000(우리 예산) | — | 확인(코드) | Free 플랜 한도 |

## 4. 공급자 실측: 조회 가능 여부

원칙: **D1 추산**(실시간, 우리 서버를 거친 것만)과 **공급자 실측**(하루 1회 또는 수동, 지연 있음)을 다른 줄로 보이고 더하지 않는다.

| 서비스 | D1·서버가 아는 것 | 공급자 API(확인(문서) 범위) | 필요한 권한 | 판단 |
|---|---|---|---|---|
| AWS 크레딧 잔액 | 추정 지출만 | Billing `GetCredits`(크레딧별 `remainingAmount`·`estimatedAmount`·`endDate`). Free Tier `GetAccountPlanState`(`accountPlanRemainingCredits`) | 읽기 전용 IAM. 액션 이름·요청 요금·Activate 포함 여부 미확인 | 2단계 1순위. 첫 호출로 Activate 포함 확인 |
| AWS Bedrock 호출·토큰 | 1단계에서 직접 기록 | CloudWatch `AWS/Bedrock` `Invocations`·`InputTokenCount`·`OutputTokenCount`(ModelId) | CloudWatch 읽기(요금 미확인) | 2단계 대조용 |
| AWS 비용 | 위 | Cost Explorer `GetCostAndUsage`(`RECORD_TYPE` Usage/Credit). **요청당 $0.01**, 갱신 24시간 이상 | `ce:*` 읽기 | 쓰지 않음(0원 원칙). 콘솔 수동 |
| Atlas | 벡터 호출 수 | Admin API `GET /api/atlas/v2/orgs/{orgId}/invoices/pending`(Billing Viewer). 크레딧 잔액 API 미확인 | Atlas API 키 | 청구액만 2단계, 잔액·M0 여부 수동 |
| Voyage 토큰 | `voyage_usage`(모델별 정확, 상류가 알려 준 토큰) | 사용량 API 못 찾음(Admin API는 속도 제한·키 관리) | — | D1이 정본, 콘솔 수동 대조 |
| Algolia | 프록시 검색 수 + 기기 보고 | Usage API(`usage.algolia.com`, `search_operations`·`records`, ACL `usage`). 문서상 **Premium/Enterprise** 제공 | usage 키 | Grow에서 되는지 미확인 → 한 번 시험, 안 되면 수동. 크레딧 잔액은 수동 |
| PostHog | 없음(앱이 직접 보냄) | `GET /api/billing/usage/`(`billing:read` 개인 키). 한도 필드 구조 미문서 | 개인 API 키 | 2단계. 잠금 상태는 수동 체크 |
| Deepgram | 연동 전 | `GET /v1/projects/{id}/balances`, Usage API | 키 범위 미확인 | 2단계(키만 있으면 됨) |
| AssemblyAI | 연동 전 | 공식 잔액 API 못 찾음 | — | 수동 |
| ElevenLabs | 연동 전 | `GET /v1/user/subscription`(`character_count`·`character_limit`·`next_character_count_reset_unix`) | API 키 | 2단계. 「자동 차감 감시」는 하루 전 값과의 차이 |
| Azure | 호출·토큰(1단계) | Consumption `credits/balanceSummary`·`lots`(lots는 MCA 계정만). 무료 $200 계정 적용 여부 미확인 | 청구 읽기 | 수동 |
| Google Places | 서버 카운터 | Cloud Monitoring 할당량 지표(정확한 지표 이름 미확인) | 서비스 계정 | 서버 값 + 수동 |
| 카카오·TourAPI | 서버 카운터 | 사용량 조회 API는 확인하지 못함(콘솔 화면) | — | 서버 값 + 수동 |

### 4-1. 동기화는 어디서 돌리나

**맥에서 돌린다**(`tools/admin-console/credits-sync.mjs`, 기존 야간 학습처럼 launchd 하루 1회 + 화면의 「지금 동기화」).
- 청구 조회 키는 `secrets.local.json`에만 두고 인터넷에 열린 Worker에 올리지 않는다. Bedrock 호출 키에 청구 권한을 더하지 않는다.
- Worker에는 숫자 스냅샷만 올린다(`POST /admin/credits/snapshots`). 계정 ID·크레딧 ID·키는 보내지 않는다.
- 맥이 꺼져 있으면 값이 낡는다 → 48시간 넘으면 「낡음」 표시. 자동 차단은 서버 D1 값만으로도 계속 동작한다.

## 5. 경고·자동 차단

판정은 순수 함수 하나(`credits.js`의 `evaluate`)가 하고, 화면과 관문이 같은 결과를 쓴다.

### 5-1. 수준

| 수준 | 기본 | 동작 |
|---|---|---|
| 주의 | 80% (`guard_warn_ratio`) | 배지, `credit_alerts`에 한 줄, 동기화 스크립트가 맥 알림 |
| 절약 | 95% (`guard_saver_ratio`) | 서비스별 축소(아래) |
| 차단 | 100% 또는 지금의 $50 | 기존 차단 유지 |

$50 정지선(대표 결정 2026-11-24)은 바꾸지 않는다. 95%($47.5)는 절약 모드만 켠다.

| 서비스 | 80% | 95% | 100% |
|---|---|---|---|
| Bedrock(월 $·일 호출) | 경고 | 절약: 장소 도구 왕복 0, 출력 상한 1500→800, 맡긴 일 대신 처리의 모델 호출 멈춤. **사용자 주 한도는 그대로** | `budget_paused` → 온디바이스(지금 동작) |
| Voyage 임베딩 | 우리 상한의 80% | — | 임베딩 중지 → 기기 검색(지금 동작) |
| Voyage 리랭크 | 신규 | — | 신규 상한 → 점수 없이 반환(앱의 기존 `degraded` 처리) |
| Google Places | 24/30 | 29/30 | 호출 안 함 → 다음 사진 출처(TourAPI 등, 앱 순서) |
| TourAPI | 800 | — | 장소 찾기는 카카오로(지금 동작), 사진은 다음 출처 |
| 카카오 | 8,000 | — | 429(지금 동작) |
| Algolia | 월 포함분 80% | 95%: 서버 검색 중지 → 앱 로컬 검색 | 같음 |
| Azure | 단가 미등록이면 자동 폴백 제외 | | |
| 음성 AI | 연동 때 같은 관문 필수. 그 전에는 화면 경고만 | | |

규칙
- 판정 값 = max(D1 추산, 같은 기간의 공급자 실측). 수동·낡은 실측은 **차단을 푸는 데 쓰지 않는다**.
- D1을 못 읽으면 AI는 지금처럼 막는 쪽, 경고 기록 실패는 요청을 막지 않는다.
- 자동 모드는 계산값이라 저장하지 않는다. 기간이 바뀌면 스스로 풀린다. 사람이 고정하려면 `server_ai_mode`.

### 5-2. 새 운영 레버 (`system_ai_config`, 기존 `PUT /ai/admin/config` 재사용)

| 키 | 값 | 기본 | 효과 |
|---|---|---|---|
| `server_ai_mode` | `auto`·`normal`·`saver`·`on_device` | `auto` | 개입 강도. `auto`는 5-1 판정, `on_device`는 서버 AI 즉시 정지 |
| `guard_warn_ratio` | 0.5~0.95 | 0.8 | 경고 |
| `guard_saver_ratio` | 0.8~1.0 | 0.95 | 절약. 1.0이면 사실상 끔 |
| `spend_day_cap_usd` | 0~1000, null | null | 일 지출 상한 |
| `azure_fallback` | bool | false | G1. **배포 때 지금 Azure를 쓰는지 먼저 확인** |
| `ai_command_daily`·`ai_converse_daily` | 0~100000, null(env 사용) | null | 하루 호출 상한을 배포 없이 조절 |
| `voyage_embed_total_cap`·`voyage_rerank_total_cap` | 토큰, null | null / 150,000,000 | 모델별 상한. 1-1은 env(`VOYAGE_TOTAL_TOKEN_CAP`·`VOYAGE_RERANK_TOTAL_TOKEN_CAP`)로 구현, 배포 없이 바꾸는 레버는 후속 |

`checkConfigPatch`에 문자열 선택·null 가능 숫자 규칙을 더한다. 옛 코드는 모르는 키를 무시하므로(`readSystem`) 되돌려도 깨지지 않는다. 화면의 「개입 강도」는 `server_ai_mode`와 기존 `fallback_minutes`·`external_first`(외부 AI 비중)·`pro_weekly`를 한 칸에 모으고, `auto_confidence`는 「바로 반영 기준」으로 이름을 나눠 보인다.

## 6. 데이터 모델 — `migrations/0008_credits.sql`

새 표만 더한다. 기존 표·칸은 바꾸지 않는다. 개인정보·좌표·식별자 칸 없음.

```sql
CREATE TABLE IF NOT EXISTS credit_grants (
  id TEXT PRIMARY KEY,                       -- 'aws_activate' 등
  service TEXT NOT NULL,                     -- 'aws', 'voyage' 등(카드 묶음)
  label TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('credit','free_quota','hard_cap')),
  amount REAL,                               -- 모르면 NULL
  unit TEXT NOT NULL,                        -- usd·tokens·requests·chars·events
  period TEXT NOT NULL CHECK (period IN ('total','month','day')),
  reset_zone TEXT,                           -- 'UTC'·'Asia/Seoul'·'America/Los_Angeles'
  expires_on TEXT,                           -- YYYY-MM-DD, 없거나 모르면 NULL
  verified TEXT NOT NULL CHECK (verified IN ('console','docs','code','stated','unknown')),
  zero_lock TEXT NOT NULL DEFAULT 'unknown' CHECK (zero_lock IN ('locked','open','unknown')),
  zero_lock_checked_on TEXT,
  note TEXT,
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS credit_snapshots (
  grant_id TEXT NOT NULL,
  metric TEXT NOT NULL,                      -- remaining·used·records·requests·chars…
  day TEXT NOT NULL,                         -- 값이 가리키는 날(YYYY-MM-DD)
  source TEXT NOT NULL CHECK (source IN ('server','provider','manual')),
  value REAL NOT NULL,
  unit TEXT NOT NULL,
  observed_at INTEGER NOT NULL,
  PRIMARY KEY (grant_id, metric, day, source)
);

CREATE TABLE IF NOT EXISTS ai_usage_daily (
  day TEXT NOT NULL,                         -- UTC
  provider TEXT NOT NULL,
  model TEXT NOT NULL,
  path TEXT NOT NULL CHECK (path IN ('command','converse','fallback','ping')),
  calls INTEGER NOT NULL DEFAULT 0,          -- 모델 왕복 수
  failed INTEGER NOT NULL DEFAULT 0,
  input_tokens INTEGER NOT NULL DEFAULT 0,
  output_tokens INTEGER NOT NULL DEFAULT 0,
  micros INTEGER NOT NULL DEFAULT 0,
  unpriced_calls INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, provider, model, path)
);

CREATE TABLE IF NOT EXISTS credit_alerts (
  grant_id TEXT NOT NULL,
  period_key TEXT NOT NULL,                  -- 날·달·'total'·만료 알림이면 'd30'
  level TEXT NOT NULL CHECK (level IN ('warn','saver','blocked','expiring')),
  first_at INTEGER NOT NULL,
  ack_at INTEGER,
  PRIMARY KEY (grant_id, period_key, level)
);
```

- 크레딧 금액·만료일은 **D1 행**으로 두고 콘솔에서 입력한다(공개 저장소 코드에 새로 적지 않음). `api-limits.js`의 일 한도는 그대로 정본이고 `credit_grants`의 `hard_cap` 줄은 응답을 만들 때 거기서 만든다(숫자 중복 금지).
- `ai_usage_daily`는 `settleSuccess`·`settleFailure`·ping이 한 곳(`recordAiUsage`)으로 쓴다. 실패 왕복 수도 남긴다. `spend_month`는 관문의 정본으로 유지한다. 도입 전 기간은 이력이 없다고 표시한다.
- 일 카운터 이력: cron `55 23 * * *`를 더해 그날 DO 값을 `credit_snapshots(source='server')`에 남긴다. `scheduled`는 `controller.cron`으로 정리/스냅샷을 가른다. UTC 23:55~24:00 호출은 빠지므로 화면에 「23:55 UTC 기준」을 적는다. `wrangler.local.toml`에도 같은 cron을 넣어야 한다.
- 보관: `ai_usage_daily`·`credit_snapshots` 800일, `credit_alerts` 800일 → `cleanupJobs`에 추가.
- D1 쓰기: AI 왕복당 1행, 하루 스냅샷 수십 행. 하루 예산 80,000에 비해 작다.

## 7. API

모두 운영자 토큰(`CLASSIFIER_ADMIN_TOKEN`), `adminHandler`·`adminGuard`(실패 잠금) 재사용, `cache-control: no-store`. 새 경로는 `/admin/credits-status`와 `/admin/credits/*`이며 기존 `/admin/api-usage`·`/ai/admin/*`와 겹치지 않는다.

| 경로 | 본문 | 응답 |
|---|---|---|
| `GET /admin/credits-status` | — | 아래 |
| `PUT /admin/credits/grants` | `{grants:[…]}` (최대 50) | `200 {ok, grants}` / `422 {errors}` |
| `POST /admin/credits/snapshots` | `{format:"bokki-credit-snapshots", version:1, items:[{grantId, metric, day, source:"provider"\|"manual", value, unit, observedAt}]}` (최대 200, `server` 출처 거절) | `204` |
| `GET /admin/credits/history?grantId=&days=90` | — | 날짜별 값(출처별) |
| `POST /admin/credits/alerts/ack` | `{grantId, periodKey, level}` | `204` |

```jsonc
{
  "format": "bokki-credits-status", "version": 1, "fetchedAt": "…",
  "ai": { "mode": "auto", "effective": "normal", "month": "2026-11",
          "spendUsd": 0.42, "capUsd": 50, "percent": 0.0084, "capSource": "month_cap",
          "today": { "calls": 12, "failed": 0, "inputTokens": 0, "outputTokens": 0, "usd": 0.01, "unpricedCalls": 0 } },
  "cards": [{
    "service": "aws", "title": "AWS Bedrock",
    "status": "ok",                       // ok·warn·saver·blocked·expiring·unknown·unconnected
    "flags": ["stale"],
    "grants": [{ "id": "aws_free_tier", "amount": 100, "unit": "usd", "verified": "stated",
                 "expiresOn": "2027-11-16", "dDay": 353, "zeroLock": "unknown" }],
    "estimate": { "used": 0.42, "unit": "usd", "period": "month", "source": "server", "asOf": "…" },
    "actual":   { "remaining": null, "used": null, "source": "provider", "asOf": null },
    "remainingPercent": null,             // 근거가 없으면 null(0으로 채우지 않음)
    "drift": null,                        // 같은 기간 값이 둘 다 있을 때만
    "forecast": { "exhaustsOn": null, "unusedAtExpiry": null },
    "links": { "where": "AWS 콘솔 › Billing › Credits" }
  }],
  "timeline": [{ "grantId": "aws_free_tier", "expiresOn": "2027-11-16", "dDay": 353, "zeroLock": "unknown" }],
  "alerts": []
}
```

- 상태 우선순위: `blocked`(잠금) > `expiring`(D-30 이하 또는 지남) > `saver` > `warn` > `ok`. 한도·사용량을 모르면 `unknown`.
- 화면 문구: `blocked`「잠금」, `saver`·`warn`「주의」, `expiring`「만료임박」, `ok`「정상」. 「0원 과금 잠금 ✓」는 상태 배지와 따로 체크 표시한다(호출 차단과 결제 차단을 섞지 않음).
- D-Day는 KST 날짜 차. 달 사용량: AWS·서버 지출은 UTC 달, 공급자는 각 청구 기간을 `period`에 적는다.
- 표가 아직 없으면(마이그레이션 전) 그 부분만 `null`로 주고 200(기존 `api-usage` 원칙).

## 8. 운영 페이지 구조

새 탭 「크레딧·사용량」(`data-tab="credits"`)을 「API 사용량」 앞에 둔다. 기존 탭은 호출 한도 상세로 그대로 둔다. 「실시간」은 지금처럼 탭이 보이고 창이 활성일 때 60초 새로 읽기다(맥 전용, 휴대폰 접속은 범위 밖).

```
크레딧·사용량
├─ SummaryStrip     이번 달 서버 AI $ / $50 막대 · 절약/정지 상태 · 읽은 시각 · [새로 읽기] [지금 동기화]
├─ AlertList        확인 안 한 경고(확인 단추)
├─ CardGrid
│  └─ CreditCard    제목·상태 배지 / 보유·이번 달 사용·잔여율·만료
│                   「D1 실시간」 줄 · 「공급자 실측(언제)」 줄 · 차이 · [수동 입력]
├─ ExpiryTimeline   만료일 순 · D-Day · 30일 안 강조 · 0원 잠금 체크(확인한 날)
├─ ControlPanel     server_ai_mode · 임계 · 일 상한 · Azure 폴백 (저장 전 확인 창, 바뀌는 값 미리보기)
└─ GrantEditor      금액·만료·확인 상태·잠금 확인 입력
```

| 파일 | 변경 |
|---|---|
| `tools/admin-console/credits-view.js` (신규) | 순수 함수: `cardModel`·`badge`·`dDay`·`timeline`. `createRefresher`는 `usage-view.js` 것 재사용 |
| `index.html`·`app.js`·`app.css` | 탭·패널 |
| `server.mjs` | `GET /api/credits`, `POST /api/credits/{grants,snapshots,ack,sync}` 중계(토큰은 브라우저에 안 나감) |
| `credits-sync.mjs` + `providers/*.mjs` (2단계) | 공급자 하나당 `fetchSnapshots(keys, fetcher)` 하나. 하나가 실패해도 나머지 진행 |
| `keys.mjs` | 「청구 조회(맥 전용)」 묶음. 서버 시크릿 명령을 보이지 않음 |

## 9. 구현 순서

### 1단계 — 외부 키 없이: 과금 구멍 막기와 한 화면

| # | 일 | 파일 | 검증 |
|---|---|---|---|
| 1-1 | G1·G2·G5: Azure 폴백 레버, 리랭크 상한·모델별 합계, Google 카운터 실패 시 차단 | `ai-models.js`/`ai-providers/index.js`, `voyage.js`, `api-usage.js`, `ai-core.js` | 상한 도달·카운터 실패·Azure 꺼짐 시험 · **구현·시험·배포 완료**(CRD1128A02) |
| 1-2 | 0008, `recordAiUsage`, 보관 정리 | `ai-gate.js`, `ai-ping.js`, `cleanup.js` | command·converse·fallback 각각 행 합계 = `spend_month` 증가분 · **완료·배포**(CRD1214A01) |
| 1-3 | `src/credits.js`(판정·응답)와 7절 API | `index.js`, `test/credits.test.mjs` | 인증·잠금, 표 없음, 상태 우선순위, D-30 경계, 모르는 값 null · **완료·배포**(CRD1214A02) |
| 1-4 | 콘솔 탭(카드·타임라인·수동 입력·경고) | `tools/admin-console/*` | `server.test.mjs`에 응답 모양·토큰 비노출 · **완료**(CRD1214A03, 맥 도구) |
| 1-5 | 문서: README 라우트·배포 순서, `api-limits.js` 주석 | | README 라우트·배포 순서는 1-3에서 · **완료**(CRD1214A04) |

배포 순서(대표): D1 0008 적용 → 서버 배포 → 콘솔에서 크레딧 입력·0원 잠금 확인. 1단계의 80% 경고는 화면 배지까지다.

### 2단계 — 자동 조절과 공급자 실측

| # | 일 | 검증 |
|---|---|---|
| 2-1 | 절약 모드·`server_ai_mode`·일 상한(5절) | 94/95/100% 경계, 기간 바뀌면 풀림, 사용자 주 한도 불변 · **코드·시험 완료, 배포 전**(CRD1214A05) |
| 2-2 | 스냅샷 cron, `credit_alerts`, Google·카카오·TourAPI 리셋 시간대(G4) | 두 cron 분기, 같은 경고 한 번 |
| 2-3 | 동기화: AWS `GetCredits` → ElevenLabs → Deepgram → PostHog → Atlas → Algolia(Grow 허용 확인 뒤) | 가짜 fetch 시험, 응답에 계정·키 없음 |
| 2-4 | `credit_remaining_usd`를 AWS 실측에서 제안(사람이 저장), 만료 전 소진 예상, 맥 알림(D-30·80%) | 낡은 값이 차단을 풀지 않음 |

범위 밖: 휴대폰·외부 접속 대시보드, 대표 기기 푸시, 음성 AI 연동 자체, 외부 콘솔 설정 변경.

## 10. 대표 결정 2026-11-28

| # | 결정 | 반영한 절 |
|---|---|---|
| D1 | 95%에서는 **절약 모드만** 켠다. 정지는 $50 그대로 | 5-1 |
| D2 | 청구 조회 키는 **이 맥에만** 둔다. 서버에는 숫자만 올린다 | 4-1 |
| D3 | Azure 자동 폴백은 **단가를 넣기 전까지 끈다**(`azure_fallback` 기본 false). 서버 반영은 1-1 구현·배포 때 | 2절 G1, 5-2 |

대표 몫 확인: 각 크레딧의 실제 잔액·만료일·적용 상품(특히 AWS 크레딧의 Bedrock 적용, Algolia 플랜 상태), PostHog 제품별 $0 한도, Deepgram·AssemblyAI·ElevenLabs·Azure의 만료일.

## 11. 외부 문서 근거 (2026-11-28 확인)

- AWS [GetCredits](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_billing_GetCredits.html) · [GetAccountPlanState](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_freetier_GetAccountPlanState.html) · [Cost Explorer 요금](https://aws.amazon.com/aws-cost-management/aws-cost-explorer/pricing/) · [Bedrock 지표](https://docs.aws.amazon.com/bedrock/latest/userguide/monitoring.html)
- [Atlas 미결 청구서](https://www.mongodb.com/docs/api/doc/atlas-admin-api-v2/operation/operation-listorginvoicepending) · [Voyage 요금](https://docs.voyageai.com/docs/pricing)
- [Algolia Usage API](https://www.algolia.com/doc/rest-api/usage) · [PostHog Billing API](https://posthog.com/docs/api/billing)
- [Deepgram 잔액](https://developers.deepgram.com/reference/manage/v-1/projects/balances/list) · [ElevenLabs 구독](https://elevenlabs.io/docs/api-reference/user/subscription/get) · [AssemblyAI 결제](https://www.assemblyai.com/docs/billing-and-pricing)
- [Azure credit lots](https://learn.microsoft.com/en-us/rest/api/consumption/lots/list-by-billing-profile?view=rest-consumption-2026-06-01) · [카카오 쿼터](https://developers.kakao.com/docs/latest/ko/getting-started/quota) · [Google 할당량 리셋](https://developers.google.com/maps/documentation/places-aggregate/usage-and-billing)

검색 요약으로 확인한 항목이 대부분이다(AWS 항목은 원문 페이지를 읽음). 구현 때 각 어댑터에서 원문 응답을 다시 확인한다.
