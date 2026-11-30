# 리팩토링 상위 20개 (RFT1116A01)

2026-11-16, `main` `b7f10e96` 기준. 동작·저장 형식·화면·문구·접근성 식별자·번역 키는 바꾸지 않고 구조만 고칩니다.

## 재는 법

대상은 `TaptionPlan/`, `Packages/*/Sources`, 위젯·Watch 타깃, `server/trip-relay/src`의 300줄 이상 파일 290개(전체 708개)입니다. 생성물·번역·시험·자원은 뺐습니다.

| 지표 | 재는 법 | 점수 |
| --- | --- | --- |
| 줄 수 | `wc -l`과 같음 | 줄 수 ÷ 1,200 × 40 (최대 100) |
| 가장 긴 함수 | 중괄호 짝으로 잰 `func`·`init`·계산 속성 길이 | 길이 ÷ 100 × 12 (최대 36) |
| 섞인 책임 | 최상위 타입 수 + 최상위 extension 수 | 개당 0.8 (최대 20) |
| 최근 수정 | `git log --since="3 months ago"`에 나온 횟수 | 회당 0.4 (최대 24) |
| 파일 안 중복 | 공백을 뺀 6줄 창이 같은 파일에서 다시 나온 횟수 | 회당 0.2 (최대 12) |

겹침은 `git diff --name-only main...<브랜치>`(`claude/*` 7개)와 각 작업 폴더의 커밋 안 된 변경으로 확인했습니다. `MapHome*`·`Travel*`·`TripShare*`·`Assistant*`·서버는 지금 변경이 없어도 다른 세션의 영역이라 「합친 뒤」로 둡니다.

새 Swift 파일은 손으로 `project.pbxproj`에 등록해야 합니다(폴더 동기화 방식 아님). `project.pbxproj`는 다른 브랜치도 고치고 있어, 새 줄은 원본 파일 줄 바로 뒤에 넣습니다.

## 표

상태: 완료 / 합친 뒤(다른 세션과 겹침) / 보류(이유) / 대기.

