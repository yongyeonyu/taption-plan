# AI·중계 서버 계획 — 지금 구조와 남은 일

2026-12-14 기준. 외부 AI ⇄ 중계 서버 ⇄ 앱, Apple 모델, 서버 AI 비용 감시와 AI 주변 기능의 **지금 구조·지킬 결정·남은 일**만 적는다. 여덟 문서(`AI_RELAY_PLAN`·`APPLE_FOUNDATION_MODELS`·`BEDROCK_AB`·`CREDITS_MONITORING_PLAN`·`UNRESOLVED_REPORT_PIPELINE`·`LIVE_DICTATION_PLAN`·`AI_PUZZLE_PLAN`·`SHARED_RULES_PLAN`)를 합치면서 끝난 단계의 설계·표는 지웠다. 옛 설계 원문은 git 기록에 있다.

- 정본: 경로·응답 모양·배포 명령은 `server/trip-relay/README.md`, AI가 부르는 규격은 `docs/ACTIVITY_RELAY_API.md`·`docs/TRIP_RELAY_API.md`, AI 행동 수칙은 `docs/AI_ASSISTANT_GUIDE.md`, 여행 공유·동행 위치는 `docs/TRIP_SHARE_PROTOCOL.md`·`docs/TRIP_LIVE_LOCATION_PLAN.md`. 요청마다의 상태와 검증은 `test.md`.
- 운영 서버: 버전 `930e20be`(2026-12-14, SRV1214A02). D1 마이그레이션 0001~0008, Durable Object 마이그레이션 `v1-user-state`~`v4-agent-session` 적용. 앱은 TestFlight 421(내부·외부 베타, TFB1214A06). 정확도 D2 `splitRecord`·`setStayPlace`(`since: 421`, ACC1214A07)는 서버 배포 대기.

## 1. 지금 구조

### 1-1. 길

| 길 | 흐름 | 핵심 |
|---|---|---|
| 외부 AI → 앱 | 외부 AI(연결 키·OAuth·`/mcp/<키>`) → `POST /command`·MCP 도구 → 주인 DO 큐 → 앱이 받아 반영 → `/command/result` | 큐 주인마다 100개·24시간 100개, 넘치면 `429 queue_full`. 앱이 이미 처리한 id는 `409 id_used`. MCP 도구 105개 |
| 앱 → AI 자료 | 앱이 `/activity`·`/app`·`/tasks`·`/answers`·`/polish`를 올리고 AI가 읽음 | 공유 수준에 따라 칸이 늘고 줄며(받은 문자 원문은 가장 높은 수준에서만, SML1214A01), 좌표·경로·주소·센서 원본은 어느 수준에서도 보내지 않음 |
| 맡긴 일 | 앱 `POST /tasks` → AI `/tasks/claim`·`/tasks/result`(쓰기 연결만) | DO. waiting → processing → asked → done·failed·expired. 30분 넘은 처리 중은 대기로, 세 번째에도 못 끝내면 실패. 맡은 연결만 끝냄(`not_claimer`) |
| 규칙 | AI `put_rules` → `/rules`(DO) → 앱 `RuleSync`(보낼 것 올리기 → `GET ?since` → ack) | 상한 500개·규칙당 1.5KB. 앱은 모르는 종류·높은 `appliesTo`를 지우지 않고 건너뛰어 ack에 `skipped` |
| 공통 규칙 | 대표 맥에서 서명 → `POST /shared/admin/publish` → 앱 `GET /shared/rules` | 서명 키·비밀값이 아직 없어 받기는 `version 0`만 줌 |
| 반영 속도 | 앱 갱신 입구 `AssistantLiveSync.refresh` 하나 ← 폴링(3초·1초·끔, 5분 안전망)·푸시·소켓 `/rt/ws` | 소켓(DO `RealtimeRoom`)이 살면 짧은 폴링을 멈춤. 이벤트는 `cmd`·`patch`뿐이고 본문은 HTTP로 가져감 |
| 푸시 | 서버 `apns.js` → 앱 | 비밀값 3개가 없어 서버는 건너뜀. 앱 권한 항목(`aps-environment`)도 빠져 있음(PSH1114A12) |
| 서버 AI | 앱 `/ai/command`·`/ai/converse` → 관문(`ai-gate.js`) → Bedrock(기본 Nova Lite) | 관문 순서: 체험 종료(403) → 월 예산·개입 강도(503) → 주·평생 한도(429) → 분당 6회·동시 1건(429) → 모델 → 성공만 차감. 명령은 28초 안에 끝냄, 실패는 `fallback:"on_device"` |
| 세션 실행층 | `/ai/command`의 `route.reason`이 `travel`·`freeform`일 때만 DO `AgentSession` | 도구 3개, 요청 안에서 최대 4번 돌고 30분 뒤 지움(AGT1208A01, 2026-12-08 배포) |
| 내장 AI 폴백 | 앱 `POST /ai/tasks/fallback` → 외부 AI가 `fallback_minutes` 안에 맡지 않은 일 | 서버 AI에 동의한 Pro·베타만. 결과는 같은 명령 큐(`keyId:"builtin"`) |
| Apple 모델 | 앱 안에서 PCC → 기기 모델 → 중계 큐(1-2) | 1·2순위는 서버를 거치지 않음 |

### 1-2. Apple 모델 3단계 길 (PCC1118A01)

| 순서 | 길 | 조건 | 안내(Alert 없이 한 줄) |
|---|---|---|---|
| 1 | Private Cloud Compute(iOS 27+) | 가용·한도 아래·온라인·좌표 없음·입력 12,000자 이하. **지금은 스위치로 꺼 둠** | 한도 임박 `cloudQuotaApproaching` |
| 2 | 기기 안 모델(iOS 26+, 문맥 4K) | 1이 안 될 때, 작업별 글자 한도 이하(메모 다듬기 1,500·초안 1,200·하루 요약 0=쓰지 않음) | PCC 한도 도달 `cloudQuotaReached` |
| 3 | 중계 큐(`AITaskQueue`·`MemoPolishQueue`) | 그 밖(미지원 기기·지역·iOS 26 미만, 기기 한도 초과) | `inputTooLongForDevice` |

- 판단은 순수 함수 `AppleModelRouter`(TaptionAssistantKit), 조건 읽기·호출은 앱 `TaptionPlan/UI/AppleModelEnvironment.swift`. PCC 호출이 실패하면(한도·네트워크·서비스·모르는 오류) 다시 골라 기기 모델로 간다. 가드레일·언어·문맥 초과는 다른 길로 넘기지 않고 안내만 한다.
- 연결된 곳: 메모 「AI 다듬기」, 지출·일정 초안(규칙 파서가 못 읽은 결제 문자와 공유 글을 `AppleDraftExtractor`가 읽고 `AppleDraftCheck`가 원문에 있는 금액·날짜·시각만 받음, PCC1118A02). 하루 요약은 중계 그대로.
- iOS 18 기기는 `#if canImport(FoundationModels)`·`#if compiler(>=6.4)`·`@available`로 갈라 3순위로 간다(프레임워크 약한 연결).

