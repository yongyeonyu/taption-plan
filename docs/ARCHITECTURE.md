# 구조·저장소·성능

지금 상태: 2026-12-14, `main` `dfcd18e2` (TestFlight 421 내부·외부 베타). 구조·저장소·성능의 지금 기준과 남은 일을 이 문서 하나에 적는다. 끝난 일의 과정과 전후 수치는 Git 기록(`git log --grep=<ID>`)과 `test.md` `## 검증 기록`에 있다. 요청 색인의 정본은 `test.md` `## 남은 작업`이고, 5절은 그중 구조·저장소·성능 몫과 아직 색인에 없는 것을 모았다.

2026-12-14에 옛 문서 10개를 합쳤다: `ARCHITECTURE_ROADMAP`·`ARCHITECTURE_V2`·`STRUCTURE_PERFORMANCE`·`PERFORMANCE_PLAN`·`DATA_PIPELINE`·`REFACTOR_TOP20`·`TECH_DEBT_20261212`·`PACKAGING_REVIEW_20261212`·`CODE_REVIEW_20261124`·`PROPOSALS`. 옛 본문은 `git show 428cde8e:docs/<이름>.md`로 본다.

규칙은 문서가 아니라 스크립트가 지킨다. `scripts/check-app-engine-import-boundary.sh`(경계)와 `scripts/architecture-metrics.py --check docs/architecture-baseline.json`(크기·위험·부채)이 CI `packages`·`architecture` 잡에서 돈다. `AGENTS.md` 4절의 대표 결정(성능 상한·백업 형식·6자리 PIN·좌표 예외 등)은 여기서 되풀이하지 않는다.

---

## 1. 지금 구조

### 1-1. 계층

아래로만 의존한다. 위 계층이 아래를 알고, 아래는 위를 모른다.

| 계층 | 무엇 | 어디 |
|---|---|---|
| 앱 셸 | 시작·권한·잠금·탭·시트 | `TaptionPlan/TaptionPlanApp.swift`, `TaptionPlan/UI/AppShell*` |
| 화면 | SwiftUI 뷰, 화면 상태, `AppModel`(확장 파일 39개) | `TaptionPlan/UI/`(342파일 116,782줄, 그중 지도 홈 `MapHome*` 172파일 67,749줄), `TaptionPlan/UX/`(53파일 18,856줄) |
| 앱 어댑터 | 기기 프레임워크(HealthKit·CoreLocation·CoreMotion·MapKit·MapLibre·Vision·EventKit·SwiftData)와 네트워크를 값으로 바꾼다 | `TaptionPlan/Core/`(100파일 30,530줄) |
| 패키지 | 판단·저장·공유 코드(1-2) | `Packages/` 18개, 원본 약 86,000줄 |
| 확장 타깃 | 위젯·Watch·Watch 위젯·공유 확장 | `TaptionPlanWidget`, `TaptionPlanWatch`, `TaptionPlanWatchWidget`, `TaptionPlanShare` |

### 1-2. 패키지

줄 수는 `Sources`/`Tests`(2026-12-14).

| 묶음 | 패키지 | 역할 | 원본/시험 |
|---|---|---|---:|
| 도메인 값 | `TaptionPlanCore` | 기록·시간 구간·저장 계약·`URLRequest.bearer`, Watch용 V3 저장소(`DayStoreV3*`), `CSQLite` | 5,227 / 2,807 |
| | `TaptionLedgerCore` | 가계부 값 타입·정산 계산 | 903 / 710 |
| 저장·공유 모델 | `TaptionPlanStore` | SQLite 정본 `TaptionStoreV2`, 스냅샷 `TaptionDataSnapshot`·`PlanDataRepository`, 품질 계수 | 14,358 / 2,847 |
| | `TaptionWatchSync` | Watch 동기 값(+ `TaptionWatchBehaviorML`, Watch만 링크) | 5,433 / 1,165 |
| 엔진(순수 계산) | `TaptionClassifierEngine` · `TaptionActivityEngine` · `TaptionRouteEngine` | 분류·활동·경로 | 1,675/491 · 2,552/1,264 · 3,957/2,028 |
| | `TaptionPlanEngine` | 위 셋과 `TaptionPlanCore`를 `@_exported`로 다시 내보내는 예전 배럴(4줄, 앱·하루 엔진에서 참조 제거, 파일은 삭제 승인 대기) | 4 / 14 |
| 앱 로직 | `TaptionDayEngine` | 하루 판정·백업 엔진·정지 맥락 분류·예상 경로 | 24,887 / 2,031 |
| | `TaptionTransit` | 이동 수단·지하철 | 5,663 / 1,870 |
| | `TaptionLedgerRules` | 가계부 규칙·결제 문자 읽기 | 2,427 / 420 |
| | `TaptionDiagnostics` | 진단 로그 입구 `TaptionDiagnosticsLog`(`record`·`attempt`) | 1,082 / 92 |
| | `TaptionMapCache` | 오프라인 벡터 타일 캐시 본체 | 445 / 325 |
| | `TaptionMapHomeKit` | 지도 홈 재생 배속·줌 계산 | 767 / 334 |
| 위젯 공유 | `TaptionWidgetKit` | 앱 그룹 저장·위젯 페이로드·Live Activity 속성·고양이 그림(iOS 전용) | 2,990 / 663 |
| 따로 선 것 | `TaptionAssistant` | AI: `TaptionRules`·`TaptionAssistantProtocol`·`TaptionAssistantKit`(`RelayCall`). 화면 타깃 `TaptionAssistantUI`는 아직 없음 | 5,756 / 1,392 |
| | `TaptionTripShare` | 여행 공유 규약·암호·정산(+ `TaptionTripShareTesting`) | 4,354 / 2,118 |
| | `SeasonPackKit` | 시즌 팩 화면(대표 결정, `AGENTS.md` 4절) | 3,733 / 1,672 |

### 1-3. 의존 방향 (`Package.swift` 기준)

