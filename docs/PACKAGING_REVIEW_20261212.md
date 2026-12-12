# 패키지화·라이브러리화 검토 (2026-12-12, PKG1212A01)

`main` `212035e2` 기준으로 전체 코드를 재서, 무엇을 패키지로 더 뺄지와 밖에서 쓰는 라이브러리로 만들지를 검토한다. 지금 구조와 규칙은 `docs/ARCHITECTURE_V2.md`, 남은 구조 단계(배럴 제거·`AppModel` 조립·저장소 정합성)는 `docs/ARCHITECTURE_ROADMAP.md`에 있고, 여기서는 되풀이하지 않는다.

## 1. 지금 모양 (측정)

| 묶음 | 파일 | 줄 | 비고 |
|---|---:|---:|---|
| 패키지 16개 `Sources` | — | 약 82,000 | 시험 약 16,000줄 |
| 앱 `UI/` | 344 | 116,798 | 그중 지도 홈(`MapHome*`) 174개 68,194줄 |
| 앱 `Core/` | 113 | 33,942 | 기기·네트워크 어댑터 |
| 앱 `UX/` | 53 | 18,772 | `AppModel`과 화면 상태 |
| 앱 시험 `TaptionPlanTests` | 175 | — | 시험 3,697건, 시뮬레이터 빌드가 있어야 돈다(한 번에 수십 분) |

지도 홈 68,194줄을 나누면 다음과 같다.
- **뷰·지도 엔진 연결 32,827줄**: SwiftUI 뷰, `UIViewRepresentable`, 코디네이터.
- **`extension MapHomeView` 16,035줄**: 화면 상태에 붙은 함수.
- **계산만 하는 파일 19,332줄**: 뷰도 `MapHomeView`도 아닌 파일. 재생 수학·줌 정책, 시간 막대, 편집(NLE) 계산, 장소 책 자료, 급여·성장 정책 등이 여기 든다.
  - 이 묶음이 앱 전용 타입을 부르는 곳은 적다. `AppModel`을 부르는 파일은 4개다(`MapHomeAICommandContext`, `MapHomeNLEMultiDay`, `MapHomeRangeSampleLoader`, `MapHomeVisitLedger`).
  - 나머지 앱 타입 참조는 주로 `Core/`의 `NLETrack`·`NLEClip`, `MapHomePlaybackLocation`·`MapHomePlaybackLookup`, 편집기 `MapHomeNLEClipEditor`다.
  - 다만 35개 파일이 SwiftUI를, 24개가 CoreLocation을, 16개가 MapKit을 import한다. `CGPoint`·`CLLocationCoordinate2D`·`MKMapPoint` 같은 값을 쓰기 때문이다.

**여러 타깃이 같이 컴파일하는 앱 파일이 20개다.** 패키지가 아니라 타깃 멤버십으로 나눠 쓴다.
- 앱 + 위젯 14개: `FeatureModels`, `PlanRepository`, `TaptionStoreRepository`, `WidgetShared`, `WidgetSharedStore`, `WidgetCommandStore`, `WidgetPayloadFactory`, `WidgetCatEngines`, `CatAnimationShared`, `HwarangPoseAtlas`, `LiveActivityShared`, `LiveActivityDaySummaryState`, `LiveActivityStopIntent`, `SensorCollectionActivityShared`
- 앱 + Watch 2개: `WatchAmbientSummaryAccumulator`, `WatchSensorQueryPlan`
- Watch + Watch 위젯 2개: `WatchDayDatabase`, `WatchWidgetShared`
- 앱·위젯·Watch·Watch 위젯 4곳: `WatchSyncModels`
- 앱 + 공유 확장 1개: `FlightShareStore`

**시험이 앱에 몰린 패키지가 있다.** 이 두 패키지의 판단은 거의 앱 시험(시뮬레이터)으로만 검증된다.
- `TaptionDayEngine`: 원본 24,842줄, 패키지 시험 162줄, 의존 패키지 7개.
- `TaptionTransit`: 원본 5,547줄, 패키지 시험 54줄.

## 2. 무엇을 얻으려는가

