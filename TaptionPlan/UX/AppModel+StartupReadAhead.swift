import Foundation
import os

/// 앱을 켤 때 구매 확인을 기다리는 동안 저장소를 미리 읽어 둔다(PRF1202A01).
/// 읽은 값은 원래 시작 순서(구매 확인 → 잠금 확인 → 설정 → 기록)에 이르러야 쓰고, 그 전에는 아무 데도 내보내지 않는다.
@MainActor
final class StartupReadAhead {
    let generation: UInt64
    let settings: Task<TaptionDataSnapshot?, Error>
    let records: Task<TaptionDataSnapshot, Error>
    /// 미리 읽기가 끝난 뒤 저장이 끼어들 수 있어 사용 직전에 변경 시각을 다시 확인한다.
    private let loaded = OSAllocatedUnfairLock(initialState: false)
    var hasFinishedRecords: Bool { loaded.withLock { $0 } }

    init(repository: any PlanDataRepository, generation: UInt64) {
        self.generation = generation
        // 설정(행 하나)을 먼저 읽는다. 저장소는 한 번에 하나만 읽으므로 기록 전체 뒤에 서면 설정이 늦어진다.
        // 두 읽기는 본 스레드 밖에서 바로 시작한다(PRF1210A03). 본 스레드에서 시작하게 두면 첫 화면을 그리는
        // 0.3초 동안 시작도 못 하고 기다려, 미리 읽는 뜻이 없었다.
        let settings = Task { @concurrent in try await repository.loadStartupSnapshot() }
        self.settings = settings
        self.records = Task { @concurrent [loaded] in
            _ = try? await settings.value
            try Task.checkCancellation()
            let snapshot = AppModel.inStoredOrder(try await repository.loadRecentFirst(since: AppModel.startupHistoryWindowStart()))
            // 첫 화면을 그리는 동안 메인 액터가 바빠도 읽기 완료를 즉시 알린다.
            loaded.withLock { $0 = true }
            return snapshot
        }
    }

    func cancel() {
        settings.cancel()
        records.cancel()
    }
}

extension AppModel {
    /// 장면이 뜬 뒤 실행당 한 번 부른다. 백그라운드 깨우기에서는 부르지 않는다.
    func beginStartupReadAhead() {
        guard !isBootstrapped, !hasPreparedStartupSettings, !isDeletingUserData,
              startupReadAhead == nil, bootstrapTask == nil, startupSettingsTask == nil,
              TaptionDataDeletionFence.allows(generation: dataDeletionGeneration) else { return }
        #if DEBUG || BENCH
        // 측정 전용: 미리 읽지 않는 옛 순서와 번갈아 잰다.
        if ProcessInfo.processInfo.arguments.contains("-benchNoReadAhead") { return }
        #endif
        beginLastDayRead()
        startupReadAhead = StartupReadAhead(repository: repository, generation: dataDeletionGeneration)
    }

    func discardStartupReadAhead() {
        startupReadAhead?.cancel()
        startupReadAhead = nil
    }

    func startupSettingsSnapshot() async throws -> TaptionDataSnapshot? {
        if let ahead = startupReadAhead, ahead.generation == dataDeletionGeneration {
            let header = try await ahead.settings.value
            // 설정을 기다리는 사이 기록까지 준비됐을 때도 중간 화면을 생략한다.
            return ahead.hasFinishedRecords ? nil : header
        }
        return try await repository.loadStartupSnapshot()
    }

    /// 읽는 중이면 기다리고, 이미 끝났으면 변경 시각이 같은 경우에만 재사용한다.
    func startupRecordsSnapshot() async throws -> TaptionDataSnapshot {
        let ahead = startupReadAhead
        startupReadAhead = nil
        if let ahead, ahead.generation == dataDeletionGeneration {
            let hadFinished = ahead.hasFinishedRecords
            if let snapshot = try? await ahead.records.value {
                if !hadFinished { return snapshot }
                // 이미 다 읽어 둔 값은 그 뒤 저장이 끼지 않았을 때만 쓴다(PRF1210A02). 저장은 머리 행의 시각을 바꾸므로
                // 행 하나만 다시 읽어 확인한다. 다르거나 확인하지 못하면 예전처럼 다시 읽는다.
                if snapshot.updatedAt != .distantPast,
                   let header = try? await repository.loadStartupSnapshot(),
                   header.updatedAt == snapshot.updatedAt {
                    return snapshot
                }
            }
        }
        return await Self.inStoredOrderInBackground(try await repository.loadRecentFirst(since: Self.startupHistoryWindowStart()))
    }

    /// 읽은 실제 기록을 시작 정리가 두는 순서로 맞춘다(PRF1210A03). 저장소의 순번은 기록마다 고정이라 읽은 순서가
    /// 시각 순서와 달랐고, 그래서 켤 때마다 정리 뒤에 오늘 화면을 한 번 더 계산했다(아이폰 11에서 약 0.2초).
    nonisolated static func inStoredOrder(_ snapshot: TaptionDataSnapshot) -> TaptionDataSnapshot {
        var ordered = snapshot
        ordered.actuals.sort(by: TaptionActivityEngineAdapter.isInStoredOrder)
        return ordered
    }

    @concurrent nonisolated private static func inStoredOrderInBackground(_ snapshot: TaptionDataSnapshot) async -> TaptionDataSnapshot {
        inStoredOrder(snapshot)
    }
}

// MARK: 옛 기록 뒤에 읽기 (PRF1210A02)

extension AppModel {
    /// 시작 때 먼저 읽는 장소·층 이동의 구간. 이보다 먼저 시작한 기록은 뒤에서 읽어 합친다.
    nonisolated static let startupHistoryWindowDays = 8