```
의존 없음: TaptionPlanCore, TaptionLedgerCore, TaptionMapCache, TaptionRouteEngine, TaptionTripShare, SeasonPackKit
TaptionWatchSync        → PlanCore
TaptionMapHomeKit       → PlanCore
TaptionClassifierEngine → PlanCore
TaptionActivityEngine   → ClassifierEngine
TaptionPlanEngine       → PlanCore, ActivityEngine, RouteEngine, ClassifierEngine
TaptionPlanStore        → PlanCore, WatchSync
TaptionDiagnostics      → PlanCore, PlanStore, WatchSync
TaptionTransit          → PlanCore, PlanStore, WatchSync
TaptionAssistant        → PlanCore, PlanStore, WatchSync, LedgerCore
TaptionWidgetKit        → PlanCore, PlanStore, Diagnostics, WatchSync
TaptionDayEngine        → PlanCore, ActivityEngine, RouteEngine, ClassifierEngine, PlanStore, WatchSync, Transit, Diagnostics, Assistant(TaptionRules)
TaptionLedgerRules      → LedgerCore, PlanCore, PlanStore, DayEngine, WatchSync, Assistant(Rules·Protocol)
```

앱 `TaptionPlan/Core/` 18개 파일, 앱 시험 12개 파일과 `TaptionDayEngine` 원본 80개 파일의 배럴 import를 정리했다. 각 엔진을 직접 의존하도록 앱 타깃과 하루 엔진의 `Package.swift`를 바꿨고, 배럴 import는 독립 배럴 패키지의 자체 시험 1곳에 남아 있다.

앱은 패키지를 파일마다 import하지 않고 한 곳의 `@_exported import`로 모듈 전체에 보인다: `Core/FeatureModels.swift`(PlanCore·PlanStore·Diagnostics·WidgetKit, 앱·위젯), `Core/LedgerCore.swift`(LedgerCore·Transit·DayEngine·LedgerRules), `Core/OfflineVectorTileCache.swift`(MapCache), `Core/MapHomeWBSPlayback.swift`(MapHomeKit), `Core/WatchSyncModels.swift`(WatchSync), `Core/TaptionStoreRepository.swift`(PlanStore), `Core/AssistantRuleStore.swift`(TaptionRules), `UI/TripRelay.swift`(AssistantKit), `UI/AssistantCommands.swift`(AssistantProtocol).

여러 타깃이 함께 컴파일하는 앱 파일이 아직 8개다: `FeatureModels`·`PlanRepository`·`TaptionStoreRepository`·`LiveActivityStopIntent`(앱+위젯), `FlightShareStore`(앱+공유 확장), `WatchSyncModels`(4타깃), `WatchDayDatabase`·`WatchWidgetShared`(Watch+Watch 위젯).

### 1-4. 경계 검사 (`scripts/check-app-engine-import-boundary.sh`)

1. 앱 소스에서 구체 엔진(`TaptionRouteEngine`·`TaptionActivityEngine`·`TaptionClassifierEngine`)은 `Core/` 어댑터에서만 직접 import한다.
2. 앱 소스·앱 시험·`TaptionDayEngine`은 배럴 `TaptionPlanEngine`을 import하지 않는다.
3. `TaptionAssistant`는 엔진·UIKit·MapKit·Photos·AppIntents·Vision을 모른다(화면 타깃 `TaptionAssistantUI`만 SwiftUI).
4. `TaptionLedgerCore`도 같고 SwiftUI도 쓰지 않는다.
5. 앱 로직 패키지(`TaptionTransit`·`TaptionDayEngine`·`TaptionDiagnostics`·`TaptionLedgerRules`·`TaptionMapCache`·`TaptionMapHomeKit`)는 화면·기기 프레임워크(SwiftUI·UIKit·MapKit·MapLibre·Photos·Vision·WidgetKit·ActivityKit·SwiftData·CoreLocation·CoreMotion·HealthKit·EventKit·AppIntents)를 모른다.
6. `TaptionWidgetKit`은 엔진·지도·AI 모듈을 모른다. iOS 전용이라 CI `packages`(맥 `swift test`)가 아니라 `app-tests` 잡의 시뮬레이터 `xcodebuild test`로 돈다.

스크립트가 막지 않지만 지킬 것: 저장 형식(백업·DayStore·SwiftData 모델·앱 그룹 키)은 옮기거나 이름을 바꾸지 않는다. 파일 하나는 1,200줄 안. 모듈은 20개를 넘기지 않는다(4절).

### 1-5. 지표 기준선 (`docs/architecture-baseline.json`)

측정 대상은 제품 소스만이다(`TaptionPlan`·위젯·Watch·`Packages`, 시험·`.build` 제외). `--check`는 아래 값이 기준선보다 **늘면** 실패하고, 줄이지 않아도 실패하지 않는다. 목표는 `--progress`로 보여 주기만 한다.

| 지표 | 기준선(2026-12-13) | 목표 | 뜻 |
|---|---:|---:|---|
| 가장 큰 파일 | 1,200줄(예산 상한, 동결 목록 비어 있음) | ≤1,200 | 넘는 새 파일이 생기면 실패 |
| 가장 큰 타입 | 1,192줄(`MapHomeNLEClipEditor`) | ≤1,500 | 달성. 기준선 파일도 2026-12-14에 현재 값(1,200·1,192)으로 조임 |
| `Task.detached` | 30 | 0 | 구조화되지 않은 동시성 |
| `@unchecked Sendable` | 18 | 0 | 남은 것은 SQLite 연결·파일 잠금·로거·Apple 델리게이트 등 |
| `nonisolated(unsafe)` | 5 | 0 | |
| `DispatchQueue.main` | 7 | 0 | |
| `fatalError` / `try!` | 2 / 0 | 0 | |
| `try?` | 1,087 | 줄이기 | 저장·파일·네트워크만 고친다 |
| `static var` | 310 | 줄이기 | |
| `UserDefaults.standard` | 29 | 여기서 멈춤 | 남은 것은 표준 저장소여야 하는 곳(시스템 언어 키 등) |
| `JSONSerialization` | 64 | 줄이기 | 바깥 API(위키·버스·카카오)는 사전 읽기가 안전해 남김 |
| `URLRequest(` | 14 | 여기서 멈춤 | 남은 것은 바깥 서비스 |
| `AnyView` | 36 | 여기서 멈춤 | 지도 홈 묶음 사이 약 20곳은 일부러 넣은 성능 고침(PRF1210A06) |
| 빈 `catch {}` | 4 | 0 | |

