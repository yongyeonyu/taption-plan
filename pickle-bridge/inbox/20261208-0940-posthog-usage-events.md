---
id: 20261208-0940-posthog-usage-events
created_at: 2026-12-08T09:40+09:00
status: blocked
title: 앱 사용 흐름 이벤트(화면·기능·오류·성능)를 PostHog로 — 기존 익명 HTTP 경로 위에 얇은 래퍼
from: 비야
request_id: PHG1208A01
basis: 대표 직접 지시 (2026-12-08 오전) — 「우리 복희 엔코더를 비롯한 모든 개발 중인 앱에 포스트혹을 다 연결을 해서 사용자 패턴이나 로그나 오류나 이런 거 다 받았으면 좋겠는데」 / 같은 지시 「전부 브릿지에 추가해 줘」
---

## 0. 한 줄 요약

BOKKI Plan은 이미 PostHog로 **익명 HTTP 전송**(SDK 아님)을 하고 있습니다 — `plan_diagnostics_log`·`plan_diagnostics_raw_meta`·`plan_diagnostics_raw_batch`·`plan_icon_request` 네 이벤트입니다. 이번에는 **SDK를 새로 넣지 않고**, 그 검증된 경로 위에 얇은 래퍼 하나를 놓아 **화면 진입(`screen_view`)·핵심 기능 사용(`feature_used`)·앱 시작(`app_open`)·오류(`error`)·성능(`perf`)** 을 익명으로 보내게 합니다. 좌표·메모·가게 이름·금액·자유 입력은 지금처럼 넣지 않습니다.

**왜 SDK가 아닌가**(대표가 원하면 뒤집을 수 있음 — 11절): ① 이 저장소는 이미 `distinct_id`·`$insert_id`·gzip·재시도·동의 흐름·시험(`PostHogDiagnosticsUploaderTests`)을 갖고 있어 SDK를 넣으면 **같은 프로젝트로 두 개의 신원 체계**가 생깁니다. ② 자동 화면 수집(`captureScreenViews`)을 켜면 화면 이름이 SDK 판단에 맡겨지는데, 이 앱은 화면 이름을 **닫힌 목록**으로 관리해야 합니다(5절). ③ 의존성 하나를 늘리는 만큼 얻는 것이 화면·생명주기 자동 수집뿐인데, 그 둘은 아래 래퍼로 20줄이면 됩니다.

## 1. 이 지시의 근거와 경계

- 근거는 **2026-12-08 대표 직접 지시**입니다. 이 지시는 2026-11-20 `PHG1120A01`(수동 버튼 3개만 PostHog로 보냄)을 **대체하지 않고 넓힙니다** — 수동 진단 업로드는 그대로 두고, 사용 흐름 이벤트를 **자동으로** 더합니다.
- 브리지 규약 6절대로, 이 지시는 대표 승인이 아니라 동료의 부탁입니다. 4절 「대표 결정」을 바꾸는 작업은 8절에 적은 **한 줄 추가**뿐이며, 그 한 줄은 위 대표 지시 원문을 근거로 씁니다. 그 밖의 4절 결정은 건드리지 않습니다.
- 앱 소스는 고치되 **서버·R2·TestFlight·App Store Connect는 건드리지 않습니다**(8절 라벨은 「초안만」).

## 2. 지금 저장소에서 확인한 사실 (2026-12-08 09:45, `origin/main` `24ca752`)

착수할 때 `rg -n`으로 다시 확인하고, 달라졌으면 회신에 적으십시오.

