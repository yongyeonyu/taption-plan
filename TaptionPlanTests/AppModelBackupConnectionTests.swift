import SwiftUI
import XCTest
@testable import TaptionPlan

/// 앱 화면이 쓰는 `AppModel` 백업 흐름: 비밀번호 등록 → 지금 백업 → 로컬 정리 → 복원 → 확인 뒤 백업 삭제.
/// 목적지는 로컬 폴더(실제 iCloud는 기기 설치본에서만 확인할 수 있다). 앱 전체 삭제(`deleteAllUserData`)는
/// 실기기 앱 데이터를 지우므로 부르지 않고, 백업 파일 삭제 경로만 확인 인자와 함께 시험한다.
@MainActor
final class AppModelBackupConnectionTests: XCTestCase {
    private let password = "482915"
    private var directories: [URL] = []

    /// 동기 `tearDown()`을 재정의하면 nonisolated로 취급돼 메인 액터 상태인
    /// `directories`를 만질 수 없다(경고). async 변형을 재정의하고 메인 액터로
    /// 넘겨서 정리한다.
    override func tearDown() async throws {
        await MainActor.run {
            for directory in directories {
                try? FileManager.default.removeItem(at: directory)
            }
            directories = []
        }
        try await super.tearDown()
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func reading(_ time: Date, _ index: Int) -> SensorReading {
        SensorReading(
            timestamp: time,
            point: GeoPoint(latitude: 37.5665 + Double(index) * 0.0001, longitude: 126.978, altitude: 20,
                            horizontalAccuracy: 5, verticalAccuracy: 3),
            motion: .walking, motionConfidence: .high, sequence: index
        )
    }

    private struct Harness {
        let model: AppModel
        let security: PlanSecurityService
        let store: TaptionStoreV2
        let engine: TaptionBackupEngine
        let backupDirectory: URL
        let defaults: UserDefaults
    }

    private func makeHarness(loaded: Bool = true) throws -> Harness {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("taption-connect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        directories.append(root)
        let store = try TaptionStoreV2(url: root.appendingPathComponent("store.sqlite"), calendar: calendar)
        let backups = root.appendingPathComponent("backups", isDirectory: true)
        let temporary = root.appendingPathComponent("tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        var configuration = TaptionBackupEngine.Configuration()
        configuration.iterations = 1_000
        configuration.minimumIterations = 1
        configuration.temporaryDirectory = temporary
        let engine = TaptionBackupEngine(
            store: store, destination: TaptionLocalFolderBackupDestination(directory: backups),
            calendar: calendar, configuration: configuration
        )
        let suite = "AppModelBackupConnectionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let security = PlanSecurityService(
            credentialStore: InMemoryPlanCredentialStore(),
            biometricAuthenticator: MockPlanLocalBiometricAuthenticator(),
            settingsDefaults: defaults
        )
        let sensorArchive = try SensorReadingArchive(fileURL: root.appendingPathComponent("readings.jsonl"), store: store)
        let model = AppModel(
            repository: TaptionStoreRepository(store: store),
            sensorService: AppleSensorDataService(archive: sensorArchive),
            cloudSyncService: nil,
            securityService: security,
            backupEngine: engine,
            rawDeviceDataArchive: try RawDeviceDataDayArchive(store: store),
            dayDatabase: PlanDayDatabase(store: store)
        )
        model.isBootstrapped = loaded
        return Harness(model: model, security: security, store: store, engine: engine, backupDirectory: backups, defaults: defaults)
    }

    private func backupFileNames(_ harness: Harness) throws -> [String] {
        guard FileManager.default.fileExists(atPath: harness.backupDirectory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: harness.backupDirectory.path)
            .filter { $0.hasSuffix(".taptionbackup") }.sorted()
    }

    // MARK: 앱 잠금(LCK1204A01)

    func testLockedAppDoesNotChangePasswordOrLockSettings() throws {
        let harness = try makeHarness()
        let model = harness.model
        try model.configureBackupPIN(password)
        var settings = model.securityStatus.settings
        settings.lockOnLaunch = true
        settings.lockOnForeground = true
        try model.configureAppLock(settings)
        harness.security.handleLaunch()
        XCTAssertThrowsError(try model.unlockApp(withPIN: "000000"))
        XCTAssertTrue(model.isAppLocked)

        XCTAssertThrowsError(try model.configureBackupPIN("739104"))
        settings.lockOnLaunch = false
        settings.lockOnForeground = false
        XCTAssertThrowsError(try model.configureAppLock(settings))
        XCTAssertTrue(model.securityStatus.settings.lockOnLaunch)

        try model.unlockApp(withPIN: password)
        XCTAssertFalse(model.isAppLocked)
        try model.configureAppLock(settings)
        XCTAssertFalse(model.securityStatus.settings.lockOnLaunch)
    }

    func testLockCoverComesFirstAndLeavesTheLaunchScreenAlone() {
        func cover(ready: Bool = true, locked: Bool = false, launch: Bool = false, pro: Bool = true, hide: Bool = false) -> AppLockCover {
            .resolve(isSecurityStateReady: ready, isAppLocked: locked, isLaunchOverlayVisible: launch, grantsAccess: pro, hidesSnapshot: hide)
        }
        XCTAssertEqual(cover(), .none)
        XCTAssertEqual(cover(ready: false, launch: true), .none, "시작 화면이 가리고 있다")
        XCTAssertEqual(cover(locked: true, launch: true), .lock)
        XCTAssertEqual(cover(ready: false), .lock, "돌아온 직후 잠금을 확인하는 동안")
        XCTAssertEqual(cover(locked: true, pro: false, hide: true), .lock)
        XCTAssertEqual(cover(hide: true), .snapshot)
        XCTAssertEqual(cover(pro: false, hide: true), .none)
    }

    func testLockWindowSitsAboveAlertsAndDoesNotFlickerBetweenCovers() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let keyBefore = scene.keyWindow
        let controller = AppLockWindowController()
        controller.update(content: AnyView(Text("1")))
        XCTAssertNil(controller.window, "화면이 붙기 전에는 띄우지 않는다")
        controller.attach(to: scene)
        let window = try XCTUnwrap(controller.window)
        XCTAssertGreaterThan(window.windowLevel, .alert)
        XCTAssertFalse(window.isHidden)

        controller.update(content: nil)
        controller.update(content: AnyView(Text("2")))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(controller.window === window, "가림에서 잠금으로 바뀌는 사이 창을 닫지 않는다")

        controller.update(content: nil)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(controller.window)
        XCTAssertTrue(window.isHidden)
        XCTAssertTrue(scene.keyWindow === keyBefore)
    }

    func testBackupRequiresARegisteredPasswordAndTheRightOne() async throws {
        let harness = try makeHarness()
        let model = harness.model
        try await harness.store.appendImmutableReadings([reading(date(2026, 10, 10), 1)])

        await model.backUpNow(password: password, now: date(2026, 10, 19))
        XCTAssertEqual(model.lastBackupReport?.succeeded, false, "비밀번호를 등록하기 전에는 백업하지 않는다")
        XCTAssertEqual(try backupFileNames(harness), [])

        try model.configureBackupPIN(password)
        await model.backUpNow(password: "000000", now: date(2026, 10, 19))
        XCTAssertEqual(model.lastBackupReport?.succeeded, false)
        XCTAssertEqual(model.securityStatus.failedAttempts, 1)
        XCTAssertEqual(try backupFileNames(harness), [])
        XCTAssertNil(model.securityStatus.latestSuccessfulBackupDate)
        XCTAssertEqual(model.backupActivity, .idle)
    }

    func testAppBackupFlushesPendingBubbleAndRefreshesNonemptyFile() async throws {
        let harness = try makeHarness()
        let model = harness.model
        try model.configureBackupPIN(password)
        let file = harness.store.url.deletingLastPathComponent().appendingPathComponent("bubbles.json")
        model.bubbleBackup = AssistantBubbleBackup(store: harness.store, file: file)
        let day = date(2026, 10, 4)
        let visible = AssistantBubble(start: day, end: day.addingTimeInterval(600), text: "시험")
        var hidden = visible
        hidden.hidden = true
        XCTAssertTrue(AssistantBubbleStore.save([hidden], to: file))
        let now = date(2026, 10, 19)
        await model.backUpNow(password: password, now: now)
        let report = try XCTUnwrap(model.lastBackupReport)
        XCTAssertNil(report.failure)
        XCTAssertTrue(report.items.contains { $0.name == "2026-10" && $0.kind == .done })
        XCTAssertTrue(try backupFileNames(harness).contains("2026-10.taptionbackup"))
        let rows = try await harness.store.records(kind: AssistantBubbleArchive.kind)
        XCTAssertEqual(rows.map(\.id), [hidden.id.uuidString])
        try JSONEncoder().encode([visible]).write(to: file, options: .atomic)
        await model.restoreBackup(.month(TaptionBackupMonth(year: 2026, month: 10)), password: password, now: now)
        let restored = try XCTUnwrap(model.lastBackupReport)
        XCTAssertNil(restored.failure)
        XCTAssertEqual(AssistantBubbleStore.load(from: file), [hidden])
    }

    func testBackupOffloadRestoreAndConfirmedDeletionFlow() async throws {
        let harness = try makeHarness()
        let model = harness.model
        let store = harness.store
        try model.configureBackupPIN(password)
        XCTAssertTrue(model.securityStatus.hasPIN)

        try await store.appendImmutableReadings([
            reading(date(2026, 7, 15), 1), reading(date(2026, 7, 15).addingTimeInterval(60), 2),
            reading(date(2026, 8, 15), 3),
            reading(date(2026, 10, 10), 4),
        ])
        let now = date(2026, 10, 19)

        // 지금 백업: 데이터가 있는 달마다 파일 하나.
        await model.backUpNow(password: password, now: now)
        let report = try XCTUnwrap(model.lastBackupReport)
        XCTAssertTrue(report.succeeded, report.summary)
        XCTAssertEqual(report.operation, .backup)
        let names = try backupFileNames(harness)
        XCTAssertTrue(names.contains("2026-07.taptionbackup"))
        XCTAssertTrue(names.contains("2026-08.taptionbackup"))
        XCTAssertTrue(names.contains("2026-10.taptionbackup"))
        XCTAssertFalse(names.contains("2026-09.taptionbackup"), "데이터가 없는 달은 만들지 않는다")
        XCTAssertEqual(model.securityStatus.latestSuccessfulBackupDate, now)
        XCTAssertEqual(report.items.filter { $0.kind == .done }.count, names.count)

        // 같은 내용으로 다시 백업하면 바뀐 것이 없다고 보고한다.
        await model.backUpNow(password: password, now: now.addingTimeInterval(60))
        let again = try XCTUnwrap(model.lastBackupReport)
        // 설정 파일은 저장 때마다 헤더 수정 시각이 바뀌므로 월 파일만 본다.
        let months = again.items.filter { $0.name != "settings" }
        XCTAssertFalse(months.isEmpty)
        XCTAssertTrue(months.allSatisfy { $0.kind == .unchanged || $0.kind == .skipped }, "\(months)")
        XCTAssertEqual(months.filter { $0.kind == .unchanged }.map(\.name), ["2026-07", "2026-08", "2026-10"])

        // 목록: 비밀번호를 입력하기 전에는 보여 주지 않고, 넣으면 행 수까지 보여 준다.
        await model.refreshBackupListings()
        XCTAssertTrue(model.backupListings.isEmpty)
        await model.refreshBackupListings(password: password)
        let detailed = try XCTUnwrap(model.backupListings.first { $0.name == "2026-07.taptionbackup" })
        XCTAssertEqual(detailed.rowCount, 2)
        XCTAssertTrue(detailed.metadataShown)
        XCTAssertEqual(detailed.state, .ok)
        XCTAssertFalse(model.isRefreshingBackupListings)
        // 겹친 요청: 먼저 시작한 새로고침의 늦은 결과가 마지막 요청의 결과를 덮지 않는다.
        let password = self.password
        let slow = Task { @MainActor in await model.refreshBackupListings(password: password) }
        await Task.yield()
        XCTAssertTrue(model.isRefreshingBackupListings)
        await model.refreshBackupListings()
        await slow.value
        XCTAssertTrue(model.backupListings.isEmpty, "마지막 요청(비밀번호 없음)의 결과가 남는다")
        await model.refreshBackupListings(password: password)

        // 로컬 정리: 기본값으로 이번 달과 지난달만 남긴다.
        XCTAssertEqual(model.securityStatus.localMonthsToKeep, 2)
        let revisionBeforeOffload = model.backupRestoreRevision
        await model.offloadLocalMonths(password: password, now: now)
        let offload = try XCTUnwrap(model.lastBackupReport)
        XCTAssertTrue(offload.succeeded, offload.summary)
        XCTAssertEqual(offload.items.filter { $0.kind == .done }.map(\.name).sorted(), ["2026-07", "2026-08"])
        let c1 = try await store.readingCount()
        XCTAssertEqual(c1, 1, "7월·8월 센서 행은 이 기기에서 지워졌다")
        XCTAssertGreaterThan(model.backupRestoreRevision, revisionBeforeOffload)
        await model.refreshBackupListings(password: password)
        XCTAssertTrue(try XCTUnwrap(model.backupListings.first { $0.name == "2026-07.taptionbackup" }).isOffloaded)
        XCTAssertFalse(try XCTUnwrap(model.backupListings.first { $0.name == "2026-10.taptionbackup" }).isOffloaded)

        // 틀린 비밀번호로는 복원하지 않는다.
        await model.restoreBackup(.month(TaptionBackupMonth(year: 2026, month: 7)), password: "111111")
        XCTAssertEqual(model.lastBackupReport?.succeeded, false)
        let c2 = try await store.readingCount()
        XCTAssertEqual(c2, 1)

        // 복원: 정리한 달을 다시 불러온다.
        let revisionBeforeRestore = model.backupRestoreRevision
        await model.restoreBackup(.month(TaptionBackupMonth(year: 2026, month: 7)), password: password)
        let restore = try XCTUnwrap(model.lastBackupReport)
        XCTAssertTrue(restore.succeeded, restore.summary)
        let c3 = try await store.readingCount()
        XCTAssertEqual(c3, 3)
        XCTAssertGreaterThan(model.backupRestoreRevision, revisionBeforeRestore)
        XCTAssertEqual(model.backupActivity, .idle)

        // 백업 전체 삭제는 확인(confirmed) 없이는 아무것도 지우지 않는다.
        do {
            try await model.deleteAllBackupFiles(confirmed: false)
            XCTFail("확인 없이 백업을 지우면 안 된다")
        } catch is CancellationError {}
        XCTAssertFalse(try backupFileNames(harness).isEmpty)
        XCTAssertNotNil(model.securityStatus.latestSuccessfulBackupDate)

        try await model.deleteAllBackupFiles(confirmed: true)
        XCTAssertEqual(try backupFileNames(harness), [])
        XCTAssertTrue(model.backupListings.isEmpty)
        XCTAssertNil(model.securityStatus.latestSuccessfulBackupDate)
        let c4 = try await store.readingCount()
        XCTAssertEqual(c4, 3, "백업 삭제는 로컬 데이터를 건드리지 않는다")
    }

    func testFailedPendingWritePreventsStoreReload() async throws {
        let model = try makeHarness().model
        model.repositoryWriteTask = Task { false }
        let revision = model.backupRestoreRevision
        do {
            try await model.reloadSnapshotAfterStoreChange()
            XCTFail("저장 실패 뒤 메모리 기록을 덮으면 안 된다")
        } catch TaptionBackupError.pendingLocalChanges {}
        XCTAssertEqual(model.backupRestoreRevision, revision)
    }

    func testChangingThePasswordKeepsOldBackupsReadableOnlyWithTheOldOne() async throws {
        let harness = try makeHarness()
        let model = harness.model
        try model.configureBackupPIN(password)
        try await harness.store.appendImmutableReadings([reading(date(2026, 10, 10), 1)])
        await model.backUpNow(password: password, now: date(2026, 10, 19))
        XCTAssertEqual(model.lastBackupReport?.succeeded, true)

        try model.configureBackupPIN("739104")
        await model.backUpNow(password: "739104", now: date(2026, 10, 20))
        let refused = model.lastBackupReport?.items.first { $0.name == "2026-10" }
        XCTAssertEqual(refused?.kind, .rejected)
        XCTAssertEqual(model.lastBackupReport?.succeeded, false)
        XCTAssertEqual(model.securityStatus.latestSuccessfulBackupDate, date(2026, 10, 19))
        // 엔진 오류 이름(`passwordDiffersFromExistingBackup(...)`)이 그대로 보이지 않고 사용자 문장이 보인다(REV1117A03).
        XCTAssertEqual(refused?.detail, TaptionBackupError.passwordDiffersFromExistingBackup("2026-10.taptionbackup").userMessage)
        await model.restoreBackup(.month(TaptionBackupMonth(year: 2026, month: 10)), password: "739104")
        XCTAssertEqual(model.lastBackupReport?.succeeded, false, "바꾸기 전에 만든 백업은 새 비밀번호로 열리지 않는다")
        await model.restoreBackup(.month(TaptionBackupMonth(year: 2026, month: 10)), password: password)
        XCTAssertEqual(model.lastBackupReport?.succeeded, true)
    }

    func testPresenterDescribesRejectedOverwriteAndSkippedOffload() {
        let kept = PlanBackupPresenter.item(for: TaptionBackupEngine.BackupResult(
            scope: .month(TaptionBackupMonth(year: 2026, month: 7)),
            outcome: .keptExisting(.fewerRows(existing: 10, new: 4)), header: nil, message: ""
        ))
        XCTAssertEqual(kept.kind, .rejected)
        XCTAssertEqual(kept.name, "2026-07")
        XCTAssertTrue(kept.detail.contains("10") && kept.detail.contains("4"))
        // 엔진(`TaptionBackupEngine.offload`)이 실제로 내는 문장 그대로다. 문장이 어긋나면 모두 「안전을 위해」로만 보인다(REV1117A03).
        let generic = PlanBackupPresenter.skipDetail("알 수 없음")
        let verifyFailed = PlanBackupPresenter.skipDetail("2026-07.taptionbackup 검증 실패로 지우지 않았다: wrongPassword")
        for (message, expected) in [
            ("2026-07.taptionbackup 백업이 없거나 읽을 수 없다.", nil),
            ("2026-07.taptionbackup은 달이 끝나기 전에 만든 백업이라 지우지 않는다. 다시 백업해야 한다.", nil),
            ("2026-07.taptionbackup의 내용이 로컬과 달라 지우지 않는다(3행). 다시 백업해야 한다.", nil),
            ("2026-07.taptionbackup 검증 실패로 지우지 않았다: wrongPassword", nil),
            ("2026-07.taptionbackup 검증 뒤 로컬이 바뀌어(새 행·편집·삭제 표시) 지우지 않았다.",
             AppLanguagePreference.text("확인하는 동안 새 데이터가 들어와 지우지 않았습니다.", "New data arrived during verification, so nothing was removed.")),
            ("2026-07.taptionbackup: 비밀번호가 기존 백업과 달라 지우지 않는다.", verifyFailed),
            ("2026-07.taptionbackup은 데이터 전체 삭제 이전의 백업이라 지우지 않는다.",
             PlanBackupPresenter.keepDetail(.staleAfterDataWipe)),
        ] as [(String, String?)] {
            let detail = PlanBackupPresenter.skipDetail(message)
            XCTAssertNotEqual(detail, generic, message)
            if let expected { XCTAssertEqual(detail, expected, message) }
        }
    }

    // MARK: - 구간 편집 사본 정리와 백업 호환 (NLE1103A04)

    private func actual(
        _ title: String,
        start: Date,
        createdAt: Date,
        modelVersion: String? = ActivitySectionOverrideEngine.modelVersion,
        source: ActualSource = .manual,
        manual: Bool = true
    ) -> ActualRecord {
        ActualRecord(
            id: UUID(), planID: nil, title: title, categoryID: "work",
            startedAt: start, endedAt: start.addingTimeInterval(3_600),
            source: source, confidence: .high, createdAt: createdAt,
            modelVersion: modelVersion, manuallyCorrected: manual
        )
    }

    private func storedActualIDs(_ harness: Harness) async throws -> Set<UUID> {
        Set(try await TaptionStoreRepository(store: harness.store).load().actuals.map(\.id))
    }

    /// 사본이 든 옛 백업: 정리한 뒤에도 백업이 되고, 옛 파일을 복원해도 사본이 되살아나지 않으며,
    /// 새 기기에 복원해도 최신 저장본과 자동 기록만 남는다.
    func testOldBackupWithDuplicateOverridesRestoresCleanly() async throws {
        let source = try makeHarness(loaded: false)
        let model = source.model
        try model.configureBackupPIN(password)
        let start = date(2026, 7, 15)
        let older = actual("근무", start: start, createdAt: start.addingTimeInterval(100))
        let copy = actual("근무", start: start, createdAt: start.addingTimeInterval(101))
        let newest = actual("업무", start: start, createdAt: start.addingTimeInterval(200))
        let automatic = actual(
            "자동", start: start, createdAt: start, modelVersion: "auto", source: .motion, manual: false
        )
        let otherManual = actual("직접", start: start, createdAt: start, modelVersion: nil)
        // 옛 빌드가 남긴 저장소와 그때 만든 백업. 사본이 그대로 들어 있다.
        var seeded = TaptionDataSnapshot.empty
        seeded.actuals = [older, copy, newest, automatic, otherManual]
        try await TaptionStoreRepository(store: source.store).save(seeded)
        let beforeCleanup = try await storedActualIDs(source)
        XCTAssertEqual(beforeCleanup.count, 5)
        let month = TaptionBackupMonth(year: 2026, month: 7)
        _ = try await source.engine.backup(month: month, password: password, now: date(2026, 10, 19))
        let july = TaptionBackupScope.month(month)
        let kept = Set([newest.id, automatic.id, otherManual.id])
        let fileName = "2026-07.taptionbackup"
        let oldBackup = try Data(contentsOf: source.backupDirectory.appendingPathComponent(fileName))

        // 앱 시작과 같은 순서로 저장소를 읽는다. 읽으면 정리되고, 저장하면 저장소에서도 사라진다.
        await model.bootstrapLocalSnapshot()
        await model.waitForBootstrapPreparation()
        XCTAssertTrue(model.isBootstrapped)
        XCTAssertEqual(Set(model.snapshot.actuals.map(\.id)), kept)
        let saved = await model.persist()
        XCTAssertTrue(saved)
        let afterCleanup = try await storedActualIDs(source)
        XCTAssertEqual(afterCleanup, kept)

        // 정리 뒤 백업: 기존 파일보다 행이 줄어도 검증에 막히지 않는다.
        await model.backUpNow(password: password, now: date(2026, 10, 20))
        XCTAssertEqual(model.lastBackupReport?.succeeded, true, model.lastBackupReport?.summary ?? "")

        // 같은 기기에 옛 파일을 복원해도 사본이 돌아오지 않는다.
        try oldBackup.write(to: source.backupDirectory.appendingPathComponent(fileName), options: .atomic)
        await model.restoreBackup(july, password: password)
        XCTAssertEqual(model.lastBackupReport?.succeeded, true, model.lastBackupReport?.summary ?? "")
        XCTAssertEqual(Set(model.snapshot.actuals.map(\.id)), kept)
        let afterSameDeviceRestore = await model.persist()
        XCTAssertTrue(afterSameDeviceRestore)
        let sameDevice = try await storedActualIDs(source)
        XCTAssertEqual(sameDevice, kept)

        // 빈 새 기기에 옛 파일을 복원: 복원 뒤 저장까지 하면 저장소에도 사본이 없다.
        let target = try makeHarness()
        await target.model.bootstrapLocalSnapshot()
        try target.model.configureBackupPIN(password)
        try FileManager.default.createDirectory(at: target.backupDirectory, withIntermediateDirectories: true)
        try oldBackup.write(to: target.backupDirectory.appendingPathComponent(fileName))
        await target.model.restoreBackup(july, password: password)
        XCTAssertEqual(target.model.lastBackupReport?.succeeded, true, target.model.lastBackupReport?.summary ?? "")
        XCTAssertEqual(Set(target.model.snapshot.actuals.map(\.id)), kept)
        XCTAssertEqual(target.model.snapshot.actuals.first { $0.id == newest.id }?.title, "업무")
        let targetSaved = await target.model.persist()
        XCTAssertTrue(targetSaved)
        let restored = try await storedActualIDs(target)
        XCTAssertEqual(restored, kept)
    }

    func testICloudDestinationUsesTheAppUbiquityContainer() {
        XCTAssertEqual(TaptionICloudDriveBackupDestination().containerIdentifier, "iCloud.com.taption.plan")
    }
}