| # | 파일 | 줄 | 최장 함수 | 타입 | 3개월 수정 | 점수 | 문제 | 할 일 | 위험 | 겹침 | 상태 | 뒤 줄 수 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- | --- | --- | --- | --- | ---: |
| 1 | `TaptionPlan/UI/MapHomeTimeSidebar.swift` (동결) | 2,733 | 461 `sidebarBody` | 27 | 115 | 174.3 | 한도의 2.3배, 타입 25개, 본문 461줄 | 타입별 파일, 본문을 구역별로 | 중 | home-ux | 완료(파일만) RFT1125A01 — 타입 묶음 5개 파일, `sidebarBody`는 그대로 | 1,140 |
| 2 | `TaptionPlan/Core/RouteTimelineData.swift` (동결) | 2,754 | 191 `requests` | 18 | 36 | 145.3 | 값 타입·색인·예상 경로 엔진(730줄)·타임라인 엔진(1,392줄)이 한 파일 | 값·색인 / 예상 경로 엔진 / 타임라인 엔진(extension으로 둘)로 가름 | 하 | 없음 | 완료 `7dcd30c1` | 641 |
| 3 | `TaptionPlan/UI/SettingsView.swift` (동결) | 2,097 | 455 `body` | 10 | 47 | 135.9 | 본문 455줄, 한 타입 1,402줄 | 구역별 하위 뷰 파일 | 중 | mode-transition | 완료 `77dea72b`(RFT1116A02) — 연결·자주 가는 곳 extension, 장소 상세 화면 파일. `body` 455줄은 그대로 | 826 |
| 4 | `TaptionPlan/Core/PlanningEngine.swift` (동결) | 2,260 | 187 `make` | 29 | 25 | 128.4 | 서로 무관한 엔진 29개(타임라인·메모·목표·관계·날씨·수면) | 주제별 파일 5~6개 | 하 | 없음 | 완료 `d0fff0b9` | 532 |
| 5 | `Packages/TaptionPlanCore/…/DayStoreV3.swift` (동결) | 2,409 | 163 `rawEventPage` | 11 | 13 | 115.9 | actor 하나가 2,127줄 | 값 타입 파일, actor를 원본 사건·outbox·확정 하루 extension으로 | 중(사설 상태 공개 범위) | 없음 | 완료 `2e2fcbc1` | 548 |
| 6 | `TaptionPlanWatch/WatchWorkoutManager.swift` (동결) | 2,336 | 202 `startSensorCollection` | 10 | 10 | 114.7 | 클래스 1,930줄, 보관 actor·취소 도우미 동거 | 도우미 타입 파일, 클래스를 기능 extension으로 | 중(Watch는 빌드로만 확인) | 없음 | 완료 `a8fb9c48` | 972 |
| 7 | `TaptionPlan/Core/WidgetShared.swift` (동결) | 1,679 | 82 | 27 | 40 | 105.4 | 라이브 액티비티·수집 상태·위젯 엔진·고양이·공유 저장소 27개 타입 | 주제별 파일 4~5개(여러 타깃 등록) | 중(타깃 등록) | 없음 | 완료 `30b2fc48` | 458 |
| 8 | `TaptionPlan/UI/AddPlanSheet.swift` (동결) | 2,123 | 141 `body` | 8 | 8 | 98.7 | 시트 1,053줄에 편집기·화면 5개 동거 | 하위 화면별 파일, 시트는 extension으로 | 하 | 없음 | 완료 `613207a4` | 983 |
| 9 | `TaptionPlan/Core/TaptionActivityEngineAdapter.swift` (동결) | 1,872 | 121 | 7 | 30 | 94.7 | enum 하나가 1,424줄 | 잠금 엔진·색인 파일, 어댑터를 주제 extension으로 | 하 | 없음 | 완료 `4bc88223` | 777 |
| 10 | `TaptionPlan/UI/GoalsView.swift` (동결) | 1,832 | 125 | 14 | 6 | 92.5 | 목록·상세(637줄)·슬라이더·작은 부품 동거 | 상세·엔진·슬라이더·부품 파일 | 하 | 없음 | 완료 `38e15e1e` | 518 |
| 11 | `TaptionPlan/UI/MapHomeView+Support.swift` | 1,193 | 451 `presentationModifiers` | 1 | 37 | 91.4 | 시트 연결 함수 하나가 451줄, 옛 지도 여행 모드 코드 | 시트 묶음별 수정자, 죽은 코드 걷기 | 중 | home-ux, mode-transition | 완료 죽은 코드 `f2bf0878`, 가르기 `f30c27f7`(RFT1116A02) — 시트 연결을 수식어 순서 그대로 세 덩어리로 | 631 |
| 12 | `TaptionPlan/UX/AppModel.swift` | 977 | 259 `init` | 1 | 170 | 88.4 | 수정 170회, `init` 259줄 | `init`의 구독·복원 단계를 사설 함수로 | 중(초기화 순서) | 없음 | 완료 `49421478` (`init` 259→154줄) | 984 |
| 13 | `TaptionPlan/Core/WatchConnectivitySupport.swift` | 1,154 | 254 `receiveEnvelope` | 11 | 25 | 88.3 | 정책·저장소 10개와 서비스 881줄, 수신 함수 254줄 | 정책·저장소 파일, 수신 함수를 종류별로 | 중 | 없음 | 완료 — 파일 `46a96957`, `receiveEnvelope` 분리 RFT1125A05(결과 8) | 884 |
| 14 | `TaptionPlan/UI/AppShellView.swift` (동결) | 1,420 | 106 `body` | 5 | 71 | 88.1 | 한도 초과, 수정 71회 | 시작 관문·잠금 화면 분리 | 중 | mode-transition | 성능 작업 뒤(RFT1116A02 때 성능 세션이 고치는 중) | |
| 15 | `TaptionPlan/UI/MapHomeLocationPresentation.swift` | 1,199 | 102 | 11 | 63 | 86.4 | 한도 1줄 앞, 타입 11개 | 타입별 파일 | 하 | 홈 영역 | 완료 `4a319fc8`(RFT1116A02) | 168 |
| 16 | `TaptionPlan/UX/AppModel+Classification.swift` | 1,160 | 534 `performSensorTimelineRefresh` | 1 | 27 | 86.3 | 함수 하나가 534줄 | 단계별 함수로 쪼개기 | 상(하루 갱신 본줄기) | 없음 | 완료(RFT1116A03) — 먼저 `SensorTimelineRefreshTests` 7개로 결과·되돌리기·취소를 고정한 뒤, 되돌리기 값은 `SensorRefreshRollbackPoint`, 근거는 `SensorRefreshEvidence`·`SensorRouteEvidence`, 계산 결과는 `SensorDayDerivation`으로 묶어 단계 함수로 나눔. 파일: 갱신 진입·되돌리기 / `+SensorRefreshEvidence`(근거 읽기) / `+SensorRefreshRebuild`(지문 같은 날·다시 만드는 날) / `+ClassifierOutput`(하루 자동 분류) / `+SleepClassification` / `+RecordNaming`. 가장 긴 함수 534→109줄(`applyChargingInactivitySleepRecords`, 옮기기만 함), 갱신 경로에서는 74줄(`deriveSensorDay`) | 160 |
| 17 | `TaptionPlan/Core/TravelModeClassifier.swift` (동결) | 1,368 | 839 `classify` | 1 | 4 | 84.2 | 함수 하나가 839줄 | 판정 단계별 함수로 쪼개기 | 상(분류 결과) | 없음 | 완료 — 파일 `bcf9f3e6`, `classify` 단계 분리 RFT1125A04(결과 7) | 864 |
| 18 | `TaptionPlanWidget/TaptionPlanWidget.swift` | 1,162 | 148 `body` | 13 | 39 | 83.1 | 제공자·뷰·트랙·고양이·인텐트 동거 | 뷰·트랙·인텐트 파일(위젯 타깃) | 하 | 없음 | 완료 `3bbb1c97` | 175 |
| 19 | `TaptionPlanWatch/WatchConnectivityController.swift` (동결) | 1,620 | 122 | 2 | 16 | 79.6 | 클래스 하나가 1,612줄, 중복 15 | 기능 extension 파일 | 중(Watch는 빌드로만 확인) | 없음 | 완료 `078ff6ef` | 888 |
| 20 | `TaptionPlan/UI/MapHomeLiveMapPolicies.swift` | 1,188 | 75 | 31 | 27 | 79.4 | 정책 타입 31개 | 주제별 파일 | 하 | 홈 영역 | 완료 `32b99917`(RFT1116A02) | 236 |