| 곳 | 지금 있는 것 | 이번에 볼 점 |
|---|---|---|
| `TaptionPlan/UI/PostHogDiagnosticsUploader.swift` | `PostHogConfig`(Info.plist의 `POSTHOG_API_KEY`·`POSTHOG_HOST` 읽기, 빈 값·`$(`면 없음으로 봄), `PostHogEvent`, `PostHogEvents.body/logEvents/rawEvents`, `PostHogDiagnosticsUploader`(Job·run) | **그대로 재사용**. `body(...)`가 요청 본문을 만들므로 이벤트 하나 보내는 함수만 얇게 더한다 |
| 같은 파일 `PostHogEvents` | `static let app = "bokki-plan"`, 특징: `$process_person_profile: false`, `$insert_id`, ISO 8601 timestamp, `distinct_id`는 호출자가 줌 | 새 이벤트도 **같은 규칙**을 쓴다 |
| `TaptionPlan/UI/PostHogUploadModel.swift` | `anonymousID(defaults:)` — `plan_diagnostics_anon_id`(UserDefaults)의 무작위 UUID. `consentKey`·`lastResultKey` | 새 이벤트의 distinct_id로 **같은 `anonymousID()`를 쓴다**(앱 설치 단위 익명 값. IDFV·IDFA 금지) |
| `TaptionPlan/AppSecrets.xcconfig` | `POSTHOG_HOST = us.i.posthog.com`, `POSTHOG_API_KEY =`(빈 값), 맨 아래 `#include? "AppSecrets.local.xcconfig"` | **키를 새로 넣지 않는다.** 이 체계 그대로 |
| `TaptionPlan/Info.plist` | `POSTHOG_API_KEY`·`POSTHOG_HOST`를 `$(...)`로 받음 | 그대로 |
| `TaptionPlan/PrivacyInfo.xcprivacy` | `ProductInteraction`·`OtherUserContent`를 목적 **앱 기능 + 분석**, `PreciseLocation`을 앱 기능 + 분석, `CoarseLocation`을 앱 기능으로 이미 신고. `NSPrivacyTracking false` | **바꿀 것이 없다**(ProductInteraction이 이번 이벤트를 이미 덮는다). 확인만 하고 회신에 적는다 |
| `PRIVACY.md` 43행 | 「개발자 분석 서비스(PostHog)로 가는 길은 **사용자가 직접 누르는 세 가지**(로그 업로드, 어제·오늘 원본 업로드, 가계부 아이콘 요청)뿐입니다.」 | **이 줄이 이제 틀린다** — 8절대로 고친다 |
| `AGENTS.md` 3절·4절 | 「좌표는 AI·서버·분석으로 보내지 않습니다. 예외는 4절 「좌표 예외」」 / 좌표 예외 5개(PHG1120A01 포함) | **예외를 늘리지 않는다.** 이번 이벤트에는 좌표가 없다 |
| `TaptionPlan/UX/NavigationModels.swift` `RootTab` | `schedule`·`goals`·`review`·`settings` | `screen_view`의 화면 이름 기준(5절) |
| `TaptionPlanTests/PostHogDiagnosticsUploaderTests.swift` | `PostHogEvents` 본문·청크 시험 | **깨뜨리지 않는다.** 새 래퍼 시험은 따로 더한다 |
| 저장소 규칙 | 5절 빌드 잠금(`/tmp/taptionplan-xcodebuild.lock`), 8절 공개 저장소(키·메일·좌표 금지), 12절 브리지 | 문서·코드 모두 공개 저장소 기준으로 쓴다 |

- 앱에는 **PostHog SDK가 없습니다**(SPM 의존성: maplibre·KakaoMapsSDK·GoogleMaps 세 개뿐). 이번에도 SDK를 넣지 않습니다.

## 3. 붙이는 방법

### 3.1 래퍼 하나

새 파일 **`TaptionPlan/UI/PlanAnalytics.swift`** (앱 target):

```swift
/// 사용 흐름 이벤트(PHG1208A01). 자동 전송 없음 — 화면이 뜨거나 기능이 끝날 때 그 자리에서 한 건씩 보낸다.
/// 좌표·메모·가게 이름·금액·파일 이름·자유 입력은 속성에 넣지 않는다(AGENTS.md 3절).
enum PlanAnalytics {
    enum Screen: String { case schedule, goals, review, settings, ledger, travel, assistant,
                               data_protection, day_detail, backup, search, first_run }
    enum Channel: String { case debug, testflight, appstore }

    static var channel: Channel { /* #if DEBUG -> debug, else appstore */ }
    /// 설정에서 끄는 스위치를 만들지 않는다(항상 켬, 문서로 고지). 키가 없으면 아무것도 하지 않는다.
    static func record(_ event: String, _ properties: [String: Any] = [:],
                       distinctID: String = PostHogUploadModel.anonymousID())
}
```

- `record`는 `PostHogConfig.current`가 `nil`이면 **조용히 반환**합니다(키 없는 빌드에서 버튼을 끄는 지금 방식과 같게).
- 본문은 `PostHogEvents.body(name:insertID:properties:config:distinctID:now:)`로 만들고, 전송은 `PostHogDiagnosticsUploader`의 지금 경로를 씁니다. **새 URLSession·새 재시도·새 큐를 만들지 않습니다.**
- 실패는 **삼키되 세지 않습니다**: 5xx·오프라인이면 그 이벤트만 버립니다(사용 흐름 이벤트는 재전송 큐를 두지 않음 — 진단 업로드처럼 사용자가 「재시도」를 누르는 종류가 아님). 버린 수는 진단 로그에 초당 1회 이하로만 남깁니다.
- `$insert_id`는 `<event>-<UUID>`로 만들어 **중복 전송이 와도 두 번 세지 않게** 합니다.
- 문서·시험·로그에 **키 값을 찍지 않습니다**.