기준선은 지표가 좋아졌을 때만 `--write-baseline`으로 다시 쓰고, 커밋 메시지에 지표 변화를 적는다(예: `URLRequest 직접 생성 21→14`). 나쁜 방향으로 쓰면 게이트가 무의미해진다. `type_sizes`는 중괄호 짝으로 세므로 ±수 줄 오차가 있다.

---

## 2. 데이터 경로

### 2-1. 정본

- SQLite가 정본이다(`AGENTS.md` 3절). 앱 그룹 컨테이너에 파일 둘: `taption-store.sqlite`(표 `readings`·`records`·`raw_events`·`sealed_days`·`meta`)와 `taption-memos.sqlite`(메모).
- 아이폰에서 쓰는 actor는 `TaptionStoreV2`(`TaptionPlanStore`) 하나다. 센서는 `SensorDataServices`, Watch 요약·가속도는 `PlanDayDatabase`(→ `raw_events`), 스냅샷 기록은 `TaptionStoreRepository`가 이 actor로 쓴다. V3 actor `TaptionPlanV3Store`(`TaptionPlanCore`)는 Watch `WatchDayDatabase`만 만들고, 앱은 `projectionVersion`만 읽는다.
- `records`: `(kind, id)` 키, `origin`(`auto`·`user`·`imported`), `deleted` 삭제 표시, 본문 `body`는 압축 안 한 JSON 글자. `readings`: 센서 열(약 60열)과 `extra`. 센서 원본에는 삭제 표시를 두지 않고 전체 삭제로만 지운다. `sealed_days`는 확정 요약(LZFSE).

### 2-2. 저장 파이프라인

```
수집                       저장(정본, taption-store.sqlite)          파생(메모리)           보관
CLLocation·CoreMotion  ─→ readings (센서 열 + extra)            ─→ 하루 투영·지도 캐시 ─→ sealed_days (LZFSE)
HealthKit 표본         ─→ records kind `healthkit-sample`                              ─→ 백업: 하루·월 단위 스트리밍,
Watch 요약·가속도      ─→ raw_events (불변, provenance)                                   청크 암호화, 검증 재읽기 1회
사용자·자동 기록       ─→ records (JSON body, 삭제 표시)
```

- 쓰기: `appendImmutableReadings` → 열 코덱(JSON 0통과, DPL1024A01 P1). 같은 id에 다른 내용이면 거부한다(`readingConflict`).
- 시작 읽기(PRF1210A02): 종류마다 따로 묻는다(`readRecentRows`·`rowsByKind`). 살아 있는 행만 담는 부분 색인 `records_live_kind_start`(`deleted = 0`). 장소·층 이동은 최근 8일(적으면 200행)만 먼저 읽고 옛 이력은 첫 화면 뒤 읽기 전용 연결로 합친다(`loadRecentFirst`·`loadDeferredHistory`). 열 때 `sqlite_stat1`이 있으면 지우고 `PRAGMA optimize`는 부르지 않는다(통계가 생기면 표 전체를 훑는 계획으로 바뀜).
- 스냅샷에 종류를 더하면 `TaptionStoreRepository.Kind`에도 넣는다. 빠뜨리면 그 행이 조용히 적재에서 빠진다.
- 삭제 표시: 날씨는 표시 없이 바로 지운다(`kindsWithoutTombstones`, PRF1210A05). 자동 기록의 표시는 30일 뒤 한가할 때 지운다(`autoTombstoneRetention`). 사용자·가져온 기록의 표시는 옛 백업 복원 때 되살아나지 않게 남긴다.
- PAR1221A01 · 셸은 화면 단위 `@StateObject`로 모델과 이용권 컨트롤러를 보유해 부모 갱신 때 중복 생성을 피한다(RVW1124A01 A1). 날짜별 재분류는 실패·취소·오늘 원본 부족을 완료로 기록하지 않는다. 같은 입력 지문에서도 실패 뒤 한 번 재계산하고 완료 뒤 건너뛰는 분기를 시험한다(REF1130A02).
- 품질 계수(스키마 무변경, `TaptionStoreQuality`): G1 열 강등 `store_column_demoted`, G2 해독 실패 `store_row_unreadable`, G4 `day` 불일치 `store_day_drift`. 쓰기 충돌(G3)은 살아 있는 경로가 이미 던지거나 세서 게이트를 두지 않는다.

### 2-3. 원칙

1. 정본은 좁게, 파생은 넓게. 저장은 사실만.
2. 조용한 손실 금지. 버린 행·강등된 열·무시한 충돌은 센다.
3. 한 번에 한 단계, 단계마다 되돌릴 수 있게. 백업 형식은 바꾸지 않고 읽기 경로만 바꾼다.
4. 측정 없이 최적화하지 않는다. 시작 시간은 코덱 벤치가 아니라 실기기 `repository_local_load`의 `rows`·`read_ms`를 먼저 본다(2026-10-27: 읽은 행의 97.9%가 버려지던 `healthkit-sample`이었고, 시뮬레이터 표본 DB에는 그 행이 없었다).

하지 않을 것(측정 근거, DPL1024A01): `readings(day, ts)` 색인(부르는 곳 없음, +16.2MB), 핫 열 커버링 색인(+76.5MB로 하루 0.15ms), `PRAGMA` 조정(`synchronous=NORMAL`·WAL·`secure_delete=ON` 이미 켬), 백업 검증 재읽기 제거, 열 위치 사전 조회 제거(0.8ms, 손으로 쓴 `init(from:)` 위험).

측정 도구: `scripts/pipeline-bench.py --rows 525600`(질의·색인), `swift scripts/codec-proxy-bench.swift 20000`(코덱), `TaptionStoreColumnCodingTests/testReadPathBreakdown`(읽기 분해). 최적화 빌드로 잴 때 `-configuration Release`는 모듈·에셋 오류로 실패하므로 Debug에 `SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule`을 준다. 백업 디코더는 `scripts/taption-backup-decode.py`.