### 1-3. 앱·패키지

| 자리 | 담는 것 |
|---|---|
| `Packages/TaptionAssistant` › `TaptionRules` | 규칙 모델·모양 검사·평가기, 공통 규칙 거르기 `SharedRuleFilter`. 서버와 같은 견본(`test/fixtures/rules.json`·`shared-rules.json`)으로 시험 |
| › `TaptionAssistantProtocol` | 명령·일·질문·앱 상태 값, 동작 등록부의 이름표·읽기 |
| › `TaptionAssistantKit` | 중계 전송·등록·PIN·연결 키·맡긴 일 큐·질문 저장소, `AppleModelRouter`·`AppleDraftCheck`, 주입 `AssistantEnvironment` |
| `Packages/TaptionLedgerCore` | 가계부 값 타입·정산 계산 |
| 앱 `TaptionPlan/` | 명령 읽기 본체·실행기(`UI/AssistantCommandRunner.swift`)·적용·되돌리기·화면, `UI/AssistantLiveSync.swift`·`UI/AssistantRealtime.swift`, `UI/AppleModelEnvironment.swift`, `Core/AssistantRuleStore.swift`·`Core/SharedRuleStore.swift`, 받아쓰기 `UI/MapHomeScreenRecording.swift`(`MapHomeDictation`)·`Core/VoiceMemoServices.swift`(Cohere) |

- 방향: 앱 → Kit → Protocol → Rules. 패키지는 `AppModel`·`MapHomeView`·`LedgerBook`을 모른다(ADR-005, `scripts/check-app-engine-import-boundary.sh`, l10n `PACKAGE_TARGETS`).
- 아직 없는 것: 화면 타깃 `TaptionAssistantUI`, 호스트 프로토콜(`Assistant*Host`), 좁은 `AssistantCommandHost`(4-1 P4).

### 1-4. 서버 모듈 (`server/trip-relay/src`)

| 묶음 | 파일 |
|---|---|
| 경로·인증·저장 | `index.js`(경로표 `ROUTES`·범위), `worker.js`(진입점), `keys.js`, `oauth.js`, `crypto.js`(사용자 DEK v2), `d1kv.js`, `state.js`(DO `UserState`), `store.js` |
| 외부 AI | `mcp.js`, `openapi.js`, `actions.js`(동작 등록부: 검증·MCP 도구·OpenAPI·`list_actions`, `since`=필요 빌드), `validate.js`(옛 동작 50여 개), `rules.js`, `shared.js`, `apns.js`, `realtime.js`, `setup.js` |
| 서버 AI | `ai-gateway.js`(`/ai/command`), `assist.js`(`/ai/converse`), `ai-gate.js`, `ai-core.js`(한도·레버·예산), `ai-models.js`·`ai-providers/`·`bedrock.js`, `ai-pricing.js`, `ai-fallback.js`, `ai-learning.js`, `ai-ping.js`, `agent-core.js`·`agent-session.js` |
| 비용·사용량 | `ai-usage.js`, `credits.js`, `api-usage.js`, `api-limits.js`(한도 숫자 정본), `cleanup.js`(정리 cron UTC 18:17) |
| 검색 | `voyage.js`, `search-store.js`(Atlas M0), `algolia.js` |

### 1-5. 규칙 저장소 규격 (다른 규격 문서에 아직 없음, `ACTIVITY_RELAY_API.md`로 옮길 것)

- 형식 `{format:"bokki-rules", version, engine:1, rules:[{id,type,appliesTo,enabled,match,result,source{by,keyId,taskId},note,createdAt,updatedAt}]}`. 버전은 서버가 바뀔 때마다 1씩 올린다.
- 경로: `GET /rules?since=v`(같으면 304), `POST /rules`(AI, 한 번에 20개), `POST /rules/ops`(앱의 사용자 편집, `baseVersion`), `DELETE /rules`, `POST /rules/ack{version,engine,skipped}`. MCP `get_rules`·`put_rules`·`delete_rule`·`set_rule_enabled`, `add_payment_rule`은 별칭.
- 종류 11개(정본 `src/rules.js` `RULE_TYPES`)와 앱에서 평가하는 곳: `payment_text`(결제 문자 읽기), `skip_word`·`text_ignore`·`internal_transfer`(넣지 않음·내부 이체), `own_account`·`source_switch`(내 계좌·앱별 지출/수입), `merchant_category`(분류 짐작 앞, 맞으면 AI 다듬기 일 생략), `receipt_hint`(영수증 판정), `calendar_title`(일정 제목 → 상세 분류), `place_pair_mode`(이동 교정 조회, 사용자 교정이 우선), `ride_line`(승하차 정류소 → 노선).
- 검사: `contains` 낱말 2~40자·10개(다른 칸은 종류별 길이), 숫자만은 안 됨·숫자 9자리 연속 금지, 정규식 300자·묶음 12개·되돌아보기·역참조·겹친 반복 금지. 앱은 견본 일치와 시간 제한 시험. 상한 500개·규칙당 1.5KB, 본문은 봉인, 좌표는 받지 않는다. 서버·앱이 같은 견본 `test/fixtures/rules.json`으로 시험.
- AI 안내(`mcp.js` 도구 설명): 같은 판단이 되풀이될 때만, 가장 좁은 조건으로, 먼저 `get_rules`로 중복 확인. 일의 `context.ruleHint`가 맞는 종류를 알려 준다. 규칙이 만든 가계부 기록에는 `ruleID`.

## 2. 지켜야 할 결정

