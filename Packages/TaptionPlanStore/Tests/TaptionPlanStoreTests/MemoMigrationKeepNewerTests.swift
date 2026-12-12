import Foundation
import Testing
@testable import TaptionPlanStore

/// DBG1212A02: 옛 파일의 메모를 메모 파일로 옮길 때 더 새 본문·삭제 표시를 옛 행이 덮지 않는다.
struct MemoMigrationKeepNewerTests {
    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func memo(_ id: String, updated: Double, deleted: Bool = false, body: String) -> TaptionStoreRecord {
        TaptionStoreRecord(id: id, kind: "memo", start: Date(timeIntervalSince1970: 1_000), end: nil,
                           updatedAt: Date(timeIntervalSince1970: updated), origin: .user,
                           isDeleted: deleted, body: body)
    }

    @Test func legacyMoveKeepsNewerMemoRows() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let main = try TaptionStoreV2(url: folder.appendingPathComponent("main.sqlite"))
        let memos = try TaptionStoreV2(url: folder.appendingPathComponent("memo.sqlite"))

        // 메모 파일: 더 새 본문(a), 더 새 삭제 표시(b)
        try await memos.upsertRecords([
            Self.memo("a", updated: 3_000, body: #"{"v":"new"}"#),
            Self.memo("b", updated: 3_000, deleted: true, body: "{}"),
        ])
        // 옛 파일(복원으로 들어온 옛 메모): a·b는 더 오래됨, c는 메모 파일에 없음
        try await main.upsertRecords([
            Self.memo("a", updated: 1_000, body: #"{"v":"old"}"#),
            Self.memo("b", updated: 1_000, body: #"{"v":"old"}"#),
            Self.memo("c", updated: 1_000, body: #"{"v":"only"}"#),
        ])

        let moved = try await main.recordsIncludingDeleted(kind: "memo")
        let changed = try await memos.upsertRecordsKeepingNewer(moved)
        #expect(changed == 1)

        let rows = Dictionary(uniqueKeysWithValues: try await memos.recordsIncludingDeleted(kind: "memo").map { ($0.id, $0) })
        #expect(rows["a"]?.body == #"{"v":"new"}"#)
        #expect(rows["a"]?.updatedAt == Date(timeIntervalSince1970: 3_000))
        #expect(rows["b"]?.isDeleted == true)
        #expect(rows["c"]?.body == #"{"v":"only"}"#)
        await main.close()
        await memos.close()
    }
}
