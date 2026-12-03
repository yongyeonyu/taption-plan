import Foundation

/// 앱을 켤 때 구매 확인을 기다리는 동안 저장소를 미리 읽어 둔다(PRF1202A01).
/// 읽은 값은 원래 시작 순서(구매 확인 → 잠금 확인 → 설정 → 기록)에 이르러야 쓰고, 그 전에는 아무 데도 내보내지 않는다.
@MainActor
final class StartupReadAhead {
    let generation: UInt64
    let settings: Task<TaptionDataSnapshot?, Error>
    let records: Task<TaptionDataSnapshot, Error>
    /// 다 읽은 뒤에 저장이 끼어들 수 있으므로, 쓸 때까지 아직 읽는 중인 것만 쓴다.
    private(set) var hasFinishedRecords = false

    init(repository: any PlanDataRepository, generation: UInt64) {
        self.generation = generation
        // 설정(행 하나)을 먼저 읽는다. 저장소는 한 번에 하나만 읽으므로 기록 전체 뒤에 서면 설정이 늦어진다.
        let settings = Task { try await repository.loadStartupSnapshot() }
        self.settings = settings
        let records = Task {
            _ = try? await settings.value
            try Task.checkCancellation()
            return try await repository.load()
        }
        self.records = records
        Task { [weak self] in
            _ = await records.result
            self?.hasFinishedRecords = true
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
            return try await ahead.settings.value
        }
        return try await repository.loadStartupSnapshot()
    }

    /// 미리 읽기가 아직 돌고 있으면 그 결과를 기다리고, 없거나 이미 끝났으면 지금 다시 읽는다.
    func startupRecordsSnapshot() async throws -> TaptionDataSnapshot {
        let ahead = startupReadAhead
        startupReadAhead = nil
        if let ahead, ahead.generation == dataDeletionGeneration, !ahead.hasFinishedRecords,
           let snapshot = try? await ahead.records.value {
            return snapshot
        }
        return try await repository.load()
    }
}