| 날짜 | 결정 | 이유 |
|---|---|---|
| 2026-11-14 | AI가 만든 규칙은 바로 적용하고 되돌릴 수 있게(되돌리기 = 끄기, 삭제는 따로) | 대표 객관식 |
| 2026-11-14 | AI 동작은 위험한 것도 바로 실행하고 항목별 스위치로 끈다. 한 번에 20건 넘는 변경은 확인(`AssistantBatchPolicy`) | 대표 객관식 |
| 2026-11-14 | AI 동작으로 넣지 않는 것: 앱 잠금 켜기·끄기, PIN 바꾸기, 전부 지우기, iOS 권한 켜기. 백업 복원은 화면 열기까지 | 잘못되면 본인이 못 들어가거나 되돌릴 수 없음, 권한 켜기는 iOS 창이 필요 |
| 2026-11-14 | AI 기능은 패키지로 옮긴다(ADR-005). 옮기기만 하는 커밋과 동작을 바꾸는 커밋을 섞지 않는다 | 결합 줄이기, 회귀 위험 |
| 2026-11-14 | 서버는 옛 경로를 지우지 않고 덧붙이기만(P13 전까지). `/tasks`·`/command*`·`/app`·`/answers`·`/polish`·`/activity` 모양 유지 | 현장의 옛 빌드 |
| 2026-11-14 | 푸시에는 내용 없이 종류만. 정확성은 푸시에 기대지 않고 폴링을 예비로 둔다 | 도착 보장 없음, 개인정보 |
| 2026-11-16 | 규칙 우선순위: 기기에서 정한 값(앱별 스위치·건너뛰기 낱말·내 계좌) → 내가 정한 규칙 → 내 AI 규칙(새것부터) → 공통 규칙 → 코드에 박힌 표 | 사용자 선택이 늘 먼저 |
| 2026-11-16 | 공통 규칙 후보 올리기 동의는 AI 연결 화면 스위치(기본 꺼짐). 가게→분류도 올리되 서로 다른 기기 2대 이상만 검토 목록. 앱별 기본값은 기기에서 올리지 않고 대표가 직접 씀. 받기는 기본 켬 | 대표 객관식. 동네 가게 이름 노출 방지 |
| 2026-11-16 | 공통 규칙 서명 개인 키는 대표 맥에만. 앱은 서명 없는 묶음을 쓰지 않고, 판 번호는 오르기만 | 서버가 뚫려도 규칙을 바꾸지 못함 |
| 2026-11-16 | 「조각」 = 미정(`tentative`) 일정. 저장 형식은 바꾸지 않는다. 날짜 없는 조각은 대표 승인 뒤 | 저장·백업 호환 |
| 2026-11-18 | 좌표가 든 글은 PCC로 보내지 않는다. AI 공유 「끔」이어도 PCC는 쓴다. entitlement 승인 전에는 PCC를 꺼 둔다 | AGENTS.md 좌표 원칙, 승인 전 서명 깨짐 방지 |
| 2026-11-18 | `PRIVACY.md`의 PCC 한 줄은 스위치를 켜는 커밋에 함께 넣는다 | 방침과 동작을 같은 때 바꿈 |
| 2026-11-18 | 하루 요약은 기기 모델로 하지 않는다 | 기기 모델 문맥 4K로는 부족 |
| 2026-11-20 | 앱 전면 반영 기본 3초·통화 중 1초(1초는 30분 뒤 3초). 새 여행 계획은 자동으로 덮지 않고 「반영/나중에」 카드로 묻는다 | 대표 지시, 편집 중 덮어쓰기 방지 |
| 2026-11-22 | 서버 AI에는 위치를 장소 이름으로만. 좌표 칸은 옮기지 않고 글 속 좌표·카드번호·주민번호는 지운다 | 대표 결정 |
| 2026-11-24 | 서버 AI 월 정지선 $50(`spend_month_cap_usd`). 어느 개입 강도에서도 그대로 | 0원 원칙 |
| 2026-11-24 | 외부 AI 연결의 Pro 잠금(`byo_agent_requires_pro`)은 베타 동안 끄고 유료 출시 때 켠다 | 지금 연결한 사용자를 끊지 않음 |
| 2026-11-26 | 외부 AI 우선. `fallback_minutes`가 지난 일만 서버 AI에 동의한 Pro가 내장 AI로 받고, 성공한 것만 차감 | 대표 결정 |
| 2026-11-28 | 95%에서는 절약 모드만 켠다(정지는 $50 그대로) | 대표 결정 D1 |
| 2026-11-28 | 청구 조회 키는 이 맥에만 두고 서버에는 숫자 스냅샷만 올린다. Bedrock 호출 키에 청구 권한을 더하지 않는다 | 대표 결정 D2 |
| 2026-11-28 | Azure 자동 폴백은 단가를 넣기 전까지 끈다(`azure_fallback` false) | 대표 결정 D3. Azure 지출이 정지선에 안 잡힘 |
| 2026-11-28 | D1 추산과 공급자 실측은 따로 보이고 더하지 않는다. 판정은 둘 중 큰 값, 수동·낡은 실측은 차단을 푸는 데 쓰지 않는다. Cost Explorer(요청당 과금)는 쓰지 않는다 | 0원 원칙, 안전한 쪽 |
| 2026-12-08 | Bedrock 기본 모델은 바꾸지 않는다. 교체는 A/B를 재 본 뒤 대표가 정한다. 프롬프트 고정부 순서는 모델을 바꿔도 유지, 실패는 횟수를 깎지 않는다 | 크레딧 안에서 품질·속도 먼저 |
| 2026-12-08 | 받아쓰기는 실시간까지, Apple Speech와 Cohere Nano를 설정에서 고른다(기본 Apple). 소리·글은 기기를 떠나지 않고, 기기 안 인식을 못 쓰면 끈다. 로그·PostHog에는 길이 구간·시간·엔진 이름만 | 대표 결정 카드 |
| 2026-12-14 | 크레딧 금액·만료일은 코드에 적지 않고 D1 행(콘솔 입력)으로만 둔다 | 공개 저장소 |
| (유지) | 가맹점 이름 수집은 「다른 정보로 넓히지 않는다」(`AGENTS.md` 4절). 판단 못 한 것 신고(4-6)는 이 항을 고치는 대표 결정이 먼저 | 수집 범위는 대표 결정 |

## 3. 크레딧·사용량 감시 (CRD1128A01)

1단계(1-1~1-5)와 2-1이 끝났다. 1-1(CRD1128A02)은 그 뒤 서버 배포에 함께 실렸고, 1-2·1-3은 2026-12-14 배포(`0b99a691`, SRV1214A01, D1 0008 적용), 2-1은 같은 날 배포(`930e20be`, SRV1214A02), 1-4 콘솔 탭은 맥 도구라 배포가 없다. 운영 레버 값은 바꾸지 않았다(기본 `auto`).

### 3-1. 지금 레버 (`system_ai_config`, 운영자 토큰 `GET/PUT /ai/admin/config`)

| 키 | 기본 | 효과 |
|---|---|---|
| `server_ai_mode` | `auto` | 개입 강도. `auto` 95%에서 절약, `normal` 절약 없음, `saver` 늘 절약, `on_device` 서버 AI 바로 정지 |
| `guard_warn_ratio` · `guard_saver_ratio` | 0.8 · 0.95 | 주의(배지만)·절약 기준. 1.0이면 절약 사실상 끔 |
| `spend_day_cap_usd` | null | 하루(UTC) 지출 상한. 넘으면 그날 `503 budget_paused` |
| `spend_month_cap_usd` | 50 | 월(UTC) 정지선 |
| `credit_remaining_usd` · `credit_floor_usd` | null · 50 | 임계 = min(월 정지선, 남은 크레딧 − 바닥). 남은 크레딧이 null이라 지금은 꺼진 셈 |
| `azure_fallback` | false | Azure 자동 폴백 |
| `fallback_minutes` · `external_first` | 10 · true | 내장 AI가 맡기까지 기다림 |
| `auto_confidence` | 0.85 | 바로 반영 기준(호출량·비용은 줄이지 않음) |
| `pro_weekly` · `pro_lifetime` | 100 · 5,200 | 사용자 주/평생 한도. 절약 모드에서도 그대로 |
| `byo_agent_requires_pro` | 코드 true, 운영 D1 false | 외부 AI 연결 Pro 잠금(2절) |

