import Foundation
import TaptionPlanCore

extension AppModel {
    /// 메모 입력의 유일한 입구. 계획도 기록도 고르지 않고 순간만 받는다.
    /// `memoIDs` 가 비어 있지 않으면 그 자리에 이미 있던 메모를 펼친다.
    func openMemoEntry(at instant: Date, memoIDs: [UUID] = []) {
        memoEntry = MemoEntry(occurredAt: instant, memoIDs: memoIDs)
    }

    func closeMemoEntry() {
        memoEntry = nil
    }

    /// 메모가 놓일 순간을 옮긴다. 손가락으로만 움직이므로 키보드는 메모 글에만
    /// 쓰인다.
    func moveMemoEntry(to instant: Date) {
        guard memoEntry?.occurredAt != instant else { return }
        memoEntry?.occurredAt = instant
    }

    var memoEntryMemos: [ActionMemo] {
        guard let memoEntry, !memoEntry.memoIDs.isEmpty else { return [] }
        let ids = Set(memoEntry.memoIDs)
        return snapshot.memos
            .filter { ids.contains($0.id) }
            .sorted { $0.occurredAt < $1.occurredAt }
    }

    /// 시간표 메모 줄이 읽는 값. 항목에 붙은 메모도 결국 한 순간에 놓이므로
    /// 줄 하나가 그 기간의 메모를 전부 보여 준다.
    func timelineMemos(in span: TimeSpan) -> [ActionMemo] {
        snapshot.memos.filter {
            $0.occurredAt >= span.start && $0.occurredAt < span.end
        }
    }

    @discardableResult
    func addMemoAtEntryInstant(text: String, kind: MemoKind) -> UUID? {
        guard let entry = memoEntry,
              let id = addMemo(
                  text: text,
                  kind: kind,
                  categoryID: MemoTimelineEngine.categoryID,
                  on: entry.occurredAt,
                  syncLedger: true
              ) else {
            return nil
        }
        memoEntry?.memoIDs.append(id)
        return id
    }

    func addAttachmentMemoAtEntryInstant(
        kind: MemoKind,
        attachmentKind: AttachmentKind,
        localIdentifier: String,
        text: String? = nil
    ) {
        guard acceptsDataMutation() else { return }
        guard let entry = memoEntry else { return }
        let fallbackText = attachmentKind == .photo ? "사진 메모" : "음성 메모"
        guard let memoText = validatedMemoText(text ?? fallbackText) else {
            return
        }
        let memo = ActionMemo(
            categoryID: MemoTimelineEngine.categoryID,
            occurredAt: entry.occurredAt,
            kind: kind,
            text: memoText,
            attachments: [
                MemoAttachment(
                    kind: attachmentKind,
                    localIdentifier: localIdentifier
                ),
            ]
        )
        snapshot.memos.append(memo)
        memoEntry?.memoIDs.append(memo.id)
        Task { await persist() }
    }

    /// 알람 판정용: 선택한 날짜(오늘)의 센서 측정. 읽지 못하면 빈 배열.
    func readingsForAlarmCheck(on day: Date) async -> [SensorReading] {
        guard let sensorService else { return [] }
        let start = Calendar.autoupdatingCurrent.startOfDay(for: day)
        let end = Calendar.autoupdatingCurrent.date(byAdding: .day, value: 1, to: start) ?? start
        return (try? await sensorService.archivedReadings(in: TimeSpan(start: start, end: end))) ?? []
    }

    /// 메모(지도·일반 편집 화면)에 음성 파일을 오디오 첨부로 붙인다.
    func attachAudio(toMemo memoID: UUID, localIdentifier: String) {
        guard acceptsDataMutation() else { return }
        guard let index = snapshot.memos.firstIndex(where: { $0.id == memoID }) else { return }
        // 받아쓰기 녹음은 임시 폴더에 생긴다. 시스템이 지우기 전에 앱 폴더로 옮겨 붙인다.
        let path = VoiceMemoStorage.liveDirectory().map { VoiceMemoStorage.kept(localIdentifier, directory: $0) }
        snapshot.memos[index].attachments.append(
            MemoAttachment(kind: .audio, localIdentifier: path ?? localIdentifier)
        )
        Task { await persist() }
    }

