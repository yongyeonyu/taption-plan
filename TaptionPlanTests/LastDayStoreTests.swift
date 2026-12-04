import XCTest
@testable import TaptionPlan

/// 켤 때 먼저 보일 「오늘」 파일(PRF1202A01). 좌표와 이름은 모두 가짜다.
@MainActor
final class LastDayStoreTests: XCTestCase {
    private var directory = FileManager.default.temporaryDirectory

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("last-day-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        // 구매 잠금 시험이 켠 공용 잠금 표시가 뒤의 시험으로 새지 않게 한다.
        TaptionExternalPrivacyStore.setLocked(false)
    }

    private let saved = Date(timeIntervalSince1970: 1_700_000_000.25)
    private var generation: UInt64 { TaptionDataDeletionFence.currentGeneration() }

    private func today(readings: Int = 2, title: String = "가짜 산책") -> PlanDayDataSnapshot {
        let start = Calendar.autoupdatingCurrent.startOfDay(for: .now)
        let actual = ActualRecord(planID: nil, title: title, categoryID: "work", startedAt: start,
            endedAt: start.addingTimeInterval(1), source: .manual)
        let points = (0..<readings).map { index in
            var reading = SensorReading(timestamp: start.addingTimeInterval(Double(index) / 1_000))
            reading.point = GeoPoint(latitude: 1, longitude: 2, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
            return reading
        }
        return PlanDayDataSnapshot(day: start, sourceRevision: 1, sourceUpdatedAt: saved,
            actuals: [actual], places: [], travel: [], readings: points, isComplete: true)
    }

    private func entry(_ value: PlanDayDataSnapshot? = nil, generation: UInt64? = nil) -> LastDayStore.Entry {
        LastDayStore.Entry(value ?? today(), sourceUpdatedAt: saved, deletionGeneration: generation ?? self.generation)
    }

    private func source() -> TaptionDataSnapshot {
        var made = TaptionDataSnapshot.empty
        made.updatedAt = saved
        made.settings.locationEnabled = false
        made.settings.weatherEnabled = false
        made.settings.healthEnabled = false
        return made
    }

    /// 시뮬레이터에 남은 앱 잠금 설정에 시험이 흔들리지 않게 빈 잠금 설정을 쓴다(LCK1204A01).
    private func unlockedSecurity() -> PlanSecurityService {
        let suite = "LastDayStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return PlanSecurityService(
            credentialStore: InMemoryPlanCredentialStore(),
            biometricAuthenticator: MockPlanLocalBiometricAuthenticator(),
            settingsDefaults: defaults
        )
    }

    private func makeModel(_ store: LastDayStore, snapshot: TaptionDataSnapshot? = nil) -> AppModel {
        let model = AppModel(
            repository: GatedStartupPlanRepository(snapshot: snapshot ?? source()), cloudSyncService: nil,
            securityService: unlockedSecurity(), registersHealthBackgroundHandler: false)
        model.lastDayStore = store
        return model
    }

