import Foundation
import TaptionPlanCore
import TaptionActivityEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

extension TaptionActivityEngineAdapter {
    public static func inferredGapActuals(
        readings: [SensorReading],
        travel: [TravelSegment],
        actuals: [ActualRecord],
        inside span: TimeSpan,
        createdAt: Date = .now
    ) -> [ActualRecord] {
        let protected = actuals.filter { !AutomaticModelVersion.matches($0.modelVersion, inferredGapModelVersion) }
        let gaps = ReviewCoverageEngine.unconfirmedRecords(
            actuals: protected,
            in: [span],
            asOf: span.end
        )
        guard !gaps.isEmpty else { return [] }
        let allEvidence = evidence(from: readings, travel: travel)
        let gapEngine = ActivityGapInferenceEngine()
        return gaps.flatMap { gap -> [ActualRecord] in
            let gapSpan = TimeSpan(
                start: gap.startedAt,
                end: gap.endedAt ?? gap.startedAt
            )
            guard gapSpan.duration > 0 else { return [] }
            // 빈 구간마다 전체 기록을 걸러 새 배열을 만들지 않고 한 번 훑는다(PRF1211A01). 같은 값이면 앞의 것을 고르는 것도 예전과 같다.
            var preceding: ActualRecord?
            var following: ActualRecord?
            for record in protected {
                let end = record.endedAt ?? record.startedAt
                if end <= gapSpan.start, preceding.map({ ($0.endedAt ?? $0.startedAt) < end }) ?? true { preceding = record }
                if record.startedAt >= gapSpan.end, following.map({ record.startedAt < $0.startedAt }) ?? true { following = record }
            }
            let inferred = gapEngine.infer(.init(
                span: .init(start: gapSpan.start, end: gapSpan.end),
                evidence: allEvidence,
                precedingAnchor: preceding.map(activityGapAnchor),
                followingAnchor: following.map(activityGapAnchor)
            ))
            return inferred.map { segment in
                ActualRecord(
                    id: segment.id,
                    planID: nil,
                    title: engine.taxonomy.detail(for: segment.detailID)?.title
                        ?? engine.taxonomy.major(for: segment.majorCategoryID)?.title
                        ?? "활동",
                    categoryID: segment.majorCategoryID,
                    startedAt: segment.span.start,
                    endedAt: segment.span.end,
                    source: .motion,
                    confidence: ConfidenceLevel(score: segment.confidence),
                    createdAt: createdAt,
                    behavior: segment.behavior,
                    evidence: segment.provenance,
                    modelVersion: inferredGapModelVersion
                )
            }
        }
    }

    public static func confirmedSleepOverrides(
        corrections: [UUID: ActivityCorrection],
        actuals: [ActualRecord]
    ) -> [ActivityClassificationOverride] {
        activityOverrides(corrections: corrections, actuals: actuals)
            .filter(\.isSleep)
    }

    public static func activityOverrides(
        corrections: [UUID: ActivityCorrection],
        actuals: [ActualRecord]
    ) -> [ActivityClassificationOverride] {
        actuals.compactMap { actual -> ActivityClassificationOverride? in
            let correction = correction(for: actual, corrections: corrections)
            guard correction != nil || actual.manuallyCorrected || actual.isClassificationLocked else {
                return nil
            }
            let start = correction?.startedAt ?? actual.startedAt
            let fallbackEnd = actual.endedAt ?? start.addingTimeInterval(1)
            let end = max(start, correction?.endedAt ?? fallbackEnd)
            let categoryID = correction?.categoryID ?? actual.categoryID
            let resolvedDetailID = correction.map { self.detailID(for: $0) }
                ?? engine.taxonomy.detail(majorID: categoryID, behavior: actual.behavior ?? "")?.id
                ?? engine.taxonomy.major(for: categoryID)?.details.first?.id
            return ActivityClassificationOverride(
                id: actual.id,
                span: ActivityTimeSpan(start: start, end: end),
                majorCategoryID: categoryID,
                detailID: resolvedDetailID,
                title: correction?.title ?? actual.title,
                behavior: correction?.behavior ?? actual.behavior,
                updatedAt: actual.createdAt,
                isLocked: actual.manuallyCorrected || correction != nil || actual.isClassificationLocked,
                isUserConfirmed: correction != nil || actual.manuallyCorrected
            )
        }
    }

    public static func applyingConfirmedSleepOverrides(
        to actuals: [ActualRecord],
        corrections: [UUID: ActivityCorrection]
    ) -> [ActualRecord] {
        applying(
            confirmedSleepOverrides(corrections: corrections, actuals: actuals),
            to: actuals
        )
    }