    /// 기존 음성 첨부를 앱 폴더로 옮기거나(임시 폴더) 지금 경로로 고친다(앱 컨테이너가 바뀐 경우).
    /// 파일마다 한 번만 옮기고, 바뀐 것이 있으면 `true`. 첨부 경로 문자열 말고는 바꾸지 않는다.
    @discardableResult
    func keepVoiceMemoFiles(
        directory: URL? = VoiceMemoStorage.liveDirectory(),
        temporary: URL = FileManager.default.temporaryDirectory
    ) -> Bool {
        guard let directory else { return false }
        var changed = false
        for memoIndex in snapshot.memos.indices {
            for index in snapshot.memos[memoIndex].attachments.indices
            where snapshot.memos[memoIndex].attachments[index].kind == .audio {
                let path = snapshot.memos[memoIndex].attachments[index].localIdentifier
                let kept = VoiceMemoStorage.kept(path, directory: directory, temporary: temporary)
                guard kept != path else { continue }
                snapshot.memos[memoIndex].attachments[index].localIdentifier = kept
                changed = true
            }
        }
        return changed
    }

    func memos(for planID: UUID?) -> [ActionMemo] {
        guard let planID else { return [] }
        return snapshot.memos
            .filter {
                $0.planID == planID
                    && ($0.targetID == nil
                        || $0.targetID == "plan.\(planID.uuidString)")
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func memos(forTargetID targetID: String?) -> [ActionMemo] {
        guard let targetID, !targetID.isEmpty else { return [] }
        return snapshot.memos
            .filter { $0.targetID == targetID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Notes left on a category row. They belong to the category and the day,
    /// not to a plan, so nothing has to be invented to store them.
    func memos(forCategoryID categoryID: String?, on date: Date) -> [ActionMemo] {
        guard let categoryID, !categoryID.isEmpty else { return [] }
        let calendar = Calendar.autoupdatingCurrent
        return snapshot.memos
            .filter {
                $0.planID == nil
                    && $0.targetID == nil
                    && $0.categoryID == categoryID
                    && calendar.isDate($0.occurredAt, inSameDayAs: date)
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func addMemo(
        text: String,
        kind: MemoKind,
        to planID: UUID
    ) {
        guard let cleanText = validatedMemoText(text),
              let plan = snapshot.plans.first(where: { $0.id == planID })
        else {
            return
        }
        let memo = ActionMemo(
            planID: planID,
            categoryID: plan.categoryID,
            occurredAt: plan.span.start,
            kind: kind,
            text: cleanText
        )
        snapshot.memos.append(memo)
        persistThenSyncMemoLedger(memo.id)
    }

    @discardableResult
    func addMemo(
        text: String,
        kind: MemoKind,
        categoryID: String,
        on date: Date,
        syncLedger: Bool = false
    ) -> UUID? {
        guard acceptsDataMutation() else { return nil }
        guard let cleanText = validatedMemoText(text),
              !categoryID.isEmpty else { return nil }
        let memo = ActionMemo(
            categoryID: categoryID,
            occurredAt: date,
            kind: kind,
            text: cleanText
        )
        snapshot.memos.append(memo)
        if syncLedger { persistThenSyncMemoLedger(memo.id) }
        else { Task { await persist() } }
        return memo.id
    }

    @discardableResult
    func addMapMemo(
        text: String,
        kind: MemoKind,
        mapPoint: GeoPoint,
        planID: UUID? = nil,
        targetID: String? = nil,
        occurredAt: Date,
        shouldPersist: Bool = true
    ) -> UUID? {
        guard acceptsDataMutation() else { return nil }
        guard let cleanText = validatedMemoText(text),
              occurredAt.timeIntervalSince1970.isFinite,
              mapPoint.latitude.isFinite,
              mapPoint.longitude.isFinite,
              mapPoint.altitude.isFinite,
              mapPoint.horizontalAccuracy.isFinite,
              mapPoint.verticalAccuracy.isFinite,
              (-90...90).contains(mapPoint.latitude),
              (-180...180).contains(mapPoint.longitude) else {
            return nil
        }
        let requestedPlan = planID.flatMap { planID in
            snapshot.plans.first(where: { $0.id == planID })
        }
        let linkedPlan = requestedPlan.flatMap { plan in
            plan.span.start <= occurredAt && occurredAt < plan.span.end
                ? plan
                : nil
        } ?? MapMemoLinkEngine.plan(
            containing: occurredAt,
            in: snapshot.plans
        )
        let memo = ActionMemo(
            planID: linkedPlan?.id,
            targetID: targetID,
            categoryID: linkedPlan?.categoryID ?? MemoTimelineEngine.categoryID,
            occurredAt: occurredAt,
            mapPoint: mapPoint,
            kind: kind,
            text: cleanText
        )
        snapshot.memos.append(memo)
        if shouldPersist {
            invalidateReviewArchives(dates: [occurredAt])
            Task { await persist() }
        } else {
            pendingMapMemoIDs.insert(memo.id)
        }
        return memo.id
    }

    /// 빠른 메모는 저장이 끝나야 성공으로 알리고 장부에 잇는다.
    func saveQuickMemo(text: String, at date: Date, point: GeoPoint? = nil) async -> UUID? {
        let id: UUID?
        if let point {
            id = addMapMemo(text: text, kind: .idea, mapPoint: point, occurredAt: date, shouldPersist: false)
        } else {
            id = addMemoDraft(text: text, occurredAt: date, isTimeless: false)
        }
        guard let id, let memo = snapshot.memos.last, memo.id == id else { return nil }
        pendingMapMemoIDs.remove(id)
        invalidateReviewArchives(dates: [date])
        guard await persist() else {
            // 저장 중 사용자가 고친 내용은 덮지 않는다.
            snapshot.memos.removeAll { $0 == memo }
            return nil
        }
        guard snapshot.memos.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    /// 통합 메모의 초안: 위치·시간 없이 먼저 만들고, 편집 화면에서 위치·시간을 더한 뒤 저장한다.
    /// 저장 전에는 임시(pending) 상태라 저장소에 쓰지 않는다. 시간은 기본적으로 지정하지 않음.
    func addMemoDraft(
        text: String,
        occurredAt: Date = .now,
        mapPoint: GeoPoint? = nil,
        isTimeless: Bool = true
    ) -> UUID? {
        guard acceptsDataMutation(), let cleanText = validatedMemoText(text) else { return nil }
        let memo = ActionMemo(
            planID: nil,
            categoryID: MemoTimelineEngine.categoryID,
            occurredAt: occurredAt,
            mapPoint: mapPoint,
            isTimeless: isTimeless,
            kind: .idea,
            text: cleanText
        )
        snapshot.memos.append(memo)
        pendingMapMemoIDs.insert(memo.id)
        return memo.id
    }

    /// 임시 메모 초안을 저장소에 쓰지 않고 바꾼다(위치를 고르러 편집 화면을 닫을 때 쓴다).
    /// 글자가 비어 있으면 이전 글자를 그대로 둔다.
    @discardableResult
    func updateMemoDraft(
        _ memoID: UUID,
        text: String?,
        occurredAt: Date?,
        isTimeless: Bool?,
        mapPoint: GeoPoint??
    ) -> Bool {
        guard acceptsDataMutation(), pendingMapMemoIDs.contains(memoID),
              let index = snapshot.memos.firstIndex(where: { $0.id == memoID }) else { return false }
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let clean = validatedMemoText(text) else { return false }
            snapshot.memos[index].text = clean
        }
        if let occurredAt, occurredAt.timeIntervalSince1970.isFinite {
            snapshot.memos[index].occurredAt = occurredAt
        }
        if let isTimeless { snapshot.memos[index].isTimeless = isTimeless ? true : nil }
        if let mapPoint { snapshot.memos[index].mapPoint = mapPoint }
        return true
    }

    /// 초안의 아이콘을 저장소에 쓰지 않고 바꾼다(위치를 고르고 돌아와도 고른 아이콘이 남는다).
    func updateMemoDraftSticker(_ memoID: UUID, symbol: String?, colorHex: String?) {
        guard pendingMapMemoIDs.contains(memoID),
              let index = snapshot.memos.firstIndex(where: { $0.id == memoID }) else { return }
        snapshot.memos[index].stickerSymbol = symbol
        snapshot.memos[index].stickerColorHex = symbol == nil ? nil : colorHex
    }

    func isMemoDraft(_ memoID: UUID) -> Bool { pendingMapMemoIDs.contains(memoID) }

    func discardMapMemoDraft(_ memoID: UUID, defaults: UserDefaults = .standard) {
        guard acceptsDataMutation() else { return }
        guard snapshot.memos.contains(where: { memo in
            memo.id == memoID && (memo.mapPoint != nil || pendingMapMemoIDs.contains(memoID))
        }) else {
            return
        }
        pendingMapMemoIDs.remove(memoID)
        snapshot.memos.removeAll { $0.id == memoID }
        memoEntry?.memoIDs.removeAll { $0 == memoID }
        forgetMemoAIState(memoID, defaults: defaults)
    }

    /// 지운 메모는 AI 다듬기 대기열(서버 사본 포함)과 「AI가 수정함」 표시에서도 뺀다(HOF1118A01).
    /// 어느 화면·AI 명령으로 지웠든 여기를 지난다.
    private func forgetMemoAIState(_ memoID: UUID, defaults: UserDefaults) {
        MemoPolishQueue.resolve(memoID, defaults: defaults)
        MemoAIEditMarks.clear(memoID, defaults: defaults)
    }

    func deleteMemo(_ memoID: UUID, defaults: UserDefaults = .standard) {
        guard let memo = snapshot.memos.first(where: { $0.id == memoID }) else {
            return
        }
        forgetMemoAIState(memoID, defaults: defaults)
        if pendingMapMemoIDs.remove(memoID) != nil {
            snapshot.memos.removeAll { $0.id == memoID }
            memoEntry?.memoIDs.removeAll { $0 == memoID }
            syncMemoLedger(memoID)
            return
        }
        invalidateReviewArchives(dates: [memo.occurredAt])
        snapshot.settings.cloudDeletedRecordKeys.insert(
            CloudBackupRecordKey.memo(memoID)
        )
        snapshot.memos.removeAll { $0.id == memoID }
        memoEntry?.memoIDs.removeAll { $0 == memoID }
        persistThenSyncMemoLedger(memoID)
    }

    func updateMemo(
        _ memoID: UUID,
        text: String,
        kind: MemoKind
    ) {
        guard let cleanText = validatedMemoText(text),
              let index = snapshot.memos.firstIndex(where: {
            $0.id == memoID
        }), let updated = ActionMemoEditingEngine.updating(
            snapshot.memos[index],
            text: cleanText,
            kind: kind
        ) else {
            return
        }
        snapshot.memos[index] = updated
        persistThenSyncMemoLedger(memoID)
    }

    @discardableResult
    func updateMapMemo(
        _ memoID: UUID,
        text: String,
        kind: MemoKind,
        mapPoint: GeoPoint?,
        occurredAt: Date,
        isTimeless: Bool = false
    ) -> Bool {
        guard acceptsDataMutation() else { return false }
        guard let cleanText = validatedMemoText(text),
              occurredAt.timeIntervalSince1970.isFinite,
              mapPoint.map({ point in
                  point.latitude.isFinite
                      && point.longitude.isFinite
                      && point.altitude.isFinite
                      && point.horizontalAccuracy.isFinite
                      && point.verticalAccuracy.isFinite
                      && (-90...90).contains(point.latitude)
                      && (-180...180).contains(point.longitude)
              }) ?? true,
              let index = snapshot.memos.firstIndex(where: { $0.id == memoID }),
              let updated = ActionMemoEditingEngine.updating(
                  snapshot.memos[index],
                  text: cleanText,
                  kind: kind
              ) else {
            return false
        }
        let previousDate = snapshot.memos[index].occurredAt
        let existingMemo = snapshot.memos[index]
        var value = updated
        let linkedPlan = MapMemoLinkEngine.plan(
            containing: occurredAt,
            in: snapshot.plans
        )
        value.planID = isTimeless ? nil : linkedPlan?.id
        value.categoryID = isTimeless ? (existingMemo.categoryID ?? MemoTimelineEngine.categoryID) : (linkedPlan?.categoryID
            ?? (existingMemo.planID == nil
                ? (existingMemo.categoryID ?? MemoTimelineEngine.categoryID)
                : MemoTimelineEngine.categoryID))
        value.mapPoint = mapPoint
        value.isTimeless = isTimeless ? true : nil
        value.occurredAt = occurredAt
        snapshot.memos[index] = value
        pendingMapMemoIDs.remove(memoID)
        invalidateReviewArchives(dates: [previousDate, occurredAt])
        persistThenSyncMemoLedger(memoID)
        return true
    }

    /// 메모의 스티커 정보를 바꾼다. symbol이 nil이면 일반 메모가 된다.
    @discardableResult
    func setMemoSticker(_ memoID: UUID, symbol: String?, colorHex: String?) -> Bool {
        guard acceptsDataMutation(),
              let index = snapshot.memos.firstIndex(where: { $0.id == memoID }) else { return false }
        snapshot.memos[index].stickerSymbol = symbol
        snapshot.memos[index].stickerColorHex = symbol == nil ? nil : colorHex
        snapshot.memos[index].updatedAt = .now
        Task { await persist() }
        return true
    }

    private func validatedMemoText(_ text: String) -> String? {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else { return nil }
        do {
            try TaptionPlanMemoRecord.validate(text: cleanText)
            return cleanText
        } catch {
            userFacingError = AppLanguagePreference.text(
                korean: "메모는 \(TaptionPlanMemoRecord.maximumTextLength)자까지 저장할 수 있습니다.",
                english: "Memos can contain up to \(TaptionPlanMemoRecord.maximumTextLength) characters."
            )
            return nil
        }
    }

    func toggleVoicePlayback(_ attachment: MemoAttachment) {
        guard attachment.kind == .audio else { return }
        if playingVoiceAttachmentID == attachment.id {
            voiceMemoPlayer.stop()
            playingVoiceAttachmentID = nil
            return
        }
        do {
            try voiceMemoPlayer.play(
                filePath: attachment.localIdentifier
            )
            playingVoiceAttachmentID = attachment.id
        } catch {
            playingVoiceAttachmentID = nil
            userFacingError = AppLanguagePreference.text(
                korean: "음성 메모를 재생하지 못했습니다. \(error.localizedDescription)",
                english: "Could not play the voice memo. \(error.localizedDescription)"
            )
        }
    }
}

/// 날짜(하루의 시작) → 그날에 걸친 메모. 지도 홈이 그릴 때마다 전체 메모를 여러 번 훑지 않게 한다(PRF1209A02).
struct MemoDayIndex {
    var revision: UInt64
    var timeZone: TimeZone
    /// 일어난 날 또는 만든 날이 그날인 메모, 스냅샷 순서 그대로.
    var memosByDay: [Date: [ActionMemo]]
    /// 메모(시각 없는 메모는 만든 날)나 계획이 있는 날.
    var dataDayStarts: Set<Date>

    static func make(
        memos: [ActionMemo], plans: [PlanRecord], revision: UInt64, calendar: Calendar
    ) -> MemoDayIndex {
        var byDay: [Date: [ActionMemo]] = [:]
        var days = Set<Date>()
        for memo in memos {
            let occurred = calendar.startOfDay(for: memo.occurredAt)
            let created = calendar.startOfDay(for: memo.createdAt)
            byDay[occurred, default: []].append(memo)
            if created != occurred { byDay[created, default: []].append(memo) }
            days.insert(memo.isTimeless == true ? created : occurred)
        }
        for plan in plans { days.insert(calendar.startOfDay(for: plan.span.start)) }
        return MemoDayIndex(revision: revision, timeZone: calendar.timeZone, memosByDay: byDay, dataDayStarts: days)
    }
}

extension AppModel {
    private func currentMemoDayIndex() -> MemoDayIndex {
        let calendar = Calendar.autoupdatingCurrent
        // 스냅샷을 읽어 관찰에 걸어 둔다(찾기표만 읽으면 화면이 메모 변경을 놓친다).
        let source = snapshot
        if let memoDayIndex, memoDayIndex.revision == snapshotContentRevision,
           memoDayIndex.timeZone == calendar.timeZone {
            return memoDayIndex
        }
        let index = MemoDayIndex.make(
            memos: source.memos, plans: source.plans, revision: snapshotContentRevision, calendar: calendar
        )
        memoDayIndex = index
        return index
    }

    /// 일어난 날 또는 만든 날이 `day`인 메모(스냅샷 순서). 부르는 쪽이 필요한 조건으로 다시 거른다.
    func memos(touching day: Date) -> [ActionMemo] {
        currentMemoDayIndex().memosByDay[Calendar.autoupdatingCurrent.startOfDay(for: day)] ?? []
    }

    /// 메모나 계획이 있는 날(하루의 시작 시각).
    var memoPlanDayStarts: Set<Date> { currentMemoDayIndex().dataDayStarts }
}