겹치지 않는 것 14개(2·4~10·12·13·16~19), 합친 뒤 6개(1·3·11·14·15·20).

## 결과 (2026-11-16)

- 완료 13개(커밋 13개, 파일마다 하나), 보류 1개(16), 합친 뒤 6개. 동결 파일 10개가 한도 1,200줄 아래로 내려가 `docs/architecture-baseline.json`의 `frozen_files`에서 뺐습니다.
- 원본 14개 합계 줄 수 24,706 → 10,383(나머지는 새 파일 40개로 옮김). 전체로는 +307줄(파일 머리의 `import`와 `extension` 줄).
- 방법: 줄 범위를 그대로 새 파일로 옮기고, 클래스·actor는 `extension`으로 감쌌습니다. 저장 속성은 원래 타입에 남겼습니다. 다른 파일에서 쓰게 된 `private` 이름만 컴파일러가 알려 준 만큼 internal로 풀었습니다(공개 API·저장 형식·문구·접근성 식별자·번역 키 변경 없음). `extension` 안에 둘 수 없는 저장 상수 하나(`pendingAccelerationChunksFile`)는 같은 값을 돌려주는 계산 속성으로 바꿨습니다.
- 확인: 앱 시험 890개(7개 건너뜀 — 원본 기록 재생용, 자료가 없으면 건너뜀)+103개, `TaptionPlanCore` 패키지 XCTest 89개·Swift Testing 11개(저장 바이트 고정 시험 포함), Watch 스킴 빌드, 구조 점검·import 경계. 14개 묶음을 합친 상태에서 한 번에 돌렸고 중간 커밋 하나하나를 따로 빌드하지는 않았습니다. 실기기 확인 없음.
- 함수 쪼개기는 `AppModel.init`만 했습니다. `classify`(839줄, 2026-11-25 결과 7에서 완료)·`receiveEnvelope`(254줄, 2026-11-25 결과 8에서 완료)·`performSensorTimelineRefresh`(534줄)는 결과를 고정하는 시험을 먼저 늘린 뒤 따로 합니다.
- RFT1116A03(2026-11-16): `performSensorTimelineRefresh`를 시험을 먼저 더하고 갈랐습니다(16번 줄). 남긴 것: 동작 기록(Core Motion) 분기·HealthKit 경로·Watch 요약·다시 계산(`recomputing`) 분기는 시뮬레이터에서 원본을 넣을 길이 없어 새 시험이 붙잡지 못하고, 코드를 옮기기만 했습니다. 이 파일은 동결 목록에 없어 낮출 예산이 없습니다.

## 결과 2 (RFT1116A02, 2026-11-16)

「합친 뒤」 6개 중 성능 작업과 겹치지 않는 4개를 갈랐고(커밋 4개), 죽은 코드를 걷었습니다(커밋 1개). `MapHomeTimeSidebar`·`AppShellView`는 성능 작업 뒤로 둡니다.