---

## 3. 성능 기준과 최신 수치 (아이폰 11 Pro)

### 3-1. 측정 조건

- 기기: 아이폰 11 Pro(60Hz), USB, 대표의 실제 기록 그대로. 시뮬레이터·Debug 수치는 같은 표에 넣지 않는다.
- 판: Release + `-D BENCH` + `ENABLE_CODE_COVERAGE=NO`. 스킴으로 `xcodebuild build`를 하면 Release에도 커버리지 계측이 붙는다(PRF1213A05 전의 판은 절대값이 크다. 같은 판끼리 번갈아 잰 비교는 유효).
- 실행: `devicectl device process launch --console --terminate-existing com.taption.plan -- <인자>`로 `PRFBENCH` 줄(숫자만)을 받는다. 항목마다 3회 이상, 가운데 값과 범위. 기록 내용·좌표·장소 이름은 남기지 않는다.
- 순서: 같은 판에서 고치기 전 동작(`-benchBefore=<이름>`)과 번갈아 잰다. 범위가 겹치면 되돌린다. 한 변경 = 한 커밋, 측정 보조 코드는 판단 뒤 지운다.
- 도구: `MapHomePerfBench`(`UI/MapHomeInteractionMonitor.swift`, `#if DEBUG || BENCH`), `scripts/perf-bench.sh`, `scripts/perf-launch.sh`(콜드 실행만), 메인 스레드 표본기 `-benchSample`(Instruments가 기기를 「오프라인」으로 봄), `-benchOnly=idle,date,open,playback,panels`, `-benchDateDays=10,25,60`, `-benchLaunchDaysAgo=1`, 시즌 팩 `-seasonHide`·`-seasonSnowCount`.
- 함정: `-benchMapStyle`은 화면을 다시 만들어 `.task`를 취소한다(`-mapHomeAutoLandStyleState x`로 막음). `-mapHomeFogStrength off`는 값이 남으니 측정마다 `light`를 함께 준다. 설치 직후 한두 번은 디스크에서 읽어 느리다(따로 적는다). 맥 부하에 흔들리니 배율과 방향만 본다.

### 3-2. 합격선과 최신 값

60Hz라 한 프레임은 16.7ms. 「끊김」은 틱 간격 20ms 초과, 「크게 끊김」은 40ms 초과.

| # | 항목 | 합격선(가운데 값) | 최신 | 판정 | 근거 |
|---|---|---|---|---|---|
| 1 | 콜드 실행 → 홈 준비(`launch ready_ms`) | 3,000ms 이하 | 1,351ms(시작 화면 걷힘 약 1,050ms) | 합격 | PRF1213A05·PRF1210A08 |
| 2 | 대기 CPU, 10초 | 전체 1,500ms 이하 | 전체 2,203 · 메인 1,466 | 미달 | PRF1213A01 |
| 3 | 날짜 바꾸기 | 읽힘 처음 1,000·다시 300ms, 크게 끊김 3 이하 | 첫 프레임 113~117ms, 크게 끊김 1~2(읽힘 ms는 최근 기록 없음) | 끊김 합격 | PRF1213A06·A07 |
| 4 | 시간 끌기, 6초 | 342프레임 이상, 크게 끊김 0 | 356 | 합격 | PRF1213A01 |
| 5 | 지도 끌기, 12초 | 648프레임 이상, 크게 끊김 2 이하 | 718 | 합격 | PRF1213A01 |
| 6 | 화면 다시 열기 최대 간격 | 50ms 이하 | 가계부 115 · 여행 67~70 | 미달 | PRF1213A08·PRF1211A03 |
| 7 | 하루 재생 | 20ms 넘는 틱 5% 이하 | 긴 날로 다시 재지 않음 | – | |
| 8 | 메모리 최고치 | 500MB 이하 | 338MB | 합격 | PRF1210A02 |
| 9 | 날짜 바꾼 뒤 4초 메인 CPU | 1,200ms 이하 | 907~932ms | 합격 | PRF1213A06 |

못 재는 것: 손가락 핀치 줌, 사이드바 손짓 판정 자체, 120Hz(이 기기는 60Hz), 이동 중 GPS, 시트 닫기·목록 스크롤·저장 디스크 쓰기.

### 3-3. 다시 하지 않을 것 (새 근거가 있을 때만)

- 재 보고 효과가 없어 되돌린 것: 시간 레일 구간 기억, 첫 읽기 미리 걸기(PRF1117A01), 기록 미리 읽기(PRF1130A04), 「장소 나중에 읽기」 스냅샷(PRF1130A02), 고른 날 센서 원본 미리 읽기(PRF1130A05), 날씨 다시 풀기 메인 밖·언어 설정 한 번 열기(PRF1117A02), 가계부 `LedgerTintKeeper`·`LedgerMonthSummaryCache`, 기록을 다 읽은 뒤 지도 홈 한 번에 올리기(PRF1210A07), 화랑이를 뒤 스레드 비트맵 층으로(PRF1213A01: 메인 −81%, 전체 +29%).
- 문제가 아니었던 것: 같은 값 대입의 무효화(`@Observable`이 이미 거름 — `setIfChanged` 만들지 않음), `snapshot.didSet` 비교, 행 묶음 JSON 해석(8%), `AppModel.init`(3.8ms), 지도 엔진 적재(앱 초기화 58ms 안, PRF1213A05).
- 성능 안으로 하지 않는 것: `AppModel` 스냅샷을 필드별로 관찰(읽는 곳 500곳 이상), `AppModel` 분해(`@Observable`이 속성 단위로 추적해 무효화가 줄지 않음 — 정리 안으로만 남음).
- Apple 지도 타일은 저장하지 않는다(`AGENTS.md` 3절).

---

## 4. 결정 기록

대표 결정은 「대표」, 문서·검토에서 정해 지금도 따르는 것은 「채택」.

