# 전체 코드 리뷰 (2026-11-24, RVW1124A01)

대표 지시(2026-11-24) 「모든 기능 및 모든 코드에 대한 상세 코드 리뷰」의 결과다. 영역별로 코드를 읽어 확인한 결함만 적었다. **실행으로 재현한 것은 따로 표시한 것뿐이고, 나머지는 코드와 호출부를 읽어 판단한 것이다.**

- 등급: P0(지금 깨짐·자료 손실) · P1(실제로 일어날 버그·개인정보·보안) · P2(드문 경우·방어·성능)
- 상태: `고침`(커밋 있음) · `예정`(이번 작업에서 고칠 것) · `대표`(결정·배포가 필요) · `보류`(이유 적음)
- 서버 항목은 코드와 `npm test`까지만 하고, 배포는 대표 확인 뒤에 한다.

## 1. 가계부·통행료

| # | 등급 | 위치 | 무엇이 틀렸나 → 실패 시나리오 | 상태 |
| --- | --- | --- | --- | --- |
| L1 | P1 | `Core/LedgerIntents.swift:177`, `Core/LedgerReview.swift:150` | 같은 취소가 문자와 앱 알림으로 두 번 오면, 두 번째가 다른 결제를 취소 표시하거나 「환불 수입」으로 들어간다 | 고침(RVW1124A02) |
| L2 | P1 | `Core/LedgerIntents.swift:115`, `Core/LedgerMessageRules.swift:55` | 내 규칙(정규식)으로 읽힌 문자는 늘 `isCancel: false`라 「승인취소」가 지출로 한 건 더 들어간다 | 고침(RVW1124A02) |
| L3 | P1 | `UI/LedgerMerchantCollector.swift:85` | 이체 기록은 제목이 상대 이름이라, 「가맹점 이름 보내기」를 켠 사용자는 사람 이름이 서버로 간다 | 고침(RVW1124A02) |
| L4 | P1 | `UI/LedgerMemoPanel.swift:204` | 홈 「지출」 탭 합계가 여행 이체를 두 번 세고(40만 → 100만), 그릴 때마다 장부 전체를 훑는다 | 고침(RVW1124A02) |
| L5 | P2 | `Core/LedgerMemoLink.swift:24` | 메모에 「수입맥주」가 있으면 수입으로 기록 | 고침(RVW1124A02) |
| L6 | P2 | `UI/LedgerSummary.swift:115` | 기록 없는 기간의 엑셀 합계가 자기 칸을 더해 순환 참조 | 고침(RVW1124A02) |
| L7 | P2 | `UI/TripShareLedger.swift:429`, `Core/TripShareMapping.swift:227` | 방에서 금액이 바뀌어도 옛 원화 환산을 되살린다(USD 100 / 14,000원) | 고침(REV1124L7: 금액·통화가 그대로일 때만 이 기기 환산을 지키고, 바뀌면 비워 저장 때 다시 환산) |
| L8 | P2 | `UI/LedgerSheet.swift:503`, `TaptionLedgerCore/LedgerCore.swift:158` | 한 번 넣은 수동 환율이 영구히 서버 환율을 이긴다 | 고침(RVW1124A06, 대표 결정 2026-11-24: 환전한 금액의 환율을 그 통화를 다 쓸 때까지, 먼저 환전한 것부터) |
| L9 | P2 | `Core/LedgerTollGate.swift:186`, `Core/LedgerTollRepeat.swift:313` | 금방 되돌아오는 길의 통행료가 가는 길 통행료에 가려 빠진다 | 고침(REV1124L9: 그 무렵 통행료가 출발·도착이 맞바뀐 이동에 더 가까우면 그쪽 것으로 봄 `LedgerTollRepeat.claims` — 같은 길 조각·다른 곳으로 이어 간 길은 예전처럼 가림) |
| L10 | P2 | `Core/LedgerMessageRules.swift:49` | AI·공통 규칙 정규식을 시간 제한 없이 메인 액터에서 돌린다(ReDoS) — 서버 S4와 같은 뿌리 | 고침(S4와 함께: 맞춤 0.1초 상한·저장된 규칙 다시 검사) |
| L11 | P2 | `Core/LedgerTollGate.swift:103`, `Core/LedgerTollRepeat.swift:495` | 영업소 통과 판정이 메인 액터에서 영업소 × 위치 전수 계산(실측 안 함) | 예정(2단계 리팩토링과 함께) |
| L12 | P2 | `TaptionLedgerCore/LedgerTrips.swift:140` | 동행 이름이 겹치면 `Dictionary(uniqueKeysWithValues:)`가 죽어 가계부를 못 연다 | 고침(RVW1124A02) |