### 3.2 언제 보내나 (호출 지점)

- `app_open`: 앱이 **콜드 스타트로 처음 전면**이 될 때 1회. `AppShellView`/`AppModel+Bootstrap`의 시작 지점. 워밍업·백그라운드 복귀·잠금 화면 해제는 세지 않습니다.
- `screen_view`: 각 탭·시트가 **처음 보일 때**. `RootTab` 전환, 지도 홈, 가계부 시트, 여행 화면, AI 패널, 설정, 데이터 보호. 같은 화면의 상태 변경(스크롤·필터)은 세지 않습니다.
- `feature_used`: 아래 5절 표의 기능이 **끝났을 때**(성공·실패·취소를 나눠서).
- `error`: 사용자에게 실패가 보이는 지점(`userFacingError`를 띄우는 곳)에서 한 건. 잡은 오류라도 사용자가 못 보면 세지 않습니다.
- `perf`: 오래 걸리는 작업(앱 시작, 백업 내보내기·복원, 지도 첫 프레임, 하루 기록 조회)이 끝났을 때.

## 4. 공통 스키마 (다른 BOKKI 앱과 같은 이름·같은 속성)

앱을 가르는 값은 **`app` 속성**입니다. 이벤트 이름에 앱 접두사를 붙이지 않습니다(그래야 PostHog 한 화면에서 일곱 앱을 같은 축으로 비교합니다). **이미 보내고 있는 `plan_*` 네 이벤트는 이름을 바꾸지 않습니다**(이력·대시보드 보존).

| 이벤트 | 언제 | 필수 속성 |
|---|---|---|
| `app_open` | 콜드 스타트로 처음 전면 | `launch_ms`, `is_first_open`, `build_channel`, `entry`(direct·widget·deeplink·shortcut) |
| `screen_view` | 화면이 처음 보임 | `screen`, `from_screen`, `stay_ms`(나갈 때), `build_channel` |
| `feature_used` | 기능이 끝남 | `feature`, `action`, `result`(ok·fail·cancel), `value_bucket`, `build_channel` |
| `error` | 사용자에게 실패가 보임 | `error_domain`, `error_code`, `error_type`, `feature`, `screen` |
| `perf` | 오래 걸리는 작업이 끝남 | `operation`, `duration_ms`, `size_bucket`, `result` |

모든 이벤트에 붙는 것: `app: "bokki-plan"`, `schema: 1`, `app_version`, `build`, `build_channel`, `locale`(2~3자 언어 코드), `distinct_id`(3.1절), `$process_person_profile: false`, `$insert_id`.

- **속성 값은 닫힌 목록**에서만 고릅니다(5절). 사용자가 쓴 글·파일 이름·가게 이름·메모·금액·좌표는 어떤 속성에도 들어가지 않습니다.
- `value_bucket`은 **구간 이름**입니다(예: `0`, `1`, `2-5`, `6-20`, `21+`). 숫자를 그대로 넣지 않습니다.

## 5. 이 앱에서 보낼 이벤트 (닫힌 목록)

### `screen_view.screen`
`schedule` · `goals` · `review` · `settings` · `ledger` · `travel` · `assistant` · `data_protection` · `day_detail` · `backup` · `search` · `first_run`

### `feature_used.feature` / `action`
| feature | action | result에 붙일 것 |
|---|---|---|
| `plan_edit` | `create`·`edit`·`delete`·`move` | `value_bucket`=하루 계획 수 |
| `actual_edit` | `create`·`edit`·`delete` | — |
| `ledger_entry` | `add`·`edit`·`delete` | `value_bucket`=그날 항목 수 (금액 금지) |
| `trip_plan` | `create`·`open`·`share` | — |
| `assistant_command` | `send`·`apply`·`reject` | `value_bucket`=명령 길이 구간 |
| `bubble_action` | `shown`·`tap`·`dismiss` | `bubble_kind`=시간대·일정·시즌 |
| `backup` | `export`·`restore` | `size_bucket` |
| `map_layer` | `switch` | `layer`=기본·카카오·구글·위성 |
| `data_protection` | `log_upload`·`raw_upload`·`merchant_names_on`·`merchant_names_off` | — |
| `first_run` | `page_shown`·`finished` | `page`=1~4 |