| 날짜 | 결정 | 왜 | 근거 |
|---|---|---|---|
| 2026-10-24 | 채택: 마이크로서비스·멀티레포, TCA·단일 리듀서, 전체 재작성, 폴더 재정렬은 하지 않는다 | 단일 앱에 네트워크 경계만 늘고, 테스트·뷰를 다 고쳐야 하며, 동작하는 지식(수면 추론·센서 융합·백업 형식)이 사라진다 | 옛 로드맵 7절 |
| 2026-10-24 | 채택: strict concurrency를 「켠다」는 제안은 틀렸다 | 이미 `SWIFT_VERSION = 6.0`. 문제는 손으로 연 탈출구(1-5)다 | 옛 로드맵 F5 |
| 2026-10-24 | 채택: 모듈은 20개를 넘기지 않는다. 이음매가 확인된 곳만 자른다 | 모르는 경계를 자르면 두 번 일한다 | 옛 로드맵 7절, PKG1212A01 |
| 2026-11-08 | 채택: 도메인 모델은 `TaptionPlanCore`(스냅샷·저장소는 순환을 피해 `TaptionPlanStore`)에 `public`으로 둔다. `Codable` 표현은 바이트 그대로 | 어댑터 2,385줄이 타입 번역만 했다. `public`은 계약이라 옮길 때 모양을 확정한다 | ADR-001, RFA1102A01 |
| 2026-11-08 | 채택: `SensorReading`(800바이트) 박스 COW는 측정 없이 넣지 않는다 | 정렬·필터는 10~33배 빠르지만 필드 순회 2배 느리고, `@unchecked Sendable`이 늘어 게이트가 실패한다 | RFA1102A01 |
| 2026-11-11 | 대표: 경로 색 테라코타는 「백자」 지도에서만 | 도로·땅은 가라앉히고 내 경로를 가장 뚜렷하게(지도 색 원칙) | RTC1111A01 |
| 2026-11-11 | 대표: DB 경량화는 아이폰 11에서 먼저 재고 정한다 | 실제 표별 크기를 모른다 | DBM1111A01 |
| 2026-11-11 | 대표: AI가 지우는 명령은 한 번에 20개 넘을 때만 묻는다 | 지금 정책 그대로를 고름 | PLN1111A01 결정 6 |
| 2026-11-11 | 대표: 취소 문자는 원래 기록에 「취소됨」 표시하고 합계에서 뺀다. 급여 낱말이 있는 입금만 수입, 이체는 등록한 내 계좌로 가른다 | 대표 선택(객관식) | LCN1111A01·LIN1111A01 |
| 2026-11-11 | 대표: 앱을 열 때 질문은 다 묻되 「나중에 확인」을 누르면 그날은 안 띄우고 왼쪽 위 아이콘으로 표시 | 대표 선택(객관식) | LPR1111A01 |
| 2026-11-11 | 대표: 가계부 「확인 필요」는 메모 패널 「지출」 탭 위 띠. UI 다듬기는 그림자·칩·얇은 선·목록 글자·모서리 네 단계를 전 화면에 | 대표 선택(객관식) | LRV1111A01·UIR1111A01 |
| 2026-11-14 | 대표: AI 기능은 `Packages/TaptionAssistant`로 옮긴다. 패키지는 `AppModel`·`MapHomeView`·`LedgerBook`·엔진을 모르고 앱이 호스트 프로토콜로 잇는다 | 동작 하나에 11곳을 고치고 시험이 시뮬레이터에서만 돌았다 | ADR-005, `docs/AI_SERVER_PLAN.md` |
| 2026-11-16 | 대표: 성능은 아이폰 11 Pro에서 수치로 재고 영향이 큰 것부터. 동작·화면·저장·백업 형식은 바꾸지 않는다 | 대표 지시 「아이폰 11로 성능 테스트 및 벤치마킹」 | PRF1116A01 |
| 2026-11-25 | 대표: 홈 시트 표시 불리언 29개를 enum 하나로 묶지 않는다(「묶지 마」) | 한 번 묶었다 되돌림(`bb3acc82` → `2eca040d`). 두 시트가 동시에 뜨는 장면이 확인되기 전에는 다시 제안하지 않는다 | RFT1125A03 |
| 2026-12-03 | 대표: 동작 지연은 우리 코드 0.1ms와 화면 끊김 없애기 둘 다, 저장 없이 먼저. 앱 켜기는 마지막에 | 대표 지시 「전체 동작에서 딜레이가 0.1ms 이하」 | PRF1202A01 |
| 2026-12-12 | 채택: 밖에서 쓰는 라이브러리(따로 저장소·버전)는 만들지 않는다. 다른 프로젝트가 실제로 쓸 때 그 하나만 뺀다(후보: `TaptionMapCache`·`SeasonPackKit`·`TaptionRouteEngine`·`TaptionTripShare`·`TaptionLedgerCore`) | 쓰는 곳이 이 앱 하나, 공개 저장소라 내보낼 위험 | PKG1212A01 F |
| 2026-12-12 | 채택: `LedgerTrips`·`LedgerTollGate`·`AssistantRecordQueryEngine`·`TripShareMapping`·`AppleWatchMenuPolicy`는 앱 접착 코드라 앱에 둔다 | 앱 싱글턴·앱 언어 타입·엔진 입구·문구에 묶임 | PKG1212A04 |
| 2026-12-13 | 대표: 성능 고침은 모양이 그대로인 것만. 큰 작업은 측정에서 큰 것부터 | 대표 선택. 그래서 3-2의 미달 항목 일부가 남는다 | PRF1213A01 |
| 2026-12-13 | 대표: 지도 엔진(카카오·MapLibre·구글) 늦게 불러오기는 하지 않는다 | 얻는 것이 수십 ms(앱 켜기의 3% 안팎)인데 새 프레임워크 타깃·`dlopen`이 필요 | PRF1213A05 |
| 2026-12-14 | 대표: 옛 여행 화면 코드(`TravelPlanBand`·`MapHomeRailPlanSpan`, `TripImportSheet.travelPlanBand`)는 그대로 둔다 | 대표 선택. 단위 시험(`TravelPlanBandTests`)이 있는 순수 계산이다 | DEC1214A01(RFT1116A02) |
| 2026-12-14 | 대표: 앱 켜기의 구매 확인 순서는 그대로. 삭제 표시는 쌓이는 원인을 고치고 오래된 표시를 정리(백업 형식 그대로) | 대표 선택. 정리는 SML1214A01(PRF1214A01)에서 함 | DEC1214A01(PRF1210A02) |
| 2026-12-14 | 대표: 아이폰 11에 대표 백업을 복원해 DB 크기를 재도 된다(잰 뒤 앱 자료를 지워 원래대로, 백업 비밀번호는 대표가 직접) | 아이폰 11 앱 컨테이너에 저장소가 없어 복원해야 잴 수 있다 | DEC1214A01(DBM1111A01) |
| 2026-12-14 | 대표: 120Hz는 지원해야 한다. 프레임 측정은 대표가 기기로 함께 | 대표 「120 지원해야 하는데… 저녁에 테스트 가능」 | DEC1214A01 |