| 원본 | 전 | 후 | 새 파일(줄) |
| --- | ---: | ---: | --- |
| `SettingsView.swift` | 2,096 | 826 | `SettingsView+Connections`(294)·`SettingsView+FrequentPlaces`(342)·`SettingsFrequentPlaceDetailView`(644) |
| `MapHomeView+Support.swift` | 1,195 | 631 | 죽은 코드 −21줄, `MapHomeView+Presentation`(454)·`MapHomeView+Lifecycle`(120) |
| `MapHomeLocationPresentation.swift` | 1,200 | 168 | `MapHomeStickmanAction`(194)·`MapHomeStickmanActionResolver`(607)·`MapHomeStickmanMarker`(237) |
| `MapHomeLiveMapPolicies.swift` | 1,187 | 236 | `MapHomeRouteSpeedGradient`(159)·`MapHomeLiveZoomPolicies`(399)·`MapHomePlaybackDiagnostics`(214)·`MapHomeRenderMemo`(191) |

- 방법은 앞과 같음(줄 범위 그대로, extension, 다른 파일에서 쓰게 된 `private`만 internal: `SettingsView`의 상태 5개·`settingsRow`·옮긴 행 9개·`SettingsTypography`·`UserTransitLocationsSettingsView`·`FrequentPlaceDetailView`). `presentationModifiers`는 `lifecycleModifiers`처럼 수식어 순서 그대로 하루·지도·화면 세 함수로 나눠 겹쳐 부릅니다.
- `SettingsView`가 1,200줄 아래로 내려가 `frozen_files`에서 뺐습니다. 번역 추출기가 읽는 표(`englishName`)는 원래 파일에 남아 경로를 고칠 일이 없었고, 추출·생성 뒤 위젯 카탈로그는 그대로, 앱 카탈로그에서 빠지는 것은 걷은 선택 창 제목 하나뿐입니다(아래).
- 동작 고정 시험: 뷰 파일(`SettingsView`·시트 연결)은 단위 시험으로 고정할 수 없어 Debug 빌드와 전체 시험으로 확인했습니다. 순수 타입(화랑이 판정·줌·캐시)은 기존 시험(`MapHomeStickmanTests`·`MapHomeLiveMapTests` 등)이 있었습니다.

## 결과 3 (RFT1124A08, 2026-11-24)

한도 1,200줄에 딱 걸린 파일 3개를 옮기기만으로 내렸습니다. 상태: 완료(커밋 전).

| 원본 | 전 | 후 | 새 파일(줄) |
| --- | ---: | ---: | --- |
| `TaptionPlan/UI/MapHomeSectionEditSheet.swift` | 1,200 | 1,004 | `MapHomeSectionEditSheet+Gestures`(200) — 경계 손잡이·자르기·경계 끌기·세로 스크롤·확대 제스처 |
| `TaptionPlan/Core/TaptionBackupEngine.swift` | 1,200 | 1,040 | `TaptionBackupEngine+RowCodec`(170) — JSON Lines ↔ 행 변환 정적 도우미와 복원 묶음(`RestoreBuffer`·`flush`) |
| `TaptionPlan/Core/StationaryContextClassifier.swift` | 1,200 | 998 | `RestaurantMealActualEngine`(203) — 등록 식당 식사 투영 enum 통째 |

- 방법은 앞과 같음(줄 범위 그대로, `extension`). 논리·문턱값·판정 순서·백업 형식 변경 없음.
- 다른 파일에서 쓰게 된 것만 internal로: `MapHomeSectionEditSheet`의 `@State` 11개(`startMinute`·`endMinute`·`cutMinute`·`cutDragBaseMinute`·`dragBaseMinute`·`lastDragPublishUptime`·`isHandleDragging`·`viewport`·`panOrigin`·`magnifyOrigin`·`lastMagnifyPublishUptime`)·`visibleRange`·`yPosition`, 옮긴 제스처 중 원본이 부르는 4개(`boundaryHandle`·`cutDragGesture`·`sectionPanGesture`·`sectionMagnifyGesture`, 나머지 셋은 `private` 그대로). `TaptionBackupEngine`의 옮긴 정적 도우미·`RestoreBuffer`(저장 속성·`store`는 그대로 `private`). 식당 엔진은 접근 수준 변경 없음.
- 세 파일은 한도를 넘은 적이 없어 `docs/architecture-baseline.json`의 `frozen_files`에 없었고(파일별 예산은 1,200 넘는 파일만 기록), 기준선은 고치지 않았습니다.
- 확인: 구조 점검·import 경계·앱 단위 시험 전체(`TaptionPlanTests`).