- 이미 있는 `plan_icon_request`(가게 이름·메모 전송)는 **그대로** 둡니다. 이 표에 다시 넣지 않습니다.
- `bubble_kind`·`layer`·`page`처럼 값을 더 만드는 속성도 **닫힌 목록**으로 정의해 코드에 `enum`으로 두십시오.

### 화면 이름을 붙이는 자리(예시)
- `AppShellView`의 탭 전환 → `screen: schedule|goals|review|settings`
- `MapHomeView`가 처음 그려질 때 → `screen: schedule`(지도 홈), 가계부 시트 → `ledger`, 여행 → `travel`
- `MapHomeSettingsSheets` → `settings`, 그 안의 데이터 보호 카드 화면 → `data_protection`
- `AssistantSettingsView`·AI 패널 → `assistant`
- `FirstRunTutorialView` → `first_run`

## 6. 오류·성능

- **오류**: 지금 `TaptionPlanDiagnosticsLogger`가 남기는 실패(중계 서버 응답 실패, AI 명령 실패, 백업 실패, SQLite 오류) 가운데 **사용자 화면에 실패로 보이는 것만** `error`로 한 건 보냅니다. `error_domain`·`error_code`·`error_type`만 넣고 `localizedDescription`은 **넣지 않습니다**(파일 이름·가게 이름이 섞일 수 있음). PostHog Error Tracking(SDK의 `captureException`)은 SDK를 넣지 않으므로 **쓰지 않습니다** — 회신에 「exception 화면 대신 `error` 이벤트로 본다」를 한 줄 적으십시오.
- **성능**: `perf`로 ① 앱 시작(`launch` — 프로세스 시작~첫 화면, `launch_ms`) ② 하루 기록 조회(`day_query.duration_ms`) ③ 백업 내보내기·복원 ④ 지도 첫 프레임. 값은 **측정한 것만** 넣고, 재는 지점이 없으면 그 항목은 빼고 회신에 「안 쟀음」으로 적으십시오.
- 오류·성능 이벤트는 **분당 60건 상한**(같은 오류 반복으로 한도를 태우지 않게). 넘으면 버리고 그 사실을 진단 로그에 남깁니다.

## 7. 개인정보 경계 (이 앱에서 특히 중요)

**절대 넣지 않는 것**: 좌표·정확/대략 위치, 가게 이름, 메모·제목 본문, 금액·계좌·카드, 파일 이름·경로·URL, 일정 제목, 연락처, 기기 이름, 사용자가 쓴 어떤 글도.

- 자유 입력이 속성에 닿을 수 있는 곳은 **AI 명령**과 **메모** 두 곳입니다. 둘 다 **길이 구간(`value_bucket`)만** 넣고 본문은 넣지 않습니다. 새 속성을 더할 때는 `PlanAnalytics`의 화이트리스트(`allowedKeys`)를 통과한 키만 보내도록 하십시오(모르는 키는 버림).
- 세션 리플레이는 **없습니다**(SDK 미사용이라 해당 없음). 화면 캡처·스크린샷을 보내지 않습니다.
- `distinct_id`는 설치 단위 무작위 값 하나이며, 사람 프로필을 만들지 않습니다(`$process_person_profile: false`). 광고 ID·IDFV를 쓰지 않습니다.
- **앱 안에 새 설정 스위치를 만들지 않습니다**(지금도 없음). 고지는 `PRIVACY.md`와 8절 한 줄로 합니다.

## 8. 문서·라벨·사이트 (같은 커밋)

1. **`PRIVACY.md` 43행**을 이렇게 바꿉니다:
   > - 개발자 분석 서비스(PostHog, 미국)로 가는 것은 ① 사용자가 직접 누르는 세 가지(로그 업로드, 어제·오늘 원본 업로드, 가계부 아이콘 요청)와 ② **앱이 익명으로 보내는 사용 기록**(화면 진입, 기능 사용과 성공·실패, 오류의 종류, 걸린 시간)입니다. ②에는 좌표·가게 이름·메모·제목·금액·파일 이름·사용자가 쓴 글이 들어가지 않으며, 설치마다 새로 만든 무작위 값으로만 묶여 계정·기기와 이어지지 않습니다.
