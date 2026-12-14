import Foundation
import TaptionPlanCore

extension AppModel {
    /// 자동 기록의 원본은 보존하고, 시간표와 상세 화면에 표시할 활동만
    /// 사용자가 교정한다. 교정표는 기록 ID로 저장되어 다음 센서 갱신에도
    /// 같은 결과를 복원한다.
    func updateActualActivity(
        _ actualID: UUID,
        with option: ActivityCorrectionOption
    ) async {
        guard let actual = snapshot.actuals.first(where: {
            $0.id == actualID
        }) else {
            return
        }
        let previous = snapshot
        let previousSpan = actual.endedAt.map {
            TimeSpan(start: actual.startedAt, end: $0)
        }
        let wasConfirmedSleep = actual.modelVersion
            == TaptionActivityEngineAdapter.confirmedSleepModelVersion
        snapshot.settings.activityCorrections[actualID] =
            ActivityCorrectionEngine.replacingActivity(
                in: snapshot.settings.activityCorrections[actualID],
                with: option,
                fallbackSpan: previousSpan
            )
        if option.isCustom {
            snapshot.settings.customActivityLabels =
                AppFeatureSettings.normalizedActivityLabels(
                    snapshot.settings.customActivityLabels + [option.title]
                )
        }
        snapshot.actuals = ActivityCorrectionEngine.applying(
            snapshot.settings.activityCorrections,
            to: snapshot.actuals
        )
        if wasConfirmedSleep, let previousSpan {
            replaceConfirmedSleepSpans(removing: [previousSpan])
        }
        if option.categoryID == "sleep", let previousSpan {
            replaceConfirmedSleepSpans(adding: [previousSpan])
        }
        snapshot.actuals.sort { $0.startedAt < $1.startedAt }
        let saved = await saveUserEdit(from: previous)
        if saved {
            captureActivityMisclassification(from: actual, span: actual.span(asOf: .now), option: option)
        }
        TaptionDiagnosticsLog.record(
            "activity_correction_applied",
            fields: [
                "record_id": actualID.uuidString,
                "scope": "record",
                "source": String(describing: actual.source),
            ]
        )
    }

    /// 자동 기록의 센서 원본은 그대로 두고, 화면에 표시할 시간만 조정한다.
    func updateActualSpan(
        _ actualID: UUID,
        startAt: Date,
        endAt: Date
    ) async {
        guard endAt > startAt,
              let actual = snapshot.actuals.first(where: { $0.id == actualID })
        else { return }
        let previous = snapshot
        let previousSpan = actual.endedAt.map {
            TimeSpan(start: actual.startedAt, end: $0)
        }
        let wasConfirmedSleep = actual.modelVersion
            == TaptionActivityEngineAdapter.confirmedSleepModelVersion

        var correction = snapshot.settings.activityCorrections[actualID]
            ?? ActivityCorrection(
                title: actual.title,
                behavior: actual.behavior,
                categoryID: actual.categoryID
            )
        correction.startedAt = startAt
        correction.endedAt = endAt
        snapshot.settings.activityCorrections[actualID] = correction
        snapshot.actuals = ActivityCorrectionEngine.applying(
            snapshot.settings.activityCorrections,
            to: snapshot.actuals
        )
        if wasConfirmedSleep, let previousSpan {
            replaceConfirmedSleepSpans(removing: [previousSpan])
        }
        if correction.categoryID == "sleep" {
            replaceConfirmedSleepSpans(
                adding: [TimeSpan(start: startAt, end: endAt)]
            )
        }
        snapshot.actuals.sort { $0.startedAt < $1.startedAt }
        await saveUserEdit(from: previous)
        TaptionDiagnosticsLog.record(
            "activity_span_correction_applied",
            fields: [
                "record_id": actualID.uuidString,
                "scope": "record",
                "source": String(describing: actual.source),
                "start": String(startAt.timeIntervalSince1970),
                "end": String(endAt.timeIntervalSince1970),
            ]
        )
    }