## 결과 4 (RFT1124A01, 2026-11-24) — 중계 서버 부르기 한 길로 (계획 1·10번)

상태: 1번(같은 부르기 순서 되풀이) 부분 완료, 10번(부르기 도우미) 완료. 커밋 전.

- 새 도우미 `TaptionPlan/Core/RelayCall.swift`(95줄): `RelayCall(path, method:, query:, body:, timeout: 10)`가 `TripRelay.relayRequest`로 요청(주소·`Authorization: Bearer`·`x-bokki-client`·JSON 몸통·시간 제한)을 만들고 `TripRelay.sendResponse`로 보낸 뒤(429 다시 보내기·`singleAttempt` 그대로) `RelayResult`로 돌려준다 — `success(status:data:)`(2xx) / `notFound` / `unauthorized`(401·403) / `rateLimited(retryAfter:)`(`TripRelay.retryDelay` 그대로: 헤더 → 몸통 `retryAfter` → 15초, 0~60) / `serverError` / `offline`(요청을 못 만들었거나 응답 없음). 예전 꼴이 필요한 곳은 `.reply`(상태·몸통)·`.status`·`.isSuccess`를 쓴다. `RelayCall.preparedMaster(env)`는 `AssistantRegistration.prepare` 뒤 주 키.
- 옮긴 곳(17개 파일, 부르는 곳 34곳): `AssistantRuleStore`(6)·`SharedRuleStore`(2)·`AssistantServerErase`(2, 시간 제한 30초 그대로)·`LedgerCore`(`/fx`)·`LedgerTollGate`(3, `/ex/units` 20초 그대로)·`FlightLookup`(20초)·`AITaskQueue`·`AssistantPINReset`(2)·`LedgerMerchantCollector`(2)·`MisclassificationUploader`·`MemoAIEdits`·`AssistantCommandRunner`(2)·`AssistantActivityExtras`(4)·`AssistantActivitySync`(2)·`DeviceUsageReport`(`singleAttempt` 그대로)·`AssistantKeys`(목록 1)·`AssistantAIProvider`(2).
- 동작은 그대로: 경로·방법·몸통·헤더·시간 제한·성공으로 보는 상태(200만/201만/2xx/204·304 등)·실패 대응(오류 이름·진단 이벤트 이름·기다림 계산)은 부르는 쪽에 그대로 둠. 몸통을 못 만들면(`try?` 실패) 예전처럼 보내지 않음(`body.map { RelayCall(…) }`). 주 키가 없을 때 연동 키로 대신 부르지 않게 `clearRemote`는 주 키가 있을 때만 부름.
- 그대로 둔 곳과 이유:
  - `AssistantRealtime`(`/rt/ws`): WebSocket.
  - `AssistantKeys.registerScopedKey`·`AssistantCommands`(`/command`): `AssistantServerRefusal.parse`에 `Retry-After` 원문 헤더를 넘겨야 함(결과 꼴로 바꾸면 거절 해석이 달라질 수 있음).
  - `AssistantKeys.revokeScopedKey`: 환경 없이 연동 키·`.live`·기본 주소로 부름.
  - `StoreKitSupport`(`TaptionProServerSync`)·`ServerRecordSearch`: 요청을 `TripRelay.commandRequest`(연결 키 쪽 빌더)로 만듦.
  - `AnnouncementFeed`·`TripPublicSearch`·`TripPackSearch`·`MapHomeKakaoSearch`·`BusStopCheck`: 손으로 만든 `URLRequest`(캐시 정책·5~8초·헤더가 다름, 일부 `nonisolated`). 
  - `TravelPlacePhotos`: 다른 작업(사진 출처)이 고치는 중.
  - `Packages/TaptionAssistant`의 등록·명령·공유 코드: 패키지가 앱 `Core`를 볼 수 없음. 패키지 안 같은 도우미는 패키지를 옮기는 작업 때.
- 줄 수: 옮긴 17개 파일 +70 −85(−15), 새 도우미 95줄, 새 시험 `RelayCallTests` 157줄(시험 10개: 요청 모양·예전 빌더와 같음·주소 없음·상태별 결과·긴/짧은 `Retry-After`·몸통 `retryAfter`·15초 기본·60초 상한·`singleAttempt`·응답 없음). 시험은 `Phase3RelayStub`(URLProtocol)을 다시 씀.

