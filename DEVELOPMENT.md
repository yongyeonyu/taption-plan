# 개발 안내

이 문서는 코드 위치와 재사용 가능한 검증 명령만 설명합니다. 요청 상태·실기기 확인·실행 증거는 `test.md`에서 요청 ID로 찾고, 현재 코드를 기준으로 작업하세요. 작업 규칙(잠금·시뮬레이터·외장 볼륨·병합)은 `AGENTS.md`. 경로·명령은 2026-12-14에 저장소와 대조했습니다.

## 프로젝트 경계

| 영역 | 위치 |
| --- | --- |
| 앱 상태·저장 조정 | `TaptionPlan/UX/AppModel.swift` |
| 일자 데이터 값·원본 정렬·fingerprint·다 읽은 하루 보존 판정 | `Packages/TaptionDayEngine/Sources/TaptionDayEngine/PlanDayDataSnapshot.swift` |
| 공통 캐시·입력 예산·UUID 순서 | `Packages/TaptionPlanCore/Sources/TaptionPlanCore/RuntimeEfficiency.swift` |
| 지도 카메라·터치 정책 | `TaptionPlan/UI/MapHomeInteractionPolicy.swift` |
| 지도·시간축·시간표 UI | `TaptionPlan/UI/MapHomeView.swift`, `MapHomeTimeSidebar.swift`, `MapHomeTimeSidebarHandleMath.swift`(손잡이 세로 위치), `MapHomeSectionDetailEngine.swift`(상세활동 목록), `MapHomeTimeRailSegmentEngine.swift`(시간 막대 구간 계산)·`MapHomeTimeSidebarMath.swift`·`MapHomeTimeSidebarPolicies.swift`·`MapHomeWeatherSidebar.swift`·`MapHomeSidebarSupport.swift`(RFT1125A01에서 가름). 옛 시간표·설정·목표·되돌아보기 화면(`ScheduleView`·`TimelineBoard`·`SettingsView` 등)은 LGC1117A01에서 지웠습니다(git 이력) |
| 넓은 화면(폭 600pt 이상) 왼쪽 패널(메뉴·달력은 한 열 스크롤) | `TaptionPlan/UI/MapHomeWideLayoutPolicy.swift`(화면 방향 `AppOrientationPolicy`도 여기), 구성안은 `docs/DESIGN_NOTES.md` 2.6절 |
| 집 아이콘의 위치 기준 하늘(해·달·노을) | `TaptionPlan/UI/MapHomeHomeSkyMath.swift`, `MapHomeHomeSkyArt.swift` |
| 화랑이 장면·소품 | `TaptionPlan/UI/HwarangRig.swift`, `HwarangRigProps.swift`, `HwarangRigDailyScenes.swift`, `HwarangRigAccessories.swift` |
| 시즌 이벤트 팩(성탄 등 기간 한정 이벤트: 배급·판정·표현·상호작용·아이콘 레지스트리) | `Packages/SeasonPackKit`(앱 타입을 모름), 앱 쪽은 `TaptionPlan/Core/SeasonPackAdapter.swift`(`SeasonPackHost` 구현)와 `MapHomeView+Support.swift`의 오버레이·새로고침 연결, 팩 그림 생성 `tools/season-pack/`, 팩 파일(`.bpack`)·카탈로그 만들기 `scripts/season-pack/build_bpack.py`(이어 받기 구조는 설계 문서 3절), 설계 `docs/TRAVEL_PLAN.md` |
| 지도 안개(세기 정책·벡터/Apple 지도 렌더러) | `TaptionPlan/UI/MapHomeFogLayer.swift` |
| 벡터 지도 자동 오프라인 저장(파일 저장소·기간/LRU 정리·Wi-Fi 판정·MapLibre 가로채기) | 저장소·기간/LRU 정리·Wi-Fi 판정·캐시는 `Packages/TaptionMapCache/Sources/TaptionMapCache/`(`OfflineVectorTiles.swift`, `OfflineVectorTileCache.swift`, PKG1128A08). 앱에는 MapLibre 가로채기(`OfflineVectorTileURLProtocol`)·받기 세션·설치(`OfflineVectorMap`)·`OfflineVectorTileCache.shared`만 `TaptionPlan/Core/OfflineVectorTileCache.swift`에 남습니다 |
| 지도 카운터 표·재생 끊김 보정·라이브액티비티 현재 활동 | `TaptionPlan/UI/MapHomeCounterTable.swift`, `MapHomePlaybackContinuity.swift`, `LiveActivityCurrentActivity.swift` |
| 지하철 실제 선로 모양(OSM, ODbL) | `Packages/TaptionTransit/Sources/TaptionTransit/SubwayTrackCatalog.swift`, `SubwayTrackData.swift`(생성물, 손으로 고치지 않음), 생성 `scripts/subway-tracks/build.py`, 출처 표기 `MapHomeSupportViews` |
| 지도 검색(범위·등록 장소·역 찾기) | `TaptionPlan/UI/MapHomeSearchPolicy.swift`, `MapHomeView+Map.swift`의 `runMapSearch` |
| 거리 계산 | `Packages/TaptionPlanCore/Sources/TaptionPlanCore/Domain/GeoPoint.swift`의 `distanceMeters`(대원 거리)·`PlanarDistance`(수 km 판정용 평면 근사, 둘 다 `@inlinable`). 새 사본을 만들지 않습니다 |
| 재생 사진 칸(호 배치·3초 확대)·재생 메모 알림·지도 사진 핀 | `TaptionPlan/UI/MapHomePhotoLayer.swift` |
| 재생 영상 렌더·음악·기간 계획 | `TaptionPlan/UI/MapHomePlaybackVideoRenderer.swift`, `MapHomePlaybackVideoSheet.swift`, `MapHomePlaybackMusic.swift`, `MapHomeRangePlayback.swift`, 곡은 `TaptionPlan/Audio/PlaybackMusic/`(앱 target만) |
| 도시 여행 지도 영상(Natural Earth, 공개 도메인) | `TaptionPlan/UI/TravelMapTrip.swift`(모델·기록에서 도시 뽑기·초안), `TravelMapCityCatalog.swift`, `TravelMapBaseMap.swift`(바탕 지도·투영·색), `TravelMapVideoPlan.swift`, `TravelMapVideoRenderer.swift`, `TravelMapVideoSection.swift`, `TravelMapTripEditorSheet.swift`, 여러 날 표본 읽기 `MapHomeRangeSampleLoader.swift`, 자료 `TaptionPlan/MapData/`(생성물, 손으로 고치지 않음), 생성 `scripts/natural-earth/build.py` |
| 구글 캘린더 직접 연결 | `TaptionPlan/Core/GoogleCalendarAccount.swift`, `TaptionPlan/UI/MapHomeTodayCalendar.swift`, `TaptionPlan/UX/AppModel+CalendarTitles.swift` |
| 클립 만들기·표기 도우미(편집기 화면 본문과 분리) | `TaptionPlan/UI/MapHomeNLEClipFactory.swift`, `TaptionPlan/UI/MapHomeNLEClipEditor.swift` |
| SQLite 저장소(파일 하나 `taption-store.sqlite`: readings·records·raw_events)·워치 원본·암호화 백업 | 저장소 actor·열 코덱·원본 사건·확정한 하루(`TaptionStoreV2.swift`, `TaptionStoreColumnCoding.swift`, `TaptionStoreQuality.swift`, `TaptionStoreRawEvents.swift`, `TaptionSealedDay.swift`)와 백업 형식·암호·목적지·기록 행·병합 규칙·품질 원장은 `Packages/TaptionPlanStore/`(`TaptionStoreRepository.swift`가 앱·위젯에 다시 내보낸다). 복원 준비 파일·한 트랜잭션 합치기도 이 패키지의 `TaptionStoreBackupRestore.swift`입니다. 월 단위 백업 `TaptionBackupEngine.swift`, 백업 엔진을 부르는 창구 `PlanBackupEngineAdapter.swift`, `PlanBackupPresentation.swift`, `PlanBackupRouteFallbackEngine.swift`(백업에 원본 경로 점이 없을 때 장소·이동에서 되살리는 계산)는 `Packages/TaptionDayEngine/Sources/TaptionDayEngine/`. 앱에는 `TaptionPlan/Core/TaptionStoreRepository.swift`, `PlanDayDatabase.swift`, `PlanRepository.swift`(iCloud 스냅샷 동기화·복구 병합·메모리/사용 불가 저장소·내보내기), `AppLockAndPIN.swift`·`PlanSecurityService.swift`(비밀번호·앱 잠금)가 남습니다 |
| 도메인 기록 타입(`TimeSpan`·`ActualRecord`·`PlanRecord`·`TravelSegment`·`ActivityCorrection`·`GeoPoint`·`SensorReading`과 그 값 타입) | `Packages/TaptionPlanCore/Sources/TaptionPlanCore/Domain/`(`public`, `FeatureModels.swift`의 `@_exported import TaptionPlanCore`로 앱·위젯이 본다). 저장 바이트 계약은 `DomainRecordCompatibilityTests`. 표시·타임라인 확장 중 스냅샷에 묶이지 않은 것(`PlanRecordModels`·`SensorReadingModels`·`StableRecordID`)은 앱 `Core/`에 남는다 |
| 앱 전체 스냅샷(`TaptionDataSnapshot`)·저장소 경계(`PlanDataRepository`)와 스냅샷이 저장하는 모델 전부(설정·장소·층·날씨·메모·스티커·달력·사진·리뷰 보관본·수면·이동·분류표·타임라인 값, `PlanActualEdit`·`PlanActualStorage`) | `Packages/TaptionPlanStore/Sources/TaptionPlanStore/Snapshot/`(`public`, `TaptionStoreRepository.swift`의 `@_exported import TaptionPlanStore`로 앱·위젯이 본다). 설정이 Watch 프로필·`AppLanguagePreference`를 담아 저장소 package가 `TaptionWatchSync`에 의존한다. 저장 바이트 계약은 `TaptionDataSnapshotCompatibilityTests`. 분류 엔진의 같은 이름 때문에 앱의 `SleepSession`은 `FeatureModels.swift`의 typealias로 저장소 쪽에 고정한다. 진단 기록을 남기는 `SleepTravelReconciliationEngine.reconciled`만 앱(`AppModel+ExternalData.swift`)에 있다 |
| 센서 레코드 직접 바이너리 저장·복원 | `Packages/TaptionPlanCore/Sources/TaptionPlanCore/Domain/SensorReadingStorage.swift`, `Packages/TaptionPlanCore/Sources/TaptionPlanCore/CanonicalStorage.swift` |
| 센서·HealthKit·Apple 연동 | 앱 `TaptionPlan/Core/SensorDataServices.swift`, `HealthKitImportCoordinator.swift`, `Apple*Service.swift`·`AppleSensorCollector*.swift`. 저장·판단 쪽 `HealthKitImportStore.swift`·`AppleIntegrationPolicies.swift`는 `Packages/TaptionDayEngine/Sources/TaptionDayEngine/` |
| 지하철 하루 판정 | `Packages/TaptionDayEngine/Sources/TaptionDayEngine/RailJourneyRecognizer.swift`(역 → 역 사슬, 환승 뒤 구간), `RailRideLikelihood.swift`, 근거 문턱 `Packages/TaptionTransit/Sources/TaptionTransit/SubwayEvidenceGate.swift` |
| 앱과 엔진 연결 | `Packages/TaptionDayEngine/Sources/TaptionDayEngine/RouteTimelineData.swift`, `TaptionRouteEngineAdapter.swift`, `TaptionActivityEngineAdapter.swift`, 하루 재생 투영은 앱 `TaptionPlan/Core/MapHomeWBSPlayback.swift` |
| 공유 엔진 | `Packages/TaptionPlanCore/`, `Packages/TaptionActivityEngine/`, `Packages/TaptionRouteEngine/`, `Packages/TaptionClassifierEngine/`, `Packages/TaptionPlanEngine/`, `Packages/TaptionPlanStore/`, `Packages/TaptionWatchSync/` |
| 앱에서 떼어 낸 로직 패키지(PKG1128A01~08) | `Packages/TaptionMapCache/`(벡터 지도 오프라인 저장소·캐시·연결 상태, 앱은 `Core/OfflineVectorTileCache.swift`의 `@_exported import`로 봄), `Packages/TaptionLedgerRules/`(결제 문자 읽기·AI 읽기 규칙·받은 글함, 통행료 계산, 메모 금액, 돈 표기·분류 짐작. 장부 `LedgerBook`·검토함·중계 호출·영수증 Vision은 앱), `Packages/TaptionTransit/`(이동 수단 판정·지하철 노선표·경로·근거 문턱), `Packages/TaptionDayEngine/`(백업·하루 판정·체류 분류·수면·층·계획·가계부 계산 등 앱 엔진 약 85파일), `Packages/TaptionDiagnostics/`(진단 로그·gzip·iCloud 내보내기, 앱·위젯 공용). 앱에는 `Core/LedgerCore.swift`(앱 전용)와 `Core/FeatureModels.swift`(앱·위젯)의 `@_exported import`로 보입니다. 위젯이 함께 쓰는 기록 규칙·표시 엔진·언어 표는 `Packages/TaptionPlanStore/Sources/TaptionPlanStore/Shared/`·`Language/`. 이 패키지들은 화면·기기 프레임워크를 import하지 않습니다(`scripts/check-app-engine-import-boundary.sh` 5번) |
| 재생 배속·줌 수식, 위젯·Live Activity 공용 코드(PKG1212A03·PKG1212A06) | `Packages/TaptionMapHomeKit/`(재생 배속·카메라 줌 수식, 시험용 `MapHomeDayPlaybackTestHooks`), `Packages/TaptionWidgetKit/`(앱과 위젯 확장이 함께 링크하는 위젯·Live Activity·고양이 그림 코드. SwiftUI·ActivityKit은 쓰되 엔진·지도·AI는 모름, 경계 검사 6번). 위젯 패키지 시험은 iOS 시뮬레이터에서만 돕니다(아래 「검증 명령」) |
| 분류 알고리즘(분류표 v5·키워드·창 특징·수단 점수·HMM·구간·장소·맥락·수면·파생 지표) | `Packages/TaptionClassifierEngine/`, 연결 어댑터는 `Packages/TaptionDayEngine`의 `TaptionActivityEngineAdapter.swift` 안 `ClassifierAdapter`·`ClassificationRecomputeCoordinator` |
| 오분류 교정 표본(옵트인·내보내기) | `Packages/TaptionDayEngine/Sources/TaptionDayEngine/MisclassificationSample.swift`(값 타입·특징값), `MisclassificationCollector.swift`(곁 파일 JSONL·요약·초기화), 설정 행 `TaptionPlan/UI/MapHomeClassificationDataRow.swift`, 「서버로 보내기」(MSC1119B01) 미리보기 시트 `MapHomeClassificationUploadSheet.swift`·전송 `MisclassificationUploader.swift`(`POST /classifier-samples`, 200건씩, 성공한 묶음만 기기에서 비움, 옵트인 꺼짐·사생활 잠금이면 보내지 않음), 맥 집계 `server/trip-relay/scripts/classifier-report.mjs`(운영자 토큰은 환경변수·`--token-file`만) |
| Watch·위젯 | `TaptionPlanWatch/`, `TaptionPlanWidget/`(일정 위젯·`SensorCollectionLiveActivity`·`TaptionPlanLiveActivity`·고양이는 앱 아틀라스), `TaptionPlanWatchWidget/` |
| 워치 공유 모델·언어 설정 | `Packages/TaptionWatchSync/`(명령 프로토콜·측정값·outbox/spool·행동 규칙·`AppLanguagePreference`, `Core/WatchSyncModels.swift`가 네 target에 다시 내보낸다), CoreML 행동 모델은 `TaptionWatchBehaviorML`(워치 앱만 링크), replay·개인화는 `Packages/TaptionDayEngine/Sources/TaptionDayEngine/WatchActivityReplay.swift` |
| 여행 공유(TSH1114A26) | 규약·암호·세션·정산은 `Packages/TaptionTripShare/`(앱·화면·저장소를 모름, 시험용 가짜 서버는 `TaptionTripShareTesting`으로 앱 시험 target에만 링크). 앱 쪽 토대는 `TaptionPlan/Core/TripShareEnvironment.swift`(전송·키체인 `com.taption.plan.tripshare`·앱 키), `TripShareStore.swift`(단일 창구), `TripShareMapping.swift`(순수 변환·id), `UX/AppModel+TripShare.swift`(한 번에 투영·`isSharedTrip` 가드). 곁 파일(`Application Support/TripShare/<roomId>.json`, 백업 제외)은 패키지의 `TripShareSidecar.swift`. 화면은 `TaptionPlan/UI/TripShare*.swift`. SQLite 스키마·저장 포맷은 바꾸지 않고 좌표는 방에 올리지 않습니다 |
| 가계부 통행료 | 계산(같은 길 규칙·정가·길 모양·시간대 할인 `LedgerTollRepeat`·`LedgerTollRoute`·`LedgerTollDiscount`, 지난 톨게이트 판정 `LedgerTollGate`·`TollUnit`, 카카오 예상 `LedgerTollKakao`, 바닥 목록·바로잡기)은 `Packages/TaptionLedgerRules/Sources/TaptionLedgerRules/`(PKG1128A07). 앱에는 실행기와 기기 캐시만 남습니다: `TaptionPlan/Core/LedgerTollRepeat.swift`(`LedgerTollRepeatRunner`·관찰자 `LedgerTollRepeatObserver`), `TaptionPlan/Core/LedgerTollGate.swift`(`TollUnitStore`·`LedgerTollFareStore`·`LedgerTollGateRunner`·`LedgerTollKakaoRunner`). 서버는 `server/trip-relay/src/expressway.js`(`GET /ex/units`·`GET /ex/fare`, 비밀값 `EX_API_KEY`)와 `server/trip-relay/src/directions.js`(`POST /kakao/directions`, `KAKAO_REST_API_KEY`). 규칙은 아래 「가계부 통행료」 |
| Apple 모델(PCC → 기기 모델 → 중계 큐) | 판단은 `Packages/TaptionAssistant/Sources/TaptionAssistantKit/AppleModelRouter.swift`(순수 함수, FoundationModels를 모름, 시험 `AppleModelRouterTests`), 조건 읽기·PCC 호출·스위치 `isPrivateCloudComputeEnabled`는 `TaptionPlan/UI/AppleModelEnvironment.swift`. 설계와 승인 뒤 할 일은 `docs/AI_SERVER_PLAN.md` |
| 중계 서버 호출 | `Packages/TaptionAssistant/Sources/TaptionAssistantKit/RelayCall.swift`(`RelayResult`, 성공으로 볼 상태는 부르는 쪽이 정함, RFT1124A01). 새 호출도 이 길을 씁니다 |
| 이동 수단 판정 | `Packages/TaptionTransit/Sources/TaptionTransit/TravelModeClassifier.swift`(순서)·`+Signals.swift`(신호)·`+Stages.swift`(단계별 판정, RFT1125A04). 결과 고정 시험 `TravelModeClassifierGoldenTests` |
| 미니 채팅·서버 AI | 화면 `UI/MapHomeAIMiniChat.swift`, 서버에 보낼 문맥 `MapHomeAICommandContext.swift`, 기기 처리 `MapHomeAIOnDevice.swift`, 받아쓰기 `MapHomeScreenRecording.swift`(`MapHomeDictationTranscript`), 동의 `AIConsentViews.swift`, 패키지 `AssistantRequestRoute.swift`·`AssistantCommandGateway.swift`·`AITaskFallback.swift`. 규칙은 아래 「AI 2단 구조」 |
| 중계 서버·운영 콘솔 | `server/trip-relay/`(Cloudflare Worker·D1·Durable Object, 규격과 배포는 그 `README.md`), `tools/admin-console/`(운영 페이지·야간 학습) |
| 글꼴 | `Font.tp(크기, 굵기)`(`TaptionPlan/UI/TaptionFont.swift`, RFT1125A02) |
| 회귀 테스트 | `TaptionPlanTests/`, 각 package의 `Tests/` |

위젯 target은 `TaptionDayEngine`(`PlanningEngine.swift` 등)을 링크하지 않습니다. 위젯이 쓰는 엔진은 앱·위젯 공용 `Packages/TaptionPlanStore/Sources/TaptionPlanStore/Shared/WidgetSharedEngines.swift`에, 위젯·Live Activity 화면 코드는 `Packages/TaptionWidgetKit`에 둡니다. 저장소 소스는 위젯 인텐트가 DB에 직접 쓰므로 위젯에도 컴파일됩니다.

센서 갱신의 체류·층·이동 계산은 `UX/SensorTimelineDerivation.swift`에서 주 스레드 밖으로 돕니다. 잠근 이동 합치기와 저장은 주 스레드의 최신 `snapshot`에서 하고, 계산 중 `snapshotRevision`이 바뀌면 마지막 단계를 다시 합니다.

Plan의 Xcode 프로젝트는 저장소와 같은 상위 폴더에 둔 `../BOKKI BYOA`의 Swift 제품 `BOKKIBYOA`를 참조한다. `AgentHandoff`와 `BYOAHandoffView`를 포함한 rc.5 이상이 필요하다. 로컬 전달은 사용자가 직접 공유하고 붙여넣은 단회 후보만 미리 본 뒤 승인한다. 인증된 제품 로그인 서버와 서명 키 등록이 끝나기 전에는 중앙 허브 세션을 주입하지 않는다. 기존 중계 키로 중앙 티켓을 만들지 않는다.