    public static func confirmedSleepOverrides(
        _ spans: [TimeSpan]
    ) -> [ActivityClassificationOverride] {
        normalizedSleepSpans(spans).map { span in
            ActivityClassificationOverride(
                id: ActivityStableID.uuid(
                    seed: "confirmed-sleep|\(span.start.timeIntervalSince1970)|\(span.end.timeIntervalSince1970)"
                ),
                span: ActivityTimeSpan(start: span.start, end: span.end),
                majorCategoryID: "sleep",
                detailID: "sleep.core",
                title: "수면",
                behavior: "core",
                updatedAt: span.start
            )
        }
    }

    public static func confirmedSleepActuals(
        _ spans: [TimeSpan],
        createdAt: Date = .now
    ) -> [ActualRecord] {
        normalizedSleepSpans(spans).map { makeConfirmedSleepActual($0, createdAt: createdAt) }
    }

    public static func migratedConfirmedSleepSpans(
        existing: [TimeSpan],
        corrections: [UUID: ActivityCorrection],
        actuals: [ActualRecord]
    ) -> [TimeSpan] {
        let current = normalizedSleepSpans(existing)
        guard current.isEmpty else { return current }

        var candidates = corrections.values.compactMap { correction -> TimeSpan? in
            guard correction.categoryID == "sleep",
                  let start = correction.startedAt,
                  let end = correction.endedAt,
                  end > start else { return nil }
            return TimeSpan(start: start, end: end)
        }
        candidates += actuals.compactMap { actual -> TimeSpan? in
            guard actual.categoryID == "sleep",
                  actual.manuallyCorrected,
                  let end = actual.endedAt,
                  end > actual.startedAt else { return nil }
            return TimeSpan(start: actual.startedAt, end: end)
        }
        return normalizedSleepSpans(candidates)
    }

    public static func applyingConfirmedSleepSpans(
        _ spans: [TimeSpan],
        to actuals: [ActualRecord],
        createdAt: Date = .now
    ) -> [ActualRecord] {
        let normalized = normalizedSleepSpans(spans)
        let withoutPreviousConfirmedSleep = actuals.filter {
            $0.modelVersion != confirmedSleepModelVersion
        }
        guard !normalized.isEmpty else { return withoutPreviousConfirmedSleep }
        let cut = applying(
            confirmedSleepOverrides(normalized),
            to: withoutPreviousConfirmedSleep
        )
        let preserved = cut.filter { actual in
            guard actual.categoryID == "sleep" else { return true }
            let actualSpan = TimeSpan(
                start: actual.startedAt,
                end: actual.endedAt ?? actual.startedAt.addingTimeInterval(1)
            )
            // `normalized`는 시작 순으로 정렬된 서로 안 겹치는 구간이라 겹칠 수 있는 곳만 본다(PRF1211A03).
            return !normalized[overlapRange(of: actualSpan, in: normalized) { $0 }]
                .contains { actualSpan.intersection(with: $0) != nil }
        }
        // 구간마다 모든 기록을 다시 훑으면 기록 수 × 수면 구간 수만큼 돈다(둘 다 날마다 늘어난다).
        // 확정 수면 기록만 한 번 모아 두고 구간으로 찾는다. 같은 구간이 여럿이면 전처럼 앞의 것을 쓴다(PRF1209A01).
        var existingCreatedAtBySpan: [TimeSpan: Date] = [:]
        for actual in actuals where actual.modelVersion == confirmedSleepModelVersion {
            guard let end = actual.endedAt, end >= actual.startedAt else { continue }
            let key = TimeSpan(start: actual.startedAt, end: end)
            if existingCreatedAtBySpan[key] == nil {
                existingCreatedAtBySpan[key] = actual.createdAt
            }
        }
        let freshSleep = normalized.map { span in
            makeConfirmedSleepActual(
                span,
                createdAt: existingCreatedAtBySpan[span] ?? createdAt
            )
        }
        return (preserved + freshSleep).sorted(by: isInStoredOrder)
    }

    /// 시작 순으로 정렬되고 서로 안 겹치는 구간 목록에서 `span`과 겹칠 수 있는 범위. 넉넉하게 잡으므로
    /// 실제로 겹치는지는 부르는 쪽이 다시 본다.
    static func overlapRange<Element>(
        of span: TimeSpan, in items: [Element], span itemSpan: (Element) -> TimeSpan
    ) -> Range<Int> {
        var low = 0, high = items.count
        while low < high {
            let middle = (low + high) / 2
            if itemSpan(items[middle]).end < span.start { low = middle + 1 } else { high = middle }
        }
        let first = low
        high = items.count
        while low < high {
            let middle = (low + high) / 2
            if itemSpan(items[middle]).start <= span.end { low = middle + 1 } else { high = middle }
        }
        return first..<max(first, low)
    }