1. **빨리 도는 시험.** 판단 코드를 패키지로 빼면 `swift test`로 몇 초~몇 분 안에 돈다. 오늘의 재생 줌 버그(PLZ1212A01)도 계산만의 문제였는데, 앱 전체 빌드·시험을 거쳐야 확인할 수 있었다.
2. **확장 타깃과 같은 코드를 한 벌로.** 멤버십 공유는 어느 파일이 어느 타깃에 들어가는지 pbxproj에만 남는다. 파일 하나를 고치면 위젯·Watch 빌드가 몰래 깨질 수 있다.
3. **증분 빌드.** 지도 홈 계산이 앱 모듈 밖으로 나가면, 뷰를 고칠 때 그 계산은 다시 컴파일되지 않는다.

지키는 것(이번 검토에서 바꾸지 않음): 저장 형식(백업·DayStore·SwiftData 모델·앱 그룹 키), `AGENTS.md` 4절 대표 결정 값, 6자리 PIN, 「모듈을 20개 넘게 쪼개지 않는다」(로드맵 7절).

## 3. 후보와 판단

```
            앱 셸 · 화면(UI/UX)
                 │
   ┌─────────────┼───────────────────────────┐
   │             │                           │
 [B] TaptionMapHomeKit   (Core 어댑터)   [A] TaptionAppGroupKit ◀── 위젯 · Watch · 공유 확장
   │  재생·줌·시간막대·편집 계산           │  위젯·라이브 액티비티·Watch 공유 값
   ▼             ▼                           ▼
 TaptionDayEngine · Transit · LedgerRules · Assistant · TripShare …
   ▼
 TaptionPlanStore · WatchSync  →  TaptionPlanCore · LedgerCore
```

| # | 후보 | 크기 | 얻는 것 | 위험·비용 | 판단 |
|---|---|---|---|---|---|
| A | **`TaptionAppGroupKit`**: 앱·위젯·Watch·공유 확장이 같이 쓰는 파일 20개를 한 패키지로 | 파일 20개 | 확장 타깃 계약이 코드로 보인다. 멤버십 실수가 없어진다 | `PlanRepository`·`TaptionStoreRepository`가 위젯까지 끌고 간다. 먼저 위젯이 쓰는 부분만 잘라야 한다. 라이브 액티비티 `ActivityAttributes`는 앱과 위젯이 같은 타입을 써야 해서 둘 다 이 패키지를 보게 한다. 앱 그룹 키·저장 경로는 그대로 | **1순위** |
| B1 | **`TaptionMapHomeKit` 1단계: 재생·줌** (`MapHomePlaybackMath`·`LiveZoomPolicies`·`PlaybackContinuity`·`RangePlayback`·`PlaybackDiagnostics`, 구동기의 계산 부분) | 약 2,600줄 | 오늘 같은 줌·배속 버그를 `swift test`로 잡는다 | `CoreLocation`·`CoreGraphics` 값을 쓴다. 경계 규칙 5번(앱 로직 패키지는 CoreLocation 금지)과 맞지 않는다. 「화면 계산 패키지」라는 새 칸을 만들어 CoreLocation·CoreGraphics·MapKit 값 타입만 허용하고 SwiftUI 뷰·UIKit은 막는다 | **2순위** |
| B2 | `TaptionMapHomeKit` 2단계: 시간 막대·편집(NLE) 계산 (`TimeRailSegmentEngine`·`TimeSidebarMath`·`NLE*`와 `Core/NLETrack`) | 약 4,000줄 | 시간 막대 판단을 빠르게 시험 | `MapHomeNLEClipEditor`(뷰)와 얽혀 있다. 편집기 쪽 계산을 먼저 떼야 한다 | 3순위 |
| B3 | 장소 책 자료(`MapHomeKoreaPlaceBookData`·`PlaceBookDescriptions`) | 1,611줄 | 자료와 코드를 나눈다 | 패키지보다 JSON 자원으로 옮기는 편이 낫다. 번역 추출 경로가 바뀐다 | 보류(번역과 함께) |
| C | `Core/`의 순수 파일을 이미 있는 패키지로(재 보니 `TripShareSidecar`만 깔끔히 옮겨짐, 4절): `LedgerTrips`·`LedgerTollGate` → `TaptionLedgerRules`, `AssistantRecordQueryEngine` → `TaptionAssistant`, `TripShareMapping`·`TripShareSidecar` → `TaptionTripShare`, `AppleWatchMenuPolicy` → `TaptionWatchSync` | 약 1,700줄 | 새 모듈 없이 정리 | 파일마다 `public` 붙이기. `LedgerIntents`는 AppIntents라 앱에 남긴다 | A·B1과 같이 조금씩 |
| D | `TaptionDayEngine` 나누기 (백업 엔진·정지 맥락 분류·기기 기준값·예상 경로) | 24,842줄 | 의존 7개를 줄인다 | 백업 엔진은 백업 형식과 맞닿아 있다. 형식은 그대로 두고 코드만 옮겨도 시험을 먼저 패키지로 옮겨야 안전하다. 모듈 수 한도에 걸린다 | **나누기 전에 시험부터 패키지로** |
| E | 배럴 제거(`TaptionPlanEngine`, `@_exported import`) | — | 의존이 파일마다 보인다 | 로드맵 Phase 3에 이미 있다 | 로드맵대로 |
| F | 밖에서 쓰는 라이브러리(따로 저장소·버전) | — | 다른 앱이 쓸 수 있다 | 지금 쓰는 곳이 이 앱 하나다. 저장소를 나누면 공개 API·버전·릴리스가 늘고, 공개 저장소라 실수로 내보낼 위험도 커진다 | **하지 않음**. 후보만 표시 |