| 2026-12-14 | 채택: 저장소 쓰기 경계는 「아이폰 `TaptionStoreV2` ↔ Watch `TaptionPlanV3Store`」로 확정(ADR-004). 옛 로드맵의 「V2·V3 쓰기 경로 이중화」 전제는 아이폰이 `TaptionStoreV2` 하나로 통합되며 해소됨 | 코드 확인: `TaptionPlanV3Store` 인스턴스는 `WatchDayDatabase`만 생성하고 아이폰은 `projectionVersion` 상수만 참조 | ADR-004, STO1019B01 |

제안 상태로 남은 결정(대표 승인 전): ADR-002 독립 배럴 패키지 파일 삭제, ADR-003 `AppModel` 조립 — 5절.

---

## 5. 남은 일

한 줄은 `ID · 할 일 · 막힌 이유`. 막힌 이유의 표기는 `test.md`와 같다: 대표 결정 · 대표 몫 · 실기기 · 승인 · 코드 · 자료.

### 5-1. 높음

- PRF1210A05 · 코드 개선 반영(PRF1215A01: 예보 ID 재사용·콜드 시작 워터마크·첫 그리기 전 비핵심 작업 양보·중복 호출 통합). 아이폰 11 Pro 실기기 콜드 실행 5회 실측 남음 · 실기기
- PRF1210A09 · 코드 개선 반영(PRF1215A01: 벡터 지도 4개 소스 차분 갱신·카메라 먼저 적용·패스 내 `publishViewport` 1회 통합). 아이폰 11 Pro 날짜 전환 틱 실측 남음 · 실기기
- DBM1111A01 · 실제 DB 표·종류별 바이트(`dbstat`)를 재고 가장 큰 것부터 줄이는 안을 다시 낸다(재기만, 형식 그대로). 2-x 경량화의 전제 · 실기기(대표 백업 복원, 비밀번호는 대표)
- PRF1101A01·SHT1102A01·CTR1103A02·OPT1102A01·LAG1120A01 · 120Hz 프레임 측정과 시즌 팩 120Hz 체감 · 실기기(대표와 함께)
- RVW1124A01 M7 · SDK 키 등록 거절·키 없음의 Apple 폴백 및 표시 완료(GML1219A01). SDK 등록 뒤 원격 서버 인증 실패는 공식 완료 delegate로 판별할 수 없어서 실기기 확인과 별도 판정 방법이 필요 · 자료 대기

### 5-2. 중간

- PLN1111A01 1-1·TDB1212A01 14 · 배럴 `TaptionPlanEngine` 없애기(ADR-002): 앱 `Core/` 18개 파일·앱 시험 12개 파일·`TaptionDayEngine` 80개 파일의 직접 import 전환 및 경계 검사 수정까지 반영. 앱·앱 시험·하루 엔진의 배럴 import 0건, Swift 문법 파싱 및 경계 검사 통과. Debug 빌드·관련 선택 시험 통과. 독립 배럴 패키지는 삭제 승인 대기
- TDB1212A01 5·PLN1111A01 1-7 · 탈출구 줄이기: `Task.detached` 30(이유가 주석에 없는 것부터, 약 14곳은 호출자 취소가 전달되지 않음), `@unchecked Sendable` 18, `nonisolated(unsafe)` 5, `DispatchQueue.main` 7, `fatalError` 2 · 코드, 대표 결정(취소 시점이 바뀌는 것)
- TDB1212A01 4 · 개인 기록 삭제 11개 파일과 시즌 팩 메모 저장을 `TaptionDiagnosticsLog.removeItemIfPresent`/`attempt`로 전환 완료(TDB1215A01, PIN 저장 유지). 나머지 임시 영상/캐시 `try?`는 화면별 정리 때 이어감 · 코드
- TDB1212A01 3 · 제품 코드에 시계를 주입해 고정 시간에 기대는 시험(`FeatureEngineTests+Sensors` 200~700ms, `TripShareLedgerTests` 1.3초)을 고친다. 앱 타입이 없는 시험은 패키지로, 공용 스텁(`Phase3RelayStub`)은 시험 도우미 패키지로 · 코드
- TDB1212A01 12 · 합성 원본 생성 및 15개 재생 검사를 main/매일 CI에 연결(RPL1219A03). 로컬에서 생성 1건·재생 15건 통과. 원격 CI는 공용 BYOA 패키지 미공급으로 앱 시험 전 실패(CIB1220A01); 패키지 고정 버전 공급 뒤 재검증 · 검증 기록 `test.md`
- PKG1212A01 A · 다중 타깃 파일 8개(1-3)를 패키지로. 먼저 `PlanRepository`·`TaptionStoreRepository`에서 위젯이 쓰는 부분만 자른다. 위젯·Watch·공유 확장 빌드를 모두 확인 · 코드
- DPL1024A01 D5 · 저장 시점의 `readings.day`와 현재 현지 날짜가 다른 경우에도 `dayRanges()`가 `ts` 인덱스로 현재 날짜별 범위를 구하도록 수정했다(DPL1220A01). 원본·백업 형식은 그대로이며 저장 날짜 불일치 진단도 유지한다 · 완료 근거 `test.md` DPL1220A01
- AIX1114A01·PKG1114A10·PKG1114A19·RMN1114A25 · AI 코드 패키지 이동의 나머지(`docs/AI_SERVER_PLAN.md`, 호스트 프로토콜·`TaptionAssistantUI`) · 코드, 대표 결정(P9 전 줄 수 기준선 승인)
- PRF1213A08 · 대기 전체 CPU 2,203ms/10초(합격선 1,500). 남은 몫은 집 화랑이·하늘 24fps 그리기이고 모양을 지키며 줄일 큰 몫이 없다 · 대표 결정(프레임 수를 줄일지, 합격선을 고칠지)