## 결과 5 (RFT1125A01, 2026-11-25) — 시간 막대 파일 가르기(표 1번, 계획 7번)

`MapHomeTimeSidebar.swift`(동결, 2,746줄)를 옮기기만으로 나눴습니다. 성능 작업이 끝나 「성능 작업 뒤」로 두었던 1번을 이제 합니다.

| 새 파일 | 줄 | 옮긴 것 |
| --- | ---: | --- |
| `MapHomeTimeSidebarPolicies` | 254 | 날씨 표시·끌기/화면 투영·모양·날씨 레일 배치·손잡이 쪽·활동·이동 아이콘 |
| `MapHomeTimeRailSegmentEngine` | 831 | 대분류 모형·레일 구간·미확인 검토 정책·레일 스냅숏·구간 엔진·손잡이 끌기 |
| `MapHomeUnconfirmedReviewSheet` | 207 | 미확인 빠른 분류 배치·미확인 검토 시트 |
| `MapHomeWeatherSidebar` | 188 | 날씨 레일 뷰와 날씨 기호 색(파일 안 `private` 함수, 이 뷰만 씀) |
| `MapHomeSidebarSupport` | 136 | 두 번 탭 판정·시간 표기·활동 이름 표·펼침 전환 |

- 원본은 1,140줄(`MapHomeTimeSidebar` 본체·눈금 줄·미확인 무늬, 본체만 쓰는 `private` 두 개는 그대로 `private`). 공백·`import`를 뺀 줄 묶음이 원본과 같음을 비교로 확인했고, 접근 수준을 푼 곳은 없습니다.
- 번역 추출기의 영어 표 경로(`extract.py` `EN_TABLES`)를 새 파일로 고쳤습니다. 카탈로그(`xcstrings`) 변화 없음, `source.json`은 위치 줄만 바뀜.
- 동결 파일이 모두 1,200줄 아래가 되어(`AppShellView` 1,177·`HealthKitImportCoordinator` 1,080·`MapHomeNLEClipEditor` 1,174·`MapHomeVectorMap` 910은 이미 내려와 있었음) `docs/architecture-baseline.json`의 `frozen_files`를 비웠습니다. 이제 어느 파일도 1,200줄을 넘으면 실패합니다.

## 결과 6 (RFT1125A02, 2026-11-25) — 글꼴 호출 짧게(계획 2번)

- `TaptionFont.swift`에 `Font.tp(_ size:, _ weight: = .regular)`를 두고, `.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(N)), weight: W)` 꼴 558곳(79개 파일)을 `.tp(N, W)`로 바꿨습니다. 도우미가 같은 식을 그대로 돌려주므로 글꼴·크기·굵기·글자 크기 설정 반영은 그대로입니다.
- 남긴 곳: 인자에 괄호가 있는 2곳(`AppShellView` 여러 줄 호출, `taptionStyle` 안의 `weight ?? (…)`)과 `TaptionType.label`·`caption` 같은 상수를 쓰는 호출(`snapped`를 거치지 않아 값이 다름).
- 시트 표시 불리언 29개를 enum 하나로 묶는 일(계획 4번)은 하지 않습니다. 한 번 묶었다가(RFT1125A03, `bb3acc82`) 대표가 「묶지 마」로 되돌렸습니다(`2eca040d`). 「동시에 두 시트가 뜨는 장면」이 실제로 있는지 확인된 적이 없어, 확인 전에는 다시 제안하지 않습니다.

## 결과 7 (RFT1125A04, 2026-11-25) — `classify` 단계 함수로 쪼개기(표 17번)

- 839줄 함수 하나를 `TravelModeClassifier.swift`의 순서만 남긴 몸통과 `TravelModeClassifier+Stages.swift`(1,158줄)의 단계 함수 14개로 나눴습니다: 먼저 확정(`earlyAuthoritativeInference`) → 기본 신호 → 라벨·걸음·기기 움직임·속도대 점수 → 철도 맥락·점수 → 지하철 확정 → 도로·버스·항공·배 점수 → 물리 한계 → Core Motion 우선 → 최종 판정. 본문 줄은 옮기기만 했고, 단계 사이 값은 `Travel*` 묶음 타입으로 넘깁니다.
- 먼저 결과를 고정했습니다: 시드가 정해진 입력 1,500개의 결과 해시(`TravelModeClassifierGoldenTests`).
- 그 과정에서 원래 있던 흔들림을 찾았습니다. 지하철 이웃 역 목록이 `Set` 순서라, 비용이 같은 길을 앱을 켤 때마다 다르게 고를 수 있었습니다. `SubwayStationCatalog.adjacency`를 정렬해 고정했습니다(**동작 변화는 이것 하나**: 같은 비용의 길 중 늘 같은 길). 기준값은 이 수정만 넣은 원본 `classify`로 세 번 기록해 같음을 확인했고, 분리본도 세 번 모두 일치합니다.

