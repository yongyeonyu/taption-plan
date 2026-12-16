import Foundation
import TaptionPlanCore
// 저장소 패키지(저장소 actor·열 코덱·`TaptionDataSnapshot`과 저장 모델)를 앱·위젯 전체에 다시 내보낸다.
@_exported import TaptionPlanStore

/// 계획·기록 저장소. `TaptionStoreV2`의 `records` 표에 스냅샷의 모든 항목을 행 하나씩 저장한다.
/// 저장할 때는 직전 상태와 비교해 바뀐 행만 쓰고 사라진 행은 지운다.
actor TaptionStoreRepository: PlanDataRepository {
    /// 스냅샷의 각 배열이 `records` 표에서 갖는 종류 이름과 출처.
    private enum Kind: String, CaseIterable {
        case plan, actual, recordLink, memo, sticker, category, photo
        case calendarEvent, weather, place, travel, floorTransition, yearlyReport
    }

    private struct Header: Codable {
        var schemaVersion: Int
        var updatedAt: Date
        var settings: AppFeatureSettings
    }

    private static let headerKind = "header"
    private static let headerID = "snapshot"

    private let store: TaptionStoreV2
    /// 메모 전용 저장소. 파일만 다르고 표 구조·보호 등급은 본 저장소와 같다.
    /// nil이면(시험용 주입) 예전처럼 본 저장소의 `records` 표에 메모를 둔다.
    private let memoStore: TaptionStoreV2?
    /// 이 저장소 객체가 알고 있는 전역 삭제 세대. 데이터 삭제가 진행 중이거나 그 뒤에 만들어진 세대와 다르면 쓰지 않는다.
    private var deletionGeneration = TaptionDataDeletionFence.currentGeneration()
    /// 마지막으로 저장소와 맞춘 상태: 종류 → id → (순서, 본문 지문).
    /// 본문 자체를 들고 있으면 장소만 8MB가 상주해 지문만 둔다(ARC1103A01).
    private var known: [String: [String: (ord: Int, bodyPrint: Int)]]?
    /// 마지막으로 저장소와 맞춘 스냅샷. 배열이 같으면 그 종류는 항목을 하나도 해시하지 않는다(저장 공간이 같으면 비교가 바로 끝난다).
    private var lastSynced: TaptionDataSnapshot?
    private var nextOrd: [String: Int] = [:]
    /// 마지막으로 저장소와 맞춘 각 항목의 해시: 종류 → id → hashValue. 저장할 때 해시가 같은 항목은 JSON으로 다시 만들지 않는다
    /// (이전에는 저장할 때마다 모든 기록을 JSON으로 만들어 비교해, 기록이 많으면 미확인 활동 하나를 저장하는 데도 몇 초가 걸렸다).
    private var knownHashes: [String: [String: Int]] = [:]
    /// 테스트용: 마지막 초기화 이후 JSON으로 만든 항목 수.
    private var encodedItemCount = 0
    private var saveTail: Task<Void, Error>?
    /// 시작 때 최근 구간만 읽은 종류 → 기준 시각(초). 그보다 먼저 시작한 행은 아직 읽지 않았다(PRF1210A02).
    private var deferredCutoffs: [String: Double] = [:]
    /// 앱이 최근 구간만 든 스냅샷을 쥐고 있는 동안, 종류 → 그 스냅샷이 아는 id.
    /// 여기에 없는 id는 스냅샷에 없어도 지우지 않는다. 앱이 옛 기록을 합쳤다고 알리면 비운다.
    private var windowIDs: [String: Set<String>] = [:]
    /// 시작 때 최근 구간만 읽고 나머지를 미루는 종류. 행이 가장 많고, 오늘 화면에는 최근 것만 쓰인다.
    private static let deferrableKinds: [Kind] = [.place, .floorTransition]
    static let minimumRecentRows = 200
    private var didScheduleIndexPreparation = false

    /// 패키지 저장소의 진단 이벤트를 앱 진단 로그로 잇는다(처음 한 번).
    private static let storeDiagnosticsConnected: Void = TaptionStoreDiagnostics.install { event, fields, metrics in
        TaptionDiagnosticsLog.record(event, level: .notice, fields: fields, metrics: metrics)
    }

    init(store: TaptionStoreV2, memoStore: TaptionStoreV2? = nil) {
        _ = Self.storeDiagnosticsConnected
        self.store = store
        self.memoStore = memoStore
    }

    /// 시작 화면용 가벼운 읽기: 헤더 행 하나(설정·갱신 시각)만 읽어 설정만 담은 스냅샷을 돌려준다.
    /// 모든 행을 읽고 해석하는 `load()`를 기다리지 않고 지도 시작 화면이 먼저 열리게 한다.
    /// 헤더가 없거나 해석할 수 없으면 nil이며, 이때는 `load()`가 정식 결과(또는 오류)를 낸다.
    func loadStartupSnapshot() async throws -> TaptionDataSnapshot? {
        let rows = try await store.records(kind: Self.headerKind)
        guard let body = rows.first(where: { $0.id == Self.headerID })?.body,
              let header = try? Self.decoder().decode(Header.self, from: Data(body.utf8)),
              header.updatedAt != .distantPast else { return nil }
        var startup = TaptionDataSnapshot.empty
        startup.schemaVersion = header.schemaVersion
        startup.updatedAt = header.updatedAt
        startup.settings = header.settings
        return startup
    }

    /// 줄 선 저장을 모두 기다린 뒤 읽는다. 저장 도중 읽으면 비교 기준(`known`)이 그 저장 전 상태로 돌아가
    /// 방금 쓴 행을 다음 저장이 지울 수 있다. 읽기도 같은 줄에 서서 뒤의 저장이 읽기를 앞지르지 않는다(REV1110A04).
    func load() async throws -> TaptionDataSnapshot {
        let previous = saveTail
        let task = Task { [self] in
            _ = try? await previous?.value
            return try await self.loadNow()
        }
        saveTail = Task { _ = try await task.value }
        return try await task.value
    }

    /// 시작용 읽기(PRF1210A02). 장소·층 이동은 `since` 이후에 시작한 행만, 나머지 종류는 전부 읽는다.
    /// 읽지 않은 행은 `loadDeferredHistory()`가 읽을 때까지, 그리고 앱이 합쳤다고 알릴 때까지 저장이 지우지 않는다.
    func loadRecentFirst(since: Date) async throws -> TaptionDataSnapshot {
        let previous = saveTail
        let task = Task { [self] in
            _ = try? await previous?.value
            return try await self.loadNow(recentSince: since)
        }
        saveTail = Task { _ = try await task.value }
        return try await task.value
    }

    /// 미뤄 둔 옛 장소·층 이동을 읽어 비교 기준에 더하고 돌려준다. 미룬 것이 없으면 nil.
    /// 저장과 같은 줄에 서므로 읽는 사이 다른 저장이 끼지 않는다.
    func loadDeferredHistory() async throws -> PlanDeferredHistory? {
        let previous = saveTail
        let task = Task { [self] in
            _ = try? await previous?.value
            return try await self.loadDeferredHistoryNow()
        }
        saveTail = Task { _ = try await task.value }
        return try await task.value
    }

    func acknowledgeDeferredHistory() async {
        // 아직 읽지 않은 옛 기록이 남아 있으면 앱이 합쳤을 리 없다.
        guard deferredCutoffs.isEmpty else { return }
        windowIDs = [:]
        // 읽기를 빠르게 하는 색인을 한가할 때 만들어 둔다. 이미 있으면 바로 끝난다(처음 한 번은 수 초가 걸릴 수 있다).
        guard !didScheduleIndexPreparation else { return }
        didScheduleIndexPreparation = true
        let store = store
        Task(priority: .utility) {
            try? await Task.sleep(for: .seconds(5))
            await store.prepareScanIndexes()
        }
    }

    private func loadDeferredHistoryNow() async throws -> PlanDeferredHistory? {
        let cutoffs = deferredCutoffs
        guard !cutoffs.isEmpty else { return nil }
        let startedAt = Date()
        let rows = try await Self.readRowsBefore(store, cutoffs: cutoffs)
        let readMilliseconds = Date().timeIntervalSince(startedAt) * 1_000
        let state = Self.groupedRecordRows(rows.map { ($0.kind, $0.id, $0.ord, $0.body) })
        async let places = Self.decode(state, .place, as: PlaceStay.self)
        async let floorTransitions = Self.decode(state, .floorTransition, as: FloorTransition.self)
        let decoded = try await (places, floorTransitions)
        // 비교 기준이 있을 때만 더한다. 없으면 다음 저장이 전체를 다시 읽어 기준을 만든다.
        if var merged = known {
            for (kind, entries) in state {
                var previous = merged[kind] ?? [:]
                for (id, entry) in entries { previous[id] = (entry.ord, Self.bodyPrint(entry.body)) }
                merged[kind] = previous
                nextOrd[kind] = max(nextOrd[kind] ?? 0, (entries.values.map(\.ord).max() ?? -1) + 1)
            }
            known = merged
            knownHashes[Kind.place.rawValue, default: [:]].merge(decoded.0.hashes) { _, new in new }
            knownHashes[Kind.floorTransition.rawValue, default: [:]].merge(decoded.1.hashes) { _, new in new }
        }
        lastSynced = nil
        deferredCutoffs = [:]
        #if DEBUG || BENCH
        if ProcessInfo.processInfo.arguments.contains("-autoBenchPerf") {
            print("PRFBENCH repository_history rows=\(rows.count) read_ms=\(Int(readMilliseconds)) total_ms=\(Int(Date().timeIntervalSince(startedAt) * 1_000))")
        }
        #endif
        TaptionDiagnosticsLog.record(
            "repository_history_load",
            metrics: [
                "rows": Double(rows.count), "read_ms": readMilliseconds,
                "total_ms": Date().timeIntervalSince(startedAt) * 1_000,
            ]
        )
        func order(_ kind: Kind) -> [String: Int] { (known?[kind.rawValue] ?? [:]).mapValues(\.ord) }
        return PlanDeferredHistory(
            places: decoded.0.items, floorTransitions: decoded.1.items,
            placeOrder: order(.place), floorTransitionOrder: order(.floorTransition)
        )
    }

    /// 큰 읽기는 저장소 액터 밖에서 따로 연 읽기 연결로 한다(그동안 오늘 경로 읽기가 줄 서지 않는다).
    @concurrent private nonisolated static func readRecentRows(
        _ store: TaptionStoreV2, fullKinds: [String], recentKinds: [String], since: Date
    ) async throws -> TaptionStoreStagedRows {
        try store.readRecentRows(
            fullKinds: fullKinds, recentKinds: recentKinds, since: since, minimumRows: minimumRecentRows
        )
    }

    @concurrent private nonisolated static func readRowsBefore(
        _ store: TaptionStoreV2, cutoffs: [String: Double]
    ) async throws -> [TaptionStoreStagedRows.Row] {
        try store.readRowsBefore(cutoffs: cutoffs)
    }

    private func loadNow(recentSince: Date? = nil) async throws -> TaptionDataSnapshot {
        let readStartedAt = Date()
        let memoKind = Kind.memo.rawValue
        // 스냅샷에 담기는 종류만 읽는다. 같은 `records` 표에 사는 HealthKit 원본 표본은
        // `HealthKitImportStore`가 직접 쓰고 읽으므로 시작 경로에서 읽을 이유가 없다.
        // 실기기 로그: 1,284,890행 중 1,258,394행이 그 표본이었고, 읽기 13,793ms 중
        // 거의 전부가 그것이었다(해독은 89ms). 종류를 걸러 읽으면 26,496행만 남는다.
        let snapshotKinds = Kind.allCases.map(\.rawValue) + [Self.headerKind]
        // 종류별로 다시 묶고 해석할 때 `ord`로 정렬하므로 SQL 정렬은 뺀다(PRF1130A03).
        var sortedRead = false
        #if DEBUG || BENCH
        // 측정 전용(PRF1130A03): 예전 정렬 읽기와 번갈아 잰다.
        sortedRead = ProcessInfo.processInfo.arguments.contains("-benchSortedRead")
        #endif
        var rows: [(kind: String, id: String, ord: Int, body: String)]
        // 메모는 별도 SQLite 연결이다. 이관이 일어난 경우에만 확정 뒤 다시 읽는다.
        async let memoRows = memoStore?.allRecordRows()
        var stagedCutoffs: [String: Double] = [:]
        if let recentSince {
            let recentKinds = Self.deferrableKinds.map(\.rawValue)
            let staged = try await Self.readRecentRows(
                store, fullKinds: snapshotKinds.filter { !recentKinds.contains($0) },
                recentKinds: recentKinds, since: recentSince
            )
            rows = staged.rows.map { ($0.kind, $0.id, $0.ord, $0.body) }
            stagedCutoffs = staged.cutoffs
        } else {
            rows = try await store.allRecordRows(kinds: snapshotKinds, ordered: sortedRead)
        }
        if let memoStore {
            // 메모는 별도 파일에서 읽는다. 옛 파일에 남아 있던 메모는 한 번만 옮긴다(삭제 표시도 함께 옮기고 하드 삭제).
            if rows.contains(where: { $0.kind == memoKind }) {
                _ = try? await memoRows
                let moved = try await store.recordsIncludingDeleted(kind: memoKind)
                // DBG1212A02: 메모 파일에 더 새 행이 있으면 옛 행이 덮지 않게 한다(수정 시각·삭제 표시 비교).
                if !moved.isEmpty { try await memoStore.upsertRecordsKeepingNewer(moved) }
                try await store.deleteRecords(kind: memoKind)
                TaptionDiagnosticsLog.record(
                    "memo_store_migrated",
                    fields: ["moved": String(moved.count)]
                )
                rows.removeAll { $0.kind == memoKind }
                rows += try await memoStore.allRecordRows()
            } else {
                rows += try await memoRows ?? []
            }
        }
        let readMilliseconds = Date().timeIntervalSince(readStartedAt) * 1_000
        let state = Self.groupedRecordRows(rows)
        // 비교 기준은 모든 행을 해석한 뒤에만 정한다. 해석이 중간에 실패했는데 기준이 남으면 다음 저장이
        // 읽지 못한 행을 「스냅샷에 없음」으로 보고 지운다(REV1117A03).
        known = nil
        lastSynced = nil
        knownHashes = [:]
        let loadedKnown = state.mapValues { $0.mapValues { ($0.ord, Self.bodyPrint($0.body)) } }
        // 항목마다 JSONDecoder를 새로 만들면 수만 건을 읽을 때 할당 비용이 그대로 쌓인다.
        let decoder = Self.decoder()
        let decodeStartedAt = Date()
        #if DEBUG || BENCH
        let groupMilliseconds = decodeStartedAt.timeIntervalSince(readStartedAt) * 1_000 - readMilliseconds
        #endif

        guard let headerBody = state[Self.headerKind]?[Self.headerID]?.body else {
            // 헤더 없이 다른 행만 있으면 비정상이다. 빈 스냅샷으로 보고 위에 저장하면 그 행이 지워진다.
            Self.recordLoad(
                rowCount: rows.count,
                state: state,
                readMilliseconds: readMilliseconds,
                decodeMilliseconds: Date().timeIntervalSince(decodeStartedAt) * 1_000
            )
            if state.values.contains(where: { !$0.isEmpty }) { throw RepositoryError.invalidSnapshot }
            known = loadedKnown
            nextOrd = Self.nextOrdinals(for: state)
            deferredCutoffs = [:]
            windowIDs = [:]
            return .empty
        }
        // 헤더를 해석하지 못하면 빈 스냅샷으로 넘기지 않고 실패시킨다(다음 저장이 전부 지우는 것을 막는다).
        let header: Header
        do {
            header = try decoder.decode(Header.self, from: Data(headerBody.utf8))
        } catch {
            throw RepositoryError.invalidSnapshot
        }
        // 종류별 해석은 서로 독립이라 동시에 돌린다. 항목이 수만 건인 장소·기록이 한 코어를 오래 잡지 않는다.
        async let plans = Self.decode(state, .plan, as: PlanRecord.self)
        async let actuals = Self.decode(state, .actual, as: ActualRecord.self)
        async let recordLinks = Self.decode(state, .recordLink, as: RecordLink.self)
        async let memos = Self.decode(state, .memo, as: ActionMemo.self)
        async let stickers = Self.decode(state, .sticker, as: MapSticker.self)
        async let categories = Self.decode(state, .category, as: CategoryDefinition.self)
        async let photos = Self.decode(state, .photo, as: PhotoMoment.self)
        async let calendarEvents = Self.decode(state, .calendarEvent, as: CalendarRecord.self)
        async let weather = Self.decode(state, .weather, as: WeatherContext.self)
        async let places = Self.decode(state, .place, as: PlaceStay.self)
        async let travel = Self.decode(state, .travel, as: TravelSegment.self)
        async let floorTransitions = Self.decode(state, .floorTransition, as: FloorTransition.self)
        async let yearlyReports = Self.decode(state, .yearlyReport, as: YearlyReviewArchive.self)
        let decoded = try await (plans, actuals, recordLinks, memos, stickers, categories, photos,
                                 calendarEvents, weather, places, travel, floorTransitions, yearlyReports)
        var hashes: [String: [String: Int]] = [:]
        func take<T>(_ value: Decoded<T>, _ kind: Kind) -> [T] {
            hashes[kind.rawValue] = value.hashes
            return value.items
        }
        let snapshot = TaptionDataSnapshot(
            schemaVersion: header.schemaVersion,
            updatedAt: header.updatedAt,
            plans: take(decoded.0, .plan),
            actuals: take(decoded.1, .actual),
            recordLinks: take(decoded.2, .recordLink),
            memos: take(decoded.3, .memo),
            stickers: take(decoded.4, .sticker),
            categories: take(decoded.5, .category),
            photos: take(decoded.6, .photo),
            calendarEvents: take(decoded.7, .calendarEvent),
            weather: take(decoded.8, .weather),
            places: take(decoded.9, .place),
            travel: take(decoded.10, .travel),
            floorTransitions: take(decoded.11, .floorTransition),
            yearlyReports: take(decoded.12, .yearlyReport),
            settings: header.settings
        )
        known = loadedKnown
        nextOrd = Self.nextOrdinals(for: state)
        knownHashes = hashes
        lastSynced = snapshot
        if recentSince != nil {
            // 받는 쪽은 최근 구간만 든 스냅샷으로 저장한다. 이 스냅샷이 아는 id만 지울 수 있게 적어 둔다.
            deferredCutoffs = stagedCutoffs
            windowIDs = Dictionary(uniqueKeysWithValues: stagedCutoffs.keys.map { ($0, Set(state[$0]?.keys.map { $0 } ?? [])) })
        } else if windowIDs.isEmpty {
            deferredCutoffs = [:]
        }
        // 최근 구간만 쥔 앱이 아직 옛 기록을 합치지 않았으면, 전체를 다시 읽었어도 미뤄 둔 읽기와 구간 표시는 남긴다.
        #if DEBUG || BENCH
        if ProcessInfo.processInfo.arguments.contains("-autoBenchPerf") {
            print("PRFBENCH repository rows=\(rows.count) read_ms=\(Int(readMilliseconds)) group_ms=\(Int(groupMilliseconds)) decode_ms=\(Int(Date().timeIntervalSince(decodeStartedAt) * 1_000)) mb=\(rows.reduce(0) { $0 + $1.body.utf8.count } / 1_048_576)")
            // 종류별 행 수·본문 크기(숫자만). 시작 읽기에서 무엇이 큰지 본다.
            for (kind, items) in state.sorted(by: { $0.key < $1.key }) {
                print("PRFBENCH repository_kind \(kind)_rows=\(items.count) \(kind)_kb=\(items.values.reduce(0) { $0 + $1.body.utf8.count } / 1_024)")
            }
        }
        #endif
        Self.recordLoad(
            rowCount: rows.count,
            state: state,
            readMilliseconds: readMilliseconds,
            decodeMilliseconds: Date().timeIntervalSince(decodeStartedAt) * 1_000
        )
        return snapshot
    }

    /// 저장 직후 확인용. `actual` 종류만 읽어(수백 행) 2만 행대 전체 재적재를 피한다.
    /// 지워지지 않은 행만 돌려주므로, 저장이 반영되지 않았으면 빈 결과가 나온다.
    func existingActualIDs(_ ids: Set<UUID>) async throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        let stored = Set(try await store.records(kind: Kind.actual.rawValue).map(\.id))
        return Set(ids.map { "\($0)" }.filter(stored.contains).compactMap(UUID.init(uuidString:)))
    }

    /// 시작 적재 비용을 읽기와 해석으로 나눠 남긴다. 본문·좌표는 남기지 않고 행 수와 시간만 기록한다.
    private nonisolated static func recordLoad(
        rowCount: Int,
        state: [String: [String: (ord: Int, body: String)]],
        readMilliseconds: Double,
        decodeMilliseconds: Double
    ) {
        let summary = state
            .mapValues(\.count)
            .sorted { $0.value > $1.value }
            .prefix(4)
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ",")
        TaptionDiagnosticsLog.record(
            "repository_local_load",
            fields: ["kinds": summary],
            metrics: [
                "rows": Double(rowCount),
                "kind_count": Double(state.count),
                "read_ms": readMilliseconds,
                "decode_ms": decodeMilliseconds,
                "total_ms": readMilliseconds + decodeMilliseconds,
            ]
        )
    }

    /// 한 종류의 행을 순서대로 해석하고 값 해시를 함께 만든다. 해시는 저장할 때 바뀌지 않은 항목을
    /// 다시 JSON으로 만들지 않는 기준이다.
    private struct Decoded<T: Sendable>: Sendable {
        var items: [T]
        var hashes: [String: Int]
    }

    /// 읽은 행을 종류 → id → (순서, 본문)으로 묶는다. 해석 작업들이 이 값을 나눠 읽는다.
    private nonisolated static func groupedRecordRows(
        _ rows: [(kind: String, id: String, ord: Int, body: String)]
    ) -> [String: [String: (ord: Int, body: String)]] {
        var state: [String: [String: (ord: Int, body: String)]] = [:]
        for row in rows {
            state[row.kind, default: [:]][row.id] = (row.ord, row.body)
        }
        return state
    }

    /// 본문 바이트의 지문. 값이 프로세스마다 달라 메모리에서만 쓴다.
    private nonisolated static func bodyPrint(_ body: String) -> Int {
        var body = body
        return body.withUTF8 { bytes in
            var hasher = Hasher()
            hasher.combine(bytes: UnsafeRawBufferPointer(bytes))
            return hasher.finalize()
        }
    }

    private nonisolated static func nextOrdinals(
        for state: [String: [String: (ord: Int, body: String)]]
    ) -> [String: Int] {
        var next: [String: Int] = [:]
        for (kind, entries) in state {
            next[kind] = (entries.values.map(\.ord).max() ?? -1) + 1
        }
        return next
    }

    private nonisolated static func decode<T: Decodable & Hashable & Sendable>(
        _ state: [String: [String: (ord: Int, body: String)]],
        _ kind: Kind,
        as type: T.Type
    ) async throws -> Decoded<T> {
        // 같은 순서가 같은 결과를 내도록 ord가 같으면 id로 가른다(예전 SQL `ORDER BY kind, ord, id`와 같다).
        let ordered = (state[kind.rawValue] ?? [:]).sorted {
            $0.value.ord != $1.value.ord ? $0.value.ord < $1.value.ord : $0.key < $1.key
        }
        // 장소처럼 수만 건인 종류는 덩이로 나눠 동시에 해석한다(PRF1130A03, 아이폰 11에서 한 작업이 약 0.5초를 잡았다).
        let chunkCount = ordered.count >= parallelDecodeThreshold
            ? min(parallelDecodeChunks, ordered.count / (parallelDecodeThreshold / parallelDecodeChunks)) : 1
        guard chunkCount > 1 else { return try decodeChunk(ordered[...], as: type) }
        let size = (ordered.count + chunkCount - 1) / chunkCount
        let parts = try await withThrowingTaskGroup(of: (Int, Decoded<T>).self) { group in
            for index in 0..<chunkCount {
                let slice = ordered[min(index * size, ordered.count)..<min((index + 1) * size, ordered.count)]
                group.addTask { (index, try decodeChunk(slice, as: type)) }
            }
            var parts: [(Int, Decoded<T>)] = []
            for try await part in group { parts.append(part) }
            return parts.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var items: [T] = []
        items.reserveCapacity(ordered.count)
        var hashes: [String: Int] = [:]
        hashes.reserveCapacity(ordered.count)
        for part in parts {
            items += part.items
            hashes.merge(part.hashes) { first, _ in first }
        }
        return Decoded(items: items, hashes: hashes)
    }

    static let parallelDecodeThreshold = 4_096
    static let parallelDecodeChunks = 4

    private nonisolated static func decodeChunk<T: Decodable & Hashable & Sendable>(
        _ entries: ArraySlice<(key: String, value: (ord: Int, body: String))>,
        as type: T.Type
    ) throws -> Decoded<T> {
        let decoder = decoder()
        var items: [T] = []
        items.reserveCapacity(entries.count)
        var hashes: [String: Int] = [:]
        hashes.reserveCapacity(entries.count)
        for entry in entries {
            let item = try decoder.decode(T.self, from: Data(entry.value.body.utf8))
            items.append(item)
            hashes[entry.key] = item.hashValue
        }
        return Decoded(items: items, hashes: hashes)
    }

    /// 저장은 한 번에 하나씩 순서대로 처리한다(await 사이에 다른 저장이 끼어들면 비교 기준이 어긋난다).
    func save(_ snapshot: TaptionDataSnapshot) async throws {
        guard TaptionDataDeletionFence.allows(generation: deletionGeneration) else {
            throw RepositoryError.staleGeneration
        }
        let previous = saveTail
        let task = Task { [self] in
            _ = try? await previous?.value
            // 쓰기 트랜잭션을 연 채 서스펜드되면 시스템이 0xdead10cc로 앱을 종료한다.
            // 만료 전에 끝내거나 취소하도록 백그라운드 시간을 확보한 뒤 쓴다.
            try await TaptionRepositoryBackgroundExecution.run {
                try await self.performSave(snapshot)
            }
        }
        saveTail = task
        try await task.value
    }

    private func performSave(_ snapshot: TaptionDataSnapshot) async throws {
        // 순서를 기다리는 사이에 데이터 삭제가 일어났을 수 있으므로 다시 확인한다.
        guard TaptionDataDeletionFence.allows(generation: deletionGeneration) else {
            throw RepositoryError.staleGeneration
        }
        if known == nil { _ = try await loadNow() }
        var upserts: [TaptionStoreRecord] = []
        var deletes: [(kind: String, id: String)] = []
        /// 메모는 별도 파일에 쓴다(파일이 다르면 한 트랜잭션으로 묶을 수 없다).
        var memoUpserts: [TaptionStoreRecord] = []
        var memoDeletes: [(kind: String, id: String)] = []
        var newKnown = known ?? [:]
        var newHashes = knownHashes
        // 바뀐 항목마다 JSONEncoder를 새로 만들지 않고 한 번만 만든다.
        let encoder = Self.encoder()

        func sync<T: Encodable & Identifiable & Hashable>(_ kind: Kind, _ items: [T], _ synced: [T]?) throws {
            // 지난 저장과 같은 자리·같은 id인 채 내용만 바뀐 항목을 한 번 훑어 찾는다(PRF1209A01).
            // 이동 중에는 수만 건 가운데 오늘 것 한두 건만 바뀌는데, 예전에는 그때마다 모든 항목의 id 글자열과
            // 해시를 다시 만들었다. 자리가 어긋났으면(더하기·지우기·순서 바뀜) 아래의 전체 비교로 간다.
            // 지난 저장과 같은 배열이면(버퍼가 같으면 바로 끝난다) 볼 것이 없다.
            if let synced, synced == items { return }
            var changedOnly: [T]?
            if let synced, synced.count == items.count {
                var changed: [T] = []
                var aligned = true
                for index in items.indices where synced[index] != items[index] {
                    guard synced[index].id == items[index].id else { aligned = false; break }
                    changed.append(items[index])
                }
                if aligned {
                    if changed.isEmpty { return }
                    changedOnly = changed
                }
            }
            let goesToMemoStore = kind == .memo && memoStore != nil
            var previous = newKnown[kind.rawValue] ?? [:]
            var hashes = newHashes[kind.rawValue] ?? [:]
            var seen = Set<String>()
            if changedOnly == nil { seen.reserveCapacity(items.count) }
            for item in changedOnly ?? items {
                let id = "\(item.id)"
                if changedOnly == nil { seen.insert(id) }
                let hash = item.hashValue
                // 저장소와 맞춘 뒤 바뀌지 않은 항목은 JSON으로 다시 만들지 않는다.
                if hashes[id] == hash, previous[id] != nil { continue }
                let body = try Self.encode(item, using: encoder)
                encodedItemCount += 1
                hashes[id] = hash
                let bodyPrint = Self.bodyPrint(body)
                if let existing = previous[id], existing.bodyPrint == bodyPrint { continue }
                let ord = previous[id]?.ord ?? takeOrd(kind.rawValue)
                if windowIDs[kind.rawValue] != nil { windowIDs[kind.rawValue]?.insert(id) }
                previous[id] = (ord, bodyPrint)
                let record = Self.record(kind: kind.rawValue, id: id, ord: ord, body: body,
                                         updatedAt: snapshot.updatedAt)
                if goesToMemoStore { memoUpserts.append(record) } else { upserts.append(record) }
            }
            // 자리가 그대로면 지워진 것이 없다.
            // 앱이 최근 구간만 쥔 동안에는 그 구간이 아는 id만 지운다(읽지 않은 옛 행을 「없음」으로 보지 않게).
            let window = windowIDs[kind.rawValue]
            for id in previous.keys where changedOnly == nil && !seen.contains(id) {
                if let window, !window.contains(id) { continue }
                previous[id] = nil
                hashes[id] = nil
                if goesToMemoStore { memoDeletes.append((kind.rawValue, id)) }
                else { deletes.append((kind.rawValue, id)) }
            }
            newKnown[kind.rawValue] = previous
            newHashes[kind.rawValue] = hashes
        }

        try sync(.plan, snapshot.plans, lastSynced?.plans)
        try sync(.actual, snapshot.actuals, lastSynced?.actuals)
        try sync(.recordLink, snapshot.recordLinks, lastSynced?.recordLinks)
        try sync(.memo, snapshot.memos, lastSynced?.memos)
        try sync(.sticker, snapshot.stickers, lastSynced?.stickers)
        try sync(.category, snapshot.categories, lastSynced?.categories)
        try sync(.photo, snapshot.photos, lastSynced?.photos)
        try sync(.calendarEvent, snapshot.calendarEvents, lastSynced?.calendarEvents)
        try sync(.weather, snapshot.weather, lastSynced?.weather)
        try sync(.place, snapshot.places, lastSynced?.places)
        try sync(.travel, snapshot.travel, lastSynced?.travel)
        try sync(.floorTransition, snapshot.floorTransitions, lastSynced?.floorTransitions)
        try sync(.yearlyReport, snapshot.yearlyReports, lastSynced?.yearlyReports)

        let header = Header(
            schemaVersion: snapshot.schemaVersion, updatedAt: snapshot.updatedAt, settings: snapshot.settings
        )
        let headerBody = try Self.encode(header, using: encoder)
        let headerPrint = Self.bodyPrint(headerBody)
        if newKnown[Self.headerKind]?[Self.headerID]?.bodyPrint != headerPrint {
            upserts.append(Self.record(kind: Self.headerKind, id: Self.headerID, ord: 0, body: headerBody,
                                       updatedAt: snapshot.updatedAt))
            newKnown[Self.headerKind] = [Self.headerID: (0, headerPrint)]
        }

        try await store.applyRecordChanges(upserts: upserts, deletes: deletes, deletedAt: Date())
        if let memoStore, !memoUpserts.isEmpty || !memoDeletes.isEmpty {
            try await memoStore.applyRecordChanges(
                upserts: memoUpserts,
                deletes: memoDeletes,
                deletedAt: Date()
            )
        }
        known = newKnown
        knownHashes = newHashes
        lastSynced = snapshot
    }

    /// 위젯·Live Activity 명령용 좁은 길(PRF1209A02). 계획·실제 기록·일정·분류·날씨와 `window`에 겹치는
    /// 장소·이동만 읽어 `transform`에 넘기고, 바뀐 계획·실제 기록 행과 머리 행만 쓴다.
    ///
    /// 예전에는 버튼 한 번에 전체(장소 수만 건 포함)를 읽고 통째로 비교해 썼다. 확장 프로세스는 메모리 한도가 낮아
    /// 기록이 쌓이면 느리고 위험했다. 돌려주는 스냅샷은 읽은 종류만 담으므로 `save`에 넘기면 안 된다.
    func updatePlansNarrowly(
        window: TimeSpan,
        _ transform: @escaping @Sendable (TaptionDataSnapshot) throws -> TaptionDataSnapshot
    ) async throws -> TaptionDataSnapshot {
        guard TaptionDataDeletionFence.allows(generation: deletionGeneration) else {
            throw RepositoryError.staleGeneration
        }
        let previous = saveTail
        let task = Task { [self] in
            _ = try? await previous?.value
            return try await TaptionRepositoryBackgroundExecution.run {
                try await self.performNarrowPlanUpdate(window: window, transform)
            }
        }
        saveTail = Task { _ = try await task.value }
        return try await task.value
    }

    private func performNarrowPlanUpdate(
        window: TimeSpan,
        _ transform: @Sendable (TaptionDataSnapshot) throws -> TaptionDataSnapshot
    ) async throws -> TaptionDataSnapshot {
        guard TaptionDataDeletionFence.allows(generation: deletionGeneration) else {
            throw RepositoryError.staleGeneration
        }
        let kinds: [Kind] = [.plan, .actual, .calendarEvent, .category, .weather]
        let state = Self.groupedRecordRows(
            try await store.allRecordRows(kinds: kinds.map(\.rawValue) + [Self.headerKind], ordered: false)
        )
        let decoder = Self.decoder()
        guard let headerBody = state[Self.headerKind]?[Self.headerID]?.body,
              let header = try? decoder.decode(Header.self, from: Data(headerBody.utf8)) else {
            throw RepositoryError.invalidSnapshot
        }
        func windowed<T: Decodable>(_ kind: Kind, as type: T.Type) async throws -> [T] {
            try await store.recordBodiesOverlapping(kind: kind.rawValue, start: window.start, end: window.end)
                .map { try decoder.decode(T.self, from: Data($0.utf8)) }
        }
        var source = TaptionDataSnapshot.empty
        source.schemaVersion = header.schemaVersion
        source.updatedAt = header.updatedAt
        source.settings = header.settings
        source.plans = try await Self.decode(state, .plan, as: PlanRecord.self).items
        source.actuals = try await Self.decode(state, .actual, as: ActualRecord.self).items
        source.calendarEvents = try await Self.decode(state, .calendarEvent, as: CalendarRecord.self).items
        source.categories = try await Self.decode(state, .category, as: CategoryDefinition.self).items
        source.weather = try await Self.decode(state, .weather, as: WeatherContext.self).items
        source.places = try await windowed(.place, as: PlaceStay.self)
        source.travel = try await windowed(.travel, as: TravelSegment.self)

        let updated = try transform(source)
        let encoder = Self.encoder()
        var upserts: [TaptionStoreRecord] = []
        var deletes: [(kind: String, id: String)] = []
        var written: [(kind: String, id: String, ord: Int, bodyPrint: Int, hash: Int)] = []
        func diff<T: Encodable & Identifiable & Hashable>(_ kind: Kind, _ old: [T], _ new: [T]) throws {
            let stored = state[kind.rawValue] ?? [:]
            let oldByID = Dictionary(old.map { ("\($0.id)", $0) }, uniquingKeysWith: { first, _ in first })
            var nextOrdinal = (stored.values.map(\.ord).max() ?? -1) + 1
            var kept = Set<String>()
            for item in new {
                let id = "\(item.id)"
                kept.insert(id)
                if oldByID[id] == item { continue }
                let body = try Self.encode(item, using: encoder)
                let ord: Int
                if let existing = stored[id]?.ord { ord = existing } else { ord = nextOrdinal; nextOrdinal += 1 }
                upserts.append(Self.record(kind: kind.rawValue, id: id, ord: ord, body: body,
                                           updatedAt: updated.updatedAt))
                written.append((kind.rawValue, id, ord, Self.bodyPrint(body), item.hashValue))
            }
            for id in oldByID.keys where !kept.contains(id) { deletes.append((kind.rawValue, id)) }
        }
        try diff(.plan, source.plans, updated.plans)
        try diff(.actual, source.actuals, updated.actuals)
        let newHeader = Header(
            schemaVersion: updated.schemaVersion, updatedAt: updated.updatedAt, settings: updated.settings
        )
        let newHeaderBody = try Self.encode(newHeader, using: encoder)
        if newHeaderBody != headerBody {
            upserts.append(Self.record(kind: Self.headerKind, id: Self.headerID, ord: 0, body: newHeaderBody,
                                       updatedAt: updated.updatedAt))
        }
        try await store.applyRecordChanges(upserts: upserts, deletes: deletes, deletedAt: Date())
        // 이 객체가 전체를 읽어 둔 적이 있으면 방금 쓴 행만 비교 기준에 맞춘다. 스냅샷 통째 비교는 못 쓰게 비운다.
        if known != nil {
            for row in written {
                known?[row.kind, default: [:]][row.id] = (row.ord, row.bodyPrint)
                knownHashes[row.kind, default: [:]][row.id] = row.hash
                nextOrd[row.kind] = max(nextOrd[row.kind] ?? 0, row.ord + 1)
            }
            for row in deletes {
                known?[row.kind]?[row.id] = nil
                knownHashes[row.kind]?[row.id] = nil
            }
            if newHeaderBody != headerBody {
                known?[Self.headerKind] = [Self.headerID: (0, Self.bodyPrint(newHeaderBody))]
            }
            lastSynced = nil
        }
        return updated
    }

    func deleteAll() async throws {
        try await store.deleteAllRecords()
        if let memoStore { try await memoStore.deleteAllRecords() }
        known = [:]
        knownHashes = [:]
        lastSynced = nil
        nextOrd = [:]
        deferredCutoffs = [:]
        windowIDs = [:]
        deletionGeneration = TaptionDataDeletionFence.currentGeneration()
    }

    func handleMemoryPressure() async {
        // 큰 값(마지막 스냅샷·해시)만 버린다. 행 지문(`known`)까지 버리면 다음 저장이 저장소를 다시 읽어
        // 이 저장소가 본 적 없는 다른 쪽 쓰기를 「스냅샷에 없음」으로 지운다(REV1117A03).
        knownHashes = [:]
        lastSynced = nil
    }

    func resetEncodedItemCountForTesting() { encodedItemCount = 0 }
    func encodedItemCountForTesting() -> Int { encodedItemCount }

    private func takeOrd(_ kind: String) -> Int {
        let value = nextOrd[kind] ?? 0
        nextOrd[kind] = value + 1
        return value
    }

    // MARK: 변환

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    private static func encode<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try encoder().encode(value), as: UTF8.self)
    }

    /// 여러 항목을 같은 인코더로 연속 변환한다.
    private static func encode<T: Encodable>(_ value: T, using encoder: JSONEncoder) throws -> String {
        String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    /// 본문 JSON에서 시각·출처를 뽑아 열에 채운다(분석용). 못 찾으면 비워 둔다.
    private static func record(
        kind: String, id: String, ord: Int, body: String, updatedAt: Date
    ) -> TaptionStoreRecord {
        let object = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] ?? [:]
        func seconds(_ key: String, in dictionary: [String: Any]) -> Date? {
            (dictionary[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        }
        let span = object["span"] as? [String: Any]
        let start = seconds("startedAt", in: object) ?? span.flatMap { seconds("start", in: $0) }
            ?? seconds("occurredAt", in: object) ?? seconds("capturedAt", in: object)
            ?? seconds("start", in: object) ?? seconds("date", in: object)
        let end = seconds("endedAt", in: object) ?? span.flatMap { seconds("end", in: $0) }
            ?? seconds("end", in: object)
        let origin: TaptionStoreRecord.Origin
        switch kind {
        case "place", "travel", "weather", "floorTransition", "yearlyReport": origin = .auto
        case "photo", "calendarEvent": origin = .imported
        case "actual":
            origin = (object["manuallyCorrected"] as? Bool) == true || (object["source"] as? String) == "manual"
                ? .user : .auto
        default: origin = .user
        }
        return TaptionStoreRecord(
            id: id, kind: kind, start: start, end: end, updatedAt: updatedAt, origin: origin,
            ord: ord, body: body
        )
    }
}

extension TaptionStoreRepository {
    /// 위젯 등 확장이 앱과 같은 파일(앱 그룹 컨테이너의 `taption-store.sqlite`)을 연다.
    static func appGroup(fileManager: FileManager = .default) throws -> TaptionStoreRepository {
        guard let directory = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: TaptionPlanSharedContainer.appGroupIdentifier
        ) else { throw RepositoryError.appGroupUnavailable }
        let store = try TaptionStoreV2.shared(at: directory.appendingPathComponent(TaptionStoreV2.fileName))
        let memoStore = try TaptionStoreV2.shared(
            at: directory.appendingPathComponent(TaptionStoreV2.memoFileName)
        )
        return TaptionStoreRepository(store: store, memoStore: memoStore)
    }

    /// 메모 저장소(백업 엔진이 메모 행을 함께 담을 때 쓴다).
    nonisolated var memos: TaptionStoreV2? { memoStore }
}
