# 구조 V2 — 지금의 계층과 경계, 새 기능 넣는 법 (2026-11-28)

지금 상태(2026-12-04): 1~5절은 지금 구조와 규칙이다(패키지 18개, `Packages/` 기준; 2026-12-12 `TaptionMapHomeKit`·`TaptionWidgetKit` 추가, PKG1212A03·A06). 6절에서 끝난 것(앱 셸 잠금·Pro 화면 분리 RFT1128A06, `RelayCall`을 `TaptionAssistantKit`으로 RFT1128A08, 시간 막대 `sidebarBody` 나누기 REF1130A03, `SettingsView`는 LGC1117A01에서 걷힘)은 지웠다.

`docs/ARCHITECTURE_ROADMAP.md`는 측정값과 고칠 순서를, 이 문서는 **2026-11-28 패키지화(PKG1128A01~08) 뒤의 실제 구조**와 지킬 규칙을 적는다. 규칙은 문서가 아니라 스크립트가 지킨다: `scripts/check-app-engine-import-boundary.sh`(경계), `scripts/architecture-metrics.py --check docs/architecture-baseline.json`(크기·위험 표시). 둘 다 CI `architecture` 잡에서 돈다.

## 1. 계층

아래로만 의존한다. 위 계층이 아래를 알고, 아래는 위를 모른다.

| 계층 | 무엇 | 패키지·폴더 |
|---|---|---|
| 앱 셸 | 시작, 권한, 잠금, 탭·시트 | `TaptionPlan/TaptionPlanApp.swift`, `TaptionPlan/UI/AppShell*` |
| 화면(UI·UX) | SwiftUI 뷰, 화면 상태, `AppModel` | `TaptionPlan/UI/`, `TaptionPlan/UX/` |
| 앱 어댑터(Core) | 기기 프레임워크(HealthKit·CoreLocation·CoreMotion·MapKit·MapLibre·Vision·EventKit·SwiftData)와 네트워크를 엔진 값으로 바꾼다 | `TaptionPlan/Core/` |
| 앱 로직 패키지 | 화면 없이 돌아가는 판단 — 하루 판정, 이동 수단, 가계부 규칙, 진단 로그, 지도 캐시, 지도 홈 재생 배속·줌 계산 | `TaptionDayEngine`, `TaptionTransit`, `TaptionLedgerRules`, `TaptionDiagnostics`, `TaptionMapCache`, `TaptionMapHomeKit` |
| 위젯 공유 패키지 | 앱과 위젯 확장이 함께 링크하는 위젯·Live Activity 코드 — 앱 그룹 저장소, 위젯 페이로드, Live Activity 속성, 고양이 애니메이션. SwiftUI·ActivityKit은 쓰지만 엔진·지도·AI는 모른다(경계 6번) | `TaptionWidgetKit` |
| 엔진 | 분류·경로·활동 계산(순수) | `TaptionPlanEngine`(앱이 부르는 유일한 엔진 입구) ← `TaptionActivityEngine`, `TaptionClassifierEngine`, `TaptionRouteEngine` |
| 저장·공유 모델 | 저장 형식, 위젯과 같이 쓰는 규칙·언어 표, Watch 동기 | `TaptionPlanStore`, `TaptionWatchSync` |
| 도메인 값 | 기록·시간 구간·DayStore | `TaptionPlanCore`, `TaptionLedgerCore` |
| 따로 선 패키지 | AI 프로토콜·중계, 여행 공유, 시즌 팩 | `TaptionAssistant`(`TaptionAssistantProtocol`·`TaptionAssistantKit`·`TaptionRules`; 화면 타깃 `TaptionAssistantUI`는 계획만 있고 2026-12-04 `Package.swift`에 없음), `TaptionTripShare`, `SeasonPackKit` |

패키지 의존(Package.swift 기준):

```
TaptionPlanCore, TaptionLedgerCore, TaptionMapCache, TaptionRouteEngine, TaptionTripShare, SeasonPackKit  ← 의존 없음
TaptionWatchSync     → PlanCore
TaptionMapHomeKit    → PlanCore
TaptionWidgetKit     → PlanCore, PlanStore, Diagnostics, WatchSync
TaptionPlanStore     → PlanCore, WatchSync
TaptionClassifierEngine → PlanCore
TaptionActivityEngine → ClassifierEngine
TaptionPlanEngine    → PlanCore, ActivityEngine, RouteEngine, ClassifierEngine
TaptionDiagnostics   → PlanCore, PlanStore, WatchSync
TaptionTransit       → PlanCore, PlanStore, WatchSync
TaptionAssistant     → PlanCore, PlanStore, WatchSync, LedgerCore
TaptionDayEngine     → PlanCore, PlanEngine, PlanStore, WatchSync, Transit, Diagnostics, Assistant
TaptionLedgerRules   → LedgerCore, PlanCore, PlanStore, DayEngine, WatchSync, Assistant
```

## 2. 경계 규칙 (스크립트가 막는 것)

1. 앱 소스는 엔진 패키지를 직접 부르지 않는다. `TaptionPlanEngine` 하나만 통과한다.
2. `UI/`·`UX/`는 엔진을 아예 모른다. 엔진은 `Core/` 어댑터 뒤에만 있다.
3. `TaptionAssistant`는 엔진·앱 전용 프레임워크를 모른다. 화면 타깃 `TaptionAssistantUI`만 SwiftUI를 쓴다.
4. `TaptionLedgerCore`도 같다(화면 타깃 없음).
5. 앱 로직 패키지(`TaptionTransit`·`TaptionDayEngine`·`TaptionDiagnostics`·`TaptionLedgerRules`·`TaptionMapCache`·`TaptionMapHomeKit`)는 SwiftUI·UIKit·MapKit·MapLibre·Photos·Vision·WidgetKit·ActivityKit·SwiftData·CoreLocation·CoreMotion·HealthKit·EventKit·AppIntents를 import하지 않는다.
6. `TaptionWidgetKit`(앱·위젯이 함께 링크)은 엔진·지도·AI 모듈을 모른다. SwiftUI·ActivityKit만 쓰는 iOS 전용이라 CI `packages` 잡(맥 `swift test`)에 넣지 않고 앱 빌드로 확인한다(PKG1212A06).