**F의 후보**(앱 의존이 없는 패키지): `TaptionMapCache`, `SeasonPackKit`, `TaptionRouteEngine`, `TaptionTripShare`, `TaptionLedgerCore`. 다른 프로젝트가 실제로 쓰겠다고 할 때 그 하나만 따로 뺀다. 그때까지는 이 저장소의 로컬 패키지로 둔다.

## 4. 권하는 순서

끝난 것(2026-12-12): ① 하루 판정·이동 수단 시험 97건을 패키지로(PKG1212A02). ② 재생 배속·줌 계산을 `TaptionMapHomeKit`으로(PKG1212A03). 줌 계산은 `TaptionPlanCore`와 Foundation만으로 옮길 수 있어 경계 규칙에 새 칸을 만들지 않았다. 지도 좌표 계산(`centerPreservingAnchor`, MapKit)만 앱에 남겼다.

남은 순서:

1. **A 앱 그룹 공유.** 위젯이 쓰는 저장소 부분만 잘라낸 뒤 옮긴다. 위젯·Watch·공유 확장 빌드를 모두 확인한다.
2. **C 흩어진 순수 파일 — 확인 결과 대부분 남김(PKG1212A04).** 파일마다 의존을 다시 재 보니, 깔끔히 옮겨지는 것은 `TripShareSidecar`(→ `TaptionTripShare`) 하나였다. 나머지는 앱 접착 코드라 옮기지 않는다.
   - `LedgerTrips`: `LedgerBook`(앱 싱글턴) 확장. 「여행 경비」 줄은 앱 언어 타입 `MapHomeLanguage`를 쓴다.
   - `LedgerTollGate`: `LedgerBook.shared` 저장, 카카오 길찾기 연결, 캐시 파일·UserDefaults.
   - `AssistantRecordQueryEngine`: `MapHomeRecordSearch`·`MapHomeCalendarTimeKind`(앱)와 엔진 입구 `TaptionPlanEngine`을 쓴다. `TaptionAssistant`는 엔진을 모르는 규칙(경계 3번)에 걸린다.
   - `TripShareMapping`: 앱 모델과 공유 모델을 잇는 어댑터. `TaptionTripShare`는 의존 없는 패키지로 둔다.
   - `AppleWatchMenuPolicy`: 화면 문구(한·영)를 품고, 연결 상태 타입이 WatchConnectivity 파일에 있다. 옮기려면 번역 경로와 위젯·Watch 타깃 문구를 함께 바꿔야 해서 얻는 것보다 위험이 크다.
3. 그 뒤 B2, D 나누기를 다시 잰다. 모듈 수는 지금 17(B1 포함)에 A를 더하면 18이다. 한도 20 안이다.

단계마다 `docs/ARCHITECTURE_V2.md` 5절 순서(새 패키지 만들기 → `git mv` → 프로젝트 연결 → 경계 검사·CI 목록 → 번역 경로 → 검증)를 따른다. 파일·타입 삭제는 따로 승인을 받는다.

## 5. 다시 볼 때

- 앱 시험 한 번이 다시 30분을 넘으면, D(DayEngine 나누기)를 앞당긴다.
- 위젯이나 Watch에 새 화면이 붙을 때마다, A에 넣을지 본다.
- 두 번째 앱(예: 다른 프로젝트)이 같은 계산을 쓰려 하면, F 후보 중 그것만 따로 저장소로 뺀다.
