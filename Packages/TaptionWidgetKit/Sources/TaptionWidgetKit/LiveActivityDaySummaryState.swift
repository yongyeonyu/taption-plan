import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionDiagnostics
import TaptionWatchSync

/// 다이나믹 아일랜드에 실어 보내는 오늘 요약. ActivityKit payload 한도(4KB) 안에 들도록
/// 표시에 필요한 짧은 값만 담는다. 글자는 앱이 지도 카운터와 같은 표기로 만들어 넘긴다.
public struct SensorCollectionDaySummary: Codable, Hashable, Sendable {
    public struct Category: Codable, Hashable, Sendable {
        public var id: String
        public var title: String
        public var minutes: Int
        public var durationText: String
        public var hex: String

        public init(
            id: String,
            title: String,
            minutes: Int,
            durationText: String,
            hex: String
        ) {
            self.id = id
            self.title = title
            self.minutes = minutes
            self.durationText = durationText
            self.hex = hex
        }
    }

    public var categories: [Category]
    public var steps: Int
    public var meters: Int
    public var distanceText: String

    public init(
        categories: [Category],
        steps: Int,
        meters: Int,
        distanceText: String
    ) {
        self.categories = categories
        self.steps = steps
        self.meters = meters
        self.distanceText = distanceText
    }
}

extension SensorCollectionActivityPolicy {
    /// 표시 값이 실제로 바뀐 경우에만 ActivityKit으로 보낸다.
    public static func shouldPublishUpdate(
        previous: SensorCollectionActivityAttributes.ContentState,
        next: SensorCollectionActivityAttributes.ContentState
    ) -> Bool {
        previous != next
    }
}

/// 잠금 화면의 빨간 심박 표시(대표 결정 2026-11-08). 외부 수신 센서(Apple Watch)일 때만 보인다.
public enum SensorExternalHeartPolicy {
    public static let freshSeconds: TimeInterval = 180

    /// 받은 지 3분이 넘은 심박은 숨긴다(REV1110A04).
    public static func text(
        isExternalSample: Bool?,
        heartRate: Double?,
        updatedAt: Date? = nil,
        now: Date = .now
    ) -> String? {
        guard isExternalSample == true else { return nil }
        if heartRate != nil, let updatedAt, now.timeIntervalSince(updatedAt) > freshSeconds { return nil }
        guard let heartRate, heartRate.isFinite, heartRate > 0, heartRate < 1000 else { return "♥︎" }
        return "♥︎ \(Int(heartRate.rounded()))"
    }
}