    /// 기록 하나를 지정한 시각에서 둘로 나눈다(ACC1214A07 D2). 앞쪽은 기존 기록의 끝 시각을 줄이고 뒤쪽은 수동 기록으로 추가한다.
    @discardableResult
    func splitActualRecord(
        _ actualID: UUID,
        at splitDate: Date,
        firstTitle: String? = nil,
        firstCategoryID: String? = nil,
        secondTitle: String? = nil,
        secondCategoryID: String? = nil
    ) async -> UUID? {
        guard acceptsDataMutation(),
              let actual = snapshot.actuals.first(where: { $0.id == actualID }),
              let endAt = actual.endedAt,
              splitDate > actual.startedAt, splitDate < endAt else { return nil }
        let previous = snapshot
        var firstCorrection = snapshot.settings.activityCorrections[actualID]
            ?? ActivityCorrection(
                title: actual.title,
                behavior: actual.behavior,
                categoryID: actual.categoryID
            )
        if let firstTitle { firstCorrection.title = firstTitle }
        if let firstCategoryID { firstCorrection.categoryID = firstCategoryID }
        firstCorrection.startedAt = actual.startedAt
        firstCorrection.endedAt = splitDate
        snapshot.settings.activityCorrections[actualID] = firstCorrection
        snapshot.actuals = ActivityCorrectionEngine.applying(
            snapshot.settings.activityCorrections,
            to: snapshot.actuals
        )
        let secondID = UUID()
        snapshot.actuals.append(
            ActualRecord(
                id: secondID,
                planID: nil,
                title: secondTitle ?? actual.title,
                categoryID: secondCategoryID ?? actual.categoryID,
                startedAt: splitDate,
                endedAt: endAt,
                source: .manual,
                confidence: .high,
                behavior: actual.behavior,
                evidence: ["AI 기록 나누기"],
                modelVersion: "manual-split-v1",
                manuallyCorrected: true
            )
        )
        snapshot.actuals.sort { $0.startedAt < $1.startedAt }
        let saved = await saveUserEdit(from: previous)
        return saved ? secondID : nil
    }

    /// 화면에서만 채워졌던 미확인 구간을 사용자가 결정한 파생 기록으로 남긴다.
    /// 센서·HealthKit 원본은 수정하거나 삭제하지 않는다.
    func classifyUnconfirmedSpan(
        _ span: TimeSpan,
        with option: ActivityCorrectionOption
    ) async {
        guard acceptsDataMutation() else { return }
        guard span.duration > 0 else { return }
        let alreadySaved = snapshot.actuals.contains { actual in
            actual.source == .manual
                && actual.manuallyCorrected
                && actual.title == option.title
                && actual.categoryID == option.categoryID
                && actual.behavior == option.behavior
                && actual.startedAt == span.start
                && actual.endedAt == span.end
        }
        guard !alreadySaved else { return }
        let previous = snapshot
        if option.isCustom {
            snapshot.settings.customActivityLabels =
                AppFeatureSettings.normalizedActivityLabels(
                    snapshot.settings.customActivityLabels + [option.title]
                )
        }
        snapshot.actuals.append(
            ActualRecord(
                planID: nil,
                title: option.title,
                categoryID: option.categoryID,
                startedAt: span.start,
                endedAt: span.end,
                source: .manual,
                confidence: .high,
                behavior: option.behavior,
                evidence: ["사용자가 미확인 구간을 분류함"],
                modelVersion: "manual-gap-classification-v1",
                manuallyCorrected: true
            )
        )
        snapshot.actuals.sort { $0.startedAt < $1.startedAt }
        if option.categoryID == "sleep" {
            storeConfirmedSleepSpan(span)
        }
        let saved = await saveUserEdit(from: previous)
        if saved {
            captureMisclassification(
                kind: .activity, span: span,
                predicted: "unconfirmed", predictedDetail: nil, predictedConfidence: nil, predictedScore: nil,
                corrected: option.categoryID, correctedDetail: option.behavior, correctedIsCustom: option.isCustom
            )
        }
    }