스크립트가 막지 않지만 지킬 것:
- 저장 형식(백업·DayStore·SwiftData 모델)은 옮기거나 이름을 바꾸지 않는다. 바꾸면 이전 백업을 못 연다.
- `AGENTS.md` 4절의 대표 결정 값(성능 상한, AI 폴링 주기, 백업 형식·6자리 PIN 등)은 구조 정리 때 건드리지 않는다.
- 파일 하나는 1,200줄 예산 안. 넘는 파일은 지표가 잡는다.

## 3. 앱이 패키지를 보는 방법

앱 타깃은 패키지를 파일마다 import하지 않고, 한 곳에서 `@_exported import`로 모듈 전체에 보인다.

| 파일 | 다시 내보내는 패키지 | 쓰는 타깃 |
|---|---|---|
| `TaptionPlan/Core/FeatureModels.swift` | `TaptionPlanCore`, `TaptionPlanStore`, `TaptionDiagnostics` | 앱·위젯 |
| `TaptionPlan/Core/LedgerCore.swift` | `TaptionLedgerCore`, `TaptionTransit`, `TaptionDayEngine`, `TaptionLedgerRules` | 앱 |
| `TaptionPlan/Core/OfflineVectorTileCache.swift` | `TaptionMapCache` | 앱 |
| `TaptionPlan/Core/MapHomeWBSPlayback.swift` | `TaptionMapHomeKit` | 앱 |
| `TaptionPlan/Core/FeatureModels.swift` | `TaptionWidgetKit` | 앱·위젯 |
| `TaptionPlan/Core/WatchSyncModels.swift` | `TaptionWatchSync` | 앱 |
| `TaptionPlan/Core/TaptionStoreRepository.swift` | `TaptionPlanStore` | 앱 |
| `TaptionPlan/Core/AssistantRuleStore.swift` | `TaptionRules` | 앱 |
| `TaptionPlan/UI/TripRelay.swift`, `UI/AssistantCommands.swift` | `TaptionAssistantKit`, `TaptionAssistantProtocol` | 앱 |

## 4. 새 기능 넣는 법

1. **판단(계산)과 기기(센서·지도·화면)를 먼저 나눈다.** 판단은 값만 받고 값만 돌려주게 쓴다.
2. 판단이 기존 패키지 영역이면 그 패키지에 넣는다(가계부 규칙 → `TaptionLedgerRules`, 이동 수단 → `TaptionTransit`, 하루 판정 → `TaptionDayEngine`). 앱이 쓰는 것만 `public`으로 열고, 공개 init은 직접 쓴다.
3. 기기 프레임워크가 필요한 부분은 `TaptionPlan/Core/`의 얇은 어댑터에 둔다(예: `OfflineVectorTileCache.swift`는 MapLibre 가로채기만, 캐시 본체는 `TaptionMapCache`).
4. 화면은 `UI/`에, 화면 상태는 뷰 옆 또는 `UX/`에. 뷰가 엔진 타입을 쓰고 싶으면 `Core/`에 어댑터를 하나 더 만든다.
5. 시험은 판단 쪽을 패키지 `swift test`로 먼저 쓰고, 화면·기기 연결만 `TaptionPlanTests`에 남긴다.

## 5. 새 패키지 만드는 법 (PKG1128A01~08에서 쓴 순서)

1. `Packages/<이름>/Package.swift`: `platforms: [.iOS(.v18), .macOS(.v15)]`, 라이브러리 하나와 시험 타깃 하나.
2. 옮길 파일은 `git mv`로 옮겨 기록을 남긴다. 앱이 쓰는 것에 `public`, 공개 init, `Sendable`을 붙인다. `private`을 다른 파일 확장이 쓰면 `internal`로.
3. 앱 Xcode 프로젝트에 로컬 패키지로 연결하고, 앱의 `Core/` 한 파일에 `@_exported import`를 둔다.
4. `scripts/check-app-engine-import-boundary.sh` 5번 목록과 CI `.github/workflows/ci.yml` `packages` 잡 목록에 이름을 더한다.
5. 문구가 있으면 `scripts/l10n/extract.py` 경로 표에 패키지 경로를 더한다.
6. 검증: 패키지 `swift test`, 앱 전체 `TaptionPlanTests`, 구조 지표, 경계 검사, l10n extract→check→generate.

## 6. 남은 구조 일

`docs/REFACTOR_TOP20.md`에 있다. 요약:
- 중계 통신·등록을 `TaptionRelayKit`으로(지금은 앱 `UI/TripRelay.swift`, `RelayCall`만 `TaptionAssistantKit`으로 옮김).
- `JSONSerialization` 직접 호출, `URLRequest` 직접 생성, `Task.detached`·`@unchecked Sendable`·`nonisolated(unsafe)`, 전역 로그 `TaptionPlanDiagnosticsLogger.shared`를 줄이고 지표 기준선을 낮춰 잠근다(RFT1128A07에서 진단 기록 입구 `TaptionDiagnosticsLog.record`를 만듦).
- 남은 긴 함수: `vectorMapAnnotationOverlay`(`UI/MapHomeView+Routes.swift`, 약 325줄).