앱 전용 프레임워크와 화면은 Swift Package로 옮기지 않습니다. 예외는 AI 기능입니다(ADR-005, 대표 결정 2026-11-14): `Packages/TaptionAssistant`로 차례로 옮기고, 패키지는 앱 모델·화면·엔진을 직접 모르며 앱이 호스트 프로토콜로 이어 줍니다. 지금 옮겨진 것(PKG1114A10·PKG1114A19): 규칙 모델·평가기(`TaptionRules`), 명령에 실려 오는 값·질문·승인 값과 글·날짜 읽기·번호 가리기, 동작 등록부의 읽기 쪽(`AssistantOperationSpec`·`AssistantOperationReading`·`AssistantParsedOperation`)(`TaptionAssistantProtocol`, 이름표 제목의 언어 값 때문에 `TaptionWatchSync`에 의존), 중계 키 보관·주소·요청 만들기·보내기·주 키 바꾸기 문, 주 키 등록·바꾸기(`AssistantRegistration`), PIN 표시와 서버 거절 읽기, 연결 키·이름표, 맡긴 일 큐, 질문 저장소, 명령 결과 알리기·처리한 id 기억·확인 간격(`TaptionAssistantKit`), 가계부 값 타입과 정산 계산(`Packages/TaptionLedgerCore`). Kit은 앱 설정·사생활 잠금을 직접 읽지 않고 `AssistantEnvironment`(키 저장소·기기 설정·세션·주소·헤더에 실을 공유 수준과 잠금 여부)로 받으며, 앱의 `AssistantEnvironment.live`가 지금 값을 넣습니다. 앱은 `@_exported import`로 보고, 문구(`MapHomeLanguage`)·앱 모델·지금 환경으로 부르는 길은 앱의 extension으로 남아 있습니다. RMN1114A25에서 더 옮긴 것: 명령이 담는 값 타입(`TripItemStatus`·`AssistantDisplayOption`·`AssistantScreen`·`AssistantSetting`·`AssistantExpenseChange`·말풍선 종류, 결제 문자 규칙 `LedgerMessageRule`은 `TaptionRules`), 등록부 동작 39개의 읽기 형과 목록(`AssistantOperations`)·종류(`AssistantActionKind`)·켜고 끄기(`AssistantActionToggles`), 명령·명령 묶음(`AssistantCommand`·`AssistantCommandBatch`), 묶음 걸러 내기(`AssistantCommandLedger.unseen`·`AssistantKeyFilter`). 이 때문에 Protocol은 `TaptionLedgerCore`·`TaptionPlanStore`·`TaptionPlanCore`의 값 타입에도 의존합니다(저장소는 부르지 않음). 앱에는 문구·저장 키·앱 모델로 읽고 쓰는 extension과 동작마다의 `apply` extension이 남아 있습니다. 명령 읽기 본체(`AssistantCommandParser.parse`와 예전 동작 49개의 읽기)·장부·실행·기록·화면은 아직 앱에 있고, 남은 순서와 멈춘 까닭은 `docs/AI_SERVER_PLAN.md`에 있습니다. 기기 설정 키·요청 모양은 패키지 시험(`swift test --package-path Packages/TaptionAssistant`)과 앱 시험 `AssistantRelayTests`(키체인 자리 포함)가 고정합니다. package import 경계 검사는 `bash scripts/check-app-engine-import-boundary.sh`로 확인합니다.

`MapHomeView`는 저장 속성·init·body만 본 파일에 두고 나머지는 `타입+기능.swift` extension에 둡니다. 동결 예산(`docs/architecture-baseline.json`의 `frozen_files`)에 붙은 파일에는 기능을 더하지 않습니다. 계산만 하고 그 파일의 사설 상태에 닿지 않는 타입은 새 파일로 떼어 내고(예: `AppShellLaunchGate.swift`, `PlanBackupRouteFallbackEngine.swift`, `MapHomeSectionDetailEngine.swift`), 뺀 만큼 예산을 낮춰 다시 잠급니다 — 남겨 둔 여유는 다음 기능이 조용히 들어오는 자리가 됩니다. 지금 동결 파일 목록(`frozen_files`)은 비어 있습니다(RFT1125A01에서 시간 막대 파일을 가름). 확인은 `python3 scripts/architecture-metrics.py --check docs/architecture-baseline.json`.

HealthKit의 앱 읽기/import 허용 목록은 `TaptionHealthReadScope`의 8개 항목(운동·수면·심박·걸음·걷기/달리기 거리·자전거 거리·활동 에너지·운동 경로)입니다. 전체 타입 카탈로그는 기존 원본 해석용이며 신규 권한/수집 범위가 아닙니다. 임상·투약·영양·시력·특성·활동 요약 신규 조회는 하지 않고 기존 저장 원본은 보존합니다.

Watch 앱은 백그라운드 수집과 시계 페이스 중심이고 상세 설정은 iPhone에서 합니다(대표 결정). 움직임 수집은 앱을 처음 확인할 때 한 번만 저전력으로 켜고(`AppleWatchCollectionDefaults`), 백그라운드 전송은 `WatchAppDelegate`가 요청합니다. 시계 페이스·Watch의 고양이 그림은 `testWriteWatchCatSpritesWhenRequested`(`TAPTION_WATCH_CATS`)로, 잠금화면 자세 아틀라스는 `testWritePoseAtlasWhenRequested`(`TAPTION_POSE_ATLAS`)로 다시 만듭니다. Apple Watch 데이터는 iPhone HealthKit과 Watch 앱 저전력 수집으로 받습니다. iPhone의 TaptionPlan target은 Watch 앱을 빌드·임베딩합니다(WCH1105A01). 앱 활성화 시 건강 연결이 켜져 있으면 즉시 증분 조회하고, 페어링된 Watch가 있으며 아직 건강 연결을 요청하지 않은 경우 사용자 승인을 요청합니다. Watch 앱 설치·실시간 메시지 응답은 건강 조회 조건이 아닙니다. 건강 데이터의 Watch→iPhone 동기화 시점과 읽기 허용 여부는 앱이 강제로 제어하거나 판별할 수 없습니다. 새로 설치한 기기는 첫 실행 시각부터 건강 앱·Watch 기록을 받습니다(`HealthRecordingStart`, HLT1106A01). 첫 실행 때 기존 기록이 있으면 0(제한 없음)으로 두어 쓰던 기기의 기록은 그대로입니다. 일정·사진은 이 제한을 받지 않습니다. Apple Watch(arm64_32)는 `Int`가 32비트라 `Int(UInt32.max)` 같은 변환이 멈추므로 Watch 소스에서는 `WatchSensorQueryPlanTests`가 이를 검사합니다(WCH1106A01).

## 보존해야 할 데이터 계약

- 분류표는 `Packages/TaptionPlanCore/Sources/TaptionPlanCore/Resources/record-classification.json`(파일 안 `version` 5) 하나입니다. 앱·위젯 카탈로그(`RecordClassificationCatalog`)와 분류 패키지(`ClassifierTaxonomy.current`)·`ActivityTaxonomy.default`가 모두 `ActivityTaxonomyResource.data`로 이 바이트를 읽습니다. 앱 번들에 따로 두지 않습니다. 제목·behavior 키워드 판정은 `ClassifierKeywords` 하나(단어 경계)만 씁니다.
- `ActualRecord.classificationScore`·`lockReason`은 `decodeIfPresent`/`encodeIfPresent`라 예전 기록은 다시 저장해도 바이트가 같습니다. 자동 재계산이 지키는 것은 `ActualRecord.userOwned(_:)`(수동 입력·`manuallyCorrected`·`lockReason == .user`·교정표, 한국어 '사용자 확인/교정' 근거는 대체 경로)뿐입니다. 분류 규칙 버전(`ClassificationRules.version`, 지금 `classifier-v1r4`)이 바뀐 날은 하루 갱신 때 한 번만 안정 잠금을 풀고 다시 분류하며 `<규칙 버전>:<yyyy-MM-dd>` 표식을 `taption-store.sqlite`의 `meta` 표에 남깁니다(전체 삭제 때 함께 지워짐). 원본 표본이 30개 미만인 날은 기존 결과를 그대로 두고 표식만 남깁니다(`skipped-no-raw`, 오늘은 제외). 저장소를 주입한 시험에서는 재계산이 꺼집니다. 규칙 버전을 올리면 `ClassificationBackfill`이 앱이 앞에 있을 때 30초 뒤부터 지난 날 전체(오늘 제외, 최신부터)를 하루씩 2초 간격으로 같은 하루 갱신 경로로 다시 만들고 저장합니다. 화면의 하루 갱신이 돌면 기다리고, 앱이 뒤로 가면 멈췄다가 날짜 표식으로 이어 하며, 끝나면 `classification-backfill:<규칙 버전>` 표식으로 다시 돌지 않습니다. 실패한 날은 그날을 열 때 하루 갱신이 다시 계산하고, 확정 요약이 있던 날은 다시 확정합니다(HMM1101A01).
- 낮잠은 Apple Watch가 잰 낮 수면만입니다(대표 결정, RIG1103A02). 워치가 잰(직접 입력 아님) 수면 세션이 9~21시 안에서 4시간 이하이고(대표 결정 2026-11-08) 그 밤(전날 18시~12시)의 가장 긴 세션이 아니면 `AppleWatchNapPolicy`가 자동 HealthKit·워치 수면 기록을 `낮잠`/`nap`으로 바꾸고 근거 `Apple Watch 낮잠 수면 기록`을 더합니다. 휴대폰 정지·아이폰 건강 앱 추정은 낮잠이 되지 않고, 사용자 기록은 건드리지 않으며, HealthKit 표본·`modelVersion`은 그대로입니다. 분석에서는 수면으로 셉니다.
- 자동 분류 기록의 `modelVersion`은 `classifier-v1/<단계>`(`AutomaticModelVersion`)입니다. 예전 문자열은 `legacyAutomaticModelVersions`로 같은 단계의 별칭이며, 비교는 반드시 `AutomaticModelVersion.matches`를 거칩니다. HealthKit·워치 원본과 사용자 확정 수면의 버전은 바꾸지 않습니다.
- 하루 자동 분류 적용 순서는 `AppModel.applyClassifierOutput` 하나입니다. 수면 규칙은 `SleepFusion` 하나입니다(ALG1102A01). 휴대폰 수면 후보 고르기는 `SleepFusion.phoneOnly`(앱 쪽 `PhoneSleepFusion`)이고, 낮 창(9~21시) 안에 다 들어가거나 30분 미만인 휴대폰 후보는 먼저 버립니다(휴대폰 정지는 낮잠이 되지 않음). 워치·HealthKit 수면과 겹치는 휴대폰 추정은 하루 갱신과 건강 갱신(`SleepActualReconciliationEngine` → `PhoneSleepFusion.droppingCovered`) 모두에서 버립니다. 낮잠 판정(`AppleWatchNapPolicy`)도 낮 창·4시간 기준을 `SleepFusion.isNap`에서 읽습니다. 체류 감지는 중심점 기준이고 예전 장소 키는 반경 절반 안에서 별칭으로 유지합니다. 연봉 잠금 화면 키는 `SalaryLiveSnapshot` 하나입니다.
- 이동 수단은 규칙·역 궤적 감지기가 만든 구간 위에서 `ClassifierAdapter.resolvingTravelModes`가 HMM으로 고칩니다. 확인·잠금·워치·사용자 근거, 유효 노선, 버스·택시·기차는 규칙을 유지하고, HMM은 지하철·기차를 새로 만들지 않으며 차량을 걷기로 내리지 않습니다. 저장 원본에 정류장·철도 표시가 없어 버스 탄 날의 효과는 아직 검증되지 않았습니다(HMM1101A01).

- `PlanRepository`와 `HealthKitImportStore`는 기존 날짜 없는 snapshot 키 `0000-00-00`을 읽기 위해 `allowsUndatedSnapshots`를 켭니다. 일반 날짜, event, map 검증은 이 예외를 물려받지 않아야 합니다.
- `TaptionPlanCore`의 정본 Codable envelope는 현재 포맷만 읽고 변환을 한 번만 수행합니다. 백업 파일(`yyyy-MM.taptionbackup`)은 `TaptionBackupFormat` 맨 위 설명을 따릅니다. 새 파일은 버전 3(`TAPTBK03`: 프레임 평문은 봉인 길이뿐이고 코덱·압축 전 크기는 봉인 안, 봉인 길이는 Padmé로 채움)으로 쓰고, 버전 2(`TAPTBK02`)는 대표 승인 예외로 계속 읽습니다(2026-11-08). 버전 1은 읽지 않습니다. 복원·합치기는 저장소 옆 `.taption-restore-staging/`에 끝까지 풀어 검증한 뒤 한 트랜잭션으로 합칩니다(`TaptionStoreBackupRestore.swift`). 메모 저장소는 커밋 뒤 표시(`backup.restore.pendingMemos`)를 따라 마저 합칩니다.
- 센서 단일 레코드는 `TaptionPlanBinaryRecord`를 통해 `TSR1` 고정 필드 순서로 직접 저장/복원합니다. UUID는 16바이트, 실수/시각은 원래 64비트, 정수는 little-endian 64비트, 문자열은 UTF-8 길이와 원문, optional은 별도 존재 태그를 사용합니다. 52개 필드·중첩 센서·enum의 모든 값을 보존하며 필드 순서/enum 코드를 바꿀 때는 형식 버전을 올려야 합니다. 기존 SHA-256·바이트 수·LZFSE envelope 검사를 생략하지 않습니다. 정상 읽기는 현재 형식만 사용하며, 실패한 센서 행의 envelope·체크섬이 유효하고 내부가 bplist00인 경우에만 기존 PropertyList를 한 번 해석해 조건부 repair 트랜잭션으로 TSR1에 저장합니다. UUID·sequence와 SQLite 시각의 1µs 이내 일치를 확인하고 삭제 generation·원래 행 비교를 유지합니다. 실제 사용자 DB를 도구로 삭제/초기화하지 않습니다. 일반 Codable/JSON 모델과 portable 백업 경로는 독립적으로 유지합니다. 읽을 수 없는 센서 원본 때문에 수동 백업이 중단되면 localSensorArchiveIncomplete로 구분하고 기존 기록/백업을 보존합니다.
- 활동 기록은 `actual_records`의 형식 있는 SQLite 열에 저장합니다. UUID와 중복 출현 순서로 행 키를 만들고 별도 `position`으로 원래 배열 순서를 보존합니다. 시작/종료/생성 시각은 Foundation 기준 시각의 REAL로 저장하며, 제목·분류·연결·source·confidence·provenance·분류 잠금은 별도 열입니다. 가변 evidence만 현재 정본 codec으로 저장합니다. `plan.actuals`에는 형식 버전과 건수만 남고, 이전512건 배열 분할/manifest/원본 중복 테이블은 사용하지 않습니다.
- `actual_record_ranges`의1차원 RTree가 겹치는 시간 구간을 찾습니다. Float 경계의 바깥 반올림으로 얻은 후보를 원래 REAL 시각으로 다시 제한하므로 자정·소수점 경계·진행 중 기록을 유지합니다. 조회는 revision과 행을 같은 WAL 읽기 트랜잭션에서 가져옵니다. DB 트리거가 행 삽입/수정/삭제 시 시간 인덱스와 활동 revision을 함께 갱신합니다.
- `SQLitePlanRepository`는 마지막 확정 snapshot 하나와 영역별 검증 정보·활동 revision·행 키를 재사용합니다. 같은 연결의 `data_version`·`total_changes64`와 삭제 generation이 같으면 payload를 읽지 않습니다. 외부 변경은 작은 snapshot 영역의 바이트와 활동 revision으로 구분하며, 센서·설정만 바뀌면 활동 전체를 다시 읽지 않습니다. 메모리 압력·삭제·로드 실패 때 캐시를 비우고 오래된 계산이 다시 채우지 못하게 합니다.
- `PlanActualEdit`는 불변 원본 배열과 한 건만 바꾼 결과 배열을 묶습니다. 저장소의 확정 배열과 입력 결과가 각각 같은 저장 공간을 공유할 때만 단건 UPSERT를 사용합니다. 다른 수정이 섞였거나 외부 revision이 바뀌면 전체 변경 비교로 돌아가며 변경된 행만 저장합니다. 루틴/계획 연결은 이 API를 사용합니다. 시작 정리 worker는 내용이 바뀌지 않은 활동 배열의 저장 공간을 유지해 이 경로와 범위 조회가 끊기지 않게 합니다. 원본이 없는 전체 가져오기는512행 단위로 SQLite 바인딩을 만듭니다. 같은 트랜잭션 안에서 행별 인덱스 트리거를 잠시 제거하고 정본 행을 넣은 뒤 SQL 한 번으로 RTree를 구성하고 트리거를 복구합니다. 활동 revision도 한 번 올리고 metadata와 함께 확정합니다. 중간 스키마는 다른 연결에 공개되지 않으며 DDL도 rollback 대상입니다. 오류·취소는 전부 rollback합니다.
- 저장 직후 반영 확인은 `PlanDataRepository.existingActualIDs(_:)`로 확인할 기록 id만 조회합니다. 전체 `load()`로 확인하면 실기기 2만8천 행을 다시 읽어(읽기 126ms·해독 67ms) 구간 편집을 드래그할 때마다 붙습니다(2026-10-28 기기 로그: 9초에 26회·세션 9.6초).
- 기존 배포본의 활동 배열은 최초 로드에서 한 번만 typed 행으로 이관합니다. 이관과 작은 형식 header 교체를 같은 트랜잭션에서 수행하며 중복 원본은 유지하지 않습니다. 구버전 앱의 DB 읽기/쓰기는 지원하지 않습니다. 개발 단계에서만 사용했던 B01 묶음 형식도 지원하지 않습니다. 실제 사용자 DB·백업 파일을 작업 도구로 삭제하거나 변환하지 않습니다. 다른 작은 snapshot 영역과 portable 백업의 현재 모델은 유지합니다.
- 신규 iCloud 백업은 Gregorian 날짜 키 `yyyy-MM-dd`로 분할합니다. 각 날짜의 snapshot/raw는 기존 V4 페이지 LZFSE 압축·AES-GCM·체크섬 계약을 사용합니다. 로컬 DB 정본 형식과 과거 월별 백업은 유지합니다. 오늘은 매번 갱신하며 지난 날짜는 마지막 하루 범위 원본 저장/검증 후 계정 키로 인증된 작은 `.dailycomplete`를 기록합니다. 전체 날짜의 저장과 검증이 끝난 뒤에만 최근 성공 시각을 갱신합니다. 이후에는 완료 표식과 참조 파일 존재만 확인하고 해당 날짜의 센서 payload·암호문을 다시 읽거나 저장하지 않습니다. 자정 경계는 고정86,400초가 아닌 시간대의 다음 날짜 시작입니다. 미래 계획은 오늘의 미완성 백업에 포함합니다.
- 센서 날짜 목록은 SQLite 시각 메타데이터만 조회합니다. snapshot 날짜 분류는 메모리에 있는 기록 수에 비례하는 비용이 남으며, 첫 일별 백업은 과거 누락 날짜를 모두 저장해야 합니다. 백그라운드 snapshot 갱신은 기존 raw 세대를 참조해 재암호화하지 않고 완료 표식을 만들지 않습니다. 일별 파일 저장은 iCloud Documents가 정본이며 기존 월별 CloudKit manifest 본문 재병합을 실행하지 않습니다. 원래 월별 파일은 복원 시 함께 읽고, 날짜 간 계획/메모 연결은 모든 조각을 합친 뒤 검사합니다. 일별 복원은 기존120개 월 파일 제한으로 잘리지 않으며 최신 날짜 파일을 읽지 못하면 부분 복원을 성공으로 표시하지 않습니다.
- 일별 저장은 최신/직전 snapshot과 동시 분기를 보존합니다. 저장 직전 세대의 조상 중 더 오래된 것만 정리하고, 제거한 snapshot에서만 참조하던 raw 세대만 정리합니다. 다른 기기가 아직 게시 중일 수 있는 고립 raw 파일은 제거하지 않습니다. 실제 두 기기 동시 게시·실기기 전송 시간은 자동 테스트와 구분합니다.
- 진단 로그 패키지는 민감정보 제거 후 표준 gzip(`.txt.gz`)으로 압축하며, latest.json의 파일명·바이트 수는 실제 압축 파일을 가리킵니다. 이전 `.txt` 업로드 파일의 읽기/전송 경로는 유지합니다.
- 백업 포맷·암호화·체크섬·세대 참조를 바꾸기 전에는 현재 구현과 요청 기록을 확인합니다. 읽기 호환·복원·rollback 기준 없이 기존 백업을 제거하거나 변환하지 않습니다.