## 2. 지도 3엔진·재생·사진

| # | 등급 | 위치 | 무엇이 틀렸나 → 실패 시나리오 | 상태 |
| --- | --- | --- | --- | --- |
| M1 | P1 | `UI/MapHomeGoogleMap.swift:81,324` | 구글 지도에서 하루 재생 중 발자국이 그려지지 않는다(벡터·카카오에는 있는 마커 층이 없음) | 고침(공통 `MapHomeCoordinatorMarkerLayer.sync`·`revealDate`, 구글 코디네이터에 층 — 겹침 순서는 기기 확인) |
| M2 | P1 | `UI/MapHomePhotoLayer.swift:164,204,405` | 전체 화면 사진(약 48MB/장)이 한도 없는 캐시에 쌓여 20~30장 넘기면 메모리로 종료될 수 있다 | 고침(RVW1124A02) |
| M3 | P2 | `UI/MapHomePlaybackDriver.swift:86`, `UI/MapHomeView+Playback.swift:242,532` | 재생을 다시 시작할 때 이전 구동기를 멈추지 않아 고아 구동기가 계속 돈다 | 고침(RVW1124A02) |
| M4 | P2 | `UI/MapHomeView+Photos.swift:21`, `UI/MapHomeView+Support.swift:292` | 늦게 끝난 사진 조회가 다른 날짜 결과로 덮어쓴다(범위 밖 접근 가능) | 고침(RVW1124A02) |
| M5 | P2 | `UX/AppModel+ExternalData.swift:308`, `Core/ApplePhotoLibraryService.swift:79` | 사진 조회 일부가 메인 스레드·`PhotoLibraryQueue` 밖에서 돈다(PHO1123A01의 남은 길) | 고침(REV1124P2A: `loadMoments`로 `refreshPhotos`·하루 갱신 조회를 대기열에서. 남은 길 `UI/MapHomeView+Photos.swift:29`·`UI/MapHomeView+Memos.swift:704`는 다른 작업이 고치는 파일이라 그대로 — 메인 밖 `Task.detached`지만 대기열 밖) |
| M6 | P2 | `Core/OfflineVectorTiles.swift:110`, `Core/OfflineVectorTileCache.swift:138` | 저장된 타일이 영원히 갱신되지 않는다 | 고침(RVW1124A06, 대표 결정 2026-11-24: 7일, 온라인이고 새로 저장할 수 있을 때만 다시 받음) |
| M7 | P1 | `UI/MapHomeGoogleMap.swift:13` | 구글이 키를 거절해도 안내·폴백이 없다. 잘못된 키로 시뮬레이터에서 확인하니 타일 완료 콜백이 그대로 와 「콜백 없음」 판정은 못 쓴다(재현함) | 보류(판정 방법 필요) |

## 3. AI 비서·중계 서버

조사 단계에서 이미 알려진 12건은 계획서 4단계 목록에 있다. 아래는 새로 나온 것이다.

