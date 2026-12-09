import XCTest
@testable import TaptionPlan

/// 구매 확인을 기다리는 동안 저장소를 미리 읽는 일(PRF1202A01).
@MainActor
final class StartupReadAheadTests: XCTestCase {
    /// 구매 잠금 시험이 켠 공용 잠금 표시가 뒤의 시험으로 새지 않게 한다.
    override func tearDown() async throws { TaptionExternalPrivacyStore.setLocked(false) }

    private actor SlowRepository: PlanDataRepository {
        private var value: TaptionDataSnapshot
        private var holds: Bool
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private(set) var loads = 0

        init(title: String, holds: Bool) {
            value = Self.snapshot(title)
            self.holds = holds
        }

        static func snapshot(_ title: String) -> TaptionDataSnapshot {
            var made = TaptionDataSnapshot.empty
            made.updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
            made.settings.locationEnabled = false
            made.settings.weatherEnabled = false
            made.settings.healthEnabled = false
            made.actuals = [ActualRecord(planID: nil, title: title, categoryID: "work",
                startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                endedAt: Date(timeIntervalSince1970: 1_700_003_600), source: .manual)]
            return made
        }

        func loadStartupSnapshot() async throws -> TaptionDataSnapshot? {
            var startup = TaptionDataSnapshot.empty
            startup.settings = value.settings
            startup.updatedAt = value.updatedAt
            return startup
        }

        func load() async throws -> TaptionDataSnapshot {
            loads += 1
            let captured = value
            if holds { await withCheckedContinuation { waiters.append($0) } }
            return captured
        }

        func release() {
            holds = false
            let pending = waiters
            waiters.removeAll()
            pending.forEach { $0.resume() }
        }

        /// 실제 저장처럼 머리 행의 시각도 바뀐다.
        func replace(title: String) {
            value = Self.snapshot(title)
            value.updatedAt = value.updatedAt.addingTimeInterval(10)
        }
        func save(_ snapshot: TaptionDataSnapshot) async throws { value = snapshot }
    }

    private func makeModel(_ repository: SlowRepository) -> AppModel {
        AppModel(repository: repository, cloudSyncService: nil,
                 registersHealthBackgroundHandler: false, startsCommerceLocked: true)
    }

    private func waitForLoads(_ count: Int, _ repository: SlowRepository) async {
        for _ in 0..<500 {
            if await repository.loads >= count { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("읽기가 시작되지 않았다")
    }

    func testReadsOnceAndShowsNothingBeforeTheLockIsLifted() async {
        let repository = SlowRepository(title: "가짜 기록", holds: true)
        let model = makeModel(repository)
        model.beginStartupReadAhead()
        model.beginStartupReadAhead()
        await waitForLoads(1, repository)
        XCTAssertTrue(model.snapshot.actuals.isEmpty)
        XCTAssertFalse(model.isBootstrapped)
        XCTAssertFalse(model.hasPreparedStartupSettings)

        model.isCommerceLocked = false
        let bootstrap = Task { await model.bootstrapLocalSnapshot() }
        await Task.yield()
        await repository.release()
        await bootstrap.value
        XCTAssertEqual(model.snapshot.actuals.map(\.title), ["가짜 기록"])
        let loads = await repository.loads
        XCTAssertEqual(loads, 1)
        XCTAssertNil(model.startupReadAhead)
    }

    /// 다 읽고 나서 바뀐 값은 다시 읽는다. 미리 읽은 옛 값을 쓰면 그 사이 저장이 사라진다.
    func testRereadsWhenTheEarlyReadHadAlreadyFinished() async {
        let repository = SlowRepository(title: "옛 기록", holds: false)
        let model = makeModel(repository)
        model.beginStartupReadAhead()
        for _ in 0..<500 where model.startupReadAhead?.hasFinishedRecords != true {
            try? await Task.sleep(for: .milliseconds(5))
        }
        await repository.replace(title: "새 기록")
        model.isCommerceLocked = false
        await model.bootstrapLocalSnapshot()
        XCTAssertEqual(model.snapshot.actuals.map(\.title), ["새 기록"])
        let loads = await repository.loads
        XCTAssertEqual(loads, 2)
    }

    /// 다 읽은 뒤 저장이 끼지 않았으면 미리 읽은 값을 그대로 쓴다(PRF1210A02). 앱이 뜨자마자 읽기 시작하므로 보통 이 길이다.
    func testFinishedEarlyReadIsUsedWhenNothingWasSavedSince() async {
        let repository = SlowRepository(title: "기록", holds: false)
        let model = makeModel(repository)
        model.beginStartupReadAhead()
        for _ in 0..<500 where model.startupReadAhead?.hasFinishedRecords != true {
            try? await Task.sleep(for: .milliseconds(5))
        }
        model.isCommerceLocked = false
        await model.bootstrapLocalSnapshot()
        XCTAssertEqual(model.snapshot.actuals.map(\.title), ["기록"])
        let loads = await repository.loads
        XCTAssertEqual(loads, 1)
    }

    func testCommerceLockThrowsTheEarlyReadAway() async {
        let repository = SlowRepository(title: "가짜 기록", holds: true)
        let model = makeModel(repository)
        model.beginStartupReadAhead()
        await waitForLoads(1, repository)
        await model.suspendForCommerceLock()
        XCTAssertNil(model.startupReadAhead)
        await repository.release()
        await model.bootstrapLocalSnapshot()
        XCTAssertTrue(model.snapshot.actuals.isEmpty)
        XCTAssertFalse(model.isBootstrapped)
    }

    /// 전체 삭제로 세대가 바뀌면 그 전에 읽은 값을 쓰지 않는다.
    func testOlderDeletionGenerationIsNotUsed() async throws {
        let repository = SlowRepository(title: "지워질 기록", holds: true)
        let model = makeModel(repository)
        let stale = StartupReadAhead(repository: repository, generation: model.dataDeletionGeneration &+ 1)
        model.startupReadAhead = stale
        await waitForLoads(1, repository)
        await repository.replace(title: "남은 기록")
        let reading = Task { try await model.startupRecordsSnapshot() }
        await waitForLoads(2, repository)
        await repository.release()
        let value = try await reading.value
        XCTAssertEqual(value.actuals.map(\.title), ["남은 기록"])
    }
}