### 5-3. 낮음

- PRF1213A08·PRF1211A03 · 다시 열기 가계부 115ms·여행 67~70ms(합격선 50). 가계부는 줄 10개를 SwiftUI가 만드는 몫이고 줄여도 15~30ms, 모양 변화 위험 · 대표 결정(합격선 또는 모양 변화)
- PRF1213A07 · 날짜 바꾼 첫 프레임 약 113ms. 지도 본문·승차 후보 계산을 메인 밖으로 옮기면 한 프레임 늦게 보인다 · 대표 결정
- PRF1202A01 · 앱 켜기 미확인: 저장본 쓰임 비율·배터리, 잠긴 폰, 전체 삭제 끝까지 · 실기기(`test.md` 실기기 확인 목록)
- PRF1117A02 · 과거 날짜 인자 `-benchPlaybackDaysAgo=N`과 입력 경계 시험은 구현됐다. 11 Pro 852행 재생 3회 측정(DEV1221A01), 아이폰 11 집 그림 눈 확인 · 코드, 실기기
- CTR1103A02 · 애플 지도 재생의 가장 큰 비용인 안개를 실기기에서 잰다(시뮬레이터에서 끄면 44fps) · 실기기
- TDB1212A01 6 · `static var` 310: 정적 캐시는 `TaptionBoundedCache` 방식(REF1130A01)으로 모은다 · 코드
- TDB1212A01 10 · `JSONSerialization` 64 중 명령 게이트웨이·대화 쪽과 저장소 칸 변환 · 코드
- TDB1212A01 2 · `TaptionDiagnostics` 시험 보강(92 → 176줄, 14건 통과, TDB1215A01). 패키지 내보내기/iCloud 경로 추가 시험은 필요 시 · 코드
- TDB1212A01 13 · 지도 SDK 네 벌(Apple·MapLibre 6.31.0·Google 11.4.0·Kakao 2.9.4). 새 설치 기본은 카카오(한국)·구글(일본). SDK 판 올림은 이 결정 뒤 · 대표 결정
- TDB1212A01 16·PKG1212A01 B2 · 지도 홈 계산을 화면을 고칠 때마다 `TaptionMapHomeKit`으로(다음 후보: `TimeRailSegmentEngine`·`NLE*` 편집기 계산. `TimeSidebarMath`의 순수 계산은 PAR1221A01에서 이관했다) · 코드
- PKG1212A01 D · `TaptionDayEngine`(24,887줄, 의존 7개) 나누기를 다시 잰다. 시험은 162 → 2,031줄로 옮겨짐(PKG1212A02·A07). 앱 시험이 30분을 넘으면 앞당긴다 · 코드
- PKG1212A01 B3 · 장소 책 자료(`MapHomeKoreaPlaceBookData`·`PlaceBookDescriptions`, 1,611줄)를 JSON 자원으로 · 코드(번역 추출 경로와 함께)
- DPL1024A01 D6 · PAR1221A01에서 날짜 범위 양끝과 실제 조회 경로의 불일치를 검사한다. 전체 집계와 다른 조회 단위 횟수만 기록한다. 기존 공개 API의 삭제 여부는 별도로 결정한다.
- DPL1024A01 P2·P3 · `readings_hot`/`readings_body` 표 분리, 이진 코덱. 열당 비용을 없앤 지금도 하루 조회가 예산을 넘을 때만 · 자료
- PLN1111A01 2-2~2-7 · DB 경량화(`healthkit-sample` 본문, `readings` 글자 열 정수화, `extra` JSON, 오래된 달 열 형식, 백업 조각 LZMA, 옛 설치 `VACUUM`) · 대표 결정(DBM1111A01 뒤)
- RFT1116A01 · 긴 함수 `vectorMapAnnotationOverlay`(`UI/MapHomeView+Routes.swift`, 325줄). 결과를 고정하는 시험을 먼저 · 코드
- PLN1111A01 9-1·9-2·9-3·9-6 · `DateFormatter()` 제품 소스 53곳 한곳으로, `UserDefaults` 글자 키 리터럴(`forKey: "..."`) 29곳 상수화, 시험 파일 나누기(`TimeScaleTests` 25·`LedgerTests` 30클래스), 번호 붙은 확장 파일 7개 이름(`MapHomeView+Map2`·`+Menu2`·`+Playback2`·`+Routes2`·`+Routes3`·`+Support2`·`+Support3`) · 코드
- PLN1111A01 9-4 · 거리 함수 사본(`CLLocation.distance` 4곳, haversine 1곳, 평면 근사 1곳) 정리. 구면으로 바꾸면 값이 0.5%까지 달라진다 · 대표 결정
- PLN1111A01 1-2 · `MapHomeView` 상태(`@State` 208·`@AppStorage` 25)를 기능별 `@Observable`로 · 대표 결정(기기 확인이 필요해 단계별로)
- RVW1124A01 · 참조가 시험뿐인 `MapHomeLocationButtonState`·`TripUnpinnedItemStatusList` 지우기 · 승인(타입 삭제)
- RVW1124A01 M1·A7 · 구글 지도 재생 발자국 층 겹침 순서, 위치 토글 인텐트의 위젯 프로세스 메모리 · 실기기
- RVW1124A01 · Watch에서 계획 명령을 보내는 길이 없다(`sendCommand` 삭제, CLN1124A02). Watch 역할 결정(설정은 iPhone, Watch는 백그라운드·페이스)과 맞는지 · 대표 결정(확인)
- PLN1111A01 3-1~3-9 · PAR1221A01에서 MCP 조회 필터·설명·등록부 명령 오류와 쓰기 도구 표시 시험을 보완했다. DEV1221A01에서 개별 명령 거절 사유를 MCP·REST에 반영했다. 운영 검증은 남았다. 시작 도구 `get_context`의 읽기 권한, 묶음 `send_commands` 승인·부분 실패, `wait` 비용·시간 제한은 결정 대기. resources·prompts·outputSchema 보류. APNs 무음 푸시는 PSH1114A06·A12 · 대표 결정(서버 배포·비용)
- PLN1111A01 5-3·5-6·5-8 · 목록 글자 공통화 반영. 지도 날씨와 단일 카운터는 알약, 미확인 기록은 원으로 유지한다(ICO1221A01). 시트 안 SF Symbols 굵기·크기 규칙(옛 5-4 시트 카드 0.5pt 제안은 DSR1201A01 테두리 1pt 확정으로 대체) · 코드
- PLN1111A01 5-5·5-7·5-9 · 메모·가계부·미확인 검토를 반 높이 시트로, 시트 배경 종이결, 하단 메뉴 이름 최소 크기(지금 `minimumScaleFactor(0.65)`) · 대표 결정
- PLN1111A01 6 · 지도 색 P2 「새벽 청자」·P3 「숯과 감」을 더할지, 「백자」를 새 설치 기본 지도로 삼을지(색 값은 옛 `PROPOSALS.md` 6절) · 대표 결정
- PLN1111A01 7 · 저장 후 되돌리기, 클립 닫기 확인, 메모 재저장 시 장부 수정 유지, 여행 미리보기 이동, 비밀번호·복원 안내 위치 반영. 자동 기록 표식·빈 화면·백업 안내는 화면 대조 대기. 여행 전체 지우기·백업 카드 순서는 대표 결정.
- PLN1111A01 8-3·8-6·8-9~8-12 · 자동 가계부: 발급사별 규칙표와 실제 문자 시험(대표가 표본을 줘야 함), 출처와 상관없는 중복 판정(가게 이름 포함), 고친 것에서 가게 → 분류 배우기(기기 안), 스크린샷 다시 읽기·여러 건 미리보기, 결제 문자 할부 개월 파싱(외화 원화 환산·남은 외화는 여행 가계부 구현 완료), 「마지막 결제 문자 받은 때」 표시 · 코드, 대표 결정(8-3)

