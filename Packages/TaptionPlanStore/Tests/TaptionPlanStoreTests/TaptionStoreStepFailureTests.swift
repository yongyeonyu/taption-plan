import Foundation
import SQLite3
import Testing
@testable import TaptionPlanStore

/// REV1124D5: `sqlite3_step`의 BUSY·오류를 「행 끝」으로 보지 않는다.
/// REV1124D8: 복원 메모 표시는 있는데 준비 파일이 없으면 조용히 지우지 않고 드러낸다.
struct TaptionStoreStepFailureTests {
    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func stepCodesOtherThanRowAndDoneThrow() throws {
        #expect(try TaptionStoreV2.hasRow(SQLITE_ROW, nil))
        #expect(try !TaptionStoreV2.hasRow(SQLITE_DONE, nil))
        for code in [SQLITE_BUSY, SQLITE_LOCKED, SQLITE_IOERR, SQLITE_CORRUPT, SQLITE_ERROR] {
            #expect(throws: TaptionStoreV2Error.self) { try TaptionStoreV2.hasRow(code, nil) }
        }
    }

    /// 행을 읽다 실패하면(BUSY·디스크 오류 등, 여기서는 중단으로 흉내) 던진다. 예전에는 meta가 `nil`(없음),
    /// 목록이 빈 배열, 개수가 0으로 돌아와 시간대 메타를 덮어쓰고 백업을 잘랐다.
    @Test func readsThrowWhenAStepFailsInsteadOfLookingEmpty() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TaptionStoreV2(url: folder.appendingPathComponent(TaptionStoreV2.fileName))
        try await store.setMeta("backup.timezone", "Asia/Seoul")
        _ = try await store.appendRawEvents([
            TaptionRawEvent(kind: "k", id: "a", timestamp: Date(timeIntervalSince1970: 1_000), sequence: 1, payload: "{}")
        ])
        try await store.upsertRecords([
            TaptionStoreRecord(id: "p1", kind: "plan", start: Date(timeIntervalSince1970: 1_000), end: nil,
                               updatedAt: Date(timeIntervalSince1970: 2_000), origin: .user, body: "{}")
        ])

        try await store.setStepsInterruptedForTesting(true)
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.meta("backup.timezone") }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.dataUTCDays() }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.dayRanges() }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.rawEvents(kind: "k") }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.rawEventCount(kind: "k") }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.rawEventDayRanges() }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.recordCount(kind: "plan") }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.rangeStats(from: 0, to: 10_000) }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.existingRecordIDs(kind: "plan", ids: ["p1"]) }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.futureRecordCount(from: 0, to: 10_000) }
        await #expect(throws: TaptionStoreV2Error.self) { _ = try await store.dayDrift() }

        try await store.setStepsInterruptedForTesting(false)
        #expect(try await store.meta("backup.timezone") == "Asia/Seoul")
        #expect(try await store.meta("missing") == nil)
        #expect(try await store.dataUTCDays() == [0])
        #expect(try await store.rawEvents(kind: "k").map(\.id) == ["a"])
        #expect(try await store.recordCount(kind: "plan") == 1)
        #expect(try await store.existingRecordIDs(kind: "plan", ids: ["p1", "p2"]) == ["p1"])
        await store.close()
    }

    @Test func pendingMemoMarkWithoutItsStagingFileIsReportedNotSilentlyDropped() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TaptionStoreV2(url: folder.appendingPathComponent(TaptionStoreV2.fileName))
        let memoStore = try TaptionStoreV2(url: folder.appendingPathComponent(TaptionStoreV2.memoFileName))
        try await store.setMeta(TaptionRestoreStaging.pendingMemoKey, UUID().uuidString)
        let before = TaptionStoreQualityLedger.shared.snapshot().missingRestoreMemoFiles

        let outcome = await TaptionRestoreStaging.recover(store: store, memoStore: memoStore)

        #expect(outcome == .memoFileMissing)
        #expect(TaptionStoreQualityLedger.shared.snapshot().missingRestoreMemoFiles >= before + 1)
        #expect(try await store.meta(TaptionRestoreStaging.pendingMemoKey) == "")
        #expect(await TaptionRestoreStaging.recover(store: store, memoStore: memoStore) == .nothingPending)
        await store.close()
        await memoStore.close()
    }

    @Test func pendingMemoStagingIsKeptWhenNoMemoStoreIsOpen() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TaptionStoreV2(url: folder.appendingPathComponent(TaptionStoreV2.fileName))
        let staging = try TaptionRestoreStaging.make(for: store)
        await staging.store.close()
        let name = staging.directory.lastPathComponent
        try await store.setMeta(TaptionRestoreStaging.pendingMemoKey, name)

        #expect(await TaptionRestoreStaging.recover(store: store, memoStore: nil) == .retryLater)
        #expect(try await store.meta(TaptionRestoreStaging.pendingMemoKey) == name)
        #expect(FileManager.default.fileExists(atPath: staging.file.path))

        let memoStore = try TaptionStoreV2(url: folder.appendingPathComponent(TaptionStoreV2.memoFileName))
        #expect(await TaptionRestoreStaging.recover(store: store, memoStore: memoStore) == .finished)
        #expect(try await store.meta(TaptionRestoreStaging.pendingMemoKey) == "")
        #expect(!FileManager.default.fileExists(atPath: staging.directory.path))
        await store.close()
        await memoStore.close()
    }
}
