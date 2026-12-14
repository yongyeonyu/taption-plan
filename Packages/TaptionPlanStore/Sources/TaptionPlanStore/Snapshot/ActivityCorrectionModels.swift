import Foundation
import TaptionPlanCore

// `ActivityCorrection`은 `TaptionPlanCore/Domain/ActivityCorrection.swift`에 있다.

public struct ActivityCorrectionOption: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var behavior: String?
    public var categoryID: String
    public var systemImage: String
    public var isAutomatic: Bool
    public var isCustom: Bool
    public var isAutomaticOnly: Bool

    public init(
        id: String,
        title: String,
        behavior: String?,
        categoryID: String,
        systemImage: String,
        isAutomatic: Bool,
        isCustom: Bool,
        isAutomaticOnly: Bool = false
    ) {
        self.id = id
        self.title = title
        self.behavior = behavior
        self.categoryID = categoryID
        self.systemImage = systemImage
        self.isAutomatic = isAutomatic
        self.isCustom = isCustom
        self.isAutomaticOnly = isAutomaticOnly
    }

    public var correction: ActivityCorrection {
        ActivityCorrection(
            title: title,
            behavior: behavior,
            categoryID: categoryID
        )
    }

    public static func custom(_ title: String) -> ActivityCorrectionOption {
        let normalized = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let systemImage = normalized.contains("양치")
            || normalized.contains("brush")
            ? "toothbrush.fill"
            : "tag.fill"
        return ActivityCorrectionOption(
            id: "custom.\(title)",
            title: title,
            behavior: nil,
            categoryID: "activity",
            systemImage: systemImage,
            isAutomatic: false,
            isCustom: true,
            isAutomaticOnly: false
        )
    }
}

public enum ActivityCorrectionEngine {
    /// 경계가 조금 움직인 자동 기록에 고아 교정을 이어 붙일 최소 겹침 비율(D4, ACC1214A06).
    public static let overlapMatchThreshold: Double = 0.6

    public static func replacingActivity(
        in existing: ActivityCorrection?,
        with option: ActivityCorrectionOption,
        fallbackSpan: TimeSpan? = nil
    ) -> ActivityCorrection {
        var correction = option.correction
        correction.startedAt = existing?.startedAt ?? fallbackSpan?.start
        correction.endedAt = existing?.endedAt ?? fallbackSpan?.end
        return correction
    }

    /// ID가 정확히 일치하거나, 고아 교정 중 시간 겹침(>= 60%)이 가장 큰 교정을 찾는다(D4, ACC1214A06).
    public static func matchingCorrection(
        for actual: ActualRecord,
        in corrections: [UUID: ActivityCorrection],
        occupiedIDs: Set<UUID> = []
    ) -> ActivityCorrection? {
        if let direct = corrections[actual.id] {
            return direct
        }
        guard actual.source != .manual, let actualEnd = actual.endedAt, actualEnd > actual.startedAt else {
            return nil
        }
        let actualSpan = TimeSpan(start: actual.startedAt, end: actualEnd)
        var best: (ratio: Double, correction: ActivityCorrection)?
        for (id, correction) in corrections where !occupiedIDs.contains(id) {
            guard let start = correction.startedAt, let end = correction.endedAt, end > start else {
                continue
            }
            let correctionSpan = TimeSpan(start: start, end: end)
            guard let overlap = actualSpan.intersection(with: correctionSpan) else { continue }
            let denominator = max(actualSpan.duration, correctionSpan.duration)
            guard denominator > 0 else { continue }
            let ratio = overlap.duration / denominator
            guard ratio >= overlapMatchThreshold else { continue }
            if ratio > (best?.ratio ?? 0) {
                best = (ratio, correction)
            }
        }
        return best?.correction
    }

    public static func applying(
        _ corrections: [UUID: ActivityCorrection],
        to actuals: [ActualRecord]
    ) -> [ActualRecord] {
        guard !corrections.isEmpty else { return actuals }
        let presentIDs = Set(actuals.map(\.id))
        let occupiedIDs = presentIDs.intersection(corrections.keys)
        return actuals.map { actual in
            let direct = corrections[actual.id]
            let matched = direct ?? matchingCorrection(for: actual, in: corrections, occupiedIDs: occupiedIDs)
            guard let correction = matched else { return actual }
            var value = actual
            value.title = correction.title
            value.behavior = correction.behavior
            value.categoryID = correction.categoryID
            if direct != nil {
                if let startedAt = correction.startedAt {
                    value.startedAt = startedAt
                }
                if let endedAt = correction.endedAt {
                    value.endedAt = endedAt
                }
            }
            value.manuallyCorrected = true
            return value
        }
    }
}