- 판정 `budgetState`: normal → warn(80%) → saver(95%) → paused(월 임계·하루 상한·`on_device`). 절약은 저장하지 않는 계산값이라 달이 바뀌면 풀린다. D1을 못 읽으면 AI는 막는 쪽, 경고 기록 실패는 요청을 막지 않는다.
- 절약 동작: 명령은 장소 도구 왕복 0·답 800토큰(보통 1,500), 대화 800 이하, 맡긴 일 대신 처리는 모델을 부르지 않고 일을 남긴다(`blocked:"budget_saver"`).
- 배포로만 바꾸는 상한(env, 기본 숫자는 `src/api-limits.js`): 서버 AI 하루 `/ai/command`+대신 처리 500(`AI_COMMAND_GLOBAL_DAILY`)·`/ai/converse` 300(`AI_GLOBAL_DAILY_CALLS`), Voyage 하루 1,000,000토큰·모델마다 누적 150,000,000(80% 경고는 우리 상한 기준), Google Places 30(카운터 저장 실패면 부르지 않음), TourAPI 1,000, 카카오 10,000, Algolia 검색 5,000, D1 쓰기 80,000. 하루 카운터는 UTC 자정 리셋이고 오늘 값만 둔다.
- 보는 곳: `GET /ai/admin/usage`(spend 줄), `GET /admin/credits-status`(카드·만료 타임라인·경고, 우선순위 blocked > expiring(D-30, KST) > saver > warn > ok, 모르면 unknown·null), `GET /admin/api-usage`, 맥 콘솔 「크레딧·사용량」 탭(카드·타임라인·수동 입력·경고 확인). 기록은 `credit_grants`와 `ai_usage_daily`(날·공급자·모델·길)·`credit_snapshots`·`credit_alerts`(뒤의 셋은 800일 보관, `cleanup.js`). 관문 지출 정본은 `spend_month`.

### 3-2. 콘솔에 넣을 크레딧 행 (대표 몫. 금액·만료는 2026-11-28 대표 제시값, 콘솔에서 대조 안 함)

| id | 크레딧·한도 | 만료 | 콘솔에서 확인할 것 |
|---|---|---|---|
| `aws_activate` | $1,000 | 2028-11-30 | 만료일, Bedrock 적용 여부, 0원 과금 잠금 |
| `aws_free_tier` | $100 | 2027-11-16 | 위와 같음. 월 평균 약 $8.6 넘게 써야 만료 전에 소진 |
| `atlas` | $500 | 2027-11-20 | M0(무료)라 지금은 줄지 않음. Voyage에 적용되는지 |
| `voyage:<모델>` | 모델마다 200M 토큰 | 없음(미확인) | 결제수단 등록 상태라 넘으면 과금 |
| `algolia` | $10,000(Grow 전용, 연장 불가) | 2027-11-16 | 지금 플랜. Grow면 만료 전 Free로 돌아가야 함 |
| `posthog` | $50,000 | 미확인 | 제품별 $0 결제 한도 |
| `deepgram`·`assemblyai`·`elevenlabs`·`azure` | $200·$50·월 글자 수·$200 | 미확인 | 연동 코드 없음(Azure는 어댑터만), 만료일 |
| `google_places`·`tour`·`kakao`·`cloudflare_writes` | 일 30·1,000·10,000·80,000 | — | `hard_cap` 줄은 `api-limits.js`에서 만든다(숫자 중복 금지) |

### 3-3. 2단계 진행 (코드 완료: CRD1215A01)

| # | 일 | 검증 | 상태 |
|---|---|---|---|
| 2-1 나머지 | 콘솔 「개입 강도」 칸: `server_ai_mode`·임계·일 상한·Azure 폴백(저장 전 확인 창, 바뀌는 값 미리보기). `auto_confidence`는 「바로 반영 기준」으로 따로 | 콘솔 시험, 토큰 비노출 | 코드 완료(CRD1215A01) |
| 2-2 | 스냅샷 cron `55 23 * * *`(정리 cron과 `controller.cron`으로 가름, `wrangler.local.toml`에도), 그날 DO 카운터를 `credit_snapshots(source='server')`로, Google·카카오·TourAPI 리셋 시간대(G4: 구글은 태평양 시각 자정) | 두 cron 분기, 같은 경고 한 번, 화면에 「23:55 UTC 기준」 | 코드 완료(CRD1215A01 · 배포 대표 몫) |
| 2-3 | 맥 동기화 `tools/admin-console/credits-sync.mjs` + `providers/*.mjs`(launchd 하루 1회 + 「지금 동기화」, 하나가 실패해도 나머지 진행). 숫자만 `POST /admin/credits/snapshots`, 48시간 넘으면 「낡음」 | 가짜 fetch 시험, 응답에 계정·키 없음 | 코드 완료(CRD1215A01 · 키·launchd 대표 몫) |
| 2-4 | `credit_remaining_usd`를 AWS 실측에서 제안(사람이 저장), 만료 전 소진 예상·남아 사라질 금액, 맥 알림(D-30·80%) | 낡은 값이 차단을 풀지 않음 | 코드 완료(CRD1215A01) |

범위 밖: 휴대폰·외부 대시보드, 대표 기기 푸시, 음성 AI 연동 자체(연동하면 같은 관문 필수), 외부 콘솔 설정 변경.