    /// 실제 기록을 두는 순서: 시작 시각, 같으면 id. 저장소에서 읽은 직후에도 이 순서로 맞춘다(PRF1210A03).
    /// 읽은 순서가 이와 다르면 시작 정리가 순서만 바꾼 것을 「기록이 바뀜」으로 보고 오늘 화면을 한 번 더 계산했다.
    public static func isInStoredOrder(_ lhs: ActualRecord, _ rhs: ActualRecord) -> Bool {
        if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    public static func applying(
        _ overrides: [ActivityClassificationOverride],
        to actuals: [ActualRecord]
    ) -> [ActualRecord] {
        // 확정 수면처럼 시작 순으로 정렬되고 서로 안 겹치는 덮어쓰기는 기록마다 전부 보지 않고
        // 겹칠 수 있는 범위만 본다. 밤이 쌓일수록 기록 수 × 밤 수로 늘던 일이다(PRF1211A03).
        let isOrdered = overrides.allSatisfy { $0.span.start <= $0.span.end }
            && overrides.indices.dropFirst().allSatisfy { overrides[$0 - 1].span.end <= overrides[$0].span.start }
        return actuals.flatMap { actual -> [ActualRecord] in
            guard actual.source != .manual else { return [actual] }
            let originalSpan = TimeSpan(
                start: actual.startedAt,
                end: actual.endedAt ?? actual.startedAt.addingTimeInterval(1)
            )
            let candidates = isOrdered
                ? overrides[overlapRange(of: originalSpan, in: overrides) { TimeSpan(start: $0.span.start, end: $0.span.end) }]
                : overrides[...]
            let relevant = candidates.filter { override in
                let span = TimeSpan(start: override.span.start, end: override.span.end)
                return originalSpan.intersection(with: span) != nil
            }
            guard !relevant.isEmpty else { return [actual] }
            var cuts = Set([originalSpan.start, originalSpan.end])
            for override in relevant {
                let span = TimeSpan(start: override.span.start, end: override.span.end)
                guard let intersection = originalSpan.intersection(with: span) else { continue }
                cuts.insert(intersection.start)
                cuts.insert(intersection.end)
            }
            let points = cuts.sorted()
            guard points.count >= 2 else { return [actual] }
            return points.indices.dropLast().compactMap { index -> ActualRecord? in
                let start = points[index]
                let end = points[index + 1]
                guard start < end else { return nil }
                let midpoint = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
                let selected = relevant
                    .filter { $0.span.start <= midpoint && midpoint < $0.span.end }
                    .sorted { lhs, rhs in
                        if lhs.isSleep != rhs.isSleep { return lhs.isSleep }
                        return lhs.updatedAt > rhs.updatedAt
                    }
                    .first
                var value = actual
                value.id = stableRecordID(
                    originalID: actual.id,
                    start: start,
                    end: end,
                    override: selected
                )
                value.startedAt = start
                value.endedAt = end
                if let selected {
                    value.title = selected.title ?? value.title
                    value.categoryID = selected.majorCategoryID
                    value.behavior = selected.behavior ?? selected.detailID
                    value.confidence = .high
                    value.evidence = unique(value.evidence + ["사용자 확인"])
                    value.manuallyCorrected = true
                }
                return value
            }
        }
    }

    public static func makeStableManualActual(
        span: TimeSpan,
        option: ActivityCorrectionOption,
        createdAt: Date = .now
    ) -> ActualRecord {
        let id = ActivityStableID.uuid(
            seed: [
                "manual",
                String(span.start.timeIntervalSince1970),
                String(span.end.timeIntervalSince1970),
                option.categoryID,
                option.behavior ?? "",
                option.title
            ].joined(separator: "|")
        )
        return ActualRecord(
            id: id,
            planID: nil,
            title: option.title,
            categoryID: option.categoryID,
            startedAt: span.start,
            endedAt: span.end,
            source: .manual,
            confidence: .high,
            createdAt: createdAt,
            behavior: option.behavior,
            evidence: ["사용자 입력"],
            manuallyCorrected: true
        )
    }

    private static func correction(
        for actual: ActualRecord,
        corrections: [UUID: ActivityCorrection]
    ) -> ActivityCorrection? {
        if let direct = corrections[actual.id] { return direct }
        return corrections.values.sorted { lhs, rhs in
            let lhsStart = lhs.startedAt ?? .distantPast
            let rhsStart = rhs.startedAt ?? .distantPast
            if lhsStart != rhsStart { return lhsStart < rhsStart }
            return (lhs.endedAt ?? .distantPast) < (rhs.endedAt ?? .distantPast)
        }.first { correction in
            guard correction.startedAt != nil || correction.endedAt != nil else { return false }
            let correctionStart = correction.startedAt ?? actual.startedAt
            let correctionEnd = correction.endedAt
                ?? actual.endedAt
                ?? correctionStart.addingTimeInterval(1)
            let actualSpan = TimeSpan(
                start: actual.startedAt,
                end: actual.endedAt ?? actual.startedAt.addingTimeInterval(1)
            )
            return actualSpan.intersection(
                with: TimeSpan(start: correctionStart, end: correctionEnd)
            ) != nil
        }
    }

    public static func detailID(for correction: ActivityCorrection) -> String {
        if let behavior = correction.behavior {
            if correction.categoryID == "sleep" { return "sleep.\(behavior)" }
            if let detail = engine.taxonomy.detail(majorID: correction.categoryID, behavior: behavior) {
                return detail.id
            }
        }
        return engine.taxonomy.major(for: correction.categoryID)?.details.first?.id
            ?? "\(correction.categoryID).automatic"
    }

    public static func detailID(for segment: TravelSegment) -> String {
        switch segment.mode {
        case .walking: return "movement.walking"
        case .running: return "movement.running"
        case .cycling: return "movement.cycling"
        case .subway: return "movement.subway"
        case .bus: return "movement.bus"
        case .car: return "movement.car"
        case .taxi: return "movement.car"
        case .train: return "movement.subway"
        case .ship: return "movement.ship"
        case .airplane: return "movement.airplane"
        }
    }

    private static func activityGapAnchor(
        _ actual: ActualRecord
    ) -> ActivityGapAnchor {
        let behavior = actual.behavior
            ?? engine.taxonomy.major(for: actual.categoryID)?.details.first?.behavior
            ?? actual.categoryID
        let detail = engine.taxonomy.detail(
            majorID: actual.categoryID,
            behavior: behavior
        )?.id ?? engine.taxonomy.major(for: actual.categoryID)?.details.first?.id
            ?? "\(actual.categoryID).automatic"
        return ActivityGapAnchor(
            majorCategoryID: actual.categoryID,
            detailID: detail,
            behavior: behavior
        )
    }

    public static func motion(for value: MotionKind) -> ActivityMotion {
        switch value {
        case .stationary: return .stationary
        case .walking: return .walking
        case .running: return .running
        case .cycling: return .cycling
        case .automotive: return .automotive
        case .unknown: return .unknown
        }
    }

    public static func behaviorHint(
        for value: String?,
        hasMovementAlgorithmResult: Bool
    ) -> String? {
        guard let value else { return nil }
        let normalized = value.localizedLowercase
        let movementBehaviors = [
            "walking", "running", "cycling", "automotive", "subway",
            "publictransit", "stairsup", "stairsdown", "elevator",
            "걷기", "걷", "달리기", "자전거", "자동차", "지하철",
            "대중교통", "계단", "엘리베이터"
        ]
        if movementBehaviors.contains(where: { normalized.contains($0) }) {
            return hasMovementAlgorithmResult ? value : nil
        }
        return value
    }

    private static func stableRecordID(
        originalID: UUID,
        start: Date,
        end: Date,
        override: ActivityClassificationOverride?
    ) -> UUID {
        guard start != end else { return originalID }
        let seed = [
            originalID.uuidString,
            String(start.timeIntervalSince1970),
            String(end.timeIntervalSince1970),
            override?.majorCategoryID ?? "original",
            override?.detailID ?? ""
        ].joined(separator: "|")
        return ActivityStableID.uuid(seed: seed)
    }

    public static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private static func normalizedSleepSpans(_ spans: [TimeSpan]) -> [TimeSpan] {
        let ordered = spans
            .filter { $0.duration > 0 }
            .sorted {
                if $0.start != $1.start { return $0.start < $1.start }
                return $0.end < $1.end
            }
        var result: [TimeSpan] = []
        for span in ordered {
            guard let previous = result.last, span.start <= previous.end else {
                result.append(span)
                continue
            }
            result[result.count - 1] = TimeSpan(
                start: previous.start,
                end: max(previous.end, span.end)
            )
        }
        return result
    }

    private static func makeConfirmedSleepActual(
        _ span: TimeSpan,
        createdAt: Date
    ) -> ActualRecord {
        let id = ActivityStableID.uuid(
            seed: "confirmed-sleep|\(span.start.timeIntervalSince1970)|\(span.end.timeIntervalSince1970)"
        )
        return ActualRecord(
            id: id,
            planID: nil,
            title: "수면",
            categoryID: "sleep",
            startedAt: span.start,
            endedAt: span.end,
            source: .manual,
            confidence: .high,
            createdAt: createdAt,
            behavior: "core",
            evidence: ["사용자 확인 수면"],
            modelVersion: confirmedSleepModelVersion,
            manuallyCorrected: true
        )
    }
}