## 옛 「지도 여행 모드」 죽은 코드 (RFT1116A02)

`MapHomeView`의 `@State var isTravelMode = false`와 그것만 쓰는 코드입니다. `main` `edd6222a` 기준으로 닿을 수 없음을 확인하고 걷었습니다.

닿을 수 없는 근거:

- `isTravelMode`에 값을 넣는 곳은 `isTravelMode = false` 두 곳(`travelModeButton`, 여권 `onSelectDay`)뿐입니다. `true`·`toggle()`·`$isTravelMode` 바인딩·`isTravelMode:` 인자는 저장소 어디에도 없습니다(`rg '\$isTravelMode|isTravelMode\s*=\s*true|isTravelMode\.toggle|isTravelMode:'` 결과 0줄). `@State`라 밖에서 넣을 길도 없습니다.
- 여행 단추는 `isTravelMode`가 거짓일 때 `isTravelHomePresented = true`로 `TravelModeView` 전체 화면만 엽니다. 붙여넣거나 중계로 받은 여행 계획도 `TravelModeView`로 가고, 옛 지도 여행 모드로는 가지 않는다는 주석이 이미 있습니다(TVX1116A01).
- 그래서 `isTravelMode`는 늘 거짓이고, 참일 때만 도는 가지와 그 가지에서만 여는 화면은 실행될 수 없습니다.

걷은 곳(동작 변화 없음 — 모두 늘 거짓 쪽 값으로 바꾼 것과 같음):

| 파일 | 걷은 것 |
| --- | --- |
| `MapHomeView.swift` | `isTravelMode`, 여행 모드 하단 「추가」에서만 쓰던 `isTravelAddChoicePresented`·`isTravelPlanPresented`·`isTripImportPresented` 상태 |
| `MapHomePlaceBookTools.swift` | `travelModeButton`의 「일상으로 돌아가기」 가지(동작·모양·접근성 이름 「여행으로 가기」·아래 이름 「일상」은 그대로), `travelBottomBarItems`, `keepSelectedDateInFuture`, `travelModeMinimumDay` |
| `MapHomeView+Support.swift` | 날짜 바뀔 때 `keepSelectedDateInFuture` 호출, 여행 계획 시트·「여행 계획 추가」 선택 창·지도 쪽 「AI로 만들기」 시트, 여권 `onSelectDay`의 끄기 줄, 달력의 `minimumDay` 인자(늘 `nil`이라 기본값과 같음) |
| `MapHomeView+Support2.swift` | 하단 막대의 `if isTravelMode { travelBottomBarItems } else { … }` 가지, 날짜 줄의 `minimumDay` 인자 |
| `MapHomeView+Support3.swift` | 안내 띠 조건의 `!isTravelMode` |
| `MapHomeView+Ledger.swift` | 가계부 `tripID: isTravelMode ? ledgerTripID : nil` → `nil`, `ledgerTripID` |
| `TripImportSheet.swift` | `travelSidebarSegments`. `travelPlanBand`는 `[]`만 돌려주게 남김(아래) |

성능 작업 파일 때문에 남긴 것:

| 파일 | 남긴 것 | 이유 |
| --- | --- | --- |
| `MapHomeView+Timeline.swift` | `planBand: travelPlanBand` 인자 | 성능 작업 파일. `isTravelMode`는 없고 계획 띠만 넘김. 띠는 이제 늘 빔 |
| `MapHomeTimeSidebar.swift` | `planBand: [MapHomeRailPlanSpan]` 속성과 그리기 | 성능 작업 파일. 위와 같이 늘 빈 값을 받음 |

더 걷을 수 있으나 이번에 두는 것(대표·메인 세션 판단):

