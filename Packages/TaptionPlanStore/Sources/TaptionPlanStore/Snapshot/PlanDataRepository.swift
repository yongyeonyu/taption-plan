import Foundation
import TaptionPlanCore

/// 앱 기록 저장소의 경계. 앱의 `TaptionStoreRepository`(SQLite)와 시험용 메모리 저장소가 따른다.
public protocol PlanDataRepository: Sendable {
    func load() async throws -> TaptionDataSnapshot
    func loadStartupSnapshot() async throws -> TaptionDataSnapshot?
    /// 시작용: 최근 구간의 장소·층 이동과 나머지 종류 전부를 먼저 읽는다(PRF1210A02).
    /// 미뤄 둔 옛 기록이 있으면 `loadDeferredHistory()`가 nil이 아닌 값을 돌려준다.
    /// 이 스냅샷은 그대로 `save`에 넘겨도 된다(읽지 않은 행은 지우지 않는다).
    func loadRecentFirst(since: Date) async throws -> TaptionDataSnapshot
    /// 미뤄 둔 옛 기록을 읽는다. 미룬 것이 없으면 nil.
    func loadDeferredHistory() async throws -> PlanDeferredHistory?
    /// 앱이 옛 기록을 스냅샷에 합친 뒤 부른다. 그 전까지 저장소는 최근 구간 밖의 행을 지우지 않는다.
    func acknowledgeDeferredHistory() async
    func save(_ snapshot: TaptionDataSnapshot) async throws
    func save(_ snapshot: TaptionDataSnapshot, actualEdit: PlanActualEdit?) async throws
    func actuals(in span: TimeSpan, matching source: [ActualRecord]) async throws -> [ActualRecord]?
    /// 저장 직후 되읽기용: 이 기록 id들이 저장소에 남아 있는지만 확인한다.
    /// 전체 스냅샷을 다시 읽으면 수만 행을 해독하므로, 확인만 필요할 때는 이 좁은 조회를 쓴다.
    func existingActualIDs(_ ids: Set<UUID>) async throws -> Set<UUID>
    func deleteAll() async throws
    func handleMemoryPressure() async
}

extension PlanDataRepository {
    public func loadStartupSnapshot() async throws -> TaptionDataSnapshot? { nil }
    public func loadRecentFirst(since: Date) async throws -> TaptionDataSnapshot { try await load() }
    public func loadDeferredHistory() async throws -> PlanDeferredHistory? { nil }
    public func acknowledgeDeferredHistory() async {}
    public func save(_ snapshot: TaptionDataSnapshot, actualEdit: PlanActualEdit?) async throws {
        try await save(snapshot)
    }
    public func actuals(in span: TimeSpan, matching source: [ActualRecord]) async throws -> [ActualRecord]? { nil }
    /// 기본 구현은 전체를 읽는다. 저장소가 좁은 조회를 지원하면 그쪽이 이긴다.
    public func existingActualIDs(_ ids: Set<UUID>) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        return Set(try await load().actuals.map(\.id)).intersection(ids)
    }
}

extension PlanDataRepository {
    public func deleteAll() async throws {
        try await save(.empty)
    }

    public func handleMemoryPressure() async {}
}