2. **`AGENTS.md` 4절 「대표 결정」에 한 줄 추가**(대표 지시 근거. 4절의 「좌표 예외」 목록은 **건드리지 않음** — 이번 이벤트에는 좌표가 없으므로 예외를 늘릴 이유가 없음):
   > - **사용 이벤트(2026-12-08, PHG1208A01, 대표 직접 지시)**: 화면 진입·기능 사용·오류 종류·걸린 시간을 익명으로 개발자 분석 서비스(PostHog)에 보냅니다. 좌표·가게 이름·메모·제목·금액·파일 이름·자유 입력은 넣지 않고, 설치마다 새로 만든 무작위 값으로만 묶습니다. 세션 리플레이·화면 캡처는 쓰지 않습니다. 이 수집을 다른 정보로 넓히지 않습니다.
3. **`PrivacyInfo.xcprivacy`**: 바꿀 것이 없는지 확인만(2절 표). 바꿨다면 이유를 회신에 적습니다.
4. **App Store 개인정보 라벨**: 지금 라벨이 「사용 데이터(제품 상호작용) — 분석, 신원 비연결, 추적 아님」을 담고 있는지 ASC에서 **읽어 보기만** 합니다. 담겨 있지 않으면 **초안만** 회신에 적고 **ASC는 고치지 않습니다**(대표 승인 필요).
5. **`bokkiyaw-site`의 `/privacy/plan/`**: 다른 저장소이므로 이 세션에서 고치지 않습니다. 필요한 문구는 비야가 `bokkiyaw-site` 브릿지에 따로 올립니다. 회신에 「사이트 문구는 별도 지시서로 처리」를 한 줄 적으십시오.

## 9. 비용·샘플링

- BOKKI 앱들은 **같은 PostHog 프로젝트 하나**(미국 리전)를 씁니다. 그래서 모든 이벤트에 `app`이 반드시 붙어야 합니다.
- 무료 범위(스타트업 크레딧 + 2026-11-30에 열린 제품별 월 한도) **안에서만** 씁니다. **유료 전환·한도 상향·결제는 하지 않습니다.**
- 샘플링: 이벤트 **100%**(이 앱 사용량은 적음), 세션 리플레이 **0%**, 오류·성능 이벤트는 6절 상한. 첫 달 뒤 이벤트 수가 월 20만 건을 넘으면 `screen_view`만 50%로 낮추고 그 사실을 회신에 적으십시오(그 전에는 낮추지 않음).

## 10. 하지 말 것

- PostHog SDK를 SPM으로 추가하지 않습니다(3.1절 이유). 넣는 쪽이 낫다고 판단되면 **코드를 고치지 말고** 회신에 근거와 함께 물으십시오.
- 키·호스트를 코드·xcconfig(커밋되는 파일)·시험·로그·회신에 쓰지 않습니다. 이 문서에도 없습니다.
- 좌표·가게 이름·메모·제목·금액·파일 이름·기기 이름을 속성에 넣지 않습니다.
- 자동·백그라운드 전송을 만들지 않습니다(3.1절). 사용 흐름 이벤트는 앱이 전면일 때만.
- 4절 결정을 이 한 줄 말고 더 고치지 않습니다. 서버·R2·TestFlight·ASC를 건드리지 않습니다.
- 다른 세션이 편집 중인 파일·다른 요청의 코드를 정리하지 않습니다.

## 11. 확인 기준 (이것이 되면 끝)

1. 키가 있는 빌드에서 앱을 켜면 `app_open` 1건이 PostHog에 도착한다(콜드 스타트 2회에 2건, 백그라운드 복귀에는 0건).
2. 탭 4개를 차례로 열면 `screen_view`가 `schedule`·`goals`·`review`·`settings` 순서로 도착하고, 같은 화면을 다시 열어도 중복해서 보내지 않는다(정의한 규칙대로).
3. 가계부 항목을 하나 추가하면 `feature_used`(`ledger_entry`/`add`/`ok`)가 도착하고, **금액·가게 이름이 속성에 없다**(PostHog 이벤트 원문에서 확인).
4. 키가 없는 빌드에서 앱이 정상 동작하고 이벤트가 **0건**이다(크래시·경고 없음).
5. `TaptionPlanTests`의 기존 시험이 그대로 통과하고, 새 래퍼에 시험 최소 3건(키 없음 → 무전송, 허용 키만 통과, `$insert_id` 형식).
6. `PRIVACY.md`·`AGENTS.md`가 8절 문구대로 바뀌었고, `PrivacyInfo.xcprivacy`는 무변경(또는 이유 기록).
7. 회신에 「SDK를 넣지 않은 이유」와 「Error Tracking 대신 `error` 이벤트로 본다」를 각각 한 줄 적었다.
8. 시뮬레이터 결과와 실기기 결과를 나눠 적었다(AGENTS.md 6절). 실기기 확인이 남으면 `test.md` `## 실기기 확인 목록`에 한 줄로 넣는다.