| # | 등급 | 위치 | 무엇이 틀렸나 → 실패 시나리오 | 상태 |
| --- | --- | --- | --- | --- |
| S1 | P1 | `server state.js:691`, `UI/AssistantCommandRunner.swift:107,169` | 이미 쓴 명령 id를 다시 쓰면 서버는 201, 앱은 조용히 지워 AI가 「반영됨」으로 보고한다 | 예정(서버는 배포 대기) |
| S2 | P1 | `UI/AssistantLiveSync.swift:32,183`, `server state.js:16,95` | 소켓이 없을 때 3초 폴링이 하루 예산 2,000건을 약 100분에 쓰고, 그 뒤에도 3초마다 429를 두드린다 | 예정(뒤로 물러나기만. 주기 자체는 4절 결정) |
| S3 | P1 | `server index.js:555`, `algolia.js:193` | 검색 색인·설정 덮어쓰기가 아무 설치 키로 열린다 | 예정(배포 대기) |
| S4 | P1 | `server validate.js:485`, `rules.js:24`, `Core/LedgerMessageRules.swift:21` | 결제 규칙 정규식에 ReDoS 검사가 없거나 우회된다 | 고침(앱·서버 같은 검사 `LedgerRegexGuard`·`patternRisk`, 견본 `regex-guard.json` — 서버는 배포 대기) |
| S5 | P2 | `server ai-gateway.js:458,481,529` | `/ai/command` 쿼터를 병렬 요청으로 넘길 수 있다 | 예정(배포 대기) |
| S6 | P2 | `server ai-gateway.js:435`, `UI/MapHomeAIMiniChat.swift:630` | 시간 초과 뒤 같은 요청을 다시 보내면 답을 잃고, 예외 경로에서 작업이 30분 잠긴다 | 예정(배포 대기) |
| S7 | P2 | `server d1kv.js:56`, `ai-core.js:248` | 만료 행·작업 기록이 정리 없이 쌓인다 | 고침(CLN1124A01, 대표 결정 2026-11-24: 하루 한 번 cron — 배포 때 `[triggers]`는 대표) |
| S8 | P2 | `UI/AssistantRealtime.swift:175,223` | 소켓 재연결에 뒤로 물러나기가 없고 URLSession이 샌다 | 고침(REV1124P2A: `AssistantRealtimeReconnect` — 1→60초 두 배·±25%, 인사 뒤 60초 넘게 붙은 접속만 처음으로. 세션은 `socketSession` 하나. 폴링 간격은 그대로) |
| S9 | P2 | `server state.js:243` | AI 일을 맡지 않은 연결이 끝낼 수 있다 | 예정(배포 대기) |
| S10 | P2 | `server assist.js:279` | `/ai/converse`가 새 쿼터 밖이다 | 고침(QTA1124A01, `/ai/converse`도 같은 관문 — 배포는 대표) |
| S11 | P2 | `server state.js:163`, `apns.js:79` | 푸시 한도가 전송 전에 깎인다 | 예정(배포 대기) |

## 4. 앱 껍데기·확장·Watch

| # | 등급 | 위치 | 무엇이 틀렸나 → 실패 시나리오 | 상태 |
| --- | --- | --- | --- | --- |
| A1 | P1 | `UI/AppShellView.swift:17`, `TaptionPlanApp.swift:36`, `UX/AppModel.swift:740` | `@State` 기본값의 `AppModel(...)`이 뷰 초기화마다 만들어져, 버려지는 인스턴스가 전역 참조·WCSession delegate를 가져갈 수 있다(실행으로 확인 안 됨) | 예정(진단 로그로 먼저 확인) |
| A2 | P1 | `Core/FlightShareIntake.swift:8` | 공유 보관함 비우기에 재진입 방지가 없어 일정·메모가 두 번 생긴다 | 고침(RVW1124A02) |
| A3 | P1 | `TaptionPlanWidget/TaptionPlanWidget.swift:63,99` | 위젯 타임라인이 15분치뿐이라 하루 예산이 바닥나면 몇 시간 묵는다 | 고침(`TaptionWidgetTimelinePlanner` 4시간치·최대 480개, 다시 묻기는 15분 그대로) |
| A4 | P2 | `UX/AppModel+WidgetLiveActivity.swift:370` | 위젯 명령 반영 때 스냅샷을 통째 바꿔 메모리에만 있던 변경이 사라질 수 있다 | 고침(REV1124P2A: `TaptionWidgetCommandMerge` — 명령한 계획과 그 실제 기록만 저장소 값으로 옮김, 다시 불러도 같음) |
| A5 | P2 | `TaptionPlanShare/FlightShareStore.swift:40` | 공유 보관함 색인을 잠금 없이 읽고-고쳐-쓴다 | 고침(REV1124P2A: 위젯 명령 파일과 같은 `flock` 잠금 `inbox.lock` 안에서 읽고-고쳐-씀. 형식 그대로) |
| A6 | P2 | `TaptionPlanShare/ShareViewController.swift:65` | 파일로 온 글은 경로 문자열이 본문으로 저장된다 | 고침(REV1124P2A: `FlightShareStore.sharedText` — 파일이면 20,000바이트까지 UTF-8로 내용을 읽고, 넘거나 UTF-8이 아니면 버림) |
| A7 | P2 | `TaptionPlanWidget/TaptionWidgetIntents.swift:60` | 위치 토글 인텐트가 위젯 프로세스에서 전체 스냅샷을 읽고 쓴다(메모리 실측 안 함) | 고침(REV1124P2A: 요청 표시만 남기고 앱이 열리며 반영(`applyPendingLocationTrackingRequest`). 위젯은 받아 둔 payload의 표시만 바꿈. 메모리 실측은 안 함) |
| A8 | P2 | `UI/TravelPlacePhotos.swift:224` | 메모리 경고 옵저버를 등록만 하고 해제하지 않는다 | 고침(REV1124P2A: 토큰을 들고 `deinit`에서 뗌) |
| A9 | P2 | `UI/AppShellView.swift:83,189,498` | 언어를 바꾸면 시작 준비가 다시 돈다 | 예정(동결 파일이라 한 줄 가드만) |