- `MapHomeTripPlanSheet`(`MapHomePlaceBookTools.swift`, 91줄): 이제 아무도 열지 않는 화면 타입 하나. 타입째 지우면 문구 5개가 번역 카탈로그에서 빠질 수 있어 두었습니다.
- `TravelTripSchedule`·`TravelPlanBand`(+ `MapHomeRailPlanSpan`): 앱에서는 더 쓰지 않거나(앞 둘) 빈 값만 오가지만 단위 시험(`InkWashThemeTests`·`TripItemStatusTests`)이 있는 순수 계산이라 두었습니다. 시간 막대 성능 작업이 끝난 뒤 `planBand`와 함께 걷을 수 있습니다.
- 번역: `extract.py`→`generate.py`를 돌리면 `TaptionPlan/UIText.xcstrings`에서 「여행 계획 추가|Add to trip」 하나가 빠집니다(지운 선택 창의 제목, 다른 곳에서 쓰지 않음). 카탈로그 생성은 메인 세션이 하므로 이 브랜치에서는 카탈로그를 고치지 않았습니다.

## 순서

1. 겹치지 않는 14개를 위험이 낮은 것부터: 타입을 파일로 옮기기만 하는 것(2·4·7·8·9·10·18) → actor·클래스를 extension으로 가르는 것(5·6·13·19) → 긴 함수를 쪼개는 것(12·16·17).
2. 파일마다 관련 단위 시험(없으면 동작을 고정하는 시험을 먼저) → 리팩토링 → 시험과 Debug 빌드 → 커밋 하나. 실패하면 그 파일만 되돌리고 이 표에 이유를 적습니다.
3. 동결 파일은 줄인 만큼 `docs/architecture-baseline.json`의 예산을 낮춥니다.
4. 「합친 뒤」 6개와 죽은 코드는 다른 세션이 `main`에 합쳐진 다음에 합니다.

## 결과 8 (RFT1125A05, 2026-11-25) — `receiveEnvelope` 나누기(표 13번)

- 254줄 함수를 순서를 부르는 본문과 종류별 수신 함수(새로고침·실행 보고·진단 로그·삭제 응답·센서 요약·가속도 묶음·건강 요약·확인 응답·위치 추적 2종)로 나눔. 파일은 그대로(949줄).
- 동작 변경 없음. 모든 수신 함수는 앞 결과와 상관없이 원래 순서대로 부름.
- 분리 전에 `WatchEnvelopeReceiveTests` 11건을 먼저 만들어 원본에서 통과시킨 뒤 분리 후에도 통과. 진단 로그 기록 내용은 시험하지 않음(옮기기만).

## 결과 9 (REF1130A02, 2026-11-30) — 하루 갱신의 Core Motion·HealthKit·Watch 분기에 시험(표 16번 남은 것)

- RFT1116A03이 「시뮬레이터에서 원본을 넣을 길이 없어」 남긴 분기에 넣을 길을 열었음. 아무것도 넣지 않으면 예전처럼 실제 원본을 읽음(앱 동작 그대로).
  - `AppleSensorDataService`: `motionActivitiesLoader`·`pedometerSummaryLoader`(조각별 걸음 `pedometerEvidence`도 같은 길을 씀).
  - `AppleHealthService`: `movementEvidenceOverride`·`workoutRouteOverride`.
  - Watch 요약은 원래 하루 데이터베이스에서 읽으므로 시험이 `recordWatchSummary`로 직접 넣음.
- `SensorTimelineRefreshTests`에 4건 추가: Core Motion만 있는 날의 동작 기록·조각별 걸음(2분 미만 조각은 읽지 않음)·지문, 같은 이력이면 다시 만들지 않고 늘면 다시 만듦, 건강 연동이 꺼져 있으면 HealthKit을 읽지 않고 켜면 읽어 지문에 남김, Watch 요약이 기록·지문이 됨.
- 시험이 실제로 잡는지 확인: 동작 이력을 비우고 건강 연동 확인을 빼는 두 군데를 일부러 고장 내자 새 시험 3건(단언 7개)이 실패, 되돌리자 11건 모두 통과.
- 남은 것: 다시 계산(`recomputing`) 분기는 `ClassificationBackfillTests`가 준비 단계만 다룸.

## 결과 10 (REF1130A03, 2026-11-30) — 시간 막대 `sidebarBody` 나누기

- 468줄 → 본문은 자리 값 계산과 층 배치만 남기고, 층마다 `@ViewBuilder` 함수 8개, `onChange`·`onDisappear` 처리 함수 5개로 나눔. 보기 트리 순서·수식어는 그대로.
- 옛 코드·새 코드로 4가지 상태를 그림으로 뽑아 비교하니 4장 모두 바이트까지 같음.
- 남은 긴 함수(300줄 안팎): `vectorMapAnnotationOverlay` 325, `applyWatchSensorSummary` 300, `currentTimeRail` 296.