- 앱의 복원 메뉴는 `loadLatestBackupPackage(streamRaw: true)`로 V4 raw 암호문을 파일 페이지로 읽고 `PlanStagedRawRestore`의 SQLite cursor를 최대 256행/기본 1MiB씩 소비합니다. 단일 항목은 하드 4MiB 제한입니다. 기존 `.available(payload)`는 호환·진단 경로이며 전체 배열을 반환합니다.
- `RestoreStaging/restore-journal.sqlite`에는 target snapshot digest·세션·필요 저장소·삭제 generation을 기록합니다. 원본 삽입과 `restore_receipts`/`raw_restore_receipts`는 같은 SQLite 트랜잭션입니다. bootstrap은 snapshot 공개 전에 pending 복원을 확정하거나 동일한 신규 원본만 rollback하며, 필요한 저장소가 없으면 journal을 지우지 않습니다. 원본 DB·App Group 경로·facade는 바꾸지 않습니다.
- 과거 snapshot에 연결된 V1–V3 월은 수동 백업에서 보호된 migration journal을 사용해 V4 불변 세대로 변환하며 원본을 유지합니다. raw-only legacy 월, V1–V3 단일 GCM의 strict streaming, 실제 peak memory는 아직 별도 미완료 기준입니다. CloudKit은 Debug Development만 자동 활성화되며, CAS의 본문 재병합·pending 참조·보존 정책은 실제 두 기기 검증과 구분합니다.

## 445와 446 실기기 비교

TFB0101A03 · 같은 11 Pro의 같은 날짜 쌍과 지도 중심·확대율을 사용한다. 무선 화면 관측값에는 전송 지연이 포함된다. 기기 내부 시간과 별도 열에 적는다.

| 항목 | 측정과 판정 |
| --- | --- |
| 날짜 왕복 | 같은 날짜를 양방향으로 각각 3회 이상 전환한다. 탭부터 선택·집계·우측 배지가 새 날짜와 일치하는 첫 프레임까지 각각 기록한다. 이전 활동 시간이 잠깐 보이는지도 확인한다. |
| 지도 재방문 | 첫 진입 후 다른 날짜로 이동했다 돌아온다. 경로·주석과 도로·지명 표시를 분리하고 같은 방향의 중앙값과 횟수를 비교한다. 자연 종료 뒤 첫 실행과 재방문을 섞지 않는다. |
| 대기 CPU | 같은 날씨 효과·줌·전면 상태에서 재생과 입력을 멈춘다. 공용 Mac 계측 시간에 Activity Monitor로 각 20초간 Plan 프로세스의 평균 CPU를 비교한다. 연결 중단·프로세스 누락은 결측으로 남긴다. 그리기 주기만으로 CPU 감소율을 추정하지 않는다. |
| 기록 보존 | 갱신 직전과 검증 직후 WBSArchive 3으로 두 DB와 존재하는 WAL을 각 두 벌 확보한다. 원본 전후 해시와 사본을 대조하고 별도 작업 사본에서 SQLite 무결성, 거래 5건의 중복 여부와 메모 전체 필드를 비교한다. 자동 활동 변동은 분리한다. |