    func saveActivitySectionEdit(
        _ request: ActivitySectionEditRequest
    ) async -> ActivitySectionEditSaveResult? {
        guard acceptsDataMutation() else { return nil }
        let records = ActivitySectionOverrideEngine.records(for: request)
        guard !records.isEmpty else { return nil }
        TaptionDiagnosticsLog.record(
            "section_edit_save_started",
            fields: [
                "source_count": String(request.sourceIDs.count),
                "piece_count": String(records.count),
                "start": String(request.originalSpan.start.timeIntervalSince1970),
                "end": String(request.originalSpan.end.timeIntervalSince1970),
            ]
        )

        let previous = snapshot
        var staged = snapshot
        guard let stage = ActivitySectionEditStaging.stage(
            request, into: &staged, sleepRule: .primarySpan
        ) else { return nil }
        snapshot = staged
        let preservedPieces = stage.preservedPieces
        let editedSpan = stage.editedSpan

        let rollback = userEditRollback(from: previous)
        guard await persist() else {
            rollBackUnsavedEdit(rollback)
            TaptionDiagnosticsLog.record(
                "section_edit_save_failed",
                level: .error,
                fields: ["stage": "persist"]
            )
            return nil
        }

        do {
            let storedIDs = try await repository.existingActualIDs(
                Set((records + preservedPieces).map(\.id)))
            let replacedByConfirmedSleep = records
                .filter { $0.categoryID == "sleep" }
            let expectedRecords = records.filter {
                !replacedByConfirmedSleep.contains($0)
            }
            guard (expectedRecords + preservedPieces).allSatisfy({ storedIDs.contains($0.id) }) else {
                userFacingError = AppLanguagePreference.text(
                    korean: "변경 내용을 저장소에서 다시 확인하지 못했습니다.",
                    english: "Changes could not be verified against storage again."
                )
                TaptionDiagnosticsLog.record(
                    "section_edit_save_failed",
                    level: .error,
                    fields: ["stage": "readback"]
                )
                return nil
            }
        } catch is CancellationError {
            return nil
        } catch {
            userFacingError = AppLanguagePreference.text(
                korean: "변경 내용을 저장소에서 다시 확인하지 못했습니다.",
                english: "Changes could not be verified against storage again."
            )
            TaptionDiagnosticsLog.record(
                "section_edit_save_failed",
                level: .error,
                fields: [
                    "stage": "readback",
                    "error": String(describing: type(of: error)),
                ]
            )
            return nil
        }

        let selectedSpan = editedSpan
        TaptionDiagnosticsLog.record(
            "section_edit_save_completed",
            fields: [
                "record_count": String(records.count),
                "selected_start": String(selectedSpan.start.timeIntervalSince1970),
                "selected_end": String(selectedSpan.end.timeIntervalSince1970),
            ]
        )
        recordUserEdit(from: previous)
        captureSectionMisclassification(request)
        return ActivitySectionEditSaveResult(
            recordIDs: records.map(\.id),
            selectedSpan: selectedSpan
        )
    }

    func applyStoredActivityCorrections() {
        let confirmedSleepSpans =
            TaptionActivityEngineAdapter.migratedConfirmedSleepSpans(
                existing: snapshot.settings.confirmedSleepSpans,
                corrections: snapshot.settings.activityCorrections,
                actuals: snapshot.actuals
            )
        if confirmedSleepSpans != snapshot.settings.confirmedSleepSpans {
            snapshot.settings.confirmedSleepSpans = confirmedSleepSpans
        }
        var corrected = ActivityCorrectionEngine.applying(
            snapshot.settings.activityCorrections,
            to: snapshot.actuals
        )
        corrected = TaptionActivityEngineAdapter.applyingConfirmedSleepSpans(
            snapshot.settings.confirmedSleepSpans,
            to: corrected
        )
        guard corrected != snapshot.actuals else { return }
        snapshot.actuals = corrected
    }

    private func storeConfirmedSleepSpan(_ span: TimeSpan) {
        guard span.duration > 0 else { return }
        replaceConfirmedSleepSpans(adding: [span])
    }

    private func replaceConfirmedSleepSpans(
        removing: [TimeSpan] = [],
        adding: [TimeSpan] = []
    ) {
        snapshot.settings.confirmedSleepSpans =
            ConfirmedSleepSpanEditor.replacing(
                snapshot.settings.confirmedSleepSpans,
                removing: removing,
                adding: adding
            )
        snapshot.actuals = TaptionActivityEngineAdapter.applyingConfirmedSleepSpans(
            snapshot.settings.confirmedSleepSpans,
            to: snapshot.actuals
        )
    }

