import BackgroundTasks
import CoreLocation
import Foundation
import MapKit
import OSLog
import SwiftUI
import TaptionPlanCore
import UIKit
import UserNotifications
import WidgetKit

private final class TaptionBackgroundTaskBox: @unchecked Sendable {
    private let task: BGTask
    private let lock = NSLock()
    private var isCompleted = false

    init(_ task: BGTask) {
        self.task = task
    }

    func complete(success: Bool) {
        lock.lock()
        guard !isCompleted else {
            lock.unlock()
            return
        }
        isCompleted = true
        lock.unlock()
        task.setTaskCompleted(success: success)
    }
}

@main
struct TaptionPlanApp: App {
    #if DEBUG
    // 앱 프로세스에 시험 번들을 주입하는 단위 시험에만 적용한다. UI 시험의 앱은 정상 실행한다.
    static let isSeasonLocalPreview = ProcessInfo.processInfo.arguments.contains("-seasonLocalPreview")
    static let isTravelBoardPreview = ProcessInfo.processInfo.arguments.contains("-travelBoardPreview")
        || ProcessInfo.processInfo.arguments.contains("-travelLongTitlePreview")
        || ProcessInfo.processInfo.arguments.contains("-travelCoursePreview")
    static let isTravelCoursePreview = ProcessInfo.processInfo.arguments.contains("-travelCoursePreview")
    static let isolatesPreview = isSeasonLocalPreview || isTravelBoardPreview

    static let hostsUnitTests: Bool = {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["XCTestBundlePath"], path.hasSuffix("TaptionPlanTests.xctest") { return true }
        return environment["XCTestConfigurationFilePath"] != nil && NSClassFromString("XCTestCase") != nil
    }()
    #endif