## 5. 저장소·백업·센서·분류

P0는 없었다. 하루 저장소 v3·백업 목적지(원자적 교체)·저장소 리포지토리에서는 입증할 수 있는 결함을 찾지 못했다.

| # | 등급 | 위치 | 무엇이 틀렸나 → 실패 시나리오 | 상태 |
| --- | --- | --- | --- | --- |
| D1 | P1 | `Core/TaptionBackupEngine.swift:1149,376`, `TaptionPlanStore/TaptionStoreV2.swift:795` | 월 경계를 넘는 기록 하나 때문에 봉인된 달이 백업마다 「로컬에 행 있음」으로 판정돼, 달 파일 전체를 다시 받아 합치고 봉인을 푼다(오프로드 용량이 되돌아옴) | 예정(백업 형식은 그대로, 세는 조건만) |
| D2 | P2 | `Core/TravelModeClassifier.swift:70`, `+Signals.swift:336` | Watch 운동이 구간 절반을 덮으면 속도 검사보다 먼저 확정 — 걷기 운동을 켠 채 운전하면 걷기 | 고침(RVW1124A06, 대표 결정 2026-11-24: 운동보다 속도 먼저) |
| D3 | P2 | `Core/TravelModeClassifier.swift:298` | 평균 198km/h 초과면 공항·고도 조건 없이 비행기 — 신칸센 무정차 구간 | 고침(RVW1124A06, 대표 결정 2026-11-24: 공항·고도 조건) |
| D4 | P2 | `Core/StationaryContextClassifier.swift:200,424` | 「저녁 회의」「아침햇살 카페」가 식사로 판정 | 고침(RVW1124A06, 대표 결정 2026-11-24: 식사 낱말 좁히기) |
| D5 | P2 | `TaptionPlanStore/TaptionStoreRawEvents.swift:103`, `TaptionStoreV2.swift:238,831,950` | `sqlite3_step` 끝 코드를 보지 않아 BUSY·오류를 「행 끝」으로 본다 → 잘린 백업, 시간대 메타 덮어쓰기 | 고침(REV1124D5: `nextRow`·`hasRow` — `SQLITE_DONE`만 끝, 나머지는 `sqlFailed`로 던짐. 패키지 안 확인 안 하던 단계 19곳 모두, 저장 형식 그대로) |
| D6 | P2 | `Core/HealthKitImportStore.swift:269,332` | 최대 기록 길이가 늘기만 해 긴 샘플 하나로 모든 조회 범위가 몇 주로 넓어진다 | 고침(CLN1124A02: 기본은 하루만 넓히고, 하루보다 긴 샘플은 구간을 따로 적어 그 구간에 걸치는 조회만 넓힘. 지우면 빠짐. 시험 `testLongSampleWidensOnlyQueriesItOverlaps`) |
| D7 | P2 | `Core/TaptionBackupEngine.swift:698,539` | 한 달 전체 행 ID를 문자열 집합으로 메모리에 올린다 | 예정(2단계 리팩토링과 함께) |
| D8 | P2 | `TaptionPlanStore/TaptionStoreBackupRestore.swift:253` | 복원 보류 표시는 있는데 임시 파일이 없으면 표시만 조용히 지운다 | 고침(REV1124D5: 진단 로그 `store_restore_memos_missing`·품질 원장 `missingRestoreMemoFiles`·`recover` 결과 `.memoFileMissing`. 메모 저장소 없이 열린 실행은 준비 파일·표시를 남김. 새 화면 없음) |
| D9 | P2 | `Core/TravelModeClassifier.swift:793`, `+Signals.swift:451` | 머문 기록 추리기가 O(n·m), 걸음 거리는 겹침 비율 없이 계산 | 예정(리팩토링 6번과 함께) |