2-3 공급자 조회(2026-11-28 문서 확인, 대부분 검색 요약이라 어댑터 만들 때 원문 응답을 다시 본다). 순서는 AWS → ElevenLabs → Deepgram → PostHog → Atlas → Algolia.
- AWS: Billing `GetCredits`(크레딧별 남은 금액·만료), Free Tier `GetAccountPlanState`. 읽기 전용 IAM, 액션 이름·요금·Activate 포함 여부는 첫 호출로 확인. Bedrock 호출·토큰은 CloudWatch `AWS/Bedrock`으로 대조만.
- ElevenLabs `GET /v1/user/subscription`(글자 수·한도·리셋), Deepgram 프로젝트 잔액, PostHog `GET /api/billing/usage/`(`billing:read` 개인 키), Atlas Admin API 미결 청구서(잔액은 수동), Algolia Usage API(문서상 Premium/Enterprise — Grow에서 한 번 시험). Voyage는 사용량 API가 없어 D1 `voyage_usage`가 정본. AssemblyAI·Azure·카카오·TourAPI·Google은 수동 또는 서버 카운터.
- 근거: [GetCredits](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_billing_GetCredits.html) · [GetAccountPlanState](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_freetier_GetAccountPlanState.html) · [Bedrock 지표](https://docs.aws.amazon.com/bedrock/latest/userguide/monitoring.html) · [Atlas 미결 청구서](https://www.mongodb.com/docs/api/doc/atlas-admin-api-v2/operation/operation-listorginvoicepending) · [Algolia Usage API](https://www.algolia.com/doc/rest-api/usage) · [PostHog Billing API](https://posthog.com/docs/api/billing) · [Deepgram 잔액](https://developers.deepgram.com/reference/manage/v-1/projects/balances/list) · [ElevenLabs 구독](https://elevenlabs.io/docs/api-reference/user/subscription/get) · [Google 할당량 리셋](https://developers.google.com/maps/documentation/places-aggregate/usage-and-billing)

## 4. 기능별 상태

### 4-1. 외부 AI 연결 (AIX1114A01)
- 된 것: P1 서버 동작 등록부, P2 맡긴 일 DO 이전·연결 고리(AIR1114A01 동시 완료 덮어쓰기 해결), P3 규칙 저장소(서버·`TaptionRules`·앱 1차 적용 자리·「AI 규칙」 화면), P5 앱 파이프라인, P7~P12 동작 묶음 1~6(ACT1114A07·ACT1114A09·RMN1114A22·APV1114A16), 실시간 반영(RTA1120A01 폴링, RTA1120A02 소켓 2026-11-21 배포), P0 가드 대부분(ADR-005·경계 검사·`PACKAGE_TARGETS`), P4 1~2단계와 3단계 형(PKG1114A10·PKG1114A19·RMN1114A25).
- 남은 것 — P4 3단계(명령 읽기 본체): 옛 동작 49개의 읽기(`AssistantCommandParser.action`·`editAction`·`dataAction`·`appAction`)가 읽는 도중 앱 상태를 본다 — 분류 짐작(`LedgerCategory.guess`+`AssistantRuleSnapshot`), 상세 분류 표(`RecordClassificationCatalog`), `setSetting`의 값 꼴 다섯, `requestApproval` 카드 문구, `addPaymentRule` 견본 검사, `setBubble` 글 검사, 예산·달 열쇠, 내 계좌 이름. 갈 길은 대표가 고른다.
  - (가) 옛 동작을 등록부 동작으로 하나씩 바꾼다. 서버 `validate.js`의 옛 동작을 `actions.js`로 옮기는 P1 「선택」과 같은 일이고, 바꾼 것은 읽기가 패키지로 들어온다.
  - (나) 읽기 환경(분류 짐작·상세 분류 id·설정 값 꼴·승인 질문·결제 규칙 검사)을 값으로 주입하고 본체를 그대로 옮긴다. 서버 명령을 받는 가장 민감한 길이라 한 번에 하면 회귀 위험이 크다.
- 남은 것 — P4 4·5단계: 좁은 `AssistantCommandHost`(6~8개 메서드) 위에 저널·실행기·기록 입출력(읽기가 앱에 남아도 호스트에 「명령 읽기」 한 메서드로 둘 수 있음). 실행기가 앱에 기대는 것은 명령 읽기, `AppModel.applyAssistantCommands`, `AssistantLogEntry`, 하루 기록 올리기, 20개 확인 규칙의 일정 수. 5단계는 적용·되돌리기를 묶음별 호스트로, 마지막에 `TaptionAssistantUI`. 멈춘 이유: 「AI가 한 일」의 동작 종류가 앱 동작 목록으로 복원돼 등록 순서를 바꾸면 저장 기록이 사라질 수 있고, 적용까지 옮기면 호스트 메서드가 40개를 넘는다.
- 남은 것 — 그 밖: P0 패키지에서 번역 조회가 되는지 시험(문구가 든 코드를 옮기기 전에), P3 규칙 종류별(`own_account`·`source_switch` 등) 기기 확인, P6 푸시(5절), P13 옛 KV 일 코드·옛 별칭(`add_payment_rule` 등)·옛 키 제거(옛 빌드가 쓰는 동안은 안 함).
- 시험·배포 기준: P4는 서버 배포 없음, 옮긴 시험은 `swift test`, 나머지 xcodebuild, 구조 지표 증가 없음, 대표 기기에서 연결·명령·되돌리기·PIN. 단계마다 TestFlight 빌드 하나 이하, 요청 ID를 `test.md`에 먼저 적는다.
- P6 때 먼저 볼 가정: Worker에서 APNs(HTTP/2) 호출, 알림 덮어쓰기 식별자. 강제 종료·저전력에서는 iOS가 조용한 푸시를 안 줄 수 있다.

### 4-2. Apple 모델 (PCC1118A01)
- 된 것: 라우터와 메모 다듬기, 지출·일정 초안의 기기 모델 연결(PCC1118A02, 2026-11-29). PCC 호출 코드는 남아 있고 탐침 시험(`TAPTION_PCC_PROBE=1`)은 요청할 때만 돈다.
- 남은 것(entitlement 승인 뒤, 한 커밋 묶음):
  0. `AppleModelEnvironment.isPrivateCloudComputeEnabled`를 `true`로(아래 2·4와 같은 커밋).
  1. Apple Developer 포털에서 App ID에 승인된 PCC 기능을 켜고 개발·배포 프로필을 다시 만든다.
  2. 승인 화면의 entitlement 키를 `TaptionPlan/TaptionPlan.entitlements`·`TaptionPlanDebug.entitlements`에만 넣는다(위젯·Watch 아님). SDK에 키 이름이 없으니 추측하지 않는다.
  3. 지원 기기에서 `availability`·`quotaUsage`·실제 다듬기 확인(아이폰 11은 대상 아님), `test.md`에 기록.
  4. `PRIVACY.md` 한 줄 초안: 「메모 다듬기 등 일부 글 정리는 Apple Intelligence의 Private Cloud Compute(Apple 서버)에서 처리될 수 있습니다. 이때 보내는 것은 그 글뿐이며 위치 좌표는 보내지 않습니다. Apple은 처리 뒤 이 글을 보관하지 않는다고 밝히고 있습니다.」
  5. `scripts/testflight/release.sh --preflight`로 서명을 먼저 본다.
  6. 그 뒤 `AppleDraftExtractor.route`를 PCC 세션에도 넓히고, 하루 요약을 PCC로 잇는다.
- 실기기(승인과 무관): 기기 모델 다듬기·좌표 든 메모·긴 메모(`test.md` 실기기 목록 PCC1118A01 ①~④). ③의 「1,000자 저장 실패」는 SML1214A01에서 1,500자로 바뀌었다.

### 4-3. 받아쓰기 (CTR1208A02)
- 된 것: Apple Speech 기기 안 실시간 받아쓰기(`MapHomeDictation`, 기기 안 인식만, 고유명사 힌트, 자리 셋: AI 대화 입력줄·가운데 미니 채팅·메모 입력). 둘째 엔진 Cohere Nano(FluidAudio 0.18.6, 설정 `dictation.engine.v1`, 모델은 「AI 연결 › 음성 받아쓰기」에서 약 505MB 받기·여유 1.2GB 확인·백업 제외·지우기, 1.2초마다 그 구간을 다시 돌려 중간 글자, 28초에 확정). 모델이 없거나 모르는 언어면 Apple로. 12개 언어 문구, `PRIVACY.md` 한 줄.
- 남은 것: 실기기 — 모델 받기 → Cohere로 받아쓰기 → 지우면 Apple로 돌아옴, 한국어 품질·첫 준비 시간·발열, 구간 경계에서 낱말이 끊기는지, Release 용량(시뮬레이터 Debug +약 44MB). 측정: 실제 발화 20건(가계부·일정 말투)으로 오류율과 첫 글자까지 시간, 통과 기준은 대표가 정한다.
- 설계만: 음성 메모 파일 → 글(비실시간). 같은 엔진 경계 위에 얹는다.

### 4-4. 조각 맞추기 (AIT1116A01)
- 된 것(1차): 여행 계획 시트의 「조각」 서랍(`TravelPuzzleDrawer.swift`)과 순수 계산(`TravelPuzzle.swift`: 미정 모으기·시간 겹침·새 조각), 「끼우기」(미정 → 계획)·되돌리기, 새 조각이 오면 「딸깍」 효과(동작 줄이기면 없음), 레퍼런스 프롬프트 한 줄, `add_trip_item`의 `status` 칸(서버 배포됨). 튜토리얼에서 AI 연결을 첫 소개 바로 다음으로.
- 남은 것: 시뮬레이터 사진·승차 후보 시험 재실행 확인.
- 2차(대표 결정): 빈 자리 채우기 — 일정 사이 45분 이상 빈 칸을 누르면 「이 자리를 채울 후보」 일(앞뒤 일정·시간·예산 요약, 좌표 없이 이름만)을 올리고 AI가 미정 후보 2~3개로 답한다. 하나를 고르면 끼우고 나머지는 지운다. 처음은 일 종류 `other` + 본문의 `slot`, 정식 종류 `trip_gap`은 서버 배포. 위험: AI 답이 분 단위로 늦고(푸시가 없으면 더), AI 연결이 있어야 의미가 있다.
- 설계만(대표 승인 뒤): 날짜 없는 조각(여행 기록에 조각 보관함 칸 + `add_trip_item`의 `date` 필수 규칙 변경, 스키마·백업 호환 입증), 대안 묶음(`alternativeOf`), `send_trip_plan`의 merge·`baseRevision`.

### 4-5. 공통 규칙 (SRL1116A01)
- 된 것: 서버 `src/shared.js`(코드는 운영에 있음), 대표 맥 스크립트 `scripts/shared-rules/admin.mjs`(`keygen`·`candidates [--min N]`·`draft`·`status`·`publish`·`withdraw`), 앱 `SharedRuleStore`·`SharedRuleFilter`, 「AI 규칙 › 공통 규칙」 화면(전체·규칙별 끄기), `PRIVACY.md` 문단·`TERMS.md` 초안, 12개 언어.
- 지금 동작: 묶음 `{format:"bokki-shared-rules", version, engine:1, issuedAt, rules}`를 글 그대로 `payload`, Ed25519 `signature`. 종류는 `payment_text`·`text_ignore`·`receipt_hint`·`merchant_category`·`source_switch`만(사람마다 다른 종류는 서버·앱이 거절). 100KB·400개. 앱은 켜질 때·하루 한 번·화면을 열 때 `GET /shared/rules?since=`(304), 기기 정보 없음. 후보는 기기에서 거른 뒤(숫자 4자리 이상·가린 글자·`@`·「이름님」 제외) 한 번에 20개·하루 40개. 서버는 지문별 하나와 기기 수·날짜만(누가 올렸는지 안 적음), 90일 지나면 지움, 2,000개 한도. 거두기는 그 규칙을 뺀 새 판, `publish`는 초안의 기준 판이 서버 판과 다르면 거절.
- 남은 것(대표 지시 뒤, 서버 먼저 앱 나중): ① `node scripts/shared-rules/admin.mjs keygen` ② `wrangler secret put SHARED_RULES_PUBLIC_KEY`·`SHARED_RULES_ADMIN_TOKEN`(32자 이상, 토큰은 대표 맥에도) ③ 서버 배포(새 DO 클래스·migration 없음) ④ `TaptionPlan/AppSecrets.local.xcconfig`에 공개 키 → 앱 빌드·TestFlight ⑤ 후보가 모이면 `candidates` → `draft`(결제 정규식은 대표가 지어낸 견본 글) → `publish`. 그 뒤 실기기 확인. `TERMS.md` 법적 확정은 대표 몫.

### 4-6. 판단 못 한 것 신고 (RPT1121A01) — 설계만, 구현 없음
- 목표: 규칙·알고리즘·AI가 판단 못 한 경우를 동의한 범위에서 모아, 맥에서 몰린 것부터 규칙으로 등록하고 앱 업데이트 없이 되돌려 준다.
- 앱: 단일 입구 `UnresolvedReporter.report(kind:key:reason:)`. 데이터 보호 화면에 스위치 하나와 종류별 하위 스위치(모두 기본 꺼짐), 「보낼 목록 보기」·「보낸 것 지우기」, 로컬 대기열(보낸 키 다시 안 셈, 6시간 간격, 100건·64KB 묶음, 실패는 지수 간격 재시도).
- 종류와 보내는 것: `merchant_icon`(정규화한 가게 이름), `payment_notice`(번들 ID·형식 지문·이유 코드), `sms_format`(채널 종류·지문·추정 분야), `activity_class`(기존 오분류 특징값), `activity_detail`(대분류·상세 후보·시간 구간), `route_undefined`(이유 코드 `gap`·`low_accuracy`·`unknown_mode`·`no_transit_match`, 거리·속도·길이 구간), `bubble_schedule`(종류·이유·규칙 버전), `calendar_title`(제목 지문). 원문·좌표·정확한 시각·금액·계정·전화·예약번호는 어느 종류로도 보내지 않는다.
- 형식 지문: 숫자·날짜·시각·금액·URL을 기호로, 상용구 사전 밖 낱말은 `W`. 골격이 20자 미만이거나 `W`가 50%를 넘으면 보내지 않고, `SHA-256(골격)` 앞 16자만 보낸다(골격도 안 보냄). FLT1120A01 E·F의 「스켈레톤」과 구현을 같이 쓴다.
- 서버: `POST`·`DELETE /reports/unresolved`(주인 키), `GET /reports/admin`(운영자 토큰). 새 D1 마이그레이션(다음 빈 번호 0009)에 집계 행만(`unresolved_reports`·`report_triage`, 기존 `unknown_merchants`를 `merchant_icon`으로 이관 — 되돌릴 수 없음). kind별 검사기는 항목 단위로 버린다. 하루 종류별 300 고유 키, 1년 보관, 같은 모양 N명(기본 2) 미만은 합계만 보인다. 서버 로그에 본문 없음.
- 맥 콘솔 「현황」 탭 확장: 종류별 표·7일 추세·이유 분포·triage(수락·무시·이미 등록, 서버 `report_triage`에 저장)·상위 N개 내보내기.
- 루프 닫기: 수락한 키를 서명한 규칙 묶음으로 낸다(묶음에는 데이터만, 앱이 아는 코드 집합 안에서만 유효). 공통 규칙(4-5)의 서명 묶음 `/shared/rules`가 이미 있으니 새 `/rules/bundle`을 만들기보다 그 길을 넓힐 수 있는지 먼저 본다(이번 정리에서 덧붙인 검토 제안).
- 단계: A 틀(앱 입구·동의·서버·D1·기존 가맹점·오분류 연결, 옛 길 유지, 배포) → D 대시보드(로컬) → B 문자·알림 지문(골격 2차 확인은 별도 승인) → C 활동·경로 이유 코드 → E 루프 닫기(서명 키). A·D만으로 「몰리는 것을 맥에서 보기」는 된다. 종류가 늘 때마다 `PRIVACY.md`·`PrivacyInfo.xcprivacy`·App Store 개인정보 답변을 같이 고친다.

### 4-7. Bedrock A/B (BRK1208A01)
- 된 것: `/ai/command` 프롬프트 고정부(역할·규칙·출력 형식·동작 목록)를 앞에, 요청마다 바뀌는 문맥과 `Server facts`를 뒤에(Nova 암묵 캐시). 도구 호출 강제(`toolChoice: any`)와 못 읽은 답 한 번만 재시도(`502 ai_no_reply` + `reason`·`retried`). 서버 계산 값 `computedFacts`(건수·합계·기록 유무, 숫자와 참·거짓만). 하네스 `server/trip-relay/scripts/ab-bedrock.mjs`(가짜 문맥 20문항 × 4모델 × 3회, `--dry-run`, 결과 `ab-result.md`·`.csv`, 정확성·한국어 점수는 사람이 채움, 단가표에 없는 모델 지출은 「미확인」). 프롬프트·응답·사용자 기록은 로그에 남기지 않는다.
- 남은 것: 실제 호출 240회(대표 AWS 계정, 대표 확인 뒤), 실제 응답 3개 전후 비교, `MODELS.seoul`의 모델 ID·지역 확인(지금 `unverified`), Claude 과금 경로(Marketplace 3P)·크레딧 적용(콘솔 `Billing › Credits › Applicable products`)·만료일 확인, `/ai/converse` 도구 강제(지금 `toolChoice: auto`, Nova 424가 늘 수 있어 실측 뒤).
- 모델을 바꿀 때 고칠 곳(대표 결정 뒤): Worker 변수 `AWS_BEDROCK_MODEL_ID`(없으면 `bedrock.js` 기본 Nova Lite)·`AWS_REGION`, 단가 `ai-pricing.js` `AI_PRICING`(없으면 월 예산에서 「확인 불가」로만 셈), Nova 전용 설정 `ai-providers/bedrock.js` `isNovaModel`(temperature 0·topK 1), 프롬프트 `ai-gateway.js` `commandPrompt`·`AGENT_GUIDE`.

### 4-8. 개인 기록 검색 (AIS1217A01, 운영 검증 전)

- 기본 AI의 방문일 질문과 일 지출 하한은 기기에서 직접 계산한다. 경로 지역 정보가 없는 날은 전체 기간의 SQLite에서 분당 첫 좌표를 기기 안에서 대조한다. 선택일 전후 이틀은 누락된 날짜의 상세 경로도 살핀다. 짧은 통과나 GPS 공백은 놓칠 수 있다. 새 확정 요약의 `routeRegionsV1`은 지역 이름만 저장하며 이전 요약은 경로에서 계산한다.
- “그때 커피 어디서 샀지?”, “그때 메모 보여줘”는 채팅 화면에 남은 방문일 중 선택일이 속한 연속 구간 또는 가장 최근 구간을 쓴다. “그때”는 같은 날 다른 지역의 지출도 포함할 수 있다. “거기서”는 해당 장소 체류 시작 이상·종료 미만 결제만 집계한다. 실제 결제 지점을 보증하지 않는다. 마지막 답의 방문 구간은 대화와 함께 복원하고 삭제한다. “그 전에는?”은 이전 구간으로 이동하며 “두 번째 갔을 때”는 오래된 순서다. 사진·재생 요청은 구간 내 선택일이나 단일 방문일을 연다. 연결 AI를 직접 고르면 선택일과 함께 기존 위임 경로를 따른다.
- 의미 검색은 클라우드·서버 AI 검색·의미 색인 동의가 모두 있고 Pro 또는 베타일 때 “의미 검색 …”으로 실행한다. 최근 2,400건과 과거 문서 ID 해시 순 표본 최대 600건의 날짜·종류·제목 단위 후보를 기기에서 대조한다. 미완료 묶음은 같은 소유자가 미니채팅을 다시 열면 서버 목록을 대조해 재개한다. 정확한 단어는 기기의 전체 후보에서 찾는다. 기존 설정만으로 벡터를 올리지 않는다. 서버는 주인 키만 허용한다. `/search/catalog`에서 누락·삭제 대상을 확인하고 `/search/batch`에서 최대 32건씩 Voyage 문서 임베딩과 Atlas 저장을 한다. 첫 묶음 이후 채팅을 열어 둔 동안 6초 이상 간격으로 이어간다. 완료 후 변경이 없는 검색 결과의 문서 ID는 같은 소유자·질문·후보 목록에 한해 메모리에서 60초간 재사용한다. `/search/embed`와 `/search/query` 결과는 기기의 현재 후보와 교집합을 취한다. 실패 시 기기 단어 검색으로 돌아간다. `/search/erase`는 구독 만료 뒤에도 주인만 요청할 수 있다.
- 공개 장소 검색은 개인 질문을 제외한다. 같은 이름이 기기 방문 결과에 있으면 해당 날짜를 표시한다. 동명 점포를 같은 지점이라고 단정하지 않는다.
- 운영 확인 순서. 중계 변경 배포 후 Atlas 소유자 필터와 1,024차원 인덱스, Voyage 사용량을 확인한다. 합성 계정으로 최초·재검색, 수정·삭제, 동의 철회와 실패 재시도를 검증한다. 외부 AI의 `search_records`는 공유된 하루 기록만 읽는다. 계약은 ACTIVITY_RELAY_API.md에 있다.

### 4-9. 외부 연결과 기록 화면 (BYO1217A01)

기기 SQLite가 원본이다. 앱이 닫혀 있으면 연결한 AI는 공유한 날짜의 요약만 검색한다. 피클·키링 등 REST 클라이언트는 `POST /activity/search`와 `POST /command`, 원격 MCP 클라이언트는 `search_records`와 `open_screen`, OpenAPI 클라이언트는 `searchRecords`와 명령 스키마를 사용한다. 연결별 읽기·쓰기, 폐기와 화면 열기 스위치는 기존 경로를 따른다. 사용량은 연결별 조회 횟수와 마지막 시각이며 요청 내용은 남기지 않는다. 명령 수신과 실제 공유 성공은 별개다.

1. 배포 후 합성 계정으로 도구 목록과 스키마에서 새 필드를 확인한다. 각 제품에서 실제 연결이 성립해야 해당 제품 검증으로 기록한다.
2. 날짜가 하루만 공유된 이틀을 조회한다. covered와 missing을 대조하고 읽기 연결로 화면 제어가 차단되는지 확인한다. 쓰기 연결에서 지도·사진·지출·재생·편집기를 하나씩 요청한다. 다른 요청이 앞 요청을 대체할 수 있다.
3. 공유되지 않은 하루에 refresh를 요청한다. 거절 후 missing 유지, 승인 후 재검색에서 해당 날짜 포함을 대조한다. 공유를 껐거나 기기가 잠긴 상태, 이력이 불완전한 상태에서 추가 업로드가 없어야 한다.
4. 연결 관리에서 검색 횟수와 최근 시각을 확인한다. 연결 해제 후 같은 키로 검색이 거절돼야 한다. 사진·영상 파일은 기기에만 남는다.

## 5. 남은 일

우선순위 차례. 막힌 이유 표기는 `test.md`와 같다: 코드(지금 할 수 있음) · 대표 결정 · 대표 몫(키·비밀값·배포·계정) · 실기기 · 승인(Apple) · 자료 대기.

- CRD1128A01 · 콘솔에서 크레딧 행(금액·만료·0원 잠금 확인한 날) 입력, `credit_remaining_usd` 값 정하기(3-2), `wrangler.local.toml`에 스냅샷 cron(`55 23 * * *`) 반영·서버 배포, 맥에 읽기 전용 과금 키 입력·launchd 등록(코드는 CRD1215A01 완료) · 대표 몫
- PSH1114A06·PSH1114A12 · 푸시: App ID에 Push Notifications, APNs 키와 비밀값 `APNS_KEY_P8`·`APNS_KEY_ID`·`APNS_TEAM_ID` → 권한 항목 `aps-environment`(배포 production·Debug development) 되살리기 → 잠긴 폰에 질문 알림·조용한 푸시 30초 안 반영 · 대표 몫, 그 뒤 코드·실기기
- BRK1208A01 · A/B 실제 호출 240회·전후 비교·서울 모델 ID·크레딧 적용과 만료 확인, 그 뒤 `/ai/converse` 도구 강제 여부 · 대표 몫(AWS 비용)
- SRL1116A01 · 공통 규칙 서명 키·비밀값·배포·앱 공개 키·TestFlight, 후보가 모이면 첫 `publish`(4-5) · 대표 몫
- AIX1114A01·RMN1114A25·PKG1114A19 · P4 3단계 읽기 본체의 길 (가)/(나) 고르기, 그 뒤 4·5단계 · 대표 결정
- AIX1114A01 · P0 패키지에서 번역 조회 시험 · 코드
- PCC1118A01 · entitlement 승인 뒤 4-2의 0~6 · 승인
- PCC1118A01 · 기기 모델 다듬기·초안 실기기 확인(①~④) · 실기기
- CTR1208A02 · Cohere 모델 받기·한국어 품질·속도·발열·Release 용량, 발화 20건 측정(통과 기준은 대표) · 실기기
- RTA1120A01·RTA1120A02 · 반영 초(소켓·3초·1초)·배터리·데이터·백그라운드 요청 0건, DO 대시보드 요금 숫자 · 실기기
- AIT1116A01 · 시뮬레이터 사진·승차 후보 시험 재실행 확인 · 코드
- AIT1116A01 · 2차 빈 자리 채우기(`trip_gap`) 할지, 날짜 없는 조각 승인 · 대표 결정
- RPT1121A01 · 대표 결정 6개: ① `AGENTS.md` 4절 수집 범위 확장 승인 ② 문자·알림은 지문만으로 충분한지, 골격 2차 확인까지 열지 ③ 종류별 스위치 기본값(꺼짐 권장) ④ k-익명 N(권장 2, 베타가 혼자면 1) ⑤ A 단계 마이그레이션(되돌릴 수 없음) 배포 시점 ⑥ E 단계 서명 키(공통 규칙 키를 같이 쓸지 포함) · 대표 결정
- ACT1114A09·RMN1114A22·AIX1114A01 · 규칙 종류별 기기 확인과 AI 연결 실기기 왕복(`test.md` 「AI 연결 실기기 왕복이 남은 요청」 줄). 서버의 값 목록(하루 카드 항목·알림 종류)은 앱 것을 옮겨 적어 앱 값이 늘면 따로 고쳐야 함 · 실기기
- AIX1114A01 · P13 옛 KV 일 코드·옛 별칭·옛 키 제거 · 자료 대기(옛 빌드가 현장에서 사라질 때)

관련 열린 요청(설계는 다른 문서):
- AGT1208A01 · 세션 실행층을 스테이징 실제 모델로 확인(한 요청에 조회 → 검색 → 초안 3개), 앱이 `sessionId`를 실어 보내기. 서버 배포는 2026-12-08에 끝남 · 대표 몫(자격 증명), 코드
- AIG1122A01·AIG1126A01 · 서버 AI 2단 구조 실기기(미니 채팅·말하기·길게 누르기) · 실기기

ID 없음:
- 규격 문서 3개(`ACTIVITY_RELAY_API.md`·`TRIP_RELAY_API.md`·`AI_ASSISTANT_GUIDE.md`)를 코드에 맞추기: 명령 한도 100개, 큐 100개·`queue_full`·`id_used`, 메모 1,500자, 쓰기 한도, 빠진 경로·MCP 도구, 저장 암호화 v2 · 코드
- 명령 결과 보관: 옛 설계(C절)는 50 → 200이었으나 코드는 50(`validate.js` `QUEUE_LIMIT`) — 늘릴지, 50을 그대로 둘지 · 대표 결정
- 받아쓰기 음성 메모 파일 → 글(비실시간) 할지 · 대표 결정