    @UIApplicationDelegateAdaptor(TaptionPlanAppDelegate.self)
    private var appDelegate

    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if Self.hostsUnitTests || Self.isolatesPreview { return }
        #endif
        #if DEBUG || BENCH
        MapHomePerfBench.stage("app_init")
        #endif
        // 설정 파일에 저장된 값을 화면이 읽기 전에 되돌린다(앱을 업데이트해도 설정이 유지된다).
        AppSettingsFile.restore()
        TaptionPlanSharedContainer.configure(
            provider: FixedTaptionPlanAppGroupProvider(
                identifier: TaptionPlanSharedContainer.defaultAppGroupIdentifier
            )
        )
        // 벡터 지도 오프라인 저장본을 MapLibre 요청보다 먼저 읽게 한다(MAP1108A02).
        OfflineVectorMap.install()
        #if DEBUG || BENCH
        BenchSeed.runIfRequested()
        #endif
        #if DEBUG || BENCH
        MapHomePerfBench.stage("app_init_end")
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if Self.hostsUnitTests {
                Color.clear
            } else if Bundle.main.bundleIdentifier == "com.taption.plan.querycheck",
                      ProcessInfo.processInfo.arguments.contains("-checkPlanReadiness") {
                PlanReadinessView()
            } else if Bundle.main.bundleIdentifier == "com.taption.plan.querycheck",
                      ProcessInfo.processInfo.arguments.contains("-checkRestoredDay") {
                TaptionFontRoot { RestoredDayCheck() }
                    .preferredColorScheme(TaptionUITheme.current.colorScheme)
            } else if Self.isSeasonLocalPreview {
                #if targetEnvironment(simulator)
                SeasonPackLocalPreview()
                #else
                AppShellView()
                #endif
            } else if Self.isTravelBoardPreview {
                #if targetEnvironment(simulator)
                TaptionFontRoot { TravelBoardPreview() }
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-ledgerRetryPreview") {
                #if targetEnvironment(simulator)
                LedgerRetryPreview()
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-bubbleRestartPreview") {
                #if targetEnvironment(simulator)
                BubbleRestartPreview()
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-tripPackPreview") {
                #if targetEnvironment(simulator)
                TaptionFontRoot { TripPackPreview() }
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-tripReviewRestartPreview") {
                #if targetEnvironment(simulator)
                TaptionFontRoot { TripReviewRestartPreview() }
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-visitChatPreview") {
                #if targetEnvironment(simulator)
                TaptionFontRoot { VisitChatPreview() }
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-demoDay") {
                #if targetEnvironment(simulator)
                if let day = SimulatorDay.active { TaptionFontRoot { SimulatorDayHost(day) } }
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-nlePreview") {
                NLEClipEditorPreviewHost()
            } else if ProcessInfo.processInfo.arguments.contains("-pinPreview") {
                MapHomePinPreviewHost()
            } else if ProcessInfo.processInfo.arguments.contains("-photoBrowserPreview") {
                MapHomePhotoBrowserPreviewHost()
            } else if ProcessInfo.processInfo.arguments.contains("-photoStripPreview") {
                MapHomePhotoStripPreviewHost()
            } else if ProcessInfo.processInfo.arguments.contains("-passportPreview") {
                if ProcessInfo.processInfo.arguments.contains("-passportBook") {
                    MapHomePassportTapPreviewHost()
                } else {
                    MapHomePassportPreviewHost()
                }
            } else if ProcessInfo.processInfo.arguments.contains("-stampPreview") {
                MapHomeStampPreviewHost()
            } else if ProcessInfo.processInfo.arguments.contains("-proPreview") {
                // Pro 안내·구매 모양 확인용(DRL1213A01, Debug 전용). 구매 단추는 누르지 않는다.
                TaptionFontRoot { TaptionProAccessPreviewHost() }
            } else if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-paymentAlertPreview") {
                let arguments = ProcessInfo.processInfo.arguments
                TaptionFontRoot { PaymentAlertPreviewHost(showsInbox: arguments.dropFirst(index + 1).first == "inbox") }
            } else if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-mockupBoard") {
                // 여행 화면 시안판(MCK1129A01, Debug 전용). 다음 인자: pins·overlap·ride·ink.
                let arguments = ProcessInfo.processInfo.arguments
                TaptionFontRoot { TravelMockupBoard(argument: arguments.indices.contains(index + 1) ? arguments[index + 1] : nil) }
            } else if ProcessInfo.processInfo.arguments.contains("-transportPreview") {
                // 이동편 찾기 모양 확인용(MCK1129A02, Debug 전용). 견본 여행 하나, 실제 기록은 쓰지 않는다(줄을 누르지 않는다).
                TaptionFontRoot {
                    TransportSearchSheet(model: AppModel(), language: .korean, trip: TravelTrip(id: "preview", title: "부산", startDay: "2026-12-05", endDay: "2026-12-06"))
                }
            } else if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-flightDraftPreview") {
                // 편명 없는 항공권 결제 확인 창(FLT1129A01, Debug 전용). 다음 인자 `picker`면 채워진 항공편 찾기. 실제 기록은 쓰지 않는다.
                let arguments = ProcessInfo.processInfo.arguments
                TaptionFontRoot { FlightDraftPreviewHost(showsPicker: arguments.dropFirst(index + 1).first == "picker") }
            } else if ProcessInfo.processInfo.arguments.contains("-inkPreview") {
                MapHomeInkPreviewHost()
            } else if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-tutorialPreview") {
                // 튜토리얼 모양 확인용(FRD1111A01, Debug 전용). 다음 인자가 단계 이름(없으면 첫 화면).
                let arguments = ProcessInfo.processInfo.arguments
                let step = arguments.indices.contains(index + 1) ? FirstRunTutorialStep(rawValue: arguments[index + 1]) : nil
                TaptionFontRoot { FirstRunTutorialView(model: AppModel(), mode: .replay, startStep: step ?? .welcome) {} }
            } else if ProcessInfo.processInfo.arguments.contains("-planRealityPreview") {
                TaptionFontRoot { PlanRealityPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-planSwipePreview") {
                TaptionFontRoot { MapHomePlanSwipePreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-arrivalStackPreview") {
                TaptionFontRoot { ArrivalStackPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-ledgerPreview") {
                // 가계부 화면 모양 확인용(DSN1201A01, Debug 전용). 이 시뮬레이터의 시험용 장부를 그대로 보여 준다.
                TaptionFontRoot { LedgerSheet(language: .korean) }
                    .preferredColorScheme(TaptionUITheme.current.colorScheme)
            } else if ProcessInfo.processInfo.arguments.contains("-planTablePreview") {
                // 여행 계획표 모양 확인용(DSN1201A03, Debug 전용). 지어낸 하루를 보인다.
                TaptionFontRoot { TravelPlanTablePreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-todayCardPreview") {
                // 여행 오늘 카드·돈 줄 모양 확인용(DSN1201A06, Debug 전용). 지어낸 하루를 보인다.
                TaptionFontRoot { TravelTodayCardPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-ledgerTransitCardPreview") {
                #if targetEnvironment(simulator)
                TaptionFontRoot { LedgerTransitCardPreviewHost() }
                #else
                AppShellView()
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-ledgerTripPreview") {
                // 여행 장부 모양 확인용(DSN1201A07, Debug 전용). 이 시뮬레이터 시험용 장부의 첫 여행.
                TaptionFontRoot { LedgerTripPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-entryFormPreview") {
                // 지출 입력 창 모양 확인용(DSN1201A08, Debug 전용). 견본 지출 하나, 저장 단추를 누르지 않으면 기록되지 않는다.
                TaptionFontRoot {
                    LedgerEntryForm(language: .korean, entry: LedgerEntry(occurredAt: .now, amount: 12.5, currency: "USD", category: .cafe, title: "커피", place: "공항"))
                }
            } else if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-settlePreview") {
                // 정산하기·예산 창 모양 확인용(DSN1201A09, Debug 전용). 다음 인자 `budget`이면 예산 창. 견본 지출, 저장하지 않는다.
                let arguments = ProcessInfo.processInfo.arguments
                TaptionFontRoot {
                    if arguments.dropFirst(index + 1).first == "budget" {
                        LedgerBudgetForm(language: .korean, period: "2026-12")
                    } else {
                        LedgerSettleView(language: .korean, entries: [
                            LedgerEntry(occurredAt: .now, amount: 48_000, amountKRW: 48_000, category: .food, title: "저녁"),
                            LedgerEntry(occurredAt: .now, amount: 36_000, amountKRW: 36_000, category: .transport, title: "택시", payer: "민수"),
                            LedgerEntry(occurredAt: .now, amount: 12_500, amountKRW: 12_500, category: .cafe, title: "커피", payer: "지영")
                        ], names: "민수, 지영")
                    }
                }
            } else if ProcessInfo.processInfo.arguments.contains("-tripFormPreview") {
                // 여행 장부 고치기 창 모양 확인용(DSN1201A10, Debug 전용). 견본 여행, 저장·지우기를 누르지 않으면 바뀌지 않는다.
                TaptionFontRoot {
                    LedgerTripForm(language: .korean, trip: LedgerTrip(id: "preview", name: "부산 여행", start: .now, end: .now.addingTimeInterval(2 * 86_400), budgetKRW: 300_000, members: ["민수", "지영"]), onDelete: {}) { _ in }
                }
            } else if ProcessInfo.processInfo.arguments.contains("-permissionPreview") {
                // 권한 안내 창 모양 확인용(DSN1201A11, Debug 전용). 「허용하기」를 누르지 않으면 권한을 묻지 않는다.
                TaptionFontRoot { PermissionOnboardingSheet(model: AppModel()) }
            } else if ProcessInfo.processInfo.arguments.contains("-placeRequestPreview") {
                // 장소 등록 요청 창 모양 확인용(DSN1202A01, Debug 전용). 현재 위치를 넘기지 않고, 보내기를 누르지 않으면 메일이 열리지 않는다.
                TaptionFontRoot { MapHomePlaceRequestSheet(language: .korean, currentCoordinate: nil) }
            } else if ProcessInfo.processInfo.arguments.contains("-transitPreview") {
                // 대중교통 위치 시트 모양 확인용(DSN1202A02, Debug 전용). 지도는 서울시청 근처, 저장된 위치는 이 시뮬레이터 시험용 자료.
                TaptionFontRoot {
                    MapHomeTransitLocationsSheet(model: AppModel(), language: .korean,
                                                 initialCenter: CLLocationCoordinate2D(latitude: 37.5665, longitude: 126.9780),
                                                 initialSpan: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02))
                }
            } else if ProcessInfo.processInfo.arguments.contains("-markerInfoPreview") {
                // 지도 핀 정보 창 모양 확인용(DSN1202A03, Debug 전용). 이 시뮬레이터의 첫 등록지점을 보여 준다(저장 단추는 누르지 않음).
                TaptionFontRoot { MapHomeMarkerInfoPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-daySummaryPreview") {
                // 하루 요약 시트 모양 확인용(DSN1202A04, Debug 전용). 예시 값만 넣는다.
                TaptionFontRoot { MapHomeDaySummaryPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-dailyCardPreview") {
                // 하루 카드 시트 모양 확인용(DSN1202A05, Debug 전용). 예시 값만 넣는다.
                TaptionFontRoot { MapHomeDailyCardPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-growthPreview") {
                // 고양이 성장 창 모양 확인용(DSN1202A09, Debug 전용). 빈 성장 기록(처음 상태)으로 연다.
                TaptionFontRoot { MapHomeGrowthSheet(growthData: .constant(Data()), language: .korean) }
            } else if ProcessInfo.processInfo.arguments.contains("-locationSheetPreview") {
                // 내 위치 시트 모양 확인용(DSN1202A10, Debug 전용). 이름 칸을 펼쳐 둔다(저장·삭제는 누르지 않음).
                TaptionFontRoot { MapHomeUserLocationPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-stickerEditorPreview") {
                // 메모·스티커 편집 창 모양 확인용(DSN1202A15, Debug 전용). 새 메모 창으로 열고 저장은 누르지 않는다.
                TaptionFontRoot { MapHomeStickerEditorSheet(model: AppModel(), target: .newMemo(UUID()), language: .korean) }
            } else if ProcessInfo.processInfo.arguments.contains("-securityPreview") {
                // 보안·백업 시트 모양 확인용(DSN1201A02, Debug 전용). 새 AppModel이라 이 시뮬레이터의 시험용 상태를 읽는다.
                TaptionFontRoot { SecurityPreviewHost() }
            } else if ProcessInfo.processInfo.arguments.contains("-planLinkPreview") {
                #if targetEnvironment(simulator)
                TaptionFontRoot { PlanLinkPreview() }
                #endif
            } else if ProcessInfo.processInfo.arguments.contains("-aiConnectPreview") {
                // AI 연결 화면 모양 확인용(AIS1111A01, Debug 전용).
                TaptionFontRoot {
                    AssistantSettingsView(model: AppModel(), language: .korean)
                        .font(.taption(size: 17))
                        // 실제 앱은 AppShellView가 테마로 밝기를 정한다. 미리보기도 같게 해 다크 모드 기기에서 흰 글자가 크림 위에 뜨지 않게(DSR1201A01).
                        .preferredColorScheme(TaptionUITheme.current.colorScheme)
                }
            } else {
                TaptionFontRoot { AppShellView() }
                    .refreshesSupportedOrientations()
            }
            #else
            // 글꼴을 고르면 모든 화면이 바로 따르게 Release에도 글꼴 뿌리를 둔다(FNT1111A01: 글꼴 선택을 더할 때 Debug에만 들어갔다).
            TaptionFontRoot { AppShellView() }
                .refreshesSupportedOrientations()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            #if DEBUG
            guard !Self.hostsUnitTests, !Self.isolatesPreview else { return }
            #endif
            // 앱이 백그라운드로 가거나 꺼질 때 현재 설정을 파일에 적는다.
            if phase == .background || phase == .inactive { AppSettingsFile.save() }
            // 하루 카드 1시간 전 창이면 연결된 AI에게 말풍선을 맡긴다(DCB1116A01).
            if phase == .active { Task { await DailyCardBubblePrompt.run() } }
            // 기기에서만 세는 API 사용 수(Algolia 검색·구글 지도 로드)를 하루 한 번 숫자만 보고한다(API1124A01).
            if phase == .active { Task { await DeviceUsageReport.reportIfDue() } }
            // 「모든 데이터 삭제」 때 서버에 닿지 못한 공유 방 지우기·나가기를 마저 한다(ASR1124A02).
            if phase == .active, TripShareErase.isPending() { Task { await TripShareErase.resume() } }
            // 서버 AI 남은 주간 한도를 전면으로 돌아올 때 한 번 읽는다(QTA1124A01 9-2, 폴링 없음).
            if phase == .active, TripRelay.host != nil, AssistantRegistration.isReady(.live) {
                Task { _ = await AssistantCommandGateway.fetchQuota(env: .live) }
            }
        }
    }
}

/// 앱의 모든 설정(화면·알림·달력·보폭·연봉 등 사용자 설정 값)을 한 파일에 보관한다.
/// 위치는 앱 Application Support 안이라 앱을 업데이트해도 지워지지 않는다. 시스템 값과 캐시는 제외한다.
@MainActor
enum AppSettingsFile {
    private static let excludedPrefixes = ["Apple", "NS", "AK", "com.apple", "WebKit"]

    static var url: URL {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("TaptionPlan/Settings", isDirectory: true)
            .appendingPathComponent("app-settings.plist")
    }

    /// 파일에 있는 값을 UserDefaults에 되돌린다. 파일이 없으면 아무것도 하지 않는다.
    /// 화면이 읽기 전에 끝나야 해서 동기로 읽되, 값이 같은 키는 쓰지 않는다(키마다 cfprefsd로 쓰기가 나갔다).
    /// 옛 XML 파일도 그대로 읽힌다.
    @discardableResult
    static func restore(from file: URL = url, to defaults: UserDefaults = .standard) -> Int {
        guard let data = try? Data(contentsOf: file),
              let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return 0 }
        lastSavedSettings = dictionary as NSDictionary
        var written = 0
        for (key, value) in dictionary where !isSame(defaults.object(forKey: key), value) {
            defaults.set(value, forKey: key)
            written += 1
        }
        return written
    }

    /// 현재 설정을 파일로 저장한다(원자적 쓰기). 내용이 같으면 쓰지 않는다. 비활성화할 때마다 불린다.
    @discardableResult
    static func save(to file: URL = url, from defaults: UserDefaults = .standard) -> Bool {
        let all = defaults.dictionaryRepresentation()
        let settings = all.filter { key, _ in
            !excludedPrefixes.contains { key.hasPrefix($0) }
        }
        guard lastSavedSettings?.isEqual(to: settings) != true
                || !FileManager.default.fileExists(atPath: file.path),
              let data = try? PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
        else { return false }
        let directory = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return false }
        lastSavedSettings = settings as NSDictionary
        return true
    }

    private static var lastSavedSettings: NSDictionary?

    private static func isSame(_ current: Any?, _ next: Any) -> Bool {
        guard let current = current as? NSObject, let next = next as? NSObject else { return false }
        return current.isEqual(next)
    }
}

enum TaptionPlanBackgroundRefresh {
    static let taskIdentifier = "com.taption.plan.widget-refresh"

    private static let logger = Logger(
        subsystem: "com.taption.plan",
        category: "BackgroundSync"
    )

    static func register() {
        let registered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            handle(task)
        }
        logger.notice(
            "Background refresh registration: \(registered, privacy: .public)"
        )
    }

    static func schedule(reason: String) {
        BGTaskScheduler.shared.cancel(
            taskRequestWithIdentifier: taskIdentifier
        )
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        // 하루 카드 1시간 전 창이 더 이르면 그때로 당긴다(DCB1116A01).
        request.earliestBeginDate = DailyCardBubblePrompt.earliestBegin(
            defaultDate: Date.now.addingTimeInterval(SensorBackgroundRefreshPolicy.savedDelay())
        )
        do {
            try BGTaskScheduler.shared.submit(request)
            logger.notice(
                "Background refresh scheduled: reason=\(reason, privacy: .public), earliest=\(request.earliestBeginDate?.timeIntervalSince1970 ?? 0, privacy: .public)"
            )
        } catch {
            logger.error(
                "Background refresh schedule failed: reason=\(reason, privacy: .public), error=\(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private static func handle(_ task: BGTask) {
        schedule(reason: "task-start")
        let taskBox = TaptionBackgroundTaskBox(task)
        let operation = Task { @MainActor in
            _ = SensorBackgroundCoordinator.shared.receiveWake(.bgAppRefresh)
            // 앱을 열지 않아도 새 공지·업데이트 안내를 알림으로 받는다(BGN1120A01). Pro 잠금과 상관없다.
            await AnnouncementService.shared.refreshAndNotify()
            guard await TaptionProAccessController.currentAccessGranted() else {
                taskBox.complete(success: true)
                logger.notice("Background refresh skipped while Pro is locked")
                return
            }
            let model = AppModel.backgroundTaskInstance()
            let success = await model.performBackgroundRefresh(
                wakeReason: .bgAppRefresh
            )
            // 앱을 열지 않아도 AI 비서 명령을 반영하고 바뀐 날을 올린다(AIR1110A02).
            await AssistantCommandRunner.runInBackground(model: model)
            await DailyCardBubblePrompt.run()
            // 시즌 팩도 미리 받아 둔다(쿨다운·ETag는 패키지가 지킨다).
            SeasonPackAdapter.sync(model: model)
            await SeasonPackAdapter.refresh()
            taskBox.complete(success: success)
            logger.notice(
                "Background refresh completed: success=\(success, privacy: .public)"
            )
        }
        task.expirationHandler = {
            operation.cancel()
            taskBox.complete(success: false)
            logger.error("Background refresh expired")
        }
    }
}

/// 예전 빌드가 예약한 "센서 기록 확인" 알림을 지운다. 센서 수신은 알리지 않는다(NTF1107A01).
enum SensorBackgroundWakeNotification {
    private static let identifier =
        "com.taption.plan.sensor-background-wake"

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}

@MainActor
final class TaptionPlanAppDelegate:
    NSObject,
    UIApplicationDelegate,
    @preconcurrency UNUserNotificationCenterDelegate
{
    private static let pendingPlanKey =
        "TaptionPlan.pendingNotificationPlanID"
    private var sensorRecoveryTask: Task<Void, Never>?

    /// 시즌 팩 파일 받기가 앱이 멈춘 사이 끝났을 때(SEA1119A01).
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        SeasonPackAdapter.handleBackgroundEvents(identifier: identifier) { completionHandler() }
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppOrientationPolicy.mask(screenSize: window?.windowScene?.screen.bounds.size ?? .zero)
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if DEBUG
        if TaptionPlanApp.hostsUnitTests || TaptionPlanApp.isolatesPreview { return true }
        #endif
        let session = TaptionPlanDiagnosticsSession.begin()
        TaptionPlanSystemDiagnostics.shared.start()
        if session.previousSessionWasUnfinished == true {
            TaptionDiagnosticsLog.record(
                "previous_session_unfinished",
                level: .notice,
                fields: TaptionPlanDiagnosticsSession.latestSummary()
            )
        }
        TaptionPlanDeviceLocalStorage.excludeFromBackup()
        Task.detached(priority: .utility) {
            try? TaptionPlanDiagnosticsICloudExporter()
                .removeLegacyPersonalHealthLogsIfNeeded()
        }
        UNUserNotificationCenter.current().delegate = self
        TaptionPlanBackgroundRefresh.register()
        let launchReason = launchOptions?[.location] == nil
            ? "launch"
            : "location-event"
        _ = SensorBackgroundCoordinator.shared.receiveWake(
            launchOptions?[.location] == nil
                ? .appLaunch
                : .locationRelaunch
        )
        TaptionPlanBackgroundRefresh.schedule(reason: launchReason)
        if launchOptions?[.location] != nil {
            sensorRecoveryTask = Task { @MainActor in
                guard await TaptionProAccessController.currentAccessGranted()
                else { return }
                let model = AppModel.backgroundTaskInstance()
                _ = await model.performBackgroundRefresh(
                    wakeReason: .locationRelaunch
                )
                // 위치 이벤트로 다시 켜졌을 때도 AI 명령을 반영하고 바뀐 날을 올린다(AIC1112A01).
                await AssistantCommandRunner.runInBackground(model: model)
            }
        }
        // 사진 보관함 감시는 첫 화면 뒤에 건다(PRF1210A03). 여기서 걸면 사진 서비스 답을 기다리느라 실행이 수십 ms 늦는다.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            ReceiptPhotoWatcher.shared.startIfNeeded()
        }
        // AI 연결이 있을 때만 푸시 토큰을 청한다(PSH1114A06).
        Task { @MainActor in await AssistantPush.syncRegistration() }
        // 지난번에 받아 둔 규칙을 바로 쓴다. 서버와 맞추는 것은 명령 확인 때 한다(AIX1114A01 P3).
        AssistantRuleStore.refreshSnapshot()
        // 공통 규칙은 하루에 한 번만 확인한다(SRL1116A01). 백그라운드 작업은 만들지 않고 앱이 켜질 때 한다.
        Task { @MainActor in await SharedRuleStore.sync() }
        // 승인된 복희 AI 가맹점 규칙도 하루에 한 번(AIG1122A01 Step 5).
        Task { @MainActor in await AIMerchantRuleStore.sync() }
        AppleHealthService.shared.startObservingChanges {
            guard await TaptionProAccessController.currentAccessGranted() else {
                return
            }
            let accepted = await SensorBackgroundCoordinator.shared.receiveWake(
                .healthKitBackgroundDelivery
            )
            guard accepted else { return }
            if await HealthBackgroundRefreshCoordinator.shared
                .dispatchIfRegistered() {
                return
            }
            let model = await MainActor.run {
                AppModel.backgroundTaskInstance()
            }
            await model.performHealthBackgroundRefresh()
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await AssistantPush.registered(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        TaptionDiagnosticsLog.record(
            "assistant_push_register_failed", level: .notice, fields: ["error": String(describing: type(of: error)), "code": String((error as NSError).code)]
        )
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await AssistantPush.receive(userInfo)
    }

    func applicationWillTerminate(_ application: UIApplication) {
        TaptionPlanDiagnosticsSession.markCleanTermination()
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        TaptionPlanDiagnosticsSession.recordPhase(.background)
        PhoneScreenActivityStore.update(
            brightness: AppWindowScreen().brightness,
            isOn: false
        )
        TaptionPlanBackgroundRefresh.schedule(reason: "application-background")
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        TaptionPlanBackgroundRefresh.schedule(reason: "application-foreground")
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        PhoneScreenActivityStore.update(
            brightness: AppWindowScreen().brightness,
            isOn: true
        )
    }

    func applicationWillResignActive(_ application: UIApplication) {
        PhoneScreenActivityStore.update(
            brightness: AppWindowScreen().brightness,
            isOn: false
        )
    }

    func applicationProtectedDataWillBecomeUnavailable(
        _ application: UIApplication
    ) {
        PhoneScreenActivityStore.update(
            brightness: AppWindowScreen().brightness,
            isOn: false
        )
    }

    func applicationProtectedDataDidBecomeAvailable(
        _ application: UIApplication
    ) {
        if let model = AppModel.applicationInstance {
            Task { @MainActor in await model.retryDeferredHealthRefreshIfNeeded() }
        }
        guard application.applicationState == .active else { return }
        PhoneScreenActivityStore.update(
            brightness: AppWindowScreen().brightness,
            isOn: true
        )
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // 앱이 앞에 있으면 푸시의 일반 문구는 띄우지 않는다. 받은 내용은 앱이 직접 보인다(PSH1114A06).
        if notification.request.trigger is UNPushNotificationTrigger, AssistantPush.kind(from: notification.request.content.userInfo) != nil { return [] }
        // 앱이 앞에 열려 있을 때 온 도착 위치 알림은 배너 대신 카드로 보인다(ARN1114A17).
        if notification.request.trigger is UNLocationNotificationTrigger,
           let raw = notification.request.content.userInfo[ArrivalCardManager.userInfoStopID] as? String,
           let stopID = UUID(uuidString: raw), await ArrivalCardManager.shared.showInForeground(stopID: stopID) { return [] }
        MapHomeAlarmDiagnostics.log(MapHomeAlarmDiagnostics.presented(
            kind: notification.request.content.userInfo[MapHomeAlarmCenter.userInfoKind] as? String
        ))
        return [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        if let raw = response.notification.request.content.userInfo[ArrivalCardManager.userInfoStopID] as? String,
           let stopID = UUID(uuidString: raw) {
            await ArrivalCardManager.shared.open(stopID: stopID)
            return
        }
        // 공지 알림을 누르면 받아 둔 공지 시트를 연다(BGN1120A01).
        if response.notification.request.content.userInfo[AnnouncementService.userInfoID] is String {
            await AnnouncementService.shared.refresh()
            AnnouncementService.shared.requestSheet()
            return
        }
        if let kind = response.notification.request.content.userInfo[MapHomeAlarmCenter.userInfoKind] as? String {
            MapHomeAlarmDiagnostics.log(MapHomeAlarmDiagnostics.tapped(
                kind: kind,
                actionIdentifier: response.actionIdentifier,
                deliveredAt: response.notification.date,
                now: .now
            ))
            let at = response.notification.request.content.userInfo[MapHomeAlarmCenter.userInfoAt] as? Double ?? Date.now.timeIntervalSince1970
            NotificationCenter.default.post(
                name: .taptionPlanAlarmTapped,
                object: nil,
                userInfo: ["kind": kind, "at": at]
            )
            return
        }
        guard let rawID = response.notification.request.content
            .userInfo["planID"] as? String,
              let planID = UUID(uuidString: rawID) else {
            return
        }
        UserDefaults.standard.set(
            rawID,
            forKey: Self.pendingPlanKey
        )
        NotificationCenter.default.post(
            name: .taptionPlanOpenNotificationPlan,
            object: planID
        )
    }

    static func takePendingPlanID() -> UUID? {
        guard let rawID = UserDefaults.standard.string(
            forKey: pendingPlanKey
        ) else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: pendingPlanKey)
        return UUID(uuidString: rawID)
    }
}

extension Notification.Name {
    static let taptionPlanOpenNotificationPlan = Notification.Name(
        "TaptionPlanOpenNotificationPlan"
    )
    static let taptionPlanAlarmTapped = Notification.Name("TaptionPlanAlarmTapped")
}

#if DEBUG || BENCH
/// 측정용: `-seedRawExport=<경로>`로 켜면 어제·오늘 원본 센서 기록(`Taption-Raw-2Days-*.json`)을 이 기기 저장소에 넣는다.
/// 넣은 뒤 앱을 다시 켜면 평소 경로로 분류·경로·재생이 돌아, 다른 기기에서 같은 데이터로 성능과 판정을 잴 수 있다.
/// `OTHER_SWIFT_FLAGS=-D BENCH`로 만든 측정 빌드와 Debug에만 들어가고 배포 빌드에는 없다(ARC1030A04).
enum BenchSeed {
    static func runIfRequested() {
        guard let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-seedRawExport=") }) else { return }
        let path = String(argument.dropFirst("-seedRawExport=".count))
        Task.detached(priority: .utility) {
            do {
                let url = path.hasPrefix("/")
                    ? URL(fileURLWithPath: path)
                    : FileManager.default.temporaryDirectory.appendingPathComponent(path)
                let days = try JSONDecoder().decode([TodaySensorRawExport].self, from: Data(contentsOf: url))
                let readings = days.flatMap(\.readings)
                try await SensorReadingArchive.applicationSupport().append(readings)
                TaptionDiagnosticsLog.record("bench_seed_done", metrics: ["readings": Double(readings.count)])
            } catch {
                TaptionDiagnosticsLog.record("bench_seed_failed", fields: ["error": String(describing: error)])
            }
        }
    }
}
#endif

#if DEBUG
/// 편명 없는 항공권 결제(확신도 ②) 모양 확인용(FLT1129A01).
private struct FlightDraftPreviewHost: View {
    let showsPicker: Bool
    @State private var model = AppModel()

    private static let draft = FlightFareDraft(expenseID: "preview", amount: 89_000, currency: "KRW", exactAmount: nil,
                                               airline: "7C", origin: "GMP", destination: "CJU", day: "2026-12-20")

    var body: some View {
        if showsPicker {
            FlightPickerSheet(
                model: model, language: .korean, trip: TravelTrip(id: "preview", title: "제주 당일", startDay: "2026-12-20", endDay: "2026-12-20"),
                preset: .init(from: "GMP", to: "CJU", day: "2026-12-20", flightQuery: "7C")
            )
        } else {
            VStack { FlightAlertNotice(model: model, language: .korean); Spacer() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.tpBackground)
                .task {
                    try? await Task.sleep(for: .seconds(1))
                    FlightAlertCenter.shared.offer(Self.draft)
                }
        }
    }
}
#endif

#if DEBUG && targetEnvironment(simulator)
import TaptionPlanStore

private struct LedgerRetryPreview: View {
    @State private var status = "준비 중"

    var body: some View {
        Text(status).task {
            let process = ProcessInfo.processInfo
            guard let raw = process.environment["LEDGER_RUN_ID"], let id = UUID(uuidString: raw),
                  let defaults = UserDefaults(suiteName: "ledger.retry." + id.uuidString) else { return }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
            let retry = folder.appendingPathComponent("pending", isDirectory: true)
            do {
                if process.arguments.contains("-stageLedgerFailure") {
                    let book = LedgerBook(retryDirectory: retry, store: { nil }, defaults: defaults)
                    await book.save(LedgerEntry(id: id, occurredAt: .now, amount: 1200, amountKRW: 1200, title: "시험"))
                    guard book.unsavedCount == 1 else { return }
                    status = "복구 대기"
                } else {
                    let store = try TaptionStoreV2(url: folder.appendingPathComponent("fixture.sqlite"))
                    let book = LedgerBook(retryDirectory: retry, store: { store }, defaults: defaults)
                    await book.load()
                    guard book.unsavedCount == 0, book.entries.map(\.id) == [id], book.entries.first?.amount == 1200 else { return }
                    let pending = try Data(contentsOf: retry.appendingPathComponent("v1-initial.json"))
                    guard pending == Data("[]".utf8) else { return }
                    status = "한 건 복구 확인"
                }
            } catch { status = "복구 실패" }
        }
    }
}
#endif

#if DEBUG
import AVFoundation
import Speech

private func requestedRouteDay(_ arguments: [String]) -> Date? {
    guard let index = arguments.firstIndex(of: "-routeDay"), arguments.indices.contains(index + 1) else { return nil }
    return try? Date.ISO8601FormatStyle().parse(arguments[index + 1])
}

private struct RestoredDayCheck: View {
    @State private var access = TaptionProAccessController(readsTrialRecordNow: false)
    @State private var model = AppModel()
    @State private var ready = false
    private let args = ProcessInfo.processInfo.arguments
    var body: some View {
        Group {
            if ready && !model.isAppLocked {
                if args.contains("-checkVoice") {
                    MapHomeAIMiniChat(model: model, language: .korean, onWriteMemo: {})
                } else {
                    MapHomeView(model: model, proAccess: access)
                }
            } else {
                ProgressView().task {
                    await model.bootstrapLocalSnapshot()
                    guard model.hasLoadedFullSnapshot, !model.isAppLocked else { return }
                    if let day = requestedRouteDay(args) {
                        model.selectedDate = day
                    }
                    await RestoredDayRouteDiagnostics.writeIfRequested(for: model.selectedDate)
                    ready = true
                }
            }
        }
    }
}

private struct SecurityPreviewHost: View {
    @State private var model = AppModel()

    @State private var presented = true
    @State private var height: PresentationDetent = .large

    var body: some View {
        Button("데이터 보호 열기") { presented = true }
            .accessibilityIdentifier("security.open")
            .sheet(isPresented: $presented) {
                MapHomeSecuritySheet(isPresented: $presented, model: model, language: .korean)
                    .presentationDetents([.medium, .large], selection: $height)
                    .presentationDragIndicator(.visible)
            }
            .task { await model.bootstrapLocalSnapshot() }
    }
}

private struct PlanReadinessView: View {
    @State private var status = "검증 준비 중"
    var body: some View {
        Text(status).padding().task {
            let mic = AVAudioApplication.shared.recordPermission
            let speech = SFSpeechRecognizer.authorizationStatus()
            let book = LedgerBook.shared
            await book.load()
            let args = ProcessInfo.processInfo.arguments
            let ready = book.isLoaded && book.unreadable[LedgerBook.entryKind] == nil
            let files = try? await TaptionLocalFolderBackupDestination(directory: .documentsDirectory).list()
            let keys = await TripRelay.scopedKeys()
            let active = keys.map { MapHomeAIMiniChat.connections(from: $0, now: .now, name: { _ in nil }).count }
            var result = [
                "ledgerReadable": ready,
                "hasExpenses": ready && book.entries.contains { $0.kind == .expense && $0.canceledAt == nil && $0.transfer == nil },
                "backupsReadable": files != nil,
                "hasBackup": files?.isEmpty == false,
                "micGranted": mic == .granted, "micNotAsked": mic == .undetermined,
                "speechGranted": speech == .authorized, "speechNotAsked": speech == .notDetermined,
                "aiRegistered": AssistantRegistration.Environment.live.secrets.read(.master) != nil,
                "aiListReceived": active != nil, "aiWritable": (active ?? 0) > 0
            ]
            if let date = requestedRouteDay(args),
               let range = Calendar.current.dateInterval(of: .day, for: date) {
                do {
                    let store = try TaptionStoreV2.applicationSupport()
                    let readings = try await store.readings(from: range.start, to: range.end)
                    let points = readings.filter { $0.locationFixQuality != .approximate }.compactMap(\.point)
                    result["dayReadable"] = true
                    result["hasReadings"] = !readings.isEmpty
                    result["hasLocation"] = readings.contains { $0.point != nil }
                    result["hasDistinctFixes"] = points.first.map { first in
                        points.contains { $0.latitude != first.latitude || $0.longitude != first.longitude }
                    } ?? false
                } catch {
                    result["dayReadable"] = false
                }
            }
            do {
                let url = URL.cachesDirectory.appendingPathComponent("PlanReadiness-" + UUID().uuidString + ".json")
                try JSONEncoder().encode(result).write(to: url, options: .atomic)
                status = "검증 준비 상태 확인 완료"
            } catch { status = "검증 상태 저장 실패" }
        }
    }
}

enum RestoredDayRouteDiagnostics {
    struct Report: Codable, Equatable, Sendable {
        let rawCount, withPointCount, approximateCount, preciseCandidateCount, changedAdjacentPairCount: Int
        let segmentCount, filteredSegmentCount, displayCount, normalizedCount, continuityRejectedPairCount: Int
        let changedPairGapSecondsSorted, segmentPointCounts, filteredSegmentPointCounts: [Int]
        let accuracyBuckets, changedPairTimeGapBuckets, changedPairSpeedBuckets, decisionCounts, continuityRejectionReasons: [String: Int]
    }

    static func writeIfRequested(for day: Date) async {
        guard let range = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: day) else { return }
        do {
            let readings = try await TaptionStoreV2.applicationSupport().readings(from: range.start, to: range.end)
            let url = URL.cachesDirectory.appendingPathComponent("RouteDiag-" + UUID().uuidString + ".json")
            try JSONEncoder().encode(try analyze(readings: readings, day: day)).write(to: url, options: .atomic)
        } catch {
            TaptionDiagnosticsLog.record("route_diag_write_failed")
        }
    }

    static func analyze(readings: [SensorReading], day: Date, calendar: Calendar = .autoupdatingCurrent) throws -> Report {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let ordered = readings.filter { RouteTimelineTimestamp.isValid($0.timestamp) && $0.timestamp >= dayStart && $0.timestamp < dayEnd }
            .sorted { $0.timestamp != $1.timestamp ? $0.timestamp < $1.timestamp : $0.id.uuidString < $1.id.uuidString }
        var accBuckets = ["le20": 0, "le50": 0, "le100": 0, "le500": 0, "gt500": 0, "invalid": 0]
        var preciseCount = 0
        var withPoint: [SensorReading] = []
        for r in ordered {
            guard let p = r.point else { accBuckets["invalid", default: 0] += 1; continue }
            withPoint.append(r)
            let a = p.horizontalAccuracy
            let accKey = (!a.isFinite || a < 0) ? "invalid" : a <= 20 ? "le20" : a <= 50 ? "le50" : a <= 100 ? "le100" : a <= 500 ? "le500" : "gt500"
            accBuckets[accKey, default: 0] += 1
            if isPreciseCandidate(r) { preciseCount += 1 }
        }
        var gapBuckets = ["le10s": 0, "le60s": 0, "le300s": 0, "le900s": 0, "le3600s": 0, "gt3600s": 0]
        var speedBuckets = ["le1": 0, "le5": 0, "le15": 0, "le40": 0, "gt40": 0]
        var gaps: [Int] = []
        for (lhs, rhs) in zip(withPoint, withPoint.dropFirst()) {
            guard let pa = lhs.point, let pb = rhs.point, pa.latitude != pb.latitude || pa.longitude != pb.longitude else { continue }
            let gap = rhs.timestamp.timeIntervalSince(lhs.timestamp)
            gaps.append(Int(gap.rounded()))
            gapBuckets[gap <= 10 ? "le10s" : gap <= 60 ? "le60s" : gap <= 300 ? "le300s" : gap <= 900 ? "le900s" : gap <= 3600 ? "le3600s" : "gt3600s", default: 0] += 1
            let mps = gap > 0 ? distanceMeters(pa, pb) / gap : .infinity
            speedBuckets[!mps.isFinite || mps > 40 ? "gt40" : mps <= 1 ? "le1" : mps <= 5 ? "le5" : mps <= 15 ? "le15" : "le40", default: 0] += 1
        }
        let filtered = try TaptionRouteEngineAdapter.prepareFilteredReadings(from: ordered, cancellationCheck: {})
        let prepared = try MapHomeRouteReadingsPreparation.prepare(routeReadings: ordered, liveReadings: [], latestReading: nil, dayStart: dayStart, dayEnd: dayEnd, cancellationCheck: {})
        let projection = RouteTimelineDataEngine.project(selectedDate: day, actuals: [], readings: prepared.display, readingsAreNormalized: true, filtersSparseRouteConnections: true, calendar: calendar)
        let index = RouteTimelineDataEngine.CoordinateIndex(readings: prepared.display, includesApproximateLocations: true, filtersSparseConnections: true)
        let filteredSegCounts = filteredSegmentCounts(from: filtered.readings)
        var rejectedPairs = 0, reasons: [String: Int] = [:]
        for (lhs, rhs) in zip(projection.samples, projection.samples.dropFirst()) where lhs.point.latitude != rhs.point.latitude || lhs.point.longitude != rhs.point.longitude {
            guard !index.isContinuous(from: lhs.timestamp, to: rhs.timestamp) else { continue }
            rejectedPairs += 1
            for (b, a) in zip(prepared.display, prepared.display.dropFirst()) where b.timestamp < rhs.timestamp && a.timestamp > lhs.timestamp {
                if b.trackingSessionEnded == true { reasons["trackingSessionEnded", default: 0] += 1 }
                let gap = a.timestamp.timeIntervalSince(b.timestamp)
                if gap > RouteTimelineDataEngine.maximumInterpolationGap { reasons["segmentGap", default: 0] += 1 }
                if gap > 300, let pb = b.point, let pa = a.point {
                    let dist = distanceMeters(pb, pa)
                    if dist > 1_000 { reasons["sparseGapAndDistance", default: 0] += 1 }
                    if gap > 0, dist / gap > 55 { reasons["impossibleSpeed_sparse", default: 0] += 1 }
                }
            }
        }
        let singlePoints = filteredSegCounts.filter { $0 == 1 }.count
        if singlePoints > 0 { reasons["singlePointSegment", default: 0] += singlePoints }
        if filtered.impossibleLocationCount > 0 { reasons["isPlausible_impossibleSpeed", default: 0] += filtered.impossibleLocationCount }
        if filtered.innovationOutlierCount > 0 { reasons["innovationOutlier", default: 0] += filtered.innovationOutlierCount }
        if filtered.ghostExcursionCount > 0 { reasons["ghostExcursion", default: 0] += filtered.ghostExcursionCount }
        if withPoint.count > preciseCount { reasons["isPrecisePathSample_false", default: 0] += (withPoint.count - preciseCount) }
        let accepted = filtered.readings.filter(isPreciseCandidate).count
        let decisions = [
            "acceptedPath": accepted, "lowConfidenceBoundary": filtered.readings.count - accepted,
            "impossibleSpeed": filtered.impossibleLocationCount, "innovationOutlier": filtered.innovationOutlierCount,
            "ghostExcursion": filtered.ghostExcursionCount,
            "excludedOther": max(0, withPoint.count - filtered.readings.count - filtered.impossibleLocationCount - filtered.innovationOutlierCount - filtered.ghostExcursionCount)
        ]
        return Report(
            rawCount: ordered.count, withPointCount: withPoint.count, approximateCount: ordered.filter { $0.locationFixQuality == .approximate }.count,
            preciseCandidateCount: preciseCount, changedAdjacentPairCount: gaps.count, segmentCount: projection.segments.count,
            filteredSegmentCount: filteredSegCounts.count, displayCount: prepared.display.count, normalizedCount: prepared.normalized.count,
            continuityRejectedPairCount: rejectedPairs, changedPairGapSecondsSorted: Array(gaps.sorted().prefix(16)),
            segmentPointCounts: projection.segments.map(\.coordinates.count), filteredSegmentPointCounts: filteredSegCounts,
            accuracyBuckets: accBuckets, changedPairTimeGapBuckets: gapBuckets, changedPairSpeedBuckets: speedBuckets,
            decisionCounts: decisions, continuityRejectionReasons: reasons
        )
    }

    private static func isPreciseCandidate(_ r: SensorReading) -> Bool {
        guard r.gpsAvailable, r.locationFixQuality != .approximate, let p = r.point else { return false }
        return p.latitude.isFinite && (-90...90).contains(p.latitude) && p.longitude.isFinite && (-180...180).contains(p.longitude)
            && p.horizontalAccuracy.isFinite && p.horizontalAccuracy >= 0 && p.horizontalAccuracy <= 150
    }

    private static func filteredSegmentCounts(from readings: [SensorReading]) -> [Int] {
        var counts: [Int] = [], current = 0
        for r in readings { current += 1; if r.trackingSessionEnded == true { counts.append(current); current = 0 } }
        if current > 0 { counts.append(current) }
        return counts
    }
}
#endif