    nonisolated static func startupHistoryWindowStart(now: Date = .now, calendar: Calendar = .current) -> Date {
        #if DEBUG || BENCH
        // 측정 전용: 예전처럼 한 번에 다 읽는 판과 번갈아 잰다.
        if ProcessInfo.processInfo.arguments.contains("-benchFullLoad") { return .distantPast }
        #endif
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -startupHistoryWindowDays, to: today) ?? today
    }

    /// 최근 구간만 든 스냅샷을 넣은 직후 부른다. 미뤄 둔 옛 기록을 읽어 합치고 저장소에 알린다.
    func beginDeferredHistoryLoad() {
        guard historyLoadTask == nil else { return }
        isHistoryComplete = false
        let generation = dataDeletionGeneration
        // 첫 화면이 그려지는 동안에는 기다린다. 수만 건 해석이 오늘 화면 만들기와 겹치면 첫 화면이 그만큼 늦어진다
        // (아이폰 11에서 0.3초). 누가 전체 이력을 기다리기 시작하면 바로 읽는다.
        historyLoadTask = Task(priority: .utility) { [weak self] in
            guard let self else { return false }
            defer { if generation == dataDeletionGeneration { historyLoadTask = nil } }
            for _ in 0..<15 where !isHistoryLoadUrgent && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
            }
            for attempt in 0..<3 {
                do {
                    let history = try await repository.loadDeferredHistory()
                    guard generation == dataDeletionGeneration, !Task.isCancelled else { return false }
                    // 읽기에 실패해 스냅샷을 받지 않는 상태면 합칠 수 없다. 저장소의 구간 보호는 그대로 둔다.
                    guard !repositoryLoadFailed, !isStartupSnapshotPartial else { return false }
                    if let history {
                        guard await mergeDeferredHistory(history, generation: generation) else { return false }
                    }
                    guard generation == dataDeletionGeneration else { return false }
                    isHistoryComplete = true
                    // 합치기 전에 잡아 줄 세운 저장이 남아 있으면, 그 값에는 옛 기록이 없다. 저장소의 구간 보호를
                    // 풀기 전에 그 저장들이 보호 아래에서 끝나게 기다린다. 풀린 뒤에 들어가면 옛 장소·층 이동을
                    // 「지워졌다」고 보고 지운다(CRV1211A01). 이 줄 뒤에 잡히는 저장은 합친 스냅샷이다.
                    if let pending = repositoryWriteTask { _ = await pending.result }
                    guard generation == dataDeletionGeneration else { return false }
                    await repository.acknowledgeDeferredHistory()
                    #if DEBUG || BENCH
                    MapHomePerfBench.stage("history_merged")
                    #endif
                    TaptionPlanDiagnosticsLogger.shared.record(
                        "history_merged",
                        fields: ["places": String(snapshot.places.count), "attempt": String(attempt)]
                    )
                    return true
                } catch {
                    TaptionPlanDiagnosticsLogger.shared.record(
                        "history_load_failed", level: .error,
                        fields: ["error": String(describing: type(of: error)), "attempt": String(attempt)]
                    )
                    try? await Task.sleep(for: .seconds(1 << attempt))
                }
            }
            return false
        }
    }

    /// 전체 이력이 스냅샷에 들어올 때까지 기다린다. 끝내 읽지 못하면 false(부른 쪽은 그 일을 건너뛴다).
    @discardableResult
    func waitForFullHistory() async -> Bool {
        if isHistoryComplete { return true }
        isHistoryLoadUrgent = true
        if historyLoadTask == nil { beginDeferredHistoryLoad() }
        return await historyLoadTask?.value ?? isHistoryComplete
    }

    /// 전체 삭제·복원처럼 스냅샷을 통째로 바꿀 때 부른다.
    func discardDeferredHistoryLoad() {
        historyLoadTask?.cancel()
        historyLoadTask = nil
        historyPlaceRewriteReadings = nil
        isHistoryComplete = true
    }

    /// 합쳤으면 true. 합치는 사이 전체 삭제가 끼었거나 스냅샷을 받지 않는 상태가 되면 false(CRV1211A01).
    private func mergeDeferredHistory(_ history: PlanDeferredHistory, generation: UInt64) async -> Bool {
        var older = history
        let rewriteReadings = historyPlaceRewriteReadings
        historyPlaceRewriteReadings = nil
        if let rewriteReadings {
            older.places = FrequentPlaceResolutionEngine().applying(
                snapshot.settings.frequentPlaces, to: older.places, readings: rewriteReadings
            )
        }
        // 수만 건을 순서대로 끼워 넣는 일은 본 스레드 밖에서 한다. 그 사이 스냅샷이 바뀌었으면 다시 한다.
        var merged: TaptionDataSnapshot?
        for _ in 0..<3 {
            let revision = snapshotRevision
            let candidate = await Self.mergedInBackground(older, into: snapshot)
            guard generation == dataDeletionGeneration, !Task.isCancelled else { return false }
            if revision == snapshotRevision { merged = candidate; break }
        }
        guard generation == dataDeletionGeneration, !repositoryLoadFailed, !isStartupSnapshotPartial else { return false }
        snapshot = merged ?? older.merged(into: snapshot)
        if rewriteReadings != nil { Task { await persist() } }
        return true
    }

    @concurrent private nonisolated static func mergedInBackground(
        _ history: PlanDeferredHistory, into snapshot: TaptionDataSnapshot
    ) async -> TaptionDataSnapshot {
        history.merged(into: snapshot)
    }
}