`HealthKitImportCoordinator.swift`에서 참조가 없는 것(삭제 후보, 합 288줄): `importWhenAvailable`, `importDocuments`·`documents(type:)`, `importUserAnnotatedMedications`·`userAnnotatedMedications()`·두 Payload, `importActivitySummaries`·`activitySummaries(from:through:)`, `HealthKitImportStore.delete(ids:)`.

## 6. 참조가 없는 코드 — 삭제 후보(대표 승인 뒤 삭제)

저장소 전체(시험 포함)에서 이름을 찾아 참조가 없음을 확인한 것이다. 줄 수는 대략값이다.

| 심볼 | 위치 | 줄 |
| --- | --- | --- |
| `RequiredPermissionGateView` | `UI/AppShellView.swift:841` | 161 |
| `correctActualFragment` | `UX/AppModel+ActualEditing.swift:112` | 107 |
| `MapHomeTripPlanSheet` | `UI/` | 91 |
| `connectActionItem` | `UX/AppModel+Plans.swift:204` | 67 |
| `connectRecordNode` | `UX/AppModel+Plans.swift:343` | 65 |
| `TravelSegmentGroup` | `UI/` | 62 |
| `calibrateFrequentPlaceFloor` | `UX/AppModel+FrequentPlaces.swift:254` | 61 |
| `toggleVoiceMemo` | `UX/AppModel+Memos.swift:448` | 59 |
| `TravelWishFooter` | `UI/TravelWishViews.swift:31` | 58 |
| `updateRoutineActualInterval` | `UX/AppModel+Plans.swift:413` | 57 |
| `addPlanToCalendar` | `UX/AppModel+Plans.swift:741` | 41 |
| `MapHomeLocationButtonIcon` | `UI/MapHomeMapAnnotations.swift:709` | 39 |
| `sendCommand(planID:kind:at:)` 둘 | `TaptionPlanWatch/WatchConnectivityController.swift:484` | 34 |
| `dayPlaybackButton` | `UI/MapHomeView+Playback.swift:121` | 30 |
| `adjustMapZoom`·`mapZoomButton` | `UI/MapHomeView+Map.swift:1141` | 53 |
| `LedgerDayCards` | `UI/LedgerMemoPanel.swift:224` | 26 |
| `toggleMapHeadingMode`·`flushMapCameraFrame` | `UI/MapHomeView+Map2.swift:504,605` | 20 |
| `LedgerMessageParser.inlineMerchant`·`isDuplicate`(시험만 씀) | `Core/LedgerCapture.swift:289,80` | 12 |
| `LedgerReviewStore.PlaceKind`의 안 만드는 3가지 | `Core/LedgerReview.swift:24` | 4 |
| `nearestStayName` | `UI/MapHomeKakaoSearch.swift:97` | 3 |
| `LedgerMerchantCollector.Result.skippedTooSoon` | `UI/LedgerMerchantCollector.swift:39` | 2 |
| `TimelineSelection.swift`의 호출 없는 함수 9개, 옛 재생 인트로 상태, `LedgerEntrySymbol` | (조사 단계 목록) | — |

참고: `sendCommand`가 안 쓰인다는 것은 Watch에서 계획 명령을 보내는 길이 지금 없다는 뜻이다(Watch 역할 결정과 맞는지 대표 확인).

**삭제함(CLN1124A02, 대표 승인 2026-11-24 「목록대로 삭제」)**: 위 표와 5절 끝 HealthKit 목록을 지웠다(Watch `sendCommand` 둘 포함, `TimelineSelection.swift`는 파일 전체가 참조가 없어 파일째 지움, `LedgerEntrySymbol`·`isDuplicate`는 그것만 보는 시험과 함께). 남긴 것: `TravelSegmentGroup`(지금 `Packages/TaptionPlanStore`에 있어 다른 작업 범위), `HealthKitImportCoordinator.activitySummaryPredicate`(시험이 씀, 목록 밖). 지운 뒤 새로 참조가 없어진 것(목록 밖이라 남김): `ActivityFragmentCorrectionEngine`·`MapHomeLocationButtonState`·`TripUnpinnedItemStatusList`(시험만 씀), `TimelineDetailSection`(정의만 남음).
