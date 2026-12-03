import Foundation

/// 저장해 둔 「오늘」로 홈을 먼저 열기(PRF1202A01). 저장본으로는 어떤 기록도 쓰거나 고치지 않는다.
extension AppModel {
    /// 앱 잠금을 쓰면 하루 파일을 만들지도 읽지도 않는다.
    var keepsNoLastDay: Bool {
        securityStatus.settings.lockOnLaunch || securityStatus.settings.lockOnForeground || isAppLocked
    }

    func beginLastDayRead() {
        guard let lastDayStore, lastDayReadTask == nil else { return }
        guard !keepsNoLastDay else {
            dropLastDay()
            return
        }
        lastDayReadTask = Task { await lastDayStore.read() }
    }

    /// 설정(머리글)을 읽은 뒤에만 부른다. 원본이 그 뒤로 바뀌었으면 nil이고, 지금처럼 전부 읽는다.
    func lastDayPreview(for date: Date) async -> PlanDayDataSnapshot? {
        guard let lastDayReadTask else { return nil }
        self.lastDayReadTask = nil
        let generation = dataDeletionGeneration
        guard let entry = await lastDayReadTask.value,
              !isBootstrapped, hasPreparedStartupSettings, !keepsNoLastDay,
              generation == dataDeletionGeneration, allowsRepositoryLoadAttempt(),
              entry.matches(day: date, sourceUpdatedAt: snapshot.updatedAt, deletionGeneration: generation)
        else { return nil }
        hasStartupDayPreview = true
        return entry.snapshot(sourceRevision: dayProjectionRevision)
    }

    /// 화면이 뒤로 갈 때 부른다. 하루 캐시를 비우기 전에 오늘 것을 하나 쥐어 둔다.
    func keepTodayForLastDay() async {
        guard lastDayStore != nil, !keepsNoLastDay,
              let today = await cachedPlanDayDataSnapshot(for: .now), today.isComplete else { return }
        lastDayToKeep = today
    }

    /// 저장이 끝난 뒤 부른다. 저장할 때마다 머리글 시각이 바뀌므로 그때마다 맞춰 쓰되 20초에 한 번만 쓴다.
    func writeLastDayIfNeeded(force: Bool = false) async {
        guard let lastDayStore, let kept = lastDayToKeep, isSceneInBackground, !keepsNoLastDay,
              acceptsDataMutation(), Calendar.autoupdatingCurrent.isDateInToday(kept.day) else { return }
        if !force, let lastDayWrittenAt, Date.now.timeIntervalSince(lastDayWrittenAt) < 20 { return }
        lastDayWrittenAt = .now
        activeDataMutationCount += 1
        defer { activeDataMutationCount -= 1 }
        let generation = dataDeletionGeneration, revision = dayProjectionRevision, source = snapshot
        guard let rebased = await Self.rebasedLastDay(kept, revision: revision, source: source),
              generation == dataDeletionGeneration else { return }
        let entry = LastDayStore.Entry(rebased, sourceUpdatedAt: source.updatedAt, deletionGeneration: generation)
        let written = await lastDayStore.write(entry)
        // 쓰는 사이에 앱 잠금을 켰으면 남기지 않는다.
        if keepsNoLastDay { try? await lastDayStore.remove() }
        TaptionDiagnosticsLog.record("last_day_written", fields: ["written": String(written)])
    }

    func dropLastDay() {
        lastDayReadTask = nil
        lastDayToKeep = nil
        guard let lastDayStore else { return }
        Task { try? await lastDayStore.remove() }
    }

    @concurrent private static func rebasedLastDay(
        _ kept: PlanDayDataSnapshot, revision: UInt64, source: TaptionDataSnapshot
    ) async -> PlanDayDataSnapshot? {
        try? PlanDayDataSnapshot.rebase(from: kept, date: kept.day, sourceRevision: revision, source: source,
            cancellationCheck: { try Task.checkCancellation() })
    }
}