    func deleteActual(_ actualID: UUID) async {
        guard acceptsDataMutation() else { return }
        guard let actual = snapshot.actuals.first(where: {
            $0.id == actualID
        }) else {
            userFacingError = AppLanguagePreference.text(
                korean: "삭제할 실제 기록을 찾지 못했습니다.",
                english: "Could not find the actual record to delete."
            )
            return
        }

        clearUserEditRedoHistory()
        let previous = snapshot
        invalidateReviewArchives(spans: [actual.span()])
        snapshot.settings.suppressedActualIDs.insert(actualID)
        snapshot.actuals.removeAll { $0.id == actualID }
        removeRecordLinks {
            $0.fromNodeID == "automatic.actual.\(actualID.uuidString)"
                || $0.toNodeID == "automatic.actual.\(actualID.uuidString)"
        }

        if actual.endedAt == nil,
           let planID = actual.planID,
           let planIndex = snapshot.plans.firstIndex(where: {
               $0.id == planID
           }),
           snapshot.plans[planIndex].status == .running {
            snapshot.plans[planIndex].status = .planned
            snapshot.plans[planIndex].updatedAt = .now
            let majorCategory = currentMajorCategory(for: snapshot.plans[planIndex])
            try? await liveActivityController.stop(
                plan: snapshot.plans[planIndex],
                catStyle: snapshot.settings.catStyle,
                majorCategoryID: majorCategory.id,
                majorCategoryTitle: majorCategory.title,
                majorCategorySystemImage: majorCategory.systemImage
            )
        }

        await persistOrRollBack(userEditRollback(from: previous))
    }

    // MARK: 오분류 교정 표본(MSC1119A01)

    /// 사용자가 손으로 고친 분류를 표본으로 남긴다. 옵트인이 꺼져 있거나 삭제 중이면 아무것도 하지 않는다.
    /// `Task`는 센서 원본을 읽는 동안만 기다린다(분리된 작업은 만들지 않는다).
    func captureMisclassification(
        kind: MisclassificationSample.Kind,
        span: TimeSpan,
        predicted: String, predictedDetail: String?,
        predictedConfidence: String?, predictedScore: Double?,
        corrected: String, correctedDetail: String?, correctedIsCustom: Bool,
        travelDistanceMeters: Double? = nil
    ) {
        let collector = MisclassificationCollector.live
        guard collector.isEnabled, !isDeletingUserData, span.duration > 0 else { return }
        Task { [span] in
            let readings = await sensorReadings(in: span)
            collector.capture(
                kind: kind, span: span, readings: readings,
                predicted: predicted, predictedDetail: predictedDetail,
                predictedConfidence: predictedConfidence, predictedScore: predictedScore,
                corrected: corrected, correctedDetail: correctedDetail, correctedIsCustom: correctedIsCustom,
                travelDistanceMeters: travelDistanceMeters, calendar: .autoupdatingCurrent
            )
        }
    }

    /// 자동 기록 하나를 사용자가 다른 분류로 고쳤을 때. 같은 분류를 다시 고른 경우는 표본이 아니다.
    func captureActivityMisclassification(from actual: ActualRecord, span: TimeSpan, option: ActivityCorrectionOption) {
        guard option.isCustom || MisclassificationSample.isChange(
            predicted: actual.categoryID, predictedDetail: actual.behavior,
            corrected: option.categoryID, correctedDetail: option.behavior
        ) else { return }
        captureMisclassification(
            kind: .activity, span: span,
            predicted: actual.categoryID, predictedDetail: actual.behavior,
            predictedConfidence: actual.confidence.rawValue, predictedScore: actual.classificationScore,
            corrected: option.categoryID, correctedDetail: option.behavior, correctedIsCustom: option.isCustom
        )
    }

    /// 시간표 구간 편집. 원래 분류와 다른 조각이 정확히 하나일 때만 담는다(자동으로 메운 「미확인」 조각은 사용자가 고른 분류가 아니라 세지 않는다).
    /// 여러 조각을 서로 다른 분류로 한꺼번에 덮은 경우는 한 줄짜리 표본으로 담을 수 없어 넣지 않는다.
    func captureSectionMisclassification(_ request: ActivitySectionEditRequest) {
        let original = request.originalOption
        let changed = ActivitySectionOverrideEngine.pieces(for: request).filter {
            $0.option.id != ActivitySectionOverrideEngine.unconfirmedOption.id
                && ($0.option.categoryID != original.categoryID || $0.option.behavior != original.behavior || $0.option.isCustom)
        }
        guard changed.count == 1, let piece = changed.first else { return }
        captureMisclassification(
            kind: .activity, span: piece.span,
            predicted: original.categoryID, predictedDetail: original.behavior, predictedConfidence: nil, predictedScore: nil,
            corrected: piece.option.categoryID, correctedDetail: piece.option.behavior, correctedIsCustom: piece.option.isCustom
        )
    }
}
