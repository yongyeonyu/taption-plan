import Foundation
import TaptionPlanCore

/// 수면 기록의 출처(SLP1210A01). 워치·HealthKit이 잰 수면과, 휴대폰 근거로 잡은 추정을
/// 화면에서 구분한다. 자동 기록의 근거를 숨기지 않고, 추정인 구간에는 「추정」을 붙인다.
public enum SleepProvenance: String, CaseIterable, Sendable {
    /// 워치가 직접 잰 수면.
    case appleWatch
    /// HealthKit(아이폰·서드파티 수면 앱)이 남긴 수면.
    case healthKit
    /// 휴대폰 근거(동작·충전·위치·화면·걸음)로 잡은 구간.
    case phoneEstimate
    /// 사람이 직접 넣거나 고친 기록.
    case userRecord

    /// 휴대폰 수면 감지기가 남기는 behavior 표식. 모델 버전 문자열보다 오래 산다.
    private static let phoneBehaviors: Set<String> = [
        "sleep-score",
        "iphone-sleep",
        "charging-inactivity-sleep",
        "sleep-rule",
    ]

    public static func of(_ actual: ActualRecord) -> SleepProvenance {
        switch actual.source {
        case .appleWatch: return .appleWatch
        case .healthKit: return .healthKit
        case .manual, .timer, .calendar, .photo: return .userRecord
        case .motion, .location, .media, .call, .appUsage:
            // 자동 기록 가운데 수면으로 잡힌 것은 휴대폰 근거로 만든 추정이다.
            if let behavior = actual.behavior, phoneBehaviors.contains(behavior) {
                return .phoneEstimate
            }
            return AutomaticRecordTimelineEngine.isSleep(actual) ? .phoneEstimate : .userRecord
        }
    }

    /// 화면에 「추정」을 붙여야 하는가.
    public var isEstimate: Bool { self == .phoneEstimate }

    /// 화면에 보일 제목. 추정 구간이면 제목 뒤에 「추정」을 붙인다.
    public static func displayTitle(
        for actual: ActualRecord,
        language: MapHomeLanguage = .current
    ) -> String {
        guard of(actual).isEstimate else { return actual.title }
        let suffix = language.text("추정", "estimated")
        guard !actual.title.localizedCaseInsensitiveContains(suffix) else {
            return actual.title
        }
        return "\(actual.title) · \(suffix)"
    }

    /// 상세 화면에 덧붙일 근거 한 줄. 근거가 직접 잰 값이면 nil이다.
    public static func evidenceNote(
        for actual: ActualRecord,
        language: MapHomeLanguage = .current
    ) -> String? {
        guard of(actual).isEstimate else { return nil }
        return language.text(
            "동작·충전·위치·화면 근거로 잡은 구간입니다",
            "Estimated from motion, charging, location, and screen evidence"
        )
    }
}