### 5-4. ID 없음 (메인 세션이 ID를 붙일 것)

- (낮음) ADR-003 `AppModel` 조립: 확장 파일로 나누기(선행 단계)는 끝. 하위 모델을 의존이 적은 순서(진단 내보내기 → 앱 사용 → 백업 → Watch 연결 → 건강 → 센서 수집)로 떼고, 계획·스냅샷·실행취소는 `AppModel`에 남긴다(`AppModelHistoryEntry`는 건드리지 않음). 성능 이득은 없고 정리 안이다 · 대표 결정
- (낮음) 중계 통신·등록을 `TaptionRelayKit` 같은 패키지로(지금 앱 `UI/TripRelay.swift`, `RelayCall`만 `TaptionAssistantKit`) · 대표 결정(모듈 수)
- (낮음) 아직 재지 않은 동작: 시트 닫기·목록 스크롤·저장 디스크 쓰기 · 코드·실기기

---

## 6. 새 기능 넣는 법

1. 판단(계산)과 기기(센서·지도·화면)를 먼저 나눈다. 판단은 값만 받고 값만 돌려준다.
2. 판단은 그 영역 패키지에 넣는다(가계부 규칙 → `TaptionLedgerRules`, 이동 수단 → `TaptionTransit`, 하루 판정 → `TaptionDayEngine`, 지도 홈 계산 → `TaptionMapHomeKit`, 위젯 값 → `TaptionWidgetKit`). 앱이 쓰는 것만 `public`으로 열고 공개 init은 직접 쓴다.
3. 기기 프레임워크가 필요한 부분은 `TaptionPlan/Core/`의 얇은 어댑터에 둔다(예: `OfflineVectorTileCache.swift`는 MapLibre 가로채기만, 캐시 본체는 `TaptionMapCache`). 뷰가 엔진 타입을 쓰고 싶으면 `Core/`에 어댑터를 하나 더 만든다.
4. 화면은 `UI/`에, 화면 상태는 뷰 옆이나 `UX/`에.
5. 시험은 판단 쪽을 패키지 `swift test`로 먼저 쓰고, 화면·기기 연결만 `TaptionPlanTests`에 남긴다.
6. 새 앱 Swift 파일은 `project.pbxproj`에 손으로 등록한다(폴더 동기화 아님). 다른 가지와 덜 부딪치게 새 줄은 비슷한 파일 줄 바로 뒤에 넣는다. 영어 표가 든 파일을 옮기면 `scripts/l10n/extract.py` 경로도 고친다.

새 패키지(모듈 20개 상한 안에서): `Packages/<이름>/Package.swift`(`platforms: [.iOS(.v18), .macOS(.v15)]`, 라이브러리 하나·시험 타깃 하나) → 옮길 파일은 `git mv`, 필요한 것에 `public`·공개 init·`Sendable` → 앱 프로젝트에 로컬 패키지로 연결하고 `Core/` 한 파일에 `@_exported import` → 경계 검사 해당 목록과 CI `.github/workflows/ci.yml` `packages` 목록에 이름 → 문구가 있으면 `scripts/l10n/extract.py` 경로 표 → 검증(패키지 `swift test`, 앱 `TaptionPlanTests`, 구조 지표, 경계 검사, l10n extract→check→generate). 파일·타입 삭제는 따로 승인을 받는다.

구조만 고칠 때: 동작·저장 형식·화면·문구·접근성 식별자·번역 키는 바꾸지 않는다. 줄 범위를 그대로 새 파일로 옮기고 클래스·actor는 `extension`으로 감싼다(저장 속성은 원래 타입에). 긴 함수는 결과를 고정하는 시험을 먼저 만들고(원본에서 통과) 쪼갠다. 동작을 바꾸지 않는 정리는 기능 수정과 커밋을 나눈다.