    func testRoundTripIsProtectedAndOutOfBackup() async throws {
        let store = LastDayStore(directory: directory)
        let made = entry()
        let written = await store.write(made)
        XCTAssertTrue(written)
        let read = await store.read()
        XCTAssertEqual(read, made)
        XCTAssertEqual(read?.snapshot(sourceRevision: 7).readings, today().readings.isEmpty ? [] : made.readings)
        XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        #if !targetEnvironment(simulator)
        let attributes = try FileManager.default.attributesOfItem(atPath: store.url.path)
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType, .completeUnlessOpen)
        #endif
        try await store.remove()
        let gone = await store.read()
        XCTAssertNil(gone)
    }

    func testAnyChangedConditionThrowsTheFileAway() {
        let base = entry()
        func matches(_ value: LastDayStore.Entry, day: Date = .now, updatedAt: Date? = nil, generation: UInt64? = nil) -> Bool {
            value.matches(day: day, sourceUpdatedAt: updatedAt ?? saved, deletionGeneration: generation ?? self.generation)
        }
        XCTAssertTrue(matches(base))
        XCTAssertFalse(matches(base, day: .now.addingTimeInterval(-86_400)))
        XCTAssertFalse(matches(base, updatedAt: saved.addingTimeInterval(0.01)))
        XCTAssertFalse(matches(base, generation: generation &+ 1))
        var other = base; other.format += 1
        XCTAssertFalse(matches(other))
        other = base; other.projectionVersion += 1
        XCTAssertFalse(matches(other))
        other = base; other.timeZone = "Fake/Zone"
        XCTAssertFalse(matches(other))
    }

    func testBrokenAndOversizedFilesAreNotUsed() async throws {
        let store = LastDayStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("깨짐".utf8).write(to: store.url)
        let broken = await store.read()
        XCTAssertNil(broken)
        let big = entry(today(title: String(repeating: "가", count: 3_000_000)))
        let written = await store.write(big)
        XCTAssertFalse(written)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path), "너무 크면 옛 파일도 남기지 않는다")
    }

    func testOlderDeletionGenerationIsNotWritten() async {
        let store = LastDayStore(directory: directory)
        let written = await store.write(entry(generation: generation &+ 1))
        XCTAssertFalse(written)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
    }

    func testMatchingFileOpensBeforeRecordsAndWritesNothing() async {
        let store = LastDayStore(directory: directory)
        await store.write(entry())
        let model = makeModel(store)
        model.beginLastDayRead()
        await model.prepareStartupSettings()
        XCTAssertFalse(model.isBootstrapped)
        let preview = await model.startupDayDataPreview(for: .now)
        XCTAssertEqual(preview?.actuals.map(\.title), ["가짜 산책"])
        XCTAssertTrue(model.hasStartupDayPreview)
        XCTAssertTrue(model.snapshot.actuals.isEmpty)
        XCTAssertFalse(model.acceptsDataMutation(), "저장본만 보이는 동안에는 기록을 고치지 않는다")
        let again = await model.startupDayDataPreview(for: .now)
        XCTAssertNil(again, "한 번만 쓴다")
    }

    func testChangedSourceFallsBackToFullRead() async {
        let store = LastDayStore(directory: directory)
        await store.write(entry())
        var changed = source()
        changed.updatedAt = saved.addingTimeInterval(60)
        let model = makeModel(store, snapshot: changed)
        model.beginLastDayRead()
        await model.prepareStartupSettings()
        let preview = await model.startupDayDataPreview(for: .now)
        XCTAssertNil(preview)
        XCTAssertFalse(model.hasStartupDayPreview)
    }

    func testAppLockNeitherReadsNorKeepsTheFile() async {
        let store = LastDayStore(directory: directory)
        await store.write(entry())
        let model = makeModel(store)
        model.beginLastDayRead()
        await model.prepareStartupSettings()
        let old = model.securityStatus
        model.securityStatus = PlanSecurityStatus(
            settings: PlanAppLockSettings(lockOnLaunch: true), state: old.state, hasPIN: true,
            failedAttempts: 0, retryAfter: nil, latestSuccessfulBackupDate: nil)
        XCTAssertNil(model.lastDayReadTask)
        let preview = await model.startupDayDataPreview(for: .now)
        XCTAssertNil(preview)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: store.url.path) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
    }

    func testPurchaseLockDoesNotReadTheFile() async {
        let store = LastDayStore(directory: directory)
        await store.write(entry())
        let model = makeModel(store)
        model.beginLastDayRead()
        await model.prepareStartupSettings()
        await model.suspendForCommerceLock()
        let preview = await model.startupDayDataPreview(for: .now)
        XCTAssertNil(preview)
        XCTAssertFalse(model.hasStartupDayPreview)
    }

    /// 앱이 뒤에 있을 때만 쓰고, 지금 저장된 머리글 시각과 맞춘다.
    func testWritesOnlyInBackgroundAndFollowsTheSavedTime() async {
        let store = LastDayStore(directory: directory)
        let repository = InMemoryPlanRepository(snapshot: source())
        let model = AppModel(repository: repository, cloudSyncService: nil, securityService: unlockedSecurity(), registersHealthBackgroundHandler: false)
        model.lastDayStore = store
        await model.bootstrap()
        await model.waitForBootstrapPreparation()
        model.lastDayToKeep = today()
        model.isSceneInBackground = false
        await model.writeLastDayIfNeeded(force: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
        model.isSceneInBackground = true
        await model.writeLastDayIfNeeded(force: true)
        let read = await store.read()
        XCTAssertEqual(read?.sourceUpdatedAt, model.snapshot.updatedAt)
        XCTAssertEqual(read?.readings.count, 2)
        XCTAssertEqual(read?.actuals, [], "기록은 쥐어 둔 것이 아니라 지금 원본에서 다시 고른다")
    }

    func testDropRemovesTheFile() async throws {
        let store = LastDayStore(directory: directory)
        await store.write(entry())
        let model = makeModel(store)
        model.dropLastDay()
        for _ in 0..<200 where FileManager.default.fileExists(atPath: store.url.path) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
    }
}