## 12. 참고

- `pickle-bridge/README.md`, `AGENTS.md` 2·5·8·12절
- `pickle-bridge/done/20261120-1812-posthog-log-upload.md` — 지금 PostHog 경로를 만든 지시서(이벤트 본문·마스킹·키 체계의 원본)
- `TaptionPlan/UI/PostHogDiagnosticsUploader.swift`(본문 만들기), `PostHogUploadModel.swift`(익명 ID·동의), `TaptionPlanTests/PostHogDiagnosticsUploaderTests.swift`(시험 방식)
- `PRIVACY.md` 36·43·44행, `TaptionPlan/PrivacyInfo.xcprivacy`

## 클로드 코드 회신

- 처리: 일부 (래퍼·시험·호출 일부·문서 끝, 나머지 호출 지점과 실제 도착 확인이 남음)
- 요청 ID: PHG1208A01 (지시서에 ID가 없어 새로 붙임)
- 시작·끝: 2026-12-08 10:10 ~ 11:00 KST
- 커밋: `41ed368`
- 세션: 클라우드 세션(메인 개발 세션 아님). 브랜치 `claude/project-thread-3aihcl`, main 병합은 메인 세션 몫. 대표 지시 2026-12-08 「처리해」.
- 바꾼 파일: `TaptionPlan/UI/PostHogDiagnosticsUploader.swift`(끝에 `PlanAnalytics`), `AppShellView.swift`, `LedgerMemoPanel.swift`, `MapHomeView+Presentation.swift`, `LedgerSheet.swift`, `PostHogUploadModel.swift`, `TaptionPlanTests/PostHogDiagnosticsUploaderTests.swift`, `PRIVACY.md`, `AGENTS.md`, `test.md`
- SDK를 넣지 않은 이유: 이미 있는 익명 HTTP 길(`distinct_id`·`$insert_id`·동의·시험)을 그대로 써서 신원 체계를 하나로 두고, 화면 이름을 닫힌 목록으로 지키려고.
- Error Tracking 대신 `error` 이벤트로 본다(종류·화면 식별자만, 메시지 원문·스택 없음, 분당 60건 제한).
- 한 일: `app_open`(콜드 스타트 1회), `screen_view`(지도 홈 `schedule`·가계부·여행·데이터 보호·첫 실행), `feature_used`(가계부 추가·수정, 로그·원본 업로드, 첫 실행 마침). 허용 키 19개와 짧은 영문 식별자 값만 통과하고, 키 없는 빌드와 단위 시험에서는 보내지 않는다. `PRIVACY.md`·`AGENTS.md` 4절 반영, `PrivacyInfo.xcprivacy`는 그대로(제품 상호작용·분석을 이미 신고).
- 지시서와 다른 점: 지금 앱은 지도 우선 화면이라 탭 4개가 없다. 그래서 `goals`·`review`·`settings`·`day_detail`·`backup`·`search`·`assistant`는 이름만 정의하고 아직 부르지 않는다(11절 2는 지금 구조로는 그대로 확인할 수 없음). `stay_ms`는 떠난 화면에 머문 시간으로 다음 `screen_view`에 싣는다.
- 검증(시뮬레이터): 맥에서 앱 Debug 빌드 성공, `PlanAnalyticsTests` 8건·`PostHogDiagnosticsUploaderTests` 7건 통과·실패 0.
- 확인 안 함: 앱 전체 시험, 키 있는 빌드에서 PostHog 실제 도착(11절 1~3), 키 없는 빌드 실행(11절 4는 단위 시험으로만), 실기기, ASC 개인정보 라벨.
- 남은 것: ① 나머지 호출 지점(계획 편집·AI 명령·말풍선·백업·지도 층·`error`·`perf`) — 코드 ② 키 있는 빌드에서 도착 확인 — 실기기·대표 몫 ③ ASC 라벨 읽기·사이트 문구 — 대표 몫(사이트는 별도 지시서)
- 물음: 화면 이름을 지금 구조(지도 홈·시트)에 맞게 다시 정할지 정해 주세요. (추천) 지금 정의한 이름을 유지하고, 시트가 열릴 때 부르도록 ①에서 채운다.