사전 불일치 시 설치를 멈추고 사후 불일치 시 복원·재삽입 없이 사본을 보존한다. 공개 기록에는 집계와 판정만 남긴다. [실기기 확인 목록](test.md#실기기-확인-목록)에 미측정 항목을 유지한다.

## 비용이 큰 경로를 찾을 때

전체 snapshot의 변경 여부는 연결의 변경 토큰으로 먼저 확인합니다. 다른 연결은 `PRAGMA data_version`, 같은 연결은 `sqlite3_total_changes64`로 감지하며 연결 간 토큰을 비교하지 않습니다. 토큰은 SELECT 전에 읽습니다. `repository_local_load`는 SQL 읽기·작은 영역 검증·모델 생성 시간과 `actual_rows_read`를 기록합니다. `repository_local_save`는 읽기·모델 변환·SQL 쓰기·작은 영역 검증 시간, `compared_actual_records`·`written_actual_records`를 기록합니다. 대량 가져오기의 `write_ms`는 바인딩용 evidence 변환과 인덱스 구성도 포함합니다. 개별 시간 필드를 실제 디스크 I/O나 UI 지연과 동일시하지 않습니다.

`repository_local_load`의 `rows`는 **스냅샷에 담기는 종류만 읽은 행 수**입니다. 같은 `records` 표에 사는 HealthKit 원본 표본(`healthkit-sample`)은 `HealthKitImportStore`가 직접 쓰고 읽으므로 시작 적재에서 읽지 않습니다(`TaptionStoreV2.allRecordRows(kinds:)`). 2026-10-27 실기기 로그에서 1,284,890행 중 1,258,394행이 그 표본이었고, 걸러 읽기 전에는 읽기에만 9.4~13.8초를 썼습니다(해독은 70~90ms). 스냅샷에 종류를 더할 때는 `TaptionStoreRepository.Kind`에 함께 넣어야 하며, 그러지 않으면 그 행은 적재에서 조용히 빠집니다 — `testLoadSkipsRowsOutsideTheSnapshotAndSaveKeepsThem`이 이 계약을 잠급니다.

하루를 읽는 동안 전역 `dayProjectionRevision`이 올랐다고 **다 읽은 하루를 버리지 않습니다**. 이 개정은 다른 날 기록이 바뀌어도 오르는 값이라, 그날 원본이 그대로여도 어긋납니다. 빌드 243 실기기 로그에서는 `day_snapshot_load_finished`가 `readings=930`인데 `map_day_snapshot_loaded`는 `is_complete=false`로 남았고, 지도는 점 1개인 채로 **60분**을 보내다 앱을 다시 열었을 때(3,630초) 비로소 810개가 됐습니다. 판정은 `PlanDayDataSnapshot.keepsLoadedSnapshot` — **완전히 읽은 하루(`isComplete`)면 개정이 어긋나도 그대로 쓰고**, 못 읽은 날만 버립니다. 화면은 개정이 다르면 `rebase`로 원본만 다시 맞춥니다. 빈 스냅샷을 돌려주는 경로를 만들 때는 그 빈 값을 **누가 언제 다시 채우는지**를 같은 자리에서 정합니다 — 다시 읽을 계기가 없으면 그 화면은 영구 손실입니다. `testCompleteDaySnapshotSurvivesARevisionBumpButIncompleteDoesNot`이 이 계약을 잠급니다.

일자 지도 문서의 생성·재계산은 `actuals(in:matching:)`으로 현재 확정 원본에 대응하는 날짜만 읽습니다. 저장 전 수정, 외부 변경 또는 메모리 압력으로 원본 일치가 보장되지 않으면 캡처한 메모리 원본을 사용하며 오래된 비동기 결과는 revision으로 폐기합니다. `repository_actual_range`에는 조회 건수·전체 건수·경과 시간만 기록합니다. 이미 완성된 일자 캐시의 조회는 정본 DB를 추가로 읽지 않습니다. 전체 앱 초기 로드·portable 백업·일괄 분석은 여전히 전체 모델을 구성하며, 일반 배열 변경의 비교와 전체 재정렬은 전체 건수에 비례합니다. 단건 API의 저장 시간은 Swift 배열 복사·화면 갱신을 포함한 전체 편집 지연과 구분합니다.

활동 전체 조회는 SQLite cursor를 한 번 순회하면서 최종 모델과 행 키를 만듭니다. 중간 전체 `ActualRow` 배열을 유지하지 않으며 순서·건수·원본 해석 오류나 취소는 부분 결과를 반환하지 않습니다. 날짜 조회는 같은 WAL 읽기 트랜잭션에서 generation·revision·root를 확인한 뒤 RTree로 `position`만 조회하고, 이미 확정한 불변 배열의 해당 항목을 반환합니다. 범위 조회에서 제목·evidence를 다시 읽거나 decode하지 않습니다. 전체 조회의 `read_ms`에는 cursor의 모델 변환도 포함되므로 이전 기록의 SQL/변환 분리 시간과 직접 비교하지 않습니다.

전체 cursor의 제목·분류·출처·확신도·행동·모델 버전과 evidence는 열마다 최대 4KiB 값 하나만 재사용합니다. SQLite의 원문 바이트와 정확히 같을 때만 기존 값을 돌려주며 Unicode 정규화 동등성으로 대체하지 않습니다. 캐시는 조회 종료/오류 시 폐기하며, 큰 값이나 다른 원문은 다시 읽고 검증합니다.

센서 조회는 `TimeSpan.contains`와 같은 양 끝 포함 조건을 SQL의 `domain`·`timestamp` 범위에 전달합니다. 날짜 키를 만든 시간대가 바뀌어도 실제 시각이 범위 안이면 가져옵니다. `events_domain_timestamp_index`는 기존 대형 DB의 동기 초기화를 늦추지 않도록 저장소 actor의 첫 범위 조회 때 생성하고, 이후 재사용합니다. payload decode 후 원래 시각 필터·원본 복구·generation·취소 검사는 유지합니다. 한 날짜 전체를 읽고 Swift에서 대부분을 버리는 경로는 사용하지 않습니다.

시작 화면은 복원 journal·잠금·접근 상태를 확인하고 설정 및 지도 shell이 준비되면 열린다. 초기 진행 표시는 목표(0.36 → 0.86)에 닿아도 준비가 끝나지 않았으면 계속 올라가되, **저장소 적재가 끝나기 전에는 0.90이 천장**이고 적재 뒤에야 0.97까지 간다(`AppShellInitialLaunchProgressMath.goal`/`crawlCap`, `AppShellView`). 예전에는 적재가 도는 내내 0.97까지 밀어 올려 데이터를 읽는 몇 초 동안 화면이 97%에서 멈춘 것처럼 보였다(대표 지적, 2026-10-26). 0.96·0.98 목표는 `sceneBecameActive()`가 돌아온 직후에 불리는데 그 안의 전체 적재는 기다리지 않으므로, 천장이 없으면 진행선이 적재보다 먼저 결승선에 닿는다. SQLite의 `loadStartupSnapshot()`은 metadata·settings·categories만 읽으며 전체 이력의 성공을 보증하거나 조회 캐시에 빈 이력을 넣지 않는다. pending 복원 journal·legacy 저장소·설정 읽기 실패 때는 기존 전체 로드 절차를 따른다. 전체 로드 전 일자 DB preview는 읽기 전용이며 편집·저장을 차단한다. 전체 로드 실패 때도 기존 원본 덮어쓰기 차단을 유지한다. `prepareLocalDataForDisplay()`는 전체 로컬 원본까지만 기다리고, 데이터 변경에 쓰는 `bootstrap()`은 기록 정리·저장 완료까지 기다린다. 정리 worker는 현재 revision과 일치하는 결과만 반영하며 그 결과를 메인 actor에서 다시 정리하지 않는다. `startup_settings_ready`, `initial_launch_ready`, `bootstrap_local_snapshot` / `bootstrap_preparation`으로 설정·화면 진입·전체 로드·정리 시간을 구분한다. `map_shell` 게이트 값만으로 "지도가 준비됐다"고 판정하지 않는다 — 15,000ms 언저리(실측 15,141ms)면 그것은 데이터가 아니라 `initialReadyForced` 안전장치가 연 시각이다. 그때는 같은 세션의 `map_day_snapshot_loaded`(`readings`·`is_complete`)를 함께 본다.

백그라운드 갱신의 성패는 **전역 오류 배너(`userFacingError`)가 아니라 이번 작업이 오류를 새로 세웠는지**로 판정한다. 배너는 앞선 실패가 남아 있거나 적재가 회복되며 지워지기도 해서, 그것을 성공 조건으로 쓰면 일을 다 하고도 `BGTask.setTaskCompleted(success: false)`를 부른다 — iOS는 그 앱의 배경 갱신을 뒤로 미룬다. 빌드 244 실기기 로그에서는 26회 중 17회가 실패로 기록됐는데, 실패한 창 안에서도 `integration_refresh_finished`는 `actuals`·`travel`·`weather`를 모두 채우고 끝났다. 배경에서는 HealthKit 오류도 배너를 세우지 않는다(`refreshEnabledData` → `refreshHealthData(showErrors: isSceneActive)`) — 잠긴 기기의 `Protected health data is inaccessible`(code 6)은 정상이다. `testBackgroundRefreshDoesNotTreatALeftoverBannerAsFailure`와 `testBackgroundRefreshReportsANewError`가 두 방향을 잠근다.

배경 갱신은 **화면이 떠 있으면 물러난다**(`performBackgroundRefresh`의 `isSceneActive` 검사, `background_refresh_yielded`). 콜드 스타트에서 BGAppRefresh가 앱을 깨우고 곧바로 사용자가 앱을 열면 두 경로가 같은 저장소·센서·통합 갱신을 나눠 쓴다. 빌드 244 로그의 23:24 세션에서 `bootstrap_local_snapshot` 517→1,946ms, `repository_local_load` 해독 85→1,066ms, `bootstrap_preparation` 46→4,657ms, 첫 화면 1,158→3,142ms였다. 화면 쪽이 같은 일을 곧바로 하므로 배경 갱신이 또 하지 않는다. `bootstrap_preparation_pass`는 준비가 몇 번 돌았는지 남긴다 — 겹칠 때 그 값이 1이면 남은 지연은 "여러 번 돌아서"가 아니라 "밀려서"다. `testBackgroundRefreshYieldsWhileTheSceneIsActive`가 대조군(배경에서는 저장까지 감)과 함께 잠근다.

시간선 창은 `timeline_window`로 남긴다(`MapHomeTimelineWindowRecord`). `source`(`zoom`·`select`·`handle_end`·`recenter_before`·`recenter_after`)와 `window`·`selected`·`duration_minutes`를 기록하고, **`handle_ratio`는 화면이 손잡이를 그리는 것과 같은 `MapHomeTimeSidebarMath.position`으로 계산한다.** 확대 단계·손잡이 위치·「현재 위치」 되돌림은 그동안 화면으로만 확인할 수 있었다. `handle_ratio`가 -1이면 선택이 없다는 뜻이다. 화면과 로그가 갈라지면 그 자체가 버그이므로 `testTimelineWindowRecordMatchesTheHandleRatio`가 두 값을 묶어 둔다.

권한 새로고침의 동시 요청은 한 작업을 기다립니다. 조회가 끝난 뒤 최신 settings에 실제 변경만 반영하고, 동일 상태의 권한·센서 상태를 다시 공개하거나 저장하지 않습니다. 지도 일자 revision이 같으면 fingerprint를 만들지 않으며, 현재 활동 캐시는 해당 시각의 기록·이동·체류·근접 이동 센서·Watch 수면 근거만 hash합니다. 활성 원본의 모든 필드는 비교에 포함합니다.

GPS 경로는 낮은 정확도의 경계 표본도 시간·거리 검사를 거치며, 급이탈을 거른 뒤에도 마지막 정상 위치를 비교 기준으로 유지합니다. 정지 표본을 줄일 때 마지막 시각과 15분 이하의 경로 체크포인트를 남깁니다. 현재 위치 마커는 일자 worker가 검증한 위치를 사용합니다. 원본 저장 형식은 그대로이며 파생 일자 projection은 버전 3, 지도 문서 캐시 키는 `route-document-v9`입니다.

분홍 발자국은 경로 좌표에 대응하는 시각을 캐시에 함께 보존합니다. 탭한 시점의 지도 좌표 변환으로 발자국을 고르고 재생·현재 위치 추적·대기 중인 위치 요청을 멈춘 뒤 초 단위 시각과 위치로 이동합니다. 회색 발자국은 전체 예상 경로와 연결하며 선택 시 강조와 변경/삭제 메뉴를 엽니다. 변경은 전체 좌표·구간·예상 좌표 출처를 사용자 확정으로 저장하고, 삭제는 해당 경로의 제외 결정을 저장합니다. 저장 후 공개하며 실패 시 경로/메뉴를 유지합니다. 이동 ID 재생성·좌표 재계산 뒤에도 선택을 적용하고, 실제 원본 센서는 수정하지 않습니다. 확정 경로의 분홍 발자국 시각은 저장된 구간의 거리 비례 시각이며 센서에서 직접 관측한 시각으로 취급하지 않습니다. 화면 시각이 다른 오래된 회색 tap 입력을 버리며 지도 드래그·확대 제스처는 지도 렌더러가 처리합니다.

지하철 발자국 규칙은 `MapHomeUnconfirmedPaws.plan`이 한곳에서 정합니다(MAP1106A01). 노선 좌표가 있는 지하철의 `rail` 예상·확정 경로는 역을 직선으로 이은 좌표라 노선 전체에 발자국을 찍지 않습니다. 회색은 GPS가 2분 넘게 끊긴 조각(`subwayGapPoints`)에만 찍고, 그 발자국에 예상 경로를 달아 변경·삭제 메뉴를 유지합니다. 탑승을 확정했거나 경로를 변경·삭제한 구간에는 회색을 그리지 않습니다. 실제 GPS 발자국 장부는 확정 여부와 관계없이 지하철 구간에도 남기되, 철도 구간에서는 오차 50m 이하이고 approximate가 아닌 위치만 받습니다. 이 규칙의 입력(계획·끊긴 조각 표본)은 발자국 메모 키에 들어갑니다.

탑승(노선이 있는 지하철·기차)의 모양·재생·거리는 `SubwayRideTrack`·`SubwayTrackLine`의 선로 좌표 하나로 정합니다(SUB1108A01). 끊긴 조각·회색 발자국·확정 노선·재생 위치가 모두 `SubwayTrackCatalog.following`을 따릅니다. 예전에는 선만 선로를 따르고 나머지는 역 직선이라, 선로 옆에 나란한 미확인 직선 발자국이 생기고 화랑이도 그 직선을 따라갔습니다. 탑승 안에서는 GPS 두 점을 직선으로 이은 재생 프레임보다 선로가 먼저이고, 탑승과 겹치는 `gps-gap` 예상 경로는 찍지 않습니다. 양 끝 위치는 탑승 직전·직후 5분 안의 GPS가 선로 300m 안이면 그 자리라 환승으로 나뉜 조각이 노선 전체를 함께 가져도 탄 몫만 지납니다. 탑승 거리는 선로 길이를 같은 탑승(같은 노선, 20분 안에 이어진 조각) 안의 시간 몫으로 나눈 값입니다(`applyingTrackDistance`, 파생 단계와 하루 요약·카운터에서 같은 값). 이어진 두 탑승 사이(환승 걷기)의 재생 위치는 앞 탑승이 내린 선로 위치 → 그 사이 GPS → 다음 탑승이 타는 위치를 잇습니다(`subwayTransferCoordinate`). 탑승 앞뒤 GPS 직선을 따르면 내린 자리에서 노선 뒤로 튑니다. 선로·역·예상 경로 좌표는 정확도가 -1(계산한 자리)이므로 화랑이 표시 좌표는 위경도만 검사합니다(`drawableCoordinate`, PLY1108A01). 정확도 0 이상을 요구하면 탑승 내내 화랑이가 숨고 구동기의 화살표만 남습니다.

지도 하단 사진링은 가운데 사진을 2초(`MapHomePlaybackPhotoStrip.enlargedSeconds`, 재생 사진 줄과 같은 값) 크게 보여 줍니다. 지도를 탭하면(`handleMapTap`) 바로 줄고 지도는 그 탭을 그대로 처리합니다. 사진링 밖을 탭하면 접혀 집 아이콘 위 반달(`MapHomePhotoRingTab`, 위 화살표)이 되고, 반달을 누르면 다시 펼쳐집니다(`isPhotoRingFolded`, 사이드바 표시와 무관). 쓸어내려 접기는 없습니다. 화면을 덮는 터치 층은 지도·단추 입력을 삼키므로 쓰지 않습니다.

발자국 표시 상한은 전체 220개입니다. 거리 간격 후보를 경로 끝까지 만든 뒤 전체 구간에 고르게 나누고, 경로별 표시 수를 순환 배정하여 앞선 긴 경로가 이후 경로를 지우지 않게 합니다. 한 개만 배정되면 마지막 좌표를 사용하고 경로 수가 상한을 넘으면 최근 시각의 경로부터 남깁니다. 예상·사용자 확정 추정 경로에는 먼저 최대 96개를 예약하고, 관측 경로의 남는 표시 수를 재사용합니다. 화면 발자국·지도 좌표 변환 마커·탭 판정은 같은 샘플 목록을 사용합니다. 지도 배율에 따른 한도 변경이나 원본 기록 삭제는 하지 않습니다.

벡터 지도의 경로는 스타일이 먼저 준비되거나 다시 로드돼도 소스·레이어를 확인해 복구합니다. 점선에는 gradient용 거리 metrics를 사용하지 않습니다. 일자 입력이 준비 중이면 같은 날의 확정된 표시를 유지하고, 준비된 revision의 빈 경로만 삭제로 반영합니다. 지하철 탑승 결정에는 선택 당시의 검증된 역 노선 좌표와 추정 근거를 저장합니다. 저장소 쓰기가 끝난 뒤 화면에 공개하며 재분석 시 같은 이동의 사용자 확정 경로·시각을 유지합니다.

탑승 결정은 선택한 이동 ID 또는 유일하게 일치하는 저장 구간에만 재적용합니다. 현재 다른 이동에 이미 연결된 노선을 ID 재생성의 fallback으로 가져오지 않습니다. 확정 취소·수단 변경 때 해당 이동의 이전 탑승 결정과 사용자 확정 노선 근거를 정리하며 같은 결정의 다른 이동은 보존합니다. 후보 삭제도 쓰기 완료와 최신 revision 확인 후 공개하고 실패 시 화면을 유지합니다.

지도 화면 진입과 백그라운드에서 활성 상태로 복귀할 때 중심·방향·기울기를 유지하고 초기 카메라 거리 3,000m를 적용합니다. 일시적인 inactive 전환과 사용 중 화면 갱신은 수동 배율을 유지합니다. 벡터 지도 크기가 0이면 카메라 명령의 revision을 소비하지 않고 첫 렌더링 프레임에서 재시도합니다. 비활성 상태 또는 이전 카메라 revision의 화면 콜백은 복귀 배율을 덮지 못합니다.

백업 manifest의 복호화·병합은 `PlanManifestBodyPreparation` actor가 세대를 순서대로 처리합니다. raw 암호문을 한 세대씩 전달하고 임시 Foundation 객체는 변환 구간에서 해제합니다. 호출자는 각 반환과 최종 저장 전에 PIN·취소·삭제 fence를 확인합니다. `backup_manifest_prepare`는 시간·개수·메인 스레드 여부만 기록하며 원본 자료를 기록하지 않습니다.

월별 백업의 저장 후 identity 검증은 JSON에 기록되는 `createdAt.timeIntervalSince1970` 값을 비교합니다. Date 내부 epoch의 추가 정밀도를 파일 왕복 값과 직접 비교하면 정상 암호문도 무결성 오류가 됩니다. digest·계정·세대·취소/삭제 검증은 유지합니다.

기록 공백은 경로 선분을 나누는 조건이며 GPS 타당성 검사를 생략하는 조건이 아닙니다. 공백 중 관측되지 않은 이동수단을 고려해 공백용 최대 속도는 별도로 검사합니다. 필터 변경 시 일자 projection version과 지도 algorithm key를 함께 올려 파생 값만 재계산하며 센서 정본은 보존합니다.

HealthKit 운동 경로를 보완할 때는 기존 위치와 20초 시간 중복을 제외한 뒤, 합친 시간순 경로로 위치 타당성을 검사합니다. 반환하는 보완 표본은 검사 통과 ID의 원래 값이며 저장 원본은 바꾸지 않습니다. 백그라운드 `sensor_timeline_evidence_loaded`의 `quality_rejections`는 수치 품질 판정 합계이고, `impossible_location_count`/`innovation_outlier_count`는 별도의 센서 경로 거부 건수입니다. 좌표나 장소 이름은 이 진단에 기록하지 않습니다.

백그라운드 전환은 지도 선계산과 메모리 캐시를 정리하며 운동 구간 종료와 지속 수집 종료를 구분합니다. `SystemDiagnostics.swift`는 앱 target에만 포함합니다. MetricKit은 iOS가 실제 제공한 종료 집계/숫자 코드만 기록하고 원문 예외·스택은 내보내지 않습니다. 이전 종료 콜백의 부재는 crash 확정 근거가 아니며 마지막 scene 단계와 OS 진단을 함께 확인합니다.

`python3 scripts/runtime-code-inventory.py`는 제품 Swift 파일의 위치·길이·import와 정렬/필터/입력 콜백 위치 수를 출력합니다. 생성물과 캐시는 검색하지 않습니다. 이 수치는 탐색용이며 실제 병목 판정은 측정으로 합니다.

- `TaptionBoundedCache`는 actor 또는 MainActor 소유자가 동기 접근합니다. 조회는 O(1), 용량 초과 삽입 때만 제한된 항목을 검사합니다. `peek`은 recency를 바꾸지 않으며 메모리 압력 시 소유자가 비웁니다.
- `AppModel`의 일자 fingerprint 캐시는 actuals/places/travel 변경 revision에 연결합니다. 캡처한 revision이 현재와 다르면 비동기 결과를 캐시에 넣지 않습니다. `PlanDayLoadCoordinator`에 공급하는 fingerprint는 동일하게 캡처한 source의 값이어야 합니다.
- 지도는 날짜·source revision이 바뀔 때 utility worker에서 불변 일자 입력을 준비합니다. 준비 중 전체 과거 이력으로 돌아가지 않으며 UI의 유효성 확인은 revision·날짜·projection version만 비교합니다. 카메라 좌표 콜백에는 준비된 활동·재생 정보를 전달합니다.
- 재생·시간축 선택의 마커와 카메라는 `MapHomePlaybackLocation`에서 같은 시각으로 조회합니다. 현재 frame(수면 포함)·지하철 노선·표시 중 예상 경로를 반영하고 나머지는 준비된 일자 GPS를 이진 탐색합니다. 시각 없는 위치 캐시·그리기용 경로 cutoff로 돌아가지 않으며 미래 첫 표본이나 다른 날짜 표본을 현재 선택 시각의 GPS로 사용하지 않습니다. 위치 조회마다 전체 센서 정렬·수면 anchor 계산을 반복하지 않습니다. 네 갈래가 모두 비어 화랑이가 사라지는 구간은 이동 구간의 출발·도착 장소 좌표를 시각 비율로 보간합니다(`resolveOrGap`, `MapHomePlaybackContinuity.swift`). 장소 좌표가 없으면 좌표를 지어내지 않고 표시하지 않습니다. **지하철은 확정 여부와 상관없이 노선 위에 올립니다**(`subwayCoordinate`) — `isConfirmed`는 "사용자가 모드를 직접 고쳤다"는 뜻이라 자동 분류 구간은 늘 false이고, 지하에는 GPS도 재생 프레임도 없어 확정 구간만 보면 화랑이가 그 구간에서 통째로 사라졌습니다.
- 재생 배속은 이동 수단이 아니라 **대분류**로 정합니다(`MapHomePlaybackCategoryRanges`). 대분류 '이동'은 이동 배속(걷기는 3배), 수면·업무·식사·취미·운동·활동은 정지 배속입니다. 확정 여부와 센서 유무는 배속을 바꾸지 않으며, 미확인 이동도 이동 구간으로 재생합니다.
- 지도 카운터는 재생 중에는 재생 시각까지로 잘라 세어(`MapHomeCounterTimelinePolicy`) 시간을 따라 올라갑니다. 하루 전체 합계는 1분 버킷으로 캐시(`MapHomeCounterValueCache`)해 30Hz 재생 틱마다 하루 phase를 다시 계산하지 않습니다. 표시 형태는 `MapHomeCounterTable`이 정합니다(1줄=알약, 2줄 이상=한 상자에 줄을 붙여 세로로 길어짐). 연봉도 **같은 상자의 마지막 줄**(머리에 가장 가까운 줄)로 넣습니다. 알약을 따로 띄우고 그 위에 표를 쌓으면 두 덩어리로 보이므로, 창은 하나만 세웁니다. 연봉이 들어가면 값이 `1,234,567원`까지 길어져 창 폭을 132→176pt로 넓힙니다.
- 화랑이를 누르면 카운터 창이 보이고, 한 번 더 누르면 숨습니다(`toggleCounterFromCat`). 숨긴 자리에 화살표·접힌 아이콘을 두지 않습니다(CTR1107A01).
- 카운터 창은 **스스로 박자**를 가집니다(`MapHomeCounterClock`). 오늘을 보고 있거나 재생 중이면 10초마다(`refreshSeconds`) 다시 그려, 진행 중인 업무·학습처럼 아직 끝나지 않은 기록이 분 단위로 올라갑니다. 예전에는 연봉 줄이 켜져 있을 때만 시계가 돌아, 연봉 카운터를 끄면 나머지 숫자가 멈춰 있었습니다(대표 지적). 값은 그릴 때마다 `asOf: now`로 세되 캐시가 1분 버킷으로 막고, 기록이 바뀌면(`dayProjectionRevision`) 버킷이 같아도 다시 셉니다. 지난 날은 값이 변하지 않으므로 시계를 돌리지 않습니다.
- 잠금화면·다이나믹 아일랜드의 현재 활동 이름·아이콘은 앱 화면과 같은 시간 레일 엔진(`MapHomeTimeRailSegmentEngine`)에서 읽습니다. 잠금 상태이거나 그 시각에 미확인뿐이면 기존 '확인 중' 표시로 물러섭니다.
- 클립 편집기(`MapHomeNLEClipEditor`)는 경계를 고르지 않은 클립에서도 다듬기로 받습니다. 대분류 경계는 `NLETrack.roll`로 **양쪽 끝을 함께** 밉니다(롤 편집). 한쪽이 늘어난 만큼 맞닿은 이웃이 줄고 빈 시간은 생기지 않으며, 클립은 자기 원본 구간을 넘어설 수 있습니다. 넘어선 시간은 `editRequests`가 그 시간을 소유한 이웃 구간의 `cover` 조각으로 실어 보내므로 원본 기록의 출처는 그대로 남습니다. 서브클립 줄은 자기 구간 안에서만 다듬습니다. 손잡이를 그릴 높이가 안 되는 짧은 클립(하루 전체 보기에서 1시간 남짓)은 자기 경계 대신 `shortClipBoundary`로 맞닿은 이웃의 경계를 넘겨받습니다 — 같은 경계라 어느 쪽에서 잡아도 결과가 같고, 이웃도 짧으면 집어 들기로 넘깁니다. 몸통은 0.4초를 누르고 있어야 집어 들고(`NLEReorderHoldPolicy`), 그 전에 18pt 넘게 움직이면 클립을 딸고 가지 않고 화면이 흐릅니다. 집어 든 클립은 그림자로 표시하고, 제자리에서 손을 떼면 되돌리기 흔적을 남기지 않습니다. 가장자리 자동 스크롤은 손가락이 닿은 깊이와 무관하게 60Hz 타이머로 360pt/s를 유지합니다. 같은 원본 구간 안에서 맞닿은 미확인 조각은 `NLETrack.normalized`가 하나로 합칩니다. 대분류 합치기는 `NLETrack.squeezedMergePair`가 정합니다. 이번 손짓으로 줄어든 쪽(이웃이든 잡은 클립이든)이 「현재 배율의 화면 18pt」와 「처음 길이의 4분의 1」 중 작은 기준 이하로 눌리면 다른 쪽에 붙일지 묻습니다. 끌고 있는 도중 기준에 닿으면 손을 떼지 않아도 묻고, 그 동안은 더 끌지 않습니다. 처음부터 1분인 클립은 줄어들 수 없으므로 손가락이 그 클립을 지나쳐 밀었을 때만 묻습니다(`fingerMinute`). 기록 없는 미확인 자리는 합치지 않습니다. 같은 분류·이름이라도 두 덩어리로 나뉘어 있으면 묻습니다(예전의 「같은 클립이면 묻지 않음」 규칙은 없습니다). 합치면 `mergeIntoDragged`가 남는 클립을 이웃 자리까지 늘리고 이웃을 지웁니다. 지운 이웃의 원본 구간은 `mergedAwayParents`로 저장 요청에 남아 기록이 빠지지 않습니다. 판정은 DEBUG 빌드의 `[NLEMerge]` 로그(기기에서는 `devicectl device process launch --console`)로 확인합니다.
- 상세활동 목록은 `MapHomeSectionDetailEngine`(`MapHomeSectionDetailEngine.swift`)이 만듭니다. 시간선의 대분류 구간 하나는 원본 기록 **여러 개를 합친 것**일 수 있으므로(`SegmentAccumulator.append`가 `sourceIDs`를 합칩니다), 상세에서 자기 자신을 빼는 대상은 **한 기록짜리 구간뿐**입니다. 합쳐진 구간의 기록을 전부 빼면 업무 세 건이 합쳐진 5시간 구간의 상세가 통째로 비어 보입니다. 클립 편집기의 서브클립 줄은 `dayDetails`로 **하루 단위 한 번에** 만듭니다 — 구간마다 잘라 만든 목록을 id로 중복 제거해 합치면 경계에 걸친 기록이 앞토막만 남고 뒷부분이 사라집니다. 분은 **반올림**합니다. 시작 내림·끝 올림은 기록을 1분씩 부풀려, 09:45:20에 끝나고 같은 시각에 시작하는 두 기록을 09:45–09:46에서 겹치게 합니다. 구간별 `details(...)`는 구간 편집 시트가 그 구간 안에 그리는 용도로만 남깁니다.
- 일자 DB는 원본 digest를 검증한 materialized 값을 한 번 읽고, source가 다르면 그 값의 raw로 다시 projection합니다. stale preview는 별도 읽기 계약을 유지합니다. 같은 날 source가 바뀌어 projection을 취소할 때 진행 중인 센서 원본 읽기는 공유합니다. raw 변경·삭제·전체 무효화·메모리 압력에는 원본 읽기도 취소합니다. 삭제 generation·취소·강제 raw 갱신을 우회하지 않습니다. Watch 원본 replay와 센서 결합·정렬은 utility worker에서 처리하고, 취소 로그는 원문 없이 호출 취소·generation 변경·archive 읽기 실패를 구분합니다.
- `DayPhaseEngine`은 하루 앞뒤35분의 근거 범위로 기록·이동·체류를 먼저 거른 뒤 제목 판정·장소 그룹을 계산합니다. 자정을 넘는 기록과 출퇴근 경계를 보존하고 원본을 수정하지 않습니다. 수면 위치도 날짜/cutoff 교집합을 확인한 뒤 기존 제목 판정을 적용합니다. 전체 과거 기록에 대한 반복 제목 검색을 화면 계산에 넣지 않습니다.
- `TaptionLatestValueProjection`과 `TaptionInputFrameGate`가 공통 입력 정책입니다. 동일 상태로 갱신 예산을 소비하지 않고, 종료 이벤트는 최종값을 즉시 반영합니다. UIKit/MapKit 제스처와 표시 좌표는 앱에 남깁니다.
- Release에서 패키지 경계를 넘는 제네릭 캐시가 특수화되도록 작은 조회 함수는 `@inlinable`입니다. Debug 측정만으로 성능 개선을 판단하지 않습니다. 공통 UUID 비교는 기존 대문자 UUID 문자열 순서와 같아 fingerprint 호환성을 유지합니다.

## 판정 규칙

- 센서 수신·백그라운드 깨어남은 알림을 보내지 않습니다(대표 지시, NTF1107A01). 예전 빌드가 예약한 「센서 기록 확인」 알림은 앱이 앞으로 올 때 `SensorBackgroundWakeNotification.cancel()`이 지웁니다. 일정·하루 카드 같은 다른 알림은 그대로입니다.
- 등록 식당은 표본이 1시간까지 비어도 앞뒤가 반경 안이면 식사로 잇습니다(`RestaurantMealActualEngine.maximumSampleGap`). 실내에서 iOS가 위치를 멈추기 때문입니다. 관측 시간이 최소 길이보다 짧으면 신뢰도를 `.medium`으로 둡니다. 식사는 자동 업무·수업을 잘라 내고, 그보다 긴 공백은 잇지 않습니다.
- 회의는 시간 레일에서 앞뒤 업무와 합치지 않습니다(`MapHomeTimeRailSegmentEngine.mergeKey`). 같은 대분류라고 합치면 앞 조각 제목만 남아 회의가 사라집니다.
- 슬라이드바로 표본이 없는 시간을 고르면 `MapHomePlaybackLocation.restingLocation`이 자리를 정합니다. 수면이면 그 시간의 체류 → 집, 그날 첫 표본 전이면 첫 표본입니다.
- 분류 선택에서 `업무(집 - 회사)`를 뺐습니다. `behavior == "work"`인 옛 기록은 그대로 읽고 "업무"로 표시합니다.

- 활동은 장소 → 장소에 따른 대분류 → 대분류 안의 상세 활동 순서로 보여 줍니다(대표 결정). `MapHomePlaceFirstPolicy`가 시간 막대와 클립 편집이 받는 구간을 파생합니다. 등록 지점 안의 걷기는 수동 기록이어도 그 곳의 대분류가 되고 `walkSpans`로 상세 걷기가 됩니다. 이어진 같은 대분류는 합칩니다. 차로 이동하지 않았다면 같은 등록 지점의 머문 기록 사이도 그 지점으로 봅니다. 원본 기록은 바꾸지 않습니다.
- 중심이 있는 등록 지점에서 반경 밖까지 나간 걷기는 반경의 절반을 지난 때부터 절반 안으로 돌아온 때까지만 걷기이고, 반경 안에서 끝난 걷기는 그 곳의 대분류(상세 걷기)입니다(대표 결정 2026-11-08, `MapHomePlaceWalkRadiusSplit.swift`). 반경 밖 판정은 정확한 표본(`PlaceZoneStayTracker.isDecisive`)만 믿고, 사용자 기록·위치 표본이 없는 걷기·중심 없는 지점은 머문 시간 겹침(70%)으로 봅니다. 흡수된 줄 이름은 분류표의 대분류 이름(업무·식사)입니다.
- 재생·지도의 고양이 동작은 머무는 대분류면 `MapHomeStickmanActionResolver.railAction`이 대분류 줄과 그 시각 상세 활동으로 먼저 정합니다. 이동·활동·미확인은 위치·센서 판정에 맡기고, 회의 일정은 `MapHomeMeetingPolicy`가 덮습니다.
- 첫 실행 튜토리얼이 끝나기 전에는 앱이 건강 권한을 먼저 묻지 않습니다(`FirstRunTutorialStore.allowsUnaskedPermissionPrompts`). 먼저 물으면 시트가 튜토리얼 뒤에서 멈추고 `isRequestingPermission` 때문에 다른 권한 단추도 듣지 않습니다.

- 위치 표본이 90분 넘게(6시간 이하) 비어도 앞뒤가 같은 등록 지점이고 그사이 자동차·자전거 움직임이 없으면 그곳 체류로 잇습니다(`RegisteredPlaceSilentStay`, 식당 제외, PLG1126A01). 앞에 5분 이상 머물렀거나 대부분 정지일 때만 잇고, 15분 이상 걷기나 반경 밖 표본이 있으면 잇지 않습니다.
- 정확도 개선(2026-12-14, ACC1214A02~A07): ① 강한 근거(`StrongEvidence`: 결제 확인·사용자 확인·버스/지하철 확정)가 잠긴 자동 기록을 이기고, 늦게 도착한 정류장·노선 기억(`TransitMemoryDigest`)과 결제를 다시 반영합니다(B1·B3). ② 답하지 않은 최근 7일 탑승 확인(최대 20건)을 할 일 목록 「확인」 탭에 모으고 지난 날 날짜를 표시합니다(`RideConfirmation.pendingRecent`·`mergedPending`, C5). ③ 지하철 탑승 확인 시트(`MapHomeTransitBoardingCandidateSheet`)에서 탄 역·내린 역·노선을 보고 수정할 수 있습니다(`SubwayStationCatalog.route(from:to:preferredLine:)`, C2). ④ 결제가 없는 체류에서도 카카오 후보가 1개뿐이고 30m 안이면 분류를 옮깁니다(확신 보통, `StayPlaceCandidate.inferredActivity`, A3). ⑤ 걷기·자동차 이동 중 또는 빈 시간의 오프라인 현장 결제(식당·카페·병원·약국, 배달 제외)는 앞 5분~뒤 2분(7분) 짧은 방문으로 분리합니다(대중교통 제외, A4). ⑥ 활동만 교정해도 원래 구간(`fallbackSpan`)을 보존하고, 재계산으로 ID가 바뀐 자동 기록에 고아 교정을 시간 겹침 60% 이상으로 재매칭합니다(`ActivityCorrectionEngine.matchingCorrection`, D4).

## 2026-11-11에 더한 규칙

판정
- 차량 오디오: 하루 판정은 등록한 차 이름만 봅니다(`CarAudioTravelConfirmation.registeredOnly`, 원본은 그대로). 걸으며 3분 넘게 연결된 기기는 이어폰입니다(`wornAudioNames`). CarPlay(`.carAudio`)는 연결되면 묻지 않고 등록하고(`AppModel.registerCarPlay`, 여러 대), 타는 동안만 연결된 미등록 기기는 앱을 열 때 묻습니다. 아니요·등록 빼기는 `dismissedCarAudioNames`(`@OmitIfEmpty`라 예전 저장 바이트가 그대로)에 남아 다시 묻지 않습니다.
- 철도 인식: 짧은 방문인데 이웃까지 열차로도 못 가는 속도면 튄 방문으로 뺍니다(`RailJourneyRecognizer.droppingTeleportVisits`). 역 사이 길은 거리 + 환승 1.5km 벌점으로 고릅니다(`SubwayCatalog+Routing.swift`). 거부 사유는 `RailJourneyRecognizer.rejections`가 「역 사이 이동 아님 · 사유」로 남깁니다. 탑승 경계를 넘는 자동 걷기는 경계에서 자릅니다.
- 등록 장소 체류: 위치가 한 점도 없는 공백은 종일·취소 아닌 일정이 덮는 시간을 빼고 60분 이하면 잇고, 돌아온 직후 아직 체류가 안 된 위치도 그 곳 조각으로 넣어 잇습니다(`StationaryContextActualEngine.ongoingTail`, CAL1111A02).
- 집 레벨: 미래 날짜는 오늘 레벨입니다(`MapHomeGrowthPolicy.level(on:now:)`).

화면
- 홈 화면 테두리는 `Color.tpBorder`(밝은 테마 #8C8C8C)와 `TaptionBorder.width`(1pt) 하나만 씁니다. 고른 상태 강조 테두리와 아이콘 선은 예외입니다.
- 듀오 바깥 화면(세로인데 오른쪽 안전 영역이 30pt 이상, `MapHomeOverlayLayoutMath.sideStatusColumn`): 시계·와이파이 알약은 시스템이 그려 숨길 수 없습니다. 날짜 배지·사이드바·확대 단추를 알약 세로 중심선에, 왼쪽 위 단추 윗줄을 알약 위쪽에 맞춥니다(`sideStatusPill*` 값은 시뮬레이터 화면에서 잰 것).
- 녹화 중에는 사이드바의 접기·연필·확대 단추를 그리지 않습니다.

AI·Siri·단축어
- AI 확인 목록: 앱 `AITaskQueue`(카드·계좌·전화번호는 끝 4자리만 남기고 가림) → 서버 `/tasks` → MCP `get_ai_tasks`(가져가면 처리중)·`complete_ai_task`, 결과는 기존 명령으로 바로 반영(가계부 고치기는 `updateExpense`, 되돌리기는 고치기 전 기록으로). 화면은 메모 패널 「AI」 탭(`AITaskPanel`).
- 결제 문자·결제 앱 알림은 `PaymentTextCapture` 하나로: 앱이 읽으면 넣고 기록 id와 함께 AI 목록에 올려 다듬게, 못 읽으면 AI에게 맡김. 「출금」도 결제로 읽습니다.
- Siri 동작은 `Core/SiriIntents.swift`, Siri 문구 단축어는 `LedgerIntents.swift`의 `BokkiShortcuts`(앱당 10개 한도라 동작은 묶고 문구를 늘림). 앱이 떠 있으면 `AppModel.live`로 바로, 아니면 `SiriInbox`에 두었다가 부트스트랩이 반영합니다. 화면 열기는 `SiriNavigation` → `MapHomeView+Siri.swift`. Siri가 「보키 플랜」으로도 알아듣게 `Info.plist`의 `INAlternativeAppNames`. 안내 화면은 `BokkiShortcutsGuide`(메뉴 › 연결 「단축어 · Siri」, 가계부, 튜토리얼 공용).

## 2026-11-13에 더한 규칙

가계부 자동 넣기
- 결제 알림 앱별 선택(PAS1113A01): 단축어 「BOKKI 결제 알림」은 알림 내용을 `[앱: 〈알림.앱〉] 〈알림.제목〉 〈알림.본문〉`으로 넘깁니다. 자동화 조건이 「제목에 원 포함」이라 금액은 대개 제목에 있습니다. `PaymentAlertSources.split`이 첫 줄의 앱 이름을 떼고, 앱마다 지출·수입 스위치(처음 본 앱은 둘 다 켬)를 `PaymentAlertSources`가 기기에 둡니다. 앱 규칙·AI 규칙·급여 입금 모두 꺼 둔 종류는 넣지 않고 받은 문자함에 남깁니다. 넘길 앱 목록 자체는 iOS가 단축어 앱에서만 고르게 하므로 앱은 안내만 합니다. 공유 링크 ID는 git 무시 `AppSecrets.local.xcconfig`에만 둡니다.
- 받은 글에 종류 정하기: 받은 글 화면의 「지출·수입·넣지 않음」은 그 글을 바로 처리하고 `payment_rule` AI 일을 `context.choice`·`context.app`과 함께 보냅니다(`PaymentInboxChoice`). 문자함 항목의 `source`·`choice`는 선택 칸이라 옛 데이터를 그대로 읽습니다.
- 충전·실패 거르기(TOP1113A01): 은행 출금·이체의 받는 곳이 전국 지역화폐(`LedgerMessageParser.localCurrencies`)이거나 「충전」이 든 글은 지출이 아닙니다(충전소·전기차 충전은 지출). 간편결제 실패 안내(「지원하지 않」「결제 실패」)는 거절과 같이 넣지 않습니다.
- 지역화폐 카드(EUM1113A01): 지역화폐 카드 이름 꼴을 카드 이름으로 읽고(`LedgerMessageParser.localCard`), 그 낱말은 가게 이름에서 뺍니다. 잔액은 금액이 아니고 충전은 결제가 아닙니다.
- 버스·지하철 요금(TRF1113A01): `LedgerTransitFareRunner`가 통행료 관찰자와 함께 오늘·어제의 버스·지하철 이동(3분 이상, 내린 뒤 30분)을 `FareCalculator`(통합환승·거리 비례, 성인)로 계산해 넣습니다. 앞뒤 30분에 교통비가 이미 있으면 넣지 않고, 버스 한 번이 30km를 넘으면 「확인 필요」(사유 `fare`)입니다. 지역은 탑승 앞 머문 곳 좌표로 정하고 요금표 밖이면 AI 「교통비 확인」이 맡습니다. 버스 종류(간선·지선·광역)와 조조 할인은 위치로 알 수 없어 간선 요금입니다.

판정
- 버스정류장(BST1113A01): 승하차 앞뒤(탑승 3분 전~1분 뒤, 하차 1분 전~2분 뒤) GPS 점이 지도 z14 타일 `poi` 층의 `bus_stop`에서 30m 안이면 정류장입니다(`BusStopCheck`, 타일은 지도와 같은 `OfflineVectorTileCache`로 읽음). 구간 끝마다 기억하고, `BusRideRecognizer`는 둘 다 정류장이면 버스(높음)·둘 다 아니면 차로 둡니다. 도로 위에도 정류장이 많아 내 차 연결이 없을 때만 씁니다.
- 버스 판별(TRF1113A01): 등록한 차가 있는데 그 차에 한 번도 연결되지 않은 5분 이상 차량 이동에서 8~75초 정차가 4번 이상·1km에 1번 이상·긴 정차보다 많으면 버스로 봅니다(`BusRideRecognizer`, 분류 끝 단계에서 등록 차 확정 바로 뒤). 근거는 「등록한 차 연결 없음 · 정류장 정차 n회」, 확신은 「보통」입니다. 사용자 확인·직접 고친 구간·차 오디오 일치 구간은 바꾸지 않습니다. 기준값은 2026-11-13 대표 원본(운전: 신호 80~160초 7번, 버스: 15~45초 12번)에서 잡았습니다.

화면
- UI 다듬기(UIR1111A01): 모서리는 `TaptionCorner` 네 단계(8·12·16·24), 17pt 미만 글자는 굵게 → 반굵게·반굵게 → 보통 굵기입니다. 여행 화면도 같은 규칙입니다(대표 결정 2026-11-13). 17pt 이상 제목·큰 숫자·아이콘 비례 크기와 여권·도장 그림은 예외입니다.
- 화면 확인용 Debug 인자: `-paymentAlertPreview`(뒤에 `inbox`)는 앱별 알림 화면·받은 글 화면을 바로 엽니다.

## 여행 항공편 (FLT1119A01, 2026-11-20)

- **공항 정본**: `Packages/TaptionRouteEngine/.../Travel/FlightAirportCatalog.swift`(좌표·IANA 시간대·이름·나라, 236곳). 앱의 `TravelAirports.coordinate`도 이 표를 읽는다(표를 따로 두지 않는다). 시차·도착·비행 시간은 `FlightTimeMath`만 쓴다.
- **여정 모델**: `FlightItinerary.swift`(`FlightLeg`·`FlightLayover`·`FlightConnectionRules` 최소 환승 60/90/120분·`FlightAirportArrival` 도착 역산 국제 180·국내 60분, 현장 안내가 앞선다).
- **알림 파서·병합**: `FlightAlertText`(정규화)·`FlightAlertParser`(8유형)·`FlightAlertMerge`(병합 키 날짜+편명 → 예약번호 → 날짜+노선+항공사 → 날짜+노선(안내형만), 후보 2개 이상은 묻기, 체크인·현장 안내는 새 카드를 만들지 않음, 손으로 적은 값은 덮지 않음). 입력은 6,000자까지이고 긴 글은 정규식 전에 막는다.
- **앱 연결**: `FlightCardMapping`(카드 ↔ `TravelTripItem` 항공 칸과 기기 전용 `flightLog`), `FlightIngest`(글 → 반영, 보관함 `FlightInbox`), `FlightIntents`(단축어 「항공 알림 넣기」), `FlightPrep`(eSIM·숙소·면세 → `TravelPrepItem`), `FlightBriefing`(출발 전날 20시·4시간 전·지연 즉시 로컬 알림), `FlightDayBoard`(당일 배너).
- **서버**: `server/trip-relay/src/flights.js`(`/flights/schedule`·`/flights/status`), 상류 응답 칸 이름은 문서로 확인하지 못해 `FIELD` 후보로 읽는다. 키를 받은 뒤 `server/trip-relay/scripts/flights-probe.mjs`로 칸 이름을 확인한다.
- **개인정보 선**: 예약번호(`pnrLocal`)·`flightLog`는 기기와 백업 파일에만 둔다. 서버로는 공항 코드·날짜·방향·편명만 보낸다. 파서·병합·로그 어디에도 이름·예약번호를 출력하지 않는다.
- **공유 확장**(새 타깃 `TaptionPlanShare`, 번들 `com.taption.plan.share`, App Group `group.com.taption.plan`): 공유 시트 「BOKKI Plan에 넣기」가 글·링크·`.pkpass`를 `FlightShareStore`(두 타깃이 같은 파일을 컴파일, Foundation만)로 보관함에 두기만 한다. 앱은 켜질 때·앞으로 올 때 `FlightShareIntake`가 읽어 `ingestFlightAlert`로 반영한다. 탑승권은 `FlightPassReader`가 zip의 `pass.json`에서 편명·공항·날짜·시각만 읽어 알림 글로 바꾼다(이름·좌석·바코드는 읽지 않고 서명은 검증하지 않는다). 확장은 네트워크를 쓰지 않는다. 릴리스 스크립트의 번들 버전 점검에 `scripts/testflight/config.json`의 `Share` 제품이 들어 있다.
- **공유 글 → 일정**(`ShareTextRouter`·`ShareScheduleParser`): 항공 알림으로 못 읽은 공유 글은 ① 기기 안 파서(날짜 `2026-11-21`·`11월 21일`·`11/21`·오늘/내일/모레/글피·`(다음 주) X요일` + `TravelQuickEntry` 시각)로 일정(여행 기간이면 여행 일정, 아니면 `applyAssistantAction(.addSchedule)`) ② 못 읽으면 `AITaskQueue` `.notificationReview`(context `sourceApp: share`) ③ AI 연결이 없으면 메모. 단축어 동작 「글을 일정으로 넣기」(`AddSharedTextIntent`)가 같은 길을 타며, 앱이 준비되지 않았으면 보관함에 넣는다. 메시지 앱 말풍선에는 공유 메뉴가 없어 문자는 단축어 자동화로 넘긴다.
- **UI는 엔진을 직접 import하지 않는다**(`check-app-engine-import-boundary.sh`): 화면은 `FlightPlacement`의 어댑터(`AirportChoice`·`draft(from:)`)를 쓴다.

## PostHog 진단 업로드 (PHG1120A01, 2026-11-20)

- 위치: 「데이터 보호」 카드 「포스트호그 로그 업로드」. 버튼을 누를 때만, 앱이 전면일 때만 보낸다(자동·백그라운드·앱 시작 전송 없음). 무인 벤치는 `makeDiagnosticsPackageLocally()`로 로컬 패키지만 만든다.
- 키: `TaptionPlan/AppSecrets.local.xcconfig`(git 무시)의 `POSTHOG_API_KEY`(`POSTHOG_HOST`를 비우면 PostHog 미국 지역 기본 주소)만. 공개 템플릿 `AppSecrets.xcconfig`에는 빈 값이 `#include?` 줄 위에 있다. 키가 없으면 두 버튼이 꺼지고 「PostHog 키가 설정되지 않았습니다」가 보인다.
- 이벤트(모두 `app = bokki-plan`, `$process_person_profile = false`, `distinct_id`는 앱이 만든 무작위 UUID): `plan_diagnostics_log`(로그 200KB 조각, 요약·지하철 노선 속성, 좌표·원본 센서 없음), `plan_diagnostics_raw_meta`(날짜별 이동·방문 장소·활동 기록), `plan_diagnostics_raw_batch`(표본 500개/256KB 중 먼저 닿는 쪽, 이벤트 1MB 이하, 전체 최근 20,000개).
- 요청은 이벤트 하나씩(`POST /batch/`, gzip). `$insert_id`는 `<세션>-log-<조각>`·`<세션>-raw-<배치>`. 재시도는 성공한 이벤트를 건너뛴다. 401·400·413은 재시도 단추를 숨긴다. 요청·응답 본문은 기록하지 않고 개수·바이트·응답 코드·초만 남긴다.
- 로컬 사본: `Application Support/TaptionPlan/Diagnostics/Packages`(로그 .txt.gz 6개), `…/RawUploads`(원본 JSON 3개), `…/upload-state.json`.

## 가계부 통행료 (2026-11-18 기준)

자동차 이동 하나에 통행료는 한 번만 넣습니다(한 이동 한 번·지운 것 다시 넣지 않기는 같은 `handled`). 차례는 ① 지난 톨게이트(도로공사) → ② 같은 길 규칙 → ③ 카카오 길찾기입니다. 앞 단계가 처리한 이동은 뒤 단계가 보지 않습니다. 좌표 예외(카카오)는 `AGENTS.md` 4절.

- ① 지난 톨게이트(TGT1118A01): `LedgerTollGateRunner`가 같은 길 통행료보다 먼저 돕니다. 영업소 목록은 중계 `/ex/units`에서 통째로 받아 `Caches/toll-units.json`(3,000곳·1MB 한도, 7일마다 새로, 실패하면 1시간 뒤)에 두고, 이동의 정확한 위치(대략 위치·오차 100m 초과 제외)와 기기에서 견줍니다(`LedgerTollGate.passes`, 2분·3km 안의 두 위치는 선으로 이어 봄). 좌표는 서버로 보내지 않고, 요금은 `/ex/fare`에 영업소 코드와 1종만 보냅니다(30일, 0건은 1일 기기 캐시).
  - 판정: 150m 안이면 지남. 두 곳 이상이면 처음 = 입구·끝 = 출구, 한 곳이면 본선 영업소(같은 코드로 조회).
  - 확실함(바로 넣음): 쓰는 영업소가 모두 80m 안·위치 오차 50m 이하, 입구와 출구 사이에 80m 안으로 지난 영업소가 없음, 요금이 한 값(0원 초과), 입구·출구 시각의 할인이 같음. 하나라도 아니면 「확인 필요」(사유 `toll`).
  - 요금 0건(개방식 일부·민자 노선): 같은 길의 배운 금액으로 넣되 늘 「확인 필요」. 영업소를 못 찾았거나 서버에 묻지 못했으면 같은 길 방식 그대로.
  - 금액: 1종 정상요금에 `LedgerTollDiscount`를 출구(본선은 그 영업소) 지난 시각으로 한 번만 적용합니다. 경차는 6종 금액을 쓰지 않고 1종에 경차 50%, 포털의 시간대 할인 칸은 쓰지 않으며, 출퇴근 할인은 영업소 사이 20km 이상이면 뺍니다.
  - 제목 「가 영업소 → 나 영업소 통행료」, 메모 「지난 톨게이트로 자동 추가 · 가 영업소 → 나 영업소 · 정상요금 900원 · 출퇴근 할인 20%」. 이 메모는 같은 길 규칙이 금액을 배우지 않는 자동 기록(`isAuto`)이고, 한 이동 한 번·지운 것 다시 넣지 않기는 같은 `handled`를 씁니다.
  - 거리 기준(150·80m)은 영업소 좌표가 요금소 한가운데라는 가정이라, 실기기 기록으로 다시 맞춰야 합니다.
- ② 같은 길 규칙(TOL1111A01·TOL1112B01·TOL1118A01): `LedgerTollRepeat`가 사용자가 확인한 통행료(손·AI 입력, 결제 문자·영수증)로 출발·도착 이름 쌍의 규칙을 배워 같은 길이면 넣습니다.
  - 정가(`base`): 손·AI 입력은 그대로 정가, 결제 문자·영수증만 그 시각 할인(차종 포함)을 되돌려 정가로 둡니다. 넣을 때 할인은 이동 가운데 시각(이틀 넘게 지난 것은 넣은 시각)으로 봅니다. 예전 규칙은 배운 기록의 출처로 정가를 채우고 없으면 금액 = 정가입니다(저장은 칸 추가만, 예전 JSON 그대로 읽힘).
  - 길 모양(`route`): 이동 중 정확한 위치(대략 위치·오차 100m 초과 제외)를 약 1km 칸으로 바꿔 기기 `UserDefaults`에만 둡니다(서버·AI로 보내지 않음). 이웃 칸까지 겹친 비율 70% 이상이면 같은 길(넣음), 40% 미만이면 다른 길(안 넣음), 그 사이·위치 부족·길 모양이 없는 예전 규칙은 「확인 필요」입니다. 확인해 남긴 자동 통행료에서도 길 모양을 배우지만, 지난 톨게이트·카카오로 넣은 통행료로는 배우지 않습니다.
  - 최근 14일 자동 통행료 중 예전 계산 금액(900·570·1,130 등)은 새 정가·시각 할인으로 고칩니다.
- ③ 카카오 길찾기(KDR1118A01): ①②로 처리하지 못한 이동 중 정착·그 무렵 통행료 없음·약 8km 넘게 달림·아직 안 물은 것만, 이동의 정확한 위치에서 처음·끝과 사이 5개를 골라 중계 `POST /kakao/directions`에 묻습니다(점은 메모리에만, 한 번에 3개). 통행료가 있으면 「○○고속도로 통행료」(메모 「카카오 길찾기로 자동 추가 · 출발 → 도착 · 카카오 예상 통행료」)로 **늘 「확인 필요」**에 올립니다. 0원이면 넣지 않고, 키 없음·한도·네트워크 실패면 1시간 쉽니다. 카카오 금액에 출퇴근 할인이 들었는지 몰라 앱 할인을 다시 적용하지 않습니다.
- 영업소 좌표 바로잡기·민자 고정 요금(TOL1123A07): `Packages/TaptionLedgerRules/Sources/TaptionLedgerRules/TollUnitCorrections.swift`가 서버·바닥 목록을 합친 뒤 마지막에 덮어씁니다. 실제 주행으로 도로 위 자리를 확인한 영업소만 `positions`에 두고, 자리를 확인 못 한 잘못된 좌표는 `excluded`로 판정에서 뺍니다(영업소 코드는 그 파일에 있음). 도로공사 요금표에 없는 민자 요금은 `fixedFares`(1종만)로 「요금을 앎」으로 쓰고, 시간대 할인이 붙는 시각이면 확인을 받습니다. 같은 출퇴근 길에서 같은 금액을 이미 확인했으면 좌표 오차만으로 다시 묻지 않습니다(`LedgerTollGate.isCertain`). 카카오 답을 기다리는 요금 모름 이동은 도착 뒤 1시간(`kakaoWait`)이 지나면 묻지 못했어도 「확인 필요」에 올립니다. 「확인 필요」 건 가운데 자리를 아는 것(톨게이트·탄 정류장·역)은 그날 지도에서 그 위에 핀으로 뜨고, 누르면 목록이 열립니다(`MapHomeLedgerReviewPins.swift`, 벡터·카카오·구글 지도). 새 영업소 좌표를 고칠 때는 `server/trip-relay/src/ex-unit-prefix.js`(`"geo":"drive"`)도 같이 고치고 `node scripts/toll-units-bundle.mjs`로 바닥 목록을 다시 만듭니다.
- 남은 것(실제 고속도로 기록으로 거리 기준 맞추기, 실제 카카오 응답, 민자 도로를 매일 다닐 때 길별 규칙 여러 개, 한국어·영어 밖 제목의 `isToll`)은 `test.md` `## 남은 작업` 「가계부·통행료」.

## 2026-11-14에 더한 규칙

AI 동작(외부 AI ⇄ 중계 서버 ⇄ 앱, `docs/AI_SERVER_PLAN.md`)
- 새 동작은 세 곳만 고칩니다: ① 서버 `server/trip-relay/src/actions.js`에 `.add(...)`(검증·MCP 도구·OpenAPI·`list_actions`가 여기서 만들어짐) 후 `npm run actions`로 견본 `test/fixtures/actions.json` 갱신, ② 패키지 `TaptionAssistantProtocol`의 `AssistantOperations+<묶음>.swift`에 읽기 형 하나(`spec`·`init?(fields:)`)와 묶음 배열(`ledger`·`plans`·`records`·`photos`·`catalog`·`system`·`direct`)의 한 줄, ③ 앱에 그 형의 `extension AssistantOperations.<형>: AssistantOperation`(`apply(host:)`). 읽기 형은 앱 화면의 형을 모르므로 알림 종류·장식 자리·여행 일정 종류·하루 카드 항목 같은 이름은 패키지의 목록(`alertKinds` 등)으로 읽고, 앱에서 그 형에 값을 더하면 목록도 함께 고칩니다(`AssistantCommandEditTests.testEveryPackageOperationHasAnApplyAndNamedListsMatchTheApp`가 적용이 빠진 형과 어긋난 목록을 잡음). 종류의 차례·저장 이름·안내문은 `testStoredLogKindNamesOrderAndSpecsSurviveThePackageSplit`가 고정하므로 동작을 더하거나 안내문을 고치면 그 시험의 지문도 고칩니다. 이름·칸 일치는 `AssistantCommandEditTests.testOperationTableMatchesTheServerRegistry`가 봅니다. 토글·안내문·알림 수는 `spec`에서 만들어집니다.
- `since`는 그 동작을 처음 받는 빌드 번호입니다(`SINCE` 341, `SINCE_DIRECT` 343, `SINCE_NEXT` 344, 정확도 D2 `splitRecord`·`setStayPlace` 421). 낮은 빌드에는 서버가 `422 app_too_old`로 막습니다. 기존 동작에 더한 값(설정 표 등)에는 빌드 검사가 없습니다.
- 기본 꺼짐은 `spec.startsOff`, 지우는 일은 `deletes`, 되돌릴 수 없으면 결과에 `cannotUndo`(「AI가 한 일」에 「되돌릴 수 없는 일이에요」). 자료 공유를 넓히거나 보관을 늘리거나 되돌릴 수 없는 동작은 기본 꺼짐으로 둡니다. 앱 잠금·PIN·전부 지우기·iOS 권한 켜기는 동작으로 만들지 않고, 백업 비밀번호가 필요한 일은 화면 열기까지만 합니다(대표 결정).
- 새 AI 일 종류(`TASK_KINDS`)나 새 동작을 넣은 빌드는 **서버를 먼저 배포**합니다. 서버가 모르는 종류가 든 `POST /tasks` 묶음은 통째로 422가 되어 같은 묶음의 다른 일까지 계속 재시도됩니다(`replan`, PVR1114A13).
- 규칙 저장소: 규칙 종류는 서버 `src/rules.js`의 `RULE_TYPES`와 앱 `TaptionRules`가 같은 견본 `test/fixtures/rules.json`으로 시험합니다. 앱이 실제로 평가하는 종류는 `AssistantRuleStore.appliedTypes`이고, 나머지는 건너뛰어 ack에 `skipped`로 보고합니다. 우선순위는 사용자 교정·규칙 → AI 규칙 → 코드의 표입니다.
- 「AI가 한 일」의 전·후 글은 반영할 때 그때의 앱 언어로 저장됩니다. 요약 글은 `AssistantChangeSummary`, 날짜별 묶음은 `AssistantDigest`(바뀐 기록의 날짜 기준)입니다. 되돌리기는 `undoAssistantEntry` 하나만 씁니다.
- 푸시: 코드는 들어 있지만 권한 파일의 `aps-environment`는 빠져 있습니다(PSH1114A12). App ID에 Push Notifications가 켜지기 전에 넣으면 TestFlight 아카이브 서명이 실패합니다.

일정·여행
- 일반 일정의 장소·예상 지출(PLB1114A18)은 `PlanRecord`의 선택 칸입니다(`place`·`plannedSpendKRW`, 값이 없으면 키를 쓰지 않음). 스키마·포맷 버전은 그대로이고, 저장 본문에 칸을 더할 때는 이 방식(선택 키 + 옛 본문 재인코딩 바이트 동일 시험 + 예전 DB·백업 왕복 시험)을 따릅니다. `updatePlan`의 `spot`이 nil이면 기존 값을 둡니다. 342 이하 빌드가 그 일정을 고치면 칸이 사라집니다.
- 도착 카드(ARC1114A14·ARN1114A17): 판정은 순수 함수 `ArrivalDetector`(반경 180m, 정확도·위치 나이·시각 창·일정당 1회), 관찰·기록은 `ArrivalCardManager`, 꺼진 앱용 위치 알림 예약은 `ArrivalAlertScheduler`(`ArrivalAlertPlan`). 감시 지역은 근처 메모(최대 10곳)를 줄이지 않고 남은 자리(8~10곳)만 씁니다. 앱 쪽 알림과 위치 알림은 같은 식별자 `arrival-card-<id>`를 씁니다. 새 권한 창은 띄우지 않습니다.
- 계획과 실제(PVR1114A13): 차이 계산은 `PlanRealityGap`(순수), 글은 `PlanRealityText`, 화면은 `PlanRealityView`·`PlanRealityMap`. 일반 일정의 쓴 돈은 그 일정을 실제로 한 시간 안의 지출 전부이고(대표 결정) 추정이라 흐리게 표시합니다. AI로 보내는 요약에는 좌표·결제 정보를 싣지 않습니다. Debug 인자 `-planRealityPreview`는 지어낸 하루로 화면을 엽니다.
- 여행 카드 사진 차례(PHS1114A01·GPH1114A11·AIP1114A08): AI가 넣은 주소(허용 서버 세 곳만) → 위키백과 → 구글 장소 사진 → 위키 공용 → (국내) 관광공사 → 카카오 → Mapillary → Unsplash → Pexels → 주변 보기 → 지도 그림. 키가 필요한 출처는 서버 `/photo/search`가 대신 부르고 키가 없으면 꺼집니다. 웹에서 받은 사진은 기기에 하루만 둡니다.
- 가계부 목록은 날짜도 같은 날 안도 최신이 위입니다(LDN1114A20).

## AI 2단 구조와 서버 AI (2026-11-27 기준)

서버 규격(한도·오류·응답 형식)의 정본은 `server/trip-relay/README.md`의 AI 절들이고, 여기에는 앱을 고칠 때 지킬 선만 적습니다.

- 처리 순서: 오늘·어제의 이동 거리·이동 시간·걸은 시간 질문은 기기 기록으로만 답합니다(`AssistantRequestRoute.asksDayMovement`, 서버에 보내는 요약에는 거리가 없음). 지출·일정·짧은 요약은 기기에서 먼저 처리하고, 못 하면 「서버 AI로 물어보기」로 넘깁니다. 기기 실패가 자동으로 서버에 올라가지는 않습니다.
- 서버로 가는 위치는 장소 이름만입니다. 좌표 칸은 보내지 않습니다.
- 연결한 외부 AI가 맡기로 한 일은 기다림(기본 10분) 안에 맡지 않을 때만 내장 AI가 처리합니다. 서버 cron은 일을 풀 수 없어 앱이 `POST /ai/tasks/fallback`을 부릅니다(`AITaskFallback`). 서버 AI 동의가 있는 Pro·베타만이고, `builtin` 명령도 동의가 있을 때만 받습니다.
- 답이 늦어 끊기면 같은 `reqId`로 다시 보냅니다. 서버가 끝낸 답을 10분 동안 암호화해 두었다가 횟수 차감 없이 돌려줍니다. 요청을 다시 만들 때 `reqId`를 바꾸지 않습니다.
- 대화와 대신 처리는 잠금이 따로입니다(각 동시 1건, 주 한도·분당 한도는 같이 셈). 서버의 모델 처리 상한은 28초, 앱 대기는 35초입니다.
- 자동 실행(`auto`)은 새로 더하기에만 붙습니다. 고치기·지우기를 자동으로 반영하지 않습니다.
- AI가 바꾼 이동 수단은 사용자 교정 표본·학습에 넣지 않습니다. 학습 동의를 거두면 서버에도 알립니다(`POST /tasks/learning-off`).
- 전송 항목·동의 문구를 바꾸면 `PRIVACY.md`를 같은 커밋에서 맞춥니다. 웹에 공개한 방침은 대표가 반영합니다.

## 구글 캘린더 연결

- 구글 클라우드 프로젝트 하나, 범위 `calendar.readonly`(읽기)와 `calendar.events`(일정 넣기, CAL1123A01: 사용자가 캘린더에 넣어 달라고 분명히 말했을 때만), iOS 클라이언트 하나입니다. 읽은 일정은 기기 안에서만 쓰고, 연결 해제 때 토큰을 취소하고 구글 일정을 지웁니다.
- 앱 게시 상태는 프로덕션이고, 데이터 액세스 인증(`calendar.readonly`)은 2026-11-08에 승인됐습니다(GOO1104A01). 이제 "확인되지 않은 앱" 경고와 사용자 100명 제한이 없어야 하며, 실기기 확인이 남았습니다. 범위를 더하면 새로 인증해야 합니다. 이 승인은 읽기 범위의 것이고, `calendar.events`의 심사 상태는 이 문서에서 확인하지 않았습니다.
- 브랜딩·범위·게시 상태를 바꾸면 다시 인증이 필요합니다. 게시 상태를 오가면 심사가 늦어질 수 있습니다. 지원 메일은 구글 그룹, 담당자 연락처는 공식 지원 메일을 쓰고 **개인 메일을 넣지 않습니다**(대표 지시).
- 시연 영상을 새로 찍으면 메일·집 주변 지도·하루 기록을 가립니다. 심사에 낸 일부 공개 영상은 다음 심사(범위·브랜딩 변경) 때 다시 쓸 수 있으니 지우기 전에 대표에게 묻습니다.

## 화면 규칙

- 홈의 시트·패널 불리언을 하나의 열거형으로 묶지 않습니다(RFT1125A03을 되돌림, 대표 결정). 두 시트가 함께 떠야 하는 경우가 있습니다.

- 시작 화면(`LaunchScreen.storyboard`)에는 **진행선을 두지 않습니다.** 이 화면은 첫 SwiftUI 프레임이 나오기 전까지 보이는 정지 그림이라 값이 움직일 수 없고, 빈 막대는 "0%에서 멈췄다"로 읽힙니다(대표 지적). 실제 진행선은 SwiftUI 스플래시(`AppShellView.initialLaunchOverlay`)에만 있습니다. 두 화면은 같은 배경색·같은 고양이·같은 제목을 쓰고, 첫 프레임이 준비되면 진행선·퍼센트·단계 문구가 함께 나타납니다.

- 지도 안개는 `MapHomeFogStrength`(끄기 0.0 · 옅게 0.28 · 진하게 0.55) 세 단계만 두고 `@AppStorage(MapHomeFogStrength.storageKey)`에 저장합니다. 기본은 옅게입니다. 걷어내는 반경(`revealRadius` 72pt · `currentLocationRadius` 96pt)과 세기는 `MapHomeFogLayer.swift`의 값 하나를 벡터 지도와 Apple 지도가 함께 씁니다. 지도 스타일을 추가해도 안개 정책을 따로 만들지 않습니다.
- 하단 1급 항목은 `메뉴 · 달력 · 현재 위치 · AI · 집 · 재생 · 녹화` 일곱 개이고(2026-11-22 메모 단추를 뺌, 배치는 대표가 고를 때만 바꿈) **맨 왼쪽이 메뉴**입니다(`bottomActionBar`). 메뉴는 2026-10-26까지 좌상단 원형 버튼이었는데, 지도와 날짜 줄을 가리고 손이 닿지 않는 구석이라 아래로 내렸습니다. 「녹화」는 재생 바로 오른쪽에 둡니다 — 재생을 마친 사람이 다음에 누르는 버튼이라 메뉴 안(메뉴 열기 → 화면 그룹)에 두면 그 자리에서 보이지 않습니다. 0f2987d에서 다섯 개로 줄이며 메뉴로 내렸다가 되돌렸습니다. 항목을 더 늘려야 하면 먼저 무엇을 내릴지 정합니다.
- 재생 단추는 **한 자리에서** `재생`↔`멈춤`으로만 바뀝니다. 예전에는 재생 중에 「일시 정지」와 「종료」를 나란히 두어 하단 항목이 하나 늘었는데, 둘을 헷갈린다는 지적을 받아 한 칸으로 되돌렸습니다(대표 요청). 재생을 취소하는 길은 단추를 늘리지 않고 **지도를 움직이는 손짓**(끌기·확대·축소·회전)과 **「현재 위치」**입니다 — `cancelDayPlaybackIfRunning()`이 재생을 멈추고, 「현재 위치」는 `requestAndFollowUserLocation`에서 날짜와 시간선 선택을 함께 지금으로 되돌립니다(`selectedTimelineMinute = nil`, `isTimelineSelectionPinned = false`). 지도만 지금으로 옮기고 시간선을 보던 시각에 두면, 확대해 둔 사이드바가 지금과 다른 시각을 가리킵니다(대표 지적, 2026-10-27). 화면 시험은 재생 중 하단 항목 **수**가 그대로인지 셉니다(`bottomBarLabels`).
- 재생 중에는 상단 진행 바를 두지 않습니다(대표 지시, 2026-11-04). 사진과 메모는 재생 중 지도 핀으로 그리지 않고, 재생이 아닐 때만 전부 핀으로 그립니다. 재생 메모는 위쪽 버튼 줄 아래로 내려와 3초 뒤 사라지고, 여러 개면 순서대로 덮어씁니다(`MapHomePlaybackMomentsOverlay`). 재생 사진은 아래 칸에서 새 사진만 3초 크게 보이고, 나머지는 양옆으로 아래로 휘는 호에 놓이며 많으면 겹칩니다(`MapHomePlaybackPhotoStrip.arcPlacement`, 한쪽 최대 12칸). 시간 사이드바를 숨기면 화면 가운데에 둡니다.
- Apple 지도에서 메모·스티커·사진 핀은 `displayPriority = .required`, `collisionMode = .none`입니다(`MapHomeAppleAnnotationKind.staysVisible`). 충돌에 넣으면 지도를 움직일 때마다 나타났다 사라집니다. 지도 위 요소를 더할 때는 벡터 지도와 Apple 지도 양쪽에 넣습니다. 사진 핀이 벡터 지도에만 있어 Apple 지도에서 안 보이던 적이 있습니다.
- 집을 뺀 장소 아이콘(회사·식당 등)을 누르면 위치 설정이 열립니다. 집은 하루 요약입니다.
- 화랑이 옆 말풍선은 `catSpeechBubble`로 붙이고 좌우는 `MapHomeCatSpeechBubble.side`가 동작별로 정합니다. 문구를 받기 전까지 동작 이름을 씁니다. 영상 렌더에는 넣지 않습니다.
- 언어 메뉴는 자동과 14개 언어입니다(대표 결정, LNG1104A02). 번역 언어를 고르면 문구는 바로 바뀌고, 글꼴·지도 글자·시스템 문구는 다시 실행한 뒤 바뀝니다. 한국어·영어를 고정해 두면 기기 언어를 따르지 않습니다.
- 재생 영상 시트의 스타일은 「경로 재생」과 「도시 여행 지도」 둘입니다(TRV1108A01, `playbackVideoStyle`). 도시 여행 지도는 MapLibre·Apple 지도·타일 서비스를 쓰지 않고, 앱에 넣은 **Natural Earth**(공개 도메인) 자료로 코어 그래픽이 직접 그립니다. 자료는 `scripts/natural-earth/build.py`가 Natural Earth 공식 저장소의 GeoJSON을 태그 v5.1.2로 고정해 받아(주소는 스크립트 안) 만듭니다: 세계 1:110m 육지·호수·국경 + 동아시아 상자(범위는 스크립트 안) 1:10m 육지·호수·국경을 Douglas–Peucker로 줄여 `ne-basemap.bin`(약 118KB), 도시 7,342곳(ne_10m_populated_places, 영어·한국어 이름) `ne-cities.tsv`(약 342KB). 원본 GeoJSON은 커밋하지 않습니다. 화면이 동아시아 상자 안이면 1:10m, 아니면 1:110m을 씁니다(걸치면 해안선이 어긋나 섞지 않습니다). 색은 `TaptionBarPalette`·`TaptionUITheme.isDark`에서 섞은 중간 톤이고(`TravelMapPalette`, L* 25~85를 시험이 잠급니다), 영상에는 「Natural Earth」를 적습니다.
- 기록에는 역지오코딩한 시·군 이름이 없어, 도시는 위치 표본·장소 체류를 앱 안 도시 목록의 가장 가까운 도시(35km 안, 인구가 큰 도시를 조금 더 당김)로 묶어 정합니다. 45분 넘게 머문 곳만 들른 도시로 치고(기차로 지나친 도시는 빠집니다), 반경 밖이면 0.25도 격자로 묶어 체류 이름 또는 좌표를 씁니다. 구간 수단은 그 사이 이동 기록에서 거리 합이 가장 큰 수단이고, 기록이 없으면 멀고 빠른 구간만 비행기, 나머지는 자동차로 둡니다. 원본 기록은 읽기만 합니다. 직접 입력한 여행(도시·수단·날짜)은 활동 기록이 아니라 `UserDefaults`(`travelMapManualTripDraft`)에만 두고, 도시 검색은 앱 안 목록을 먼저 보이고 지도 검색(`MapHomeSearchPolicy.region`, 현재 위치 둘레)을 덧붙입니다.
- 재생 영상 쓰기 도구(`MapHomePlaybackVideoWriter`)는 MP4로 씁니다(기본 1080×1920, 9:16). 하루·여러 날 지도 재생은 VideoToolbox에서 해당 해상도의 HEVC 인코더와 하드웨어 가속 표시가 모두 확인되면 HEVC, 그 외에는 H.264로 저장합니다. 자동 H.264에만 프레임 재배열 해제와 지원되는 경우 실시간 압축 설정을 적용하며 모든 프레임의 쓰기를 기다립니다. 명시 코덱은 유지합니다. 합성 시험에서 TEST_RUNNER_TAPTION_RANGE_RENDER_HEVC=1로 기존 HEVC와 대조합니다. 예전에는 MOV였습니다. 시험 `TravelMapVideoRenderTests`가 `ftyp`·9:16·H.264/HEVC를 실제 파일로 확인합니다.
- 경로 재생 영상은 벡터 지도로만 그립니다. Apple 지도를 쓰는 중이어도 진입 단추를 숨기지 않고 기본 벡터 지도로 만듭니다. 기간은 1일·1주일·1달·1년·특정 날짜(최대 366일)이고, 위치 기록이 없는 날은 앞뒤 지점을 직선으로 잇고 시트에 날 수를 알립니다(대표 선택). 화면 녹화에는 음악이 들어가지 않습니다.
- 시간선이 보이는 창(`timeSidebarVisibleStartMinute`·`timeSidebarVisibleDurationMinutes`)은 **지도 홈이 하나만** 들고, 시간 레일·날씨 띠·선택 캡슐이 그 값을 함께 씁니다(`MapHomeTimeSidebar`는 `@Binding`으로 받습니다). 사이드바가 `@State`로 따로 들고 `onViewportChanged`로 알리던 때에는, 메뉴를 열어 사이드바가 사라졌다 돌아오면 레일만 하루 전체로 돌아가고 부모가 든 창은 확대 상태로 남아 캡슐·날씨 띠가 다른 창을 썼습니다. 같은 날짜에서 날짜만 바뀔 때 `weatherVisible*`만 되돌리던 줄도 함께 지웠습니다 — **한쪽만 되돌리는 코드가 곧 두 시간축이 어긋나는 자리**입니다(대표 지적, 2026-10-27).
- 시간 사이드바 손잡이는 **선택 시각의 자리**에 둡니다(`MapHomeTimeSidebarHandleMath.y`). 창을 세로로 끄는 동안에만 트랙 가운데에 고정합니다. 확대만 했을 때까지 가운데에 붙이던 때에는, 선택 시각이 창의 가운데가 아닐 때(시간이 흘러 지금이 창 아래쪽으로 내려갔거나, 「현재 위치」로 선택이 지금으로 돌아왔거나, 자정·지금 경계에서 창이 밀린 경우) 손잡이의 시각과 그 자리의 눈금이 어긋났습니다 — 지도는 선택 시각을, 사이드바는 창의 가운데 시각을 보여 주었습니다(대표 지적, 2026-10-27). 하루 전체(창 = 하루)에서는 두 계산이 같은 자리라 예전과 같습니다. 손잡이가 자기 캡슐 밖으로 나가면 이 규칙이 깨진 것입니다.
- 시간선 확대는 두 손가락 집기만 두지 않고 시간선 아래 `＋ / －` 단추로도 합니다(`MapHomeView.timelineZoomControls`). 단계는 `MapHomeTimeSidebarMath.zoomDurations` = 하루 → 12시간 → 6시간 → 3시간 → 1시간이고, 끝 단계에서는 단추가 흐려져 더 갈 곳이 없음을 보입니다. 두 손가락만 있으면 시뮬레이터에서 확대 단계를 확인할 수 없어 화면시험이 배선을 잠그지 못합니다(`testTimelineZoomButtonsStepThroughTheLadder`). 단추는 `zoomStepToken`을 올리기만 하고 창은 여전히 지도 홈이 정합니다 — 단추가 창을 직접 쓰면 위 항목의 두 벌 문제가 그대로 돌아옵니다. 단추는 **시간선 아래 가로 알약 하나**(`HStack`, 폭 `Layout.timeRailWidth` 44 · 높이 22 · 캡슐, ＋가 왼쪽·－가 오른쪽, 가운데 0.6×12 선)로 둡니다. 사이드바 패널도 폭 44에 R 22라 양 끝이 반원으로 같고, 알약 폭은 단추 폭을 `Layout.timeRailWidth / 2`로 잡아 사이드바와 정확히 맞춥니다. 알약이 들어갈 자리는 시간선 아래 `zoomReserve` 32pt를 비워 확보하고 레일 높이를 그만큼 줄입니다 — 레일 기준점(`timeRailTop`)과 선택 캡슐 위치에서도 같은 값을 빼야 캡슐이 아래로 밀리지 않습니다.
- 화면 항목을 되돌릴 때는 그때 대신 넣었던 줄도 함께 지웁니다. 하단에 「녹화」를 되살리면서 메뉴 > 화면의 「재생 화면 녹화」를 남겨 두면 같은 동작이 두 곳에 있어 어느 쪽이 정본인지 알 수 없습니다.
- 안내 알림은 말한 목적지로 갈 수 있는 버튼을 반드시 함께 둡니다. "메뉴 > 위치에서 등록하세요"라고 하면서 확인 버튼만 두지 않습니다(`openLocationSettings()`가 메뉴를 열고 해당 그룹을 펼칩니다).
- 글자·배지 색은 배경 대비 4.5:1(WCAG AA)을 지킵니다. 토큰을 바꾸면 WCAG 명암비 식으로 실제 조합을 계산해 확인하고, 눈으로 판단하지 않습니다. `tpSecondary`·`tpAccent`·`tpNow`는 9~10pt 글자와 흰 글자 배지에 쓰이므로 명도를 낮춰 맞춰 두었습니다.
- 화면 캡처로 판단할 때는 한 장에 기대지 않습니다. 시뮬레이터는 실행 직후 캡처가 검게 나올 수 있고, 알림·시트가 뒤 화면을 어둡게 만듭니다. 세기·밝기 비교는 같은 조건의 두 장을 평균 밝기로 재서 남깁니다.
- 클립 편집기 도구는 아이콘만 두지 않습니다. 이름을 아이콘 아래에 붙이고 높이 44pt를 지킵니다(`NLEToolButton`). 무엇을 하는 단추인지 눌러서 알아내게 만들지 않습니다.
- 하루 전체 배율에서는 1시간 클립도 9pt라 경계 손잡이가 나타나지 않습니다. 그래서 확대는 두 손가락만 두지 않고 도구 막대의 「확대 → 더 확대 → 1분 → 전체」 단추로도 돌 수 있게 합니다(`NLEZoomPolicy`). 「1분」 단계는 분당 32pt(`minuteEditHeight`)로 1분 단위 경계를 손가락으로 잡을 수 있고, 두 손가락 확대의 최대는 분당 48pt입니다. 눈금은 배율에 따라 60→30→15→5→1분으로 촘촘해지며(`gridStepMinutes`) 시각 글자도 따라갑니다. 자석 거리는 화면 10pt로 환산하고(`snapThresholdMinutes`) 1분 배율에서는 붙지 않습니다. 확대 단계를 바꾸면 고른 클립을 화면 가운데에 둡니다.
- 클립 줄처럼 화면 밖까지 넓혀 그리는 요소는 눈금 띠 너비에 넘친 폭(`railBleed`)을 더해야 합니다. 빼먹으면 30분 눈금 `08:30`의 앞자리가 화면 밖으로 밀려 `30`만 남습니다.
- 재생 헤드처럼 화면을 가로지르는 잡기 영역은 다른 잡기를 이기지 않습니다. 경계 16pt 안에서는 자르기가 먼저입니다(`isNearClipBoundary`).
- 되돌리기는 상태를 실제로 바꾼 뒤에만 쌓습니다. 지울 것이 없는데 쌓으면 눌러도 화면이 그대로인 빈 되돌리기가 생깁니다.
- 오른쪽 위 날짜 배지를 누르면 날짜 줄이 펼쳐집니다(`MapHomeDateStrip`). 오늘이 아닌 날을 보고 있으면 배지를 한 번 눌러 오늘로 돌아갑니다(예전 「오늘」 알약 대신, `handleDateBadgeTap`). 줄은 달력 주(일~토)가 아니라 **선택일을 가운데 두는 칸 줄**이고, 칸은 가운데 날짜 앞뒤 10일을 만들어 두고 손가락 이동만큼 옮깁니다. **민 거리·속도만큼 여러 날 넘어가고**(`predictedEndTranslation ÷ 38pt`), 손을 떼면 가까운 칸으로 붙으며 그날이 바로 선택됩니다(대표 확인, 2026-11-01). 날짜 칸을 탭해도 그날로 갑니다. 줄과 배지는 화면 시험에서 집을 수 있게 `mapHomeDateWeekStrip`·`mapHomeDateBadge` 식별자를 둡니다(배지의 접근성 이름에는 날짜가 들어 있어 날마다 달라집니다).
- 여러 개로 나뉜 클립은 「전체 덮기」로 한 번에 바꿉니다(`MapHomeNLEOverwriteSheet` · `NLEOverwritePolicy`). 클립마다 분류를 하나씩 고르게 하면 센서가 잘게 나눈 하루는 손으로 고칠 수 없습니다. 범위는 **하루 전체 / 같은 분류만** 둘입니다 — 「지금 보이는 구간」은 두지 않습니다. 이 편집기는 하루를 세로로 세운 타임라인이라 같은 손짓이 배율에 따라 다른 시간을 덮게 됩니다. `NLETrack.overwrite`는 `parent.sourceIDs`가 빈 시간(기록 없이 채운 구멍)을 건드리지 않고, 이미 같은 분류인 클립을 다시 세지 않습니다. 창이 보여 주는 수는 `NLEOverwritePolicy.affectedCount`가 실제로 바꾸는 수와 같은 함수에서 나옵니다.
- 덮기와 합치기는 **한 창**에 둡니다. BOKKI STUDIO의 자막 합치기와 같은 자리이고, 덮은 뒤 같은 분류가 된 이웃을 붙이는 것이 실제로 원하는 결과입니다. `NLETrack.mergeAdjacent`는 `origin`이 이어져 있으면 합친 구간으로 넓히므로 가르기→합치기는 저장할 것이 없는 왕복이 되고, 한쪽이라도 분류를 바꿨으면 합쳐진 구간 전체가 바뀐 것으로 남습니다. 합칠 곳이 없으면 「합치기만」을 내밀지 않습니다.
- 전체 덮기의 대표 결정(2026-11-08, OVW1108A01): 「상세활동도 지움」은 기본 꺼짐이고, 켜면 범위 안 상세활동을 경계에서 갈라 새 분류로 채웁니다(`NLEOverwritePolicy.clearDetails`). 범위에 직접 입력(`ActualRecord.userOwned`) 기록이 들면 한 번 더 묻고, 건너뛴 원본 구간은 덮지도 합치지도 않으며 건너뛴 수를 편집기 위에 알립니다. 수면이 바뀌면 창에 「수면 N시간이 바뀝니다」(소수 첫째 자리)를 보여 줍니다. 합치기는 같은 원본 구간끼리만입니다. 「적용」은 `AppModel.saveClipEditBatch`가 모든 요청을 스냅숏 값에 반영한 뒤 **저장소에 한 번** 쓰고, 저장·되읽기가 실패하면 메모리와 저장소를 편집 전으로 되돌리고 편집기는 닫지 않습니다. 성공하면 자동 기록의 표시 사본까지 담은 되돌리기 **한 칸**(`includesAutomaticActuals`)을 남깁니다. 대분류 요청의 확정 수면은 조각마다 판단합니다(예전에는 가장 긴 조각 하나로 판단해 섞인 구간에서 수면이 틀렸습니다).
- 하루 재생은 하루를 24초에 지나갑니다(정지 120분/초). 재생 화면을 시험할 때는 하루 끝까지 남은 구간을 먼저 셉니다. 남은 구간이 짧으면 재생이 1초 만에 스스로 끝나 단추 상태를 볼 수 없으므로, 화면 시험은 시간 레일을 이른 아침으로 먼저 옮겨 재생 구간을 넉넉히 만듭니다. 앱이 멈춘 것으로 오해하지 않도록, 두 번째 재생은 앱을 새로 켜 자정부터 시작합니다.
- 시작 로딩은 단계별로 남깁니다(`launch_gate` 이벤트, `AppShellLaunchGateRecorder`). "시작이 너무 길다"는 지적을 받으면 먼저 이 기록으로 어느 단계가 마지막까지 남는지 확인합니다 — `initial_launch_ready`의 `duration_ms`는 합계만 줍니다. 스플래시는 저장소 적재·보안·첫 화면이 갖춰지면 걷고, 지도가 오늘 경로를 더 읽는 중이면 0.6초 유예 뒤 걷습니다(`scheduleMapShellGraceIfNeeded` · `AppShellInitialLaunchGate.mapShellGraceElapsed`). 경로는 그 위에 채워집니다. 권한 준비(이벤트킷·건강 읽기, 안내 시트)는 스플래시가 걷힌 뒤로 미룹니다 — 시작 화면 뒤에서 메인 스레드를 먼저 잡으면 지도 첫 화면이 그만큼 늦어집니다.
- 지도 스타일은 「애플맵」(`standard`)·「위성」(`hybrid`)과 벡터 다섯 종입니다. 벡터는 「야간」(검정 바탕·형광 파랑 도로), 「실외(고대비)」(노란 도로·연녹 땅), 「산책」(벚꽃 색상), 「판타지 지도」, 「수묵」(`mapLibreInk`, 한지 바탕·회청 물가 선·먹 큰길, 시설 아이콘 투명도 0.32, INK1108A01)입니다. 벡터 스타일 정의는 `MapHomeVectorStyle.swift`, 수묵 색·레이어는 `MapHomeInkWash.swift`에 있습니다. OpenFreeMap 글꼴은 Noto Sans뿐이라 명조 느낌은 내지 못하고, 한글은 기기 글꼴로 그려집니다. 밝게·파스텔은 없앴고, 저장된 `mapLibreLight`·`mapLibrePastel` 값은 `MapDisplayStyle` 디코딩에서 산책으로 읽습니다(`retiredRawValues`). 스타일을 더하거나 없앨 때는 `TimeScaleTests`의 스타일 목록·레이어 기대값을 함께 고칩니다. 「실외(고대비)」는 고르는 목록에서 뺐고 저장된 값·AI 명령·옛 「갈색」 테마는 계절 지도로 읽습니다(MCR1114A01). 「판타지 지도」는 「판타지」로 이름을 바꿨고, 새 설치와 지도 값이 없는 옛 설치의 기본은 계절 지도입니다(MDF1114A01).
- 벡터 지도 오프라인 저장(MAP1108A02 → MAP1108A03, 대표 결정 2026-11-08)은 OpenFreeMap 벡터 타일만 다룹니다. Apple 지도 타일과 MapKit 캐시는 건드리지 않습니다. 메뉴·영역 내려받기는 없앴고, 사용자가 지도를 보며 MapLibre가 실제로 요청한 타일만 저장하는 보통의 클라이언트 캐시입니다(미리 받기 없음). `OfflineVectorMap.install()`이 앱 시작 때 MapLibre 세션에 `OfflineVectorTileURLProtocol`을 끼우고, 이 프로토콜이 OpenFreeMap GET 요청을 모두 `OfflineVectorTileCache`로 넘깁니다. 타일(`/planet/<판>/z/x/y.pbf`, 판과 무관하게 z/x/y로 저장)은 저장본을 먼저 쓰고, TileJSON·글꼴·아이콘은 연결이 끊겼거나 받기에 실패했을 때만 저장본을 씁니다. 없으면 프로토콜을 끼우지 않은 별도 ephemeral 세션(요청에 처리 표시를 붙여 재귀 방지, User-Agent `BOKKIPlan/<버전> (iOS)`, 개인 정보 없음)으로 받아 그대로 돌려줍니다. 저장은 `NWPathMonitor`가 비싸지 않고(`isExpensive` 아님: 셀룰러·핫스폿 제외) 제한되지 않은(`isConstrained` 아님: 저데이터 모드 제외) 연결이라고 알린 때, 200 응답이고 확대 14 이하일 때만 합니다(이때는 저장할 본문을 받도록 MapLibre의 조건부 요청 머리를 뺍니다). 첫 경로 갱신 전은 저장하지 않습니다. 셀룰러에서도 지도는 평소대로 받고 저장본은 먼저 씁니다. 저장소는 SQLite가 아닌 파일(`Application Support/OfflineVectorMap`, iCloud 백업 제외)이고, 마지막 사용(파일 수정 날짜, 1시간 단위로 갱신)이 90일 지난 파일과 전체 300MB·1만 파일을 넘는 파일을 오래 안 쓴 것부터 지웁니다. 정리는 전역 utility 큐에서 앱 시작 10초 뒤·백그라운드 진입 때·저장 200건 또는 10분마다 돌고, 메모리 경고 때는 색인을 버리고 10분 동안 저장 뒤 정리를 미룹니다. Caches는 iOS가 말없이 비워 본 지역이 사라지므로 쓰지 않습니다. 한글·한자·가나는 기기 글꼴로 그려 글리프를 받지 않습니다.
- 표시 > 사이드바에는 날씨·사진·메모 표시와 시간 표시·시간 간격을 한 묶음으로 둡니다. 시간 표시(`MapHomeSidebarTimeFormat`, `mapHomeSidebarTimeFormat`)는 24시간이 기본이고, 12시간이면 정시 눈금에만 오전·오후를 붙이며 손잡이 시각은 위에 작게 적습니다. 시간 간격(`MapHomeSidebarRulerInterval`, `mapHomeSidebarRulerInterval`)은 눈금 글자의 최소 간격이며, `minuteRulerStep(minimumStep:)`이 화면 높이로 정한 간격과 고른 값 중 넓은 쪽을 씁니다.
- 구글 지도(GGL1123A01, `MapDisplayStyle.googleStandard`)는 카카오처럼 키가 있을 때만 고르는 병렬 엔진입니다. 키는 `GOOGLE_MAPS_API_KEY`(`AppSecrets.local.xcconfig` → Info.plist, 번들 ID 제한)이며 `GoogleMapAvailability`가 비면 SDK(`GMSServices.provideAPIKey`)를 켜지 않고 목록에도 없습니다. `MapHomeGoogleMap.swift`는 `GMSMapView`(지도 ID 없음, 기본 스타일, 기울기 끔)로 타일과 경로선(`GMSPolyline`)만 그리고, 핀·화랑이·말풍선은 벡터 지도와 같은 SwiftUI 층이 `MapHomeVectorViewport`로 그립니다. 오프라인 타일 저장은 하지 않습니다(구글 약관). 새 설치 기본은 일본→구글, 한국→카카오, 그 밖은 그대로이고 직접 고른 지도는 바꾸지 않습니다(`MapStyleDefaultPolicy.countryDefault`). 1단계라 말풍선·발자국 레이어·안개는 구글 위에서 검증하지 않았습니다.
- 앱 색 테마는 지도 스타일이 정합니다(`TaptionUITheme.forMap`). 따로 고르는 메뉴는 없고, 판타지·애플맵·위성은 기본 양피지, 야간은 남색, 산책은 벚꽃, 실외(고대비)는 갈색, 수묵은 한지(먹 글자·인주 강조 #B8322A, 기기 다크 모드에서도 밝은 한지 유지)입니다.
- 도장·장소 도감(INK1108A01)은 저장하지 않는 파생 표시입니다. 등록 장소 머묾(`PlaceStay.placeKey == FrequentPlace.stablePlaceKey`)이 보고 있는 날 있으면 수묵 테마의 핀에 붉은 도장(家·社·學·食, 그 밖은 이름 첫 글자)을, 없으면 점선 도장을 그립니다(`MapHomePlaceStampPolicy`). 메뉴 > 기록 > 장소 도감은 위치를 정한 등록 장소와 랜드마크 52곳을 카드로 보여 주며, 등록 장소는 머문 기록이 한 번이라도 있으면, 랜드마크는 머문 자리가 `MapHomeLandmarkSites` 반경 안이면 색 그림과 도장으로 바뀝니다. 원본 기록·SQLite·백업 형식은 바뀌지 않고, 새 설정 값은 지도 스타일 문자열 `mapLibreInk` 하나입니다(예전 빌드는 모르는 값을 애플맵으로 읽습니다). 어두운 색 구성은 `TaptionUITheme.isDark`로 판단하고 산책은 밝게 그립니다. 테마가 바뀌면 앱 화면을 새로 그리며(`AppShellView`의 `.id`), 타일을 붙이는 동안 잠깐 산책 지도로 바뀌는 때는 테마를 유지합니다(`mapHomeAutoLandStyleState`). 활동 분류 색은 테마를 따르지 않습니다. 고정 색을 새로 쓰지 말고 `tpCard`·`tpPrimaryFill`·`tpGlassTint` 같은 토큰을 씁니다. 위젯·워치·스플래시는 테마를 따르지 않습니다.
- 지도 마커와 행동 분류 글리프의 화랑이는 코드로 그립니다(`HwarangRig.swift`, 세계 좌표 가로 146). `MapHomeStickmanAction.hwarangScene`이 장면을 정하고, 행동 분류마다 장면이 달라야 합니다(`testEveryMajorCategoryHasItsOwnHwarangScene`). 장면 하나는 동작 여러 개를 이어 재생하며, 동작 사이는 0.45초 동안 자세를 섞습니다. 지도에서 움직이는 동안은 멈추지 않는 `walkLoop`·`runLoop`만 쓰고, 화면 왼쪽으로 갈 때 뒤집습니다(`MapHomeStickmanFacing`). 홈 화면 위젯은 멈춰 있는 동안 제목이 분명한 상세활동이면 자세 아틀라스(`TaptionCatPoseSprite`)를, 그 밖에는 기존 스프라이트(`TaptionCatAtlasSprite`)를 씁니다. 워치 앱과 워치 컴플리케이션은 고양이를 그리지 않습니다. 재생 영상의 화랑이는 아직 오른쪽만 봅니다.
- 화랑이 액세서리는 랜드마크별 모자 17개·스카프 17개·꼬리 리본 18개입니다(모자는 `Assets.xcassets/Hats`, 벡터 SVG. 스카프·리본은 `HwarangRigAccessories.swift`). 그림 정의는 `tools/generate_hwarang_hats.py`에 있고, 고친 뒤 이 스크립트로 자산을 다시 만듭니다. 저장값은 기존 `cat.accessory.<랜드마크 id>`를 유지하고, 랜드마크를 못 찾는 옛 값은 심볼로 보입니다.
- 「현재 위치」 단추는 배율 80으로 고정하며(`focusCurrentLocationAtFixedScale`) 하루요약 시트가 덮은 높이만큼 중심을 아래로 내려 화랑이가 가려지지 않은 영역의 가운데에 둡니다. 이 경로는 `liveZoomGovernor`를 20초 멈춰, 속도에 따른 자동 줌이 방금 맞춘 배율을 덮지 않게 합니다.

- 등록 지점 위치는 `MapHomePlacePinPicker`로 고릅니다(오픈맵, 가운데 고정 핀, 지도 이동·확대·축소, 저장 단추). 튜토리얼·메뉴 위치 설정·설정 화면이 같이 씁니다.
- 지도 사진은 `MapHomePhotoArcBrowser`로 넘겨 봅니다. 재생 사진과 같은 `MapHomePhotoArcSlot`을 쓰고, 두 반달 모두 하단 메뉴 아래 층입니다(`photoArcLayer`).
- 메뉴의 Apple Watch 항목은 `MapHomeAppleWatchMenuItem`입니다. 설치 여부(`WCSession`)·Watch 앱이 알린 버전·수집 설정을 보여 줍니다. iOS는 앱이 Watch 앱을 설치·업데이트하는 API를 주지 않으므로 단추는 iPhone의 Watch 앱을 엽니다.
- 행동 분류 이름은 분류표의 `title`(저장·판정용 한국어)과 `englishTitle`(표시·번역 키)을 씁니다. 화면에는 `localizedTitle(language)`나 `RecordClassificationCatalog.localizedDetailTitle`을 쓰고 `title`을 직접 보여 주지 않습니다.

## 검증 명령

### 합성 방문일 영상 확인

지정 시뮬레이터에서 `TaptionPlanVisitUITests/testVisitVideoOpensSelectedDay`를 실행한다. 합성 매체는 `/Volumes/TaptionPlanBuild/validation/<요청 ID>/`의 새 폴더에 `clip.mp4`와 `still.png`로 준비한다. 이 폴더의 절대 경로를 `TEST_RUNNER_TAPTION_VISIT_EXPORT`로 지정한다. 이 변수를 생략하면 편집기 날짜만 확인한다. 이미 결과물이 있는 폴더는 재사용하지 않는다.

완료 뒤 `python3 scripts/check-visit-video.py "$TEST_RUNNER_TAPTION_VISIT_EXPORT/visit.mp4"`를 실행한다. ffprobe로 영상 전체를 디코딩하고 합성 견본의 H.264 1080×1920, 60fps, 22.4초, 1,344개 표시 시각을 대조한다. 이 수치는 고정 합성 견본에만 해당한다. 카드·사진·동영상·마지막 요약의 실제 화면은 별도로 확인한다.

집 성장 그림은 `HomeEvolution001...366` 자산명과 기존 저장 레벨을 유지합니다. `tools/generate_home_evolution.py`가 `tools/home_evolution/catalog.txt`(건물 목록)와 `draw_*.py`(건물별 벡터 그림)로 자산과 `docs/HOME_EVOLUTION_LIST.md`를 만듭니다(`--check` 목록·그림 검사, `--fit` 화면 안 맞춤 배율 재계산). SVG viewBox는 128이고 기준 크기는 72pt입니다. 표시 최대가 68pt라 기준 크기를 낮춰 카탈로그의 @2x·@3x 래스터 용량을 줄였습니다. 존재·인접 일자 그림 차이·성장 회귀는 `MapHomeGrowthPolicyTests`에 있습니다. 이전 도구 `scripts/generate_home_evolution_artwork.py`와 `scripts/home_evolution_artwork_manifest.json`은 옛 그림 기준이라 쓰지 않습니다.

현재 scheme과 target은 프로젝트에서 확인합니다.

```sh
xcodebuild -list -project TaptionPlan.xcodeproj
```

CI(`.github/workflows/ci.yml`)가 보는 것을 커밋 전에 맞춥니다.

```sh
python3 scripts/architecture-metrics.py --check docs/architecture-baseline.json
bash scripts/check-app-engine-import-boundary.sh
(cd server/trip-relay && npm test)
(cd server/airkorea-proxy && npm test)
(cd tools/admin-console && node --test *.test.mjs)
(cd scripts/l10n && python3 check.py) && git checkout -q scripts/l10n/unread-report.json
```

구조 점검은 파일 크기와 함께 부채 지표 일곱(`try?`·`static var`·`UserDefaults.standard`·`JSONSerialization`·`URLRequest(` ·`AnyView`·빈 `catch`, 기준선 `debt`)도 늘지 않았는지 봅니다(TDB1212A02). CI는 이 밖에 패키지 17개(`TaptionWidgetKit` 뺀 전부)의 `swift test`와 generic iOS Debug 빌드를 돌리고, main 푸시와 매일 밤에는 위젯 패키지 시뮬레이터 시험과 `TaptionPlanTests`(시간대 Asia/Seoul, `-testLanguage ko -testRegion KR`)를 돌립니다. 운영 페이지 시험은 CI에서 `server.test.mjs`·`ai-learning.test.mjs` 둘만 돕니다.

번역 문구를 더했다면 `scripts/l10n/README.md` 절차를 따릅니다. 서버 배포는 대표가 지시할 때만 하고, 절차는 `server/trip-relay/README.md`에 있습니다.

바꾼 공유 package만 테스트합니다. 예를 들어 저장 계약 변경은 다음 명령을 사용합니다.

```sh
swift test --package-path Packages/TaptionPlanCore
```

위젯 패키지(`TaptionWidgetKit`)는 SwiftUI·ActivityKit을 쓰는 iOS 전용이라 `swift test`로 돌지 않고 시뮬레이터에서 돌립니다(TDB1212A02).

```sh
(cd Packages/TaptionWidgetKit && xcodebuild test -scheme TaptionWidgetKit \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -derivedDataPath "/Volumes/TaptionPlanBuild/dd/$TASK_ID-widgetkit" \
  -skipPackagePluginValidation COMPILER_INDEX_STORE_ENABLE=NO)
```

실기기 Debug 빌드 한 번에 DerivedData가 2~3GB 쌓입니다. 저장소 안의 `build/validation/<ID>/dd`에 두면 맥 디스크가 금방 차서 `database or disk is full`로 빌드가 실패합니다(2026-11-01 실제 발생). 빌드 전에 `df -h /System/Volumes/Data`로 남은 공간을 보고, 설치가 끝난 뒤 중간 산출물을 지웁니다. 설치 파일(`.app`)은 설치 전까지 남깁니다. 실기기 콘솔은 `xcrun devicectl device process launch --console --terminate-existing com.taption.plan`으로 받습니다. 앱 컨테이너의 진단 묶음(`Library/Application Support/TaptionPlan/Diagnostics`)은 `devicectl device copy from --domain-type appDataContainer`로 복사할 수 있지만, 앱 그룹 영역의 로그는 읽히지 않습니다. 묶음의 날짜가 오래됐으면 최근 동작은 콘솔 로그로만 남습니다.

derived data는 외장 이미지 `/Volumes/TaptionPlanBuild/dd/<요청 ID>`, SPM 캐시는 `/Volumes/TaptionPlanBuild/spm`에 둡니다(재부팅 뒤 `hdiutil attach`). 빌드·시험은 빌드 잠금 안에서 합니다(`AGENTS.md` 5절).

앱 Debug 빌드는 generic iOS destination으로 실행합니다. 아래 플래그는 현재 검증 기록에 사용한 Swift macro sandbox 우회입니다. 프로젝트의 기존 DerivedData를 재사용하고 실패하면 첫 관련 오류만 확인합니다.

```sh
xcodebuild build -project TaptionPlan.xcodeproj -scheme TaptionPlan \
  -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath "/Volumes/TaptionPlanBuild/dd/$TASK_ID" -skipPackagePluginValidation \
  COMPILER_INDEX_STORE_ENABLE=NO \
  OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -disable-sandbox'
```

Watch 코드를 바꾼 경우 Watch scheme도 별도로 빌드합니다.

```sh
xcodebuild build -project TaptionPlan.xcodeproj -scheme TaptionPlanWatch \
  -configuration Debug -destination 'generic/platform=watchOS' \
  -derivedDataPath "/Volumes/TaptionPlanBuild/dd/$TASK_ID" -skipPackagePluginValidation \
  COMPILER_INDEX_STORE_ENABLE=NO \
  OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -disable-sandbox'
```

빌드 번호는 project setting만 바꾸면 충분하지 않습니다. 앱·iPhone 위젯·공유 확장·Watch 앱·Watch 위젯 다섯 `Info.plist`의 고정 `CFBundleVersion`도 같은 값이어야 합니다(목록은 `scripts/testflight/config.json`의 `app.products`). iPhone 배포에는 다섯 제품이 모두 들어가며, 최종 산출물에서 다섯 번들의 번호를 읽어 확인합니다. 번호는 `release.sh`가 올리고 손으로 먼저 올리지 않습니다.

실기기 설치본 버전은 `xcrun devicectl device info apps --device "$DEVICE_ID" --bundle-id com.taption.plan`으로 읽습니다. 설치 및 앱 실행만으로 권한, 저장, 센서, 계정 기능을 통과 처리하지 않습니다.

앱 테스트는 지정 시뮬레이터 `99AC6F35-6B50-4741-A11D-1A46E1F7F4BD`(이름 BOKKI-STL, iPhone 17, iOS 27.0)에서 `-parallel-testing-enabled NO`로 돌립니다. 없으면 사용 가능한 Simulator UDID를 조회합니다. 관련 테스트만 선택합니다. 매 실행마다 요청 ID 아래 새 result bundle 경로를 사용합니다.

```sh
xcrun simctl list devices available
mkdir -p "build/validation/$TASK_ID"
xcodebuild test -project TaptionPlan.xcodeproj -scheme TaptionPlan \
  -configuration Debug -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -derivedDataPath "/Volumes/TaptionPlanBuild/dd/$TASK_ID" \
  -parallel-testing-enabled NO \
  -resultBundlePath "build/validation/$TASK_ID/app-tests.xcresult" \
  -only-testing:TaptionPlanTests/$TEST_CLASS
```

`TASK_ID`는 요청의 10자리 ID, `SIMULATOR_UDID`는 위 목록의 값, `TEST_CLASS`는 변경에 맞는 테스트 클래스로 설정합니다. 전체 앱 테스트를 실행했다면 xcresult의 실제 테스트 수·실패·건너뜀을 확인합니다. 시뮬레이터 결과는 설치·실기기 기능 검증이나 TestFlight 결과를 뜻하지 않습니다. 「test runner hung before establishing connection」으로 0건이면 시뮬레이터를 끄고 켜 다시 돌리고 멈춘 로그는 `hung-…`으로 남깁니다. 결과 경로가 이미 있으면 번호를 붙입니다(`…-1`).

`-only-testing`에 적은 클래스 이름이 틀리면 **0건 실행으로 초록**이 됩니다(`** TEST SUCCEEDED **`). 한 파일에 클래스가 둘 이상 있으므로 파일 이름으로 추측하지 말고 클래스 선언을 확인합니다 — `TaptionPlanSmokeUITests.swift`에는 13개(`TaptionPlanSmokeUITests`·`TaptionPlanClipRollUITests`·`TaptionPlanPlaybackHUDUITests`·`TaptionPlanOverwriteUITests`·`TaptionPlanTravelPlanUITests` 등)가, `RouteTimelineDataTests.swift`에는 `RouteTimelineDataTests`·`MapHomePawprintInteractionTests`가 함께 있습니다. 실제로 몇 건이 돌았는지는 `xcrun xcresulttool get test-results tests --path <xcresult>`로 확인합니다(2026-10-28에 이 함정으로 두 번 헛돌았다).

전체 scheme을 한 번에 돌리면 화면 시험이 하나라도 실패할 때 xcodebuild가 재시도 단계로 넘어가고, 그 단계에서 `Failed to launch app with identifier: com.taption.plan`만 반복하며 **끝나지 않는다**(2026-10-28에 두 번 겪었다. 22분을 기다려도 로그가 멈춰 있었다). 그래서 `-only-testing:TaptionPlanTests`와 `-only-testing:TaptionPlanUITests`를 나눠 돌린다. 단위 시험은 5분, 화면 시험은 11분쯤 걸렸다(2026-10 기준. 2026-12-14 단위 시험은 3,538건, CRV1214A02).

`TaptionPlanPlaybackHUDUITests.testPlayTogglesInOneSlotAndMapMoveCancelsIt`(상단 진행 바는 지웠고, 재생·멈춤 단추를 잽니다)은 하루를 24초에 재생하는 화면을 그대로 재는 시험이라 **시각에 따라 실패했다**. 2026-10-28에 이 시험 하나 때문에 두 번 실패했는데, 변경 전 커밋(`9215234`)에서도 같은 시험이 다른 줄(535행 「다시 재생되지 않는다」)에서 실패해 코드 회귀가 아님을 먼저 확인했다. 원인은 재생 구간이 `[선택 시각, 지금]`이라 오전에는 3초 남짓인데, 시험이 그 사이에 접근성 스냅숏을 여러 번 뜨는 것이다. 그래서 시험은 `-slowDayPlayback` 인자로 재생 배속만 10분의 1로 늦춘다(`MapHomeDayPlaybackTestHooks.rateScale`, `Packages/TaptionMapHomeKit`). 인자가 없으면 배속은 그대로이고, `TimeScaleTests`가 그 기본값(120분/초)을 잠근다. 화면 시험에 시간이 걸리는 동작(스크린샷·단추 세기)을 넣을 때는 같은 방식으로 시간을 벌어야 한다.

`xcodebuild test`가 `** TEST FAILED **`로 끝나는데 `Failing tests:` 목록이 비어 있으면 시험 실패가 아니다. 2026-10-28 릴리스에서 이 모양으로 두 번 막혔고, 로그 끝에 `App installation failed … No space left on device`가 있었다. 범인은 `~/Library/Developer/XCTestDevices`로, xcodebuild가 병렬 워커마다 시뮬레이터를 통째로 복제해 두고 **지우지 않는다**. 그때 97개 복제본이 134GB까지 쌓여 있었다. 그래서 `release.sh`의 시험 단계는 `-parallel-testing-enabled NO`로 복제를 1개로 묶고, 실패 로그에 `No space left on device`가 보이면 「시험 실패 아님」으로 갈라서 알린다. 디스크가 의심되면 `du -sh ~/Library/Developer/XCTestDevices`로 재고, 필요할 때만 `rm -rf ~/Library/Developer/XCTestDevices/*`로 비운다(지워도 다음 시험에서 다시 만든다).

## 11 Pro의 별도 시험 앱과 입력 경로

- **자료 보존**. TestFlight 430과 Plan Check는 별도 컨테이너를 쓴다. 같은 버전 표기만 보고 설치 대상을 고르지 않는다. 시험판의 데이터 보호 시트는 `SecurityPreviewHost`에서 로컬 스냅샷을 읽는다. 자료가 준비되기 전에 복원을 재시도하지 않는다. 이미 복원한 달은 [실장부 질문표](docs/CHAT_QUESTION_AUDIT.md)부터 확인한다.
- **음성 입력**. 미러링을 끄고 기본 음성 메모의 파형과 재생을 먼저 확인한다. 무음이면 Bluetooth 연결, 재생 출력과 내장 입력을 분리하고 전면·후면 카메라 동영상 소리도 비교한다. 기본 녹음까지 무음이면 앱의 질문 해석 문제로 단정하지 않는다. 채팅이 이미 듣는 중일 때 짧게 누르면 녹음이 끝난다.
- **실패 지점**. `MapHomeDictation`에서 권한과 입력 음소거 → 녹음 시작 → 첫 버퍼 → 신호 감지 → 전사 → 답변을 구분한다. Debug의 `voice_first_buffer`는 오디오 버퍼 도착, `voice_signal_detected`는 레벨 기준 초과만 뜻한다. 둘 다 올바른 발화나 전사 성공을 보장하지 않는다. 빈 결과·오류·중단 뒤 듣기 상태가 풀리고 빈 메시지가 전송되지 않아야 한다.
- **경로**. `-checkPlanReadiness`와 `-checkRestoredDay`는 Plan Check의 Debug 실행 경로다. `-routeDay`는 시간대가 포함된 ISO 8601 시각을 받는다. 같은 날의 원본과 사본에서 자료 개수, 표본, 연속 구간, 그려진 선과 카메라 범위를 따로 확인한다. 단절 지점을 임의로 잇거나 화면에 표시된 위치·음성·개인 장부를 검증 문서에 넣지 않는다.

## 자주 걸리는 함정

- `@MainActor` 작업 안에서 만든 클로저를 WatchConnectivity처럼 백그라운드 대기열에서 부르는 API에 넘기면 실행 중에 죽습니다(SIGTRAP). `@Sendable`로 표시합니다(CRS1125A01).
- `NSAppleMusicUsageDescription` 없이 음악 보관함 API(`MPMusicPlayerController` 등)를 부르면 앱이 종료됩니다. 시험이 이를 막습니다(`RuntimeEfficiencyTests`).

- 동결 파일(`docs/architecture-baseline.json`)이 커지면 CI 구조 점검이 실패합니다. 기능은 새 파일에 넣고 커밋 전에 `python3 scripts/architecture-metrics.py --check docs/architecture-baseline.json`을 돌립니다.
- `release.sh`는 빌드 번호를 스스로 올리고(손으로 먼저 올리면 한 번 더 올라 번호를 건너뜀, TFB1205A01), 커밋은 직접 해야 하며, 깨끗한 작업 트리를 요구합니다. 업로드 중에는 소스를 고치지 않습니다. 자세한 것은 `docs/TESTFLIGHT.md`.
- `-debugViewportWidth` 값이 시뮬레이터 설정에 남을 수 있습니다. 넓은 화면 UI 시험은 매번 값을 줍니다.
- 튜토리얼 UI 시험은 시험마다 새 시뮬레이터가 필요합니다. 같은 시뮬레이터에서 이어 돌리면 실패합니다.
- watchOS 시뮬레이터 런타임(27.2)과 시뮬레이터 BOKKI-WATCH(Apple Watch Series 11 46mm)가 있습니다(2026-12-14 확인, WUI1112A01 「받음」). Watch 화면을 시뮬레이터로 볼 수 있고, 실제 Watch 확인은 따로 적습니다.
- 지도의 지하철 선은 `SubwayTrackCatalog.following`으로 역 사이를 선로 모양으로 잇습니다. 시험 기대값을 역 좌표 수로 두면 틀립니다.
- 시뮬레이터 BOKKI-Preview(듀오)는 화면이 둘이라 `simctl io <id> screenshot --display=1`(바깥 화면)로 찍습니다. 안쪽 화면(display 3)은 접힌 상태라 검습니다. 펼침은 Claude Code의 iOS 시뮬레이터 도구 `set_posture`로 바꿀 수 있다고 되어 있으나 이 저장소에서는 아직 써 보지 않았습니다(BOKKI-Preview는 iOS 27.1 iPhone Duo). 튜토리얼·권한 시트를 건너뛰려면 `simctl spawn <id> defaults write com.taption.plan taption.firstRunTutorial.outcome skipped`.
- CI는 GitHub `macos-latest`의 기본 Xcode로 빌드하고 버전을 고정하지 않습니다(CIF1111A01 때 Xcode 26.6·Swift 6.3). iOS 27 SDK 전용 형식은 `#if compiler(>=6.4)`로 감싸고, 메인 액터 대리자 준수는 `nonisolated`로 받습니다(CIF1111A01).
- 같은 폴더에서 다른 세션이 함께 일하면 `git add -A`를 쓰지 않습니다. `project.pbxproj`처럼 둘이 같이 고친 파일은 내 줄만 남긴 내용을 `git hash-object -w`로 만들어 `git update-index --cacheinfo`로 스테이징합니다.
- `cancellationCheck`에 실제 취소 검사를 넣으면 그 경로의 `preconditionFailure` 4곳이 앱 종료가 됩니다. 그때는 `throw`로 바꿉니다(REV1026A01).
- `xcodebuild test`가 시뮬레이터 복제본(「Clone 1 of …」)에서 병렬로 돌면 `UserDefaults`·요청 기록을 나눠 쓰는 시험이 드물게 실패합니다(PVR1114A13의 1차). `-parallel-testing-enabled NO`로 돌립니다.
- 저장 바이트 계약 시험의 견본은 기본값에 기대지 않습니다. 설정 기본값을 바꾸면 `Packages/TaptionPlanStore`의 `swift test`도 돌립니다(지도 기본값 변경 뒤 `TaptionDataSnapshotCompatibilityTests`가 견본 탓에 실패하던 일).
- 작업 공간 여러 곳에서 번역 파일 끝에 줄을 덧붙이면 합칠 때 12개 파일이 모두 충돌합니다. 새 줄은 관련 기존 키 바로 뒤에 넣습니다. 합친 뒤에는 겹친 키가 없는지 보고 `generate.py`를 다시 돌립니다.
- `scripts/with-device-lock.sh`는 옛 잠금(`.git` 안 `taption-device.lock`)을 씁니다. 실기기 잠금은 `AGENTS.md` 6절(`/tmp/bokki-device-<UDID>.lock`)을 따르고 이 스크립트는 쓰지 않습니다.
- `build/` 아래의 `*-archive-dd`·`DerivedData-*`·`dd`는 다시 만들 수 있는 캐시입니다. 디스크가 차면 서명 단계가 「internal error」로 실패하므로 그것들만 지웁니다(로그·`.xcresult`·아카이브는 남김).

## 문서

- `AGENTS.md`: 작업 규칙. `docs/NEXT_PLAN.md`: 세션 인수인계 점검표. `README.md`: 개요. `test.md`: 남은 작업(영역별 색인·요청 상세)·실기기 확인 목록·검증 기록, 2026-11-20 이전에 닫힌 요청의 기록은 `test_ARCHIVE.md`. `docs/NEXT_PLAN.md`: 지금 상태와 다음 순서.
- `docs/TESTFLIGHT.md`(배포), `docs/TRAVEL_PLAN.md`·`docs/TRAVEL_PLAN.md`(여행 모드·코스 먼저), `docs/DESIGN_NOTES.md`(디자인 결정·화면별 남은 것·넓은 화면), `docs/ARCHITECTURE.md`(구조 성능), `docs/ARCHITECTURE.md`(저장소 파이프라인), `docs/ARCHITECTURE.md`(구조 로드맵·ADR), `docs/HOME_EVOLUTION_LIST.md`(집 성장 366일 목록, 생성물).
- 디자인 원문은 루트 `DESIGN.md`(Oura 분석, MIT), 우리 앱에 적용한 결정은 `docs/DESIGN_NOTES.md`.
- `scripts/l10n/README.md`: 12개 언어 팩 절차.

## 공통 규칙 (SRL1116A01)

운영자가 서명한 규칙 묶음을 앱이 서버에서 받아 쓴다(서버 `server/trip-relay/src/shared.js`, 앱 `TaptionPlan/Core/SharedRuleStore.swift`·`UI/SharedRulesView.swift`, 개인 정보 거르기 `Packages/TaptionAssistant/Sources/TaptionRules/SharedRuleFilter.swift`). 판단 순서는 내가 정한 규칙 → 내 AI 규칙 → 공통 규칙 → 코드 표. 서버와 앱의 거르기 표는 `server/trip-relay/test/fixtures/shared-rules.json` 하나로 맞춘다(바꿀 때 양쪽 시험을 같이 돌린다). 앱의 서명 확인용 공개 키는 `AppSecrets.local.xcconfig`의 `SHARED_RULES_PUBLIC_KEY`이며 비어 있으면 공통 규칙을 쓰지 않는다. 검토·배포는 `scripts/shared-rules/admin.mjs`. 자세한 것은 `docs/AI_SERVER_PLAN.md`.

### 시뮬레이터 AVC 지연 원인 분리

같은 빌드에서 빠른 AVC 한 건을 비교할 때만 사용한다. 원본과 같은 폴더에서 새 이름을 지정한다. 복사본에서 앱 시험의 libRPAC 주입만 빼며 원본 및 일반 CI 설정을 유지한다.

```bash
python3 scripts/avc-simulator-run.py "$source" "$copy"
```

두 파일을 각각 같은 시뮬레이터의 `test-without-building -xctestrun`에 지정한다. 실행 순서를 뒤집어 재측정하고, 지연이 재현되지 않으면 진단 도구를 원인으로 단정하지 않는다.
