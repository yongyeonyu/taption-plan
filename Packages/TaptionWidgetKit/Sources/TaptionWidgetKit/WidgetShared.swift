import ActivityKit
import Foundation
import OSLog
import SwiftUI
import TaptionPlanCore
import TaptionPlanStore
import TaptionDiagnostics
import TaptionWatchSync

public enum TaptionWidgetKind {
    public static let schedule = "TaptionScheduleWidget"
}

public enum TaptionWidgetCommandKind: String, Codable, CaseIterable, Sendable {
    case complete
    case postponeThirtyMinutes
    case moveToNextFreeTime
    case stopCurrentActivity
}

public struct TaptionWidgetCommand: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var planID: UUID
    public var kind: TaptionWidgetCommandKind
    public var requestedAt: Date
    public var appliedToSharedRepository: Bool?

    public init(
        id: UUID = UUID(),
        planID: UUID,
        kind: TaptionWidgetCommandKind,
        requestedAt: Date = .now,
        appliedToSharedRepository: Bool? = nil
    ) {
        self.id = id
        self.planID = planID
        self.kind = kind
        self.requestedAt = requestedAt
        self.appliedToSharedRepository = appliedToSharedRepository
    }
}

public enum TaptionWidgetLane: String, Codable, CaseIterable, Sendable {
    case schedule
    case location
    case movement
    case sleep
    case activity
    case appUsage
    case action

    public static let automatic: [Self] = [
        .schedule,
        .location,
        .movement,
        .sleep,
        .activity,
        .appUsage,
    ]

    /// The timetable row this lane mirrors. `action` has no automatic row.
    public var rowKind: TimelineRowKind? {
        TimelineRowKind(categoryID: rawValue)
    }

    public var title: String {
        rowKind?.title ?? "액션"
    }

    public var localizedTitle: String {
        switch self {
        case .schedule:
            AppLanguagePreference.text(korean: "일정", english: "Schedule")
        case .location:
            AppLanguagePreference.text(korean: "위치", english: "Location")
        case .movement:
            AppLanguagePreference.text(korean: "이동", english: "Movement")
        case .sleep:
            AppLanguagePreference.text(korean: "수면", english: "Sleep")
        case .activity:
            AppLanguagePreference.text(korean: "활동", english: "Activity")
        case .appUsage:
            AppLanguagePreference.text(korean: "어플", english: "Apps")
        case .action:
            AppLanguagePreference.text(korean: "액션", english: "Actions")
        }
    }

    public var systemImage: String {
        rowKind?.systemImage ?? "checklist.checked"
    }
}

public struct TaptionWidgetItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var categoryID: String
    public var startsAt: Date
    public var endsAt: Date
    public var status: String
    public var isFixed: Bool
    public var categoryName: String?
    public var categoryHex: String?
    public var lane: TaptionWidgetLane?
    /// 끝나지 않은 자동 기록. 위젯이 그리는 시각까지 막대를 늘린다(WLA1117A01). 옛 payload에는 없다.
    public var isOpenEnded: Bool?

    public init(
        id: UUID,
        title: String,
        categoryID: String,
        startsAt: Date,
        endsAt: Date,
        status: String,
        isFixed: Bool,
        categoryName: String? = nil,
        categoryHex: String? = nil,
        lane: TaptionWidgetLane? = nil,
        isOpenEnded: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.categoryID = categoryID
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.status = status
        self.isFixed = isFixed
        self.categoryName = categoryName
        self.categoryHex = categoryHex
        self.lane = lane
        self.isOpenEnded = isOpenEnded
    }

    public var isRunning: Bool {
        status == "running"
    }

    public var isCompleted: Bool {
        status == "completed"
    }

    public var resolvedLane: TaptionWidgetLane {
        if let lane { return lane }
        return switch categoryID {
        case "calendar": .schedule
        case "location": .location
        case "movement": .movement
        case "sleep": .sleep
        case "activity": .activity
        case "appUsage": .appUsage
        default: .action
        }
    }
}

public enum TaptionWidgetPlaybackEngine {
    public static let defaultWindowDuration: TimeInterval = 6 * 3_600
    public static var defaultResolutionLabel: String { AppLanguagePreference.text("6시간", "6h") }

    public static func lanes(
        for items: [TaptionWidgetItem],
        at date: Date,
        windowDuration: TimeInterval = defaultWindowDuration
    ) -> [TaptionWidgetLane] {
        let hasAction = visibleItems(
            in: .action,
            from: items,
            at: date,
            windowDuration: windowDuration
        ).isEmpty == false
        return TaptionWidgetLane.automatic + (hasAction ? [.action] : [])
    }

    public static func visibleItems(
        in lane: TaptionWidgetLane,
        from items: [TaptionWidgetItem],
        at date: Date,
        windowDuration: TimeInterval = defaultWindowDuration
    ) -> [TaptionWidgetItem] {
        let halfWindow = max(60, windowDuration) / 2
        let start = date.addingTimeInterval(-halfWindow)
        let end = date.addingTimeInterval(halfWindow)
        return items
            .filter { $0.resolvedLane == lane }
            .filter { lane != .action || !$0.isCompleted }
            .filter { $0.startsAt < end && start < $0.endsAt }
            .sorted {
                if $0.startsAt == $1.startsAt {
                    return $0.endsAt < $1.endsAt
                }
                return $0.startsAt < $1.startsAt
            }
    }

    public static func activeItems(
        in lane: TaptionWidgetLane,
        from items: [TaptionWidgetItem],
        at date: Date
    ) -> [TaptionWidgetItem] {
        items
            .filter { $0.resolvedLane == lane }
            .filter { lane != .action || !$0.isCompleted }
            .filter { $0.startsAt <= date && date < $0.endsAt }
            .sorted { $0.startsAt < $1.startsAt }
    }

    public static func timelineDates(
        for items: [TaptionWidgetItem],
        from now: Date,
        horizon: Date,
        minuteInterval: Int = 1
    ) -> [Date] {
        guard now < horizon else { return [now] }
        let step = TimeInterval(max(1, minuteInterval) * 60)
        var dates = [now]
        var next = now.addingTimeInterval(step)
        while next <= horizon {
            dates.append(next)
            next = next.addingTimeInterval(step)
        }
        dates.append(contentsOf: items.flatMap { [$0.startsAt, $0.endsAt] })
        return Array(Set(dates.filter { now <= $0 && $0 <= horizon }))
            .sorted()
    }
}

/// 홈 화면 위젯 타임라인 계획(A3). 하루 갱신 예산이 바닥나 WidgetKit이 다시 묻지 않아도
/// 현재선·시각·지금 칸이 넘어가도록 몇 시간치 항목을 미리 만든다. 다시 묻는 시각은 전과 같은
/// 15분 뒤라 예산을 더 쓰지 않고, 그 사이 갱신되면 새 타임라인이 남은 항목을 대신한다.
public enum TaptionWidgetTimelinePlanner {
    /// WidgetKit에 다시 묻는 시각(전과 같음).
    public static let refreshInterval: TimeInterval = 15 * 60
    /// 미리 만드는 항목의 끝.
    public static let entryHorizon: TimeInterval = 4 * 3_600
    /// 항목 수 상한. 4시간 분 단위(241) + 일정 경계 + 고양이 걸음보다 넉넉하다.
    public static let maxEntryCount = 480

    public struct Plan: Equatable {
        public var entryDates: [Date]
        public var refreshDate: Date

        public init(
            entryDates: [Date],
            refreshDate: Date
        ) {
            self.entryDates = entryDates
            self.refreshDate = refreshDate
        }
    }

    public static func plan(
        for items: [TaptionWidgetItem],
        from now: Date,
        reducesMotion: Bool
    ) -> Plan {
        let horizon = now.addingTimeInterval(entryHorizon)
        var dates = TaptionWidgetPlaybackEngine.timelineDates(
            for: items,
            from: now,
            horizon: horizon
        )
        // WidgetKit may put a widget in its low-frequency rendering mode,
        // where AnimationTimelineSchedule is evaluated only once.  Keep a
        // short explicit playback window as a fallback so the cat still
        // advances on the home screen.  The entries are limited to one walk
        // cycle; real data boundaries continue to control the long timeline.
        if !reducesMotion {
            let step = TaptionWidgetCatWalkEngine.defaultStepDuration
            let playbackEnd = min(
                horizon,
                now.addingTimeInterval(TaptionWidgetCatWalkEngine.sequenceDuration)
            )
            var frame = now.addingTimeInterval(step)
            while frame <= playbackEnd {
                dates.append(frame)
                frame = frame.addingTimeInterval(step)
            }
        }
        let entryDates = Array(Array(Set(dates)).sorted().prefix(maxEntryCount))
        return Plan(
            entryDates: entryDates,
            refreshDate: now.addingTimeInterval(refreshInterval)
        )
    }
}

public enum TaptionWidgetAutoScrollEngine {
    public static let visibleRowCount = 4
    public static let cycleDuration: TimeInterval = 6

    public static func progress(
        at date: Date,
        rowCount: Int,
        visibleRows: Int = visibleRowCount,
        reducesMotion: Bool = false
    ) -> Double {
        guard rowCount > max(1, visibleRows) else { return 0 }
        if reducesMotion {
            let minute = Int(
                floor(date.timeIntervalSinceReferenceDate / 60)
            )
            return minute.isMultiple(of: 2) ? 0 : 1
        }

        let rawPhase = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: cycleDuration)
        let phase = rawPhase < 0 ? rawPhase + cycleDuration : rawPhase
        switch phase {
        case 0..<2:
            return 0
        case 2..<3:
            return eased(phase - 2)
        case 3..<5:
            return 1
        default:
            return 1 - eased(phase - 5)
        }
    }

    public static func offset(
        at date: Date,
        contentHeight: Double,
        viewportHeight: Double,
        rowCount: Int,
        visibleRows: Int = visibleRowCount,
        reducesMotion: Bool = false
    ) -> Double {
        // A fixed lane count can be larger than the nominal family limit
        // while still fitting in the actual widget height. In that case
        // there is no content to reveal, so never run the vertical motion.
        guard contentHeight > viewportHeight else { return 0 }
        return max(0, contentHeight - viewportHeight)
            * progress(
                at: date,
                rowCount: rowCount,
                visibleRows: visibleRows,
                reducesMotion: reducesMotion
            )
    }

    private static func eased(_ value: Double) -> Double {
        let clamped = min(1, max(0, value))
        return clamped * clamped * (3 - (2 * clamped))
    }
}

public enum TaptionWidgetContentPolicy {
    public static func locationTitle(
        displayName: String,
        floor: Int?
    ) -> String {
        let cleanName = displayName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let baseTitle = cleanName.isEmpty ? "위치 기록" : cleanName
        guard let floor else { return baseTitle }
        return "\(baseTitle) · \(floor)층"
    }
}

public enum TaptionWidgetCommandEngine {
    public static func apply(
        _ command: TaptionWidgetCommand,
        to source: TaptionDataSnapshot
    ) throws -> TaptionDataSnapshot {
        guard let index = source.plans.firstIndex(where: {
            $0.id == command.planID
        }) else {
            return source
        }
        var snapshot = source
        let plan = snapshot.plans[index]
        switch command.kind {
        case .complete, .stopCurrentActivity:
            let result = QuickActionEngine.complete(
                plan: plan,
                actuals: snapshot.actuals,
                at: command.requestedAt,
                copyPlannedDurationWhenMissing:
                    command.kind == .complete
            )
            snapshot.plans[index] = result.plan
            snapshot.actuals = result.actuals
        case .postponeThirtyMinutes:
            snapshot.plans[index] = try QuickActionEngine.postpone(plan: plan)
        case .moveToNextFreeTime:
            let occupied = snapshot.plans
                .filter {
                    $0.id != command.planID && $0.status != .skipped
                }
                .map(\.span)
                + snapshot.calendarEvents.map(\.span)
            snapshot.plans[index] = try QuickActionEngine.moveToNextFreeTime(
                plan: plan,
                occupied: occupied,
                after: command.requestedAt
            )
        }
        snapshot.updatedAt = .now
        return snapshot
    }
}

public struct TaptionWidgetPayload: Codable, Hashable, Sendable {
    public var generatedAt: Date
    public var sourceSnapshotUpdatedAt: Date?
    public var sourceFingerprint: String?
    public var viewportStart: Date
    public var viewportEnd: Date
    public var displayCenterDate: Date?
    public var displayDuration: TimeInterval?
    public var displayResolutionLabel: String?
    public var items: [TaptionWidgetItem]
    public var catStyle: String
    public var hidesSensitiveContent: Bool
    public var weatherSymbolName: String?
    public var temperatureCelsius: Double?
    public var reducesMotion: Bool?
    public var locationTrackingEnabled: Bool? = nil
    public var locationPermissionState: String? = nil

    public struct Spending: Hashable, Codable, Sendable {
        public let dayKRW: Double
        public let monthKRW: Double
        private let dayStart: Date

        public init?(dayKRW: Double, monthKRW: Double, date: Date, calendar: Calendar) {
            guard dayKRW.isFinite, monthKRW.isFinite, dayKRW >= 0, monthKRW >= 0 else { return nil }
            self.dayKRW = dayKRW
            self.monthKRW = monthKRW
            self.dayStart = calendar.startOfDay(for: date)
        }

        public func applies(at date: Date, calendar: Calendar) -> Bool {
            dayStart == calendar.startOfDay(for: date)
        }
    }

    public var spending: Spending? = nil

    public func visibleSpending(at date: Date, locked: Bool, calendar: Calendar = .current) -> Spending? {
        guard !locked, !hidesSensitiveContent, let spending, spending.applies(at: date, calendar: calendar) else { return nil }
        return spending
    }

    /// payload는 만든 시각의 끝만 담아 열린 기록 막대가 멈췄다. 그리는 시각을 막 지나도록 늘려
    /// 막대가 자라고 지금 칸으로도 잡히게 한다(WLA1117A01).
    public func extendingOpenEndedItems(to date: Date) -> TaptionWidgetPayload {
        guard items.contains(where: { $0.isOpenEnded == true }) else { return self }
        let end = date.addingTimeInterval(1)
        var copy = self
        copy.items = items.map { item in
            guard item.isOpenEnded == true, item.endsAt < end else { return item }
            var item = item
            item.endsAt = end
            return item
        }
        return copy
    }

    public static var empty: TaptionWidgetPayload {
        let calendar = Calendar.autoupdatingCurrent
        let day = calendar.startOfDay(for: .now)
        return TaptionWidgetPayload(
            generatedAt: .now,
            sourceSnapshotUpdatedAt: nil,
            sourceFingerprint: nil,
            viewportStart: day,
            viewportEnd: day.addingTimeInterval(86_400),
            displayCenterDate: .now,
            displayDuration: TaptionWidgetPlaybackEngine.defaultWindowDuration,
            displayResolutionLabel: TaptionWidgetPlaybackEngine.defaultResolutionLabel,
            items: [],
            catStyle: "calico",
            hidesSensitiveContent: true,
            weatherSymbolName: nil,
            temperatureCelsius: nil,
            reducesMotion: false
        )
    }

    public static var placeholder: TaptionWidgetPayload {
        let calendar = Calendar.autoupdatingCurrent
        let day = calendar.startOfDay(for: .now)
        let now = Date.now
        return TaptionWidgetPayload(
            generatedAt: .now,
            sourceSnapshotUpdatedAt: nil,
            sourceFingerprint: nil,
            viewportStart: day,
            viewportEnd: day.addingTimeInterval(86_400),
            displayCenterDate: now,
            displayDuration: TaptionWidgetPlaybackEngine.defaultWindowDuration,
            displayResolutionLabel: TaptionWidgetPlaybackEngine.defaultResolutionLabel,
            items: [
                TaptionWidgetItem(
                    id: UUID(),
                    title: AppLanguagePreference.text("팀 회의", "Team meeting"),
                    categoryID: "calendar",
                    startsAt: now.addingTimeInterval(-2.82 * 3_600),
                    endsAt: now.addingTimeInterval(-1.14 * 3_600),
                    status: "planned",
                    isFixed: true,
                    lane: .schedule
                ),
                TaptionWidgetItem(
                    id: UUID(),
                    title: AppLanguagePreference.text("회사 · 10층", "Office · 10F"),
                    categoryID: "location",
                    startsAt: now.addingTimeInterval(-2.5 * 3_600),
                    endsAt: now.addingTimeInterval(1.6 * 3_600),
                    status: "recorded",
                    isFixed: true,
                    lane: .location
                ),
                TaptionWidgetItem(
                    id: UUID(),
                    title: AppLanguagePreference.text("자동차", "Car"),
                    categoryID: "movement",
                    startsAt: now.addingTimeInterval(-0.8 * 3_600),
                    endsAt: now.addingTimeInterval(-0.25 * 3_600),
                    status: "recorded",
                    isFixed: true,
                    lane: .movement
                ),
                TaptionWidgetItem(
                    id: UUID(),
                    title: AppLanguagePreference.text("수면", "Sleep"),
                    categoryID: "sleep",
                    startsAt: now.addingTimeInterval(-4.8 * 3_600),
                    endsAt: now.addingTimeInterval(-1.2 * 3_600),
                    status: "recorded",
                    isFixed: true,
                    lane: .sleep
                ),
                TaptionWidgetItem(
                    id: UUID(),
                    title: AppLanguagePreference.text("걷기", "Walking"),
                    categoryID: "exercise",
                    startsAt: now.addingTimeInterval(-0.2 * 3_600),
                    endsAt: now.addingTimeInterval(0.2 * 3_600),
                    status: "recorded",
                    isFixed: true,
                    lane: .activity
                ),
                TaptionWidgetItem(
                    id: UUID(),
                    title: AppLanguagePreference.text("신제품 기획", "Product planning"),
                    categoryID: "project",
                    startsAt: now.addingTimeInterval(-0.24 * 3_600),
                    endsAt: now.addingTimeInterval(1.98 * 3_600),
                    status: "running",
                    isFixed: false,
                    lane: .action
                ),
            ],
            catStyle: "calico",
            hidesSensitiveContent: false,
            weatherSymbolName: "cloud.sun",
            temperatureCelsius: 23,
            reducesMotion: false
        )
    }

    public init(
        generatedAt: Date,
        sourceSnapshotUpdatedAt: Date? = nil,
        sourceFingerprint: String? = nil,
        viewportStart: Date,
        viewportEnd: Date,
        displayCenterDate: Date? = nil,
        displayDuration: TimeInterval? = nil,
        displayResolutionLabel: String? = nil,
        items: [TaptionWidgetItem],
        catStyle: String,
        hidesSensitiveContent: Bool,
        weatherSymbolName: String? = nil,
        temperatureCelsius: Double? = nil,
        reducesMotion: Bool? = nil,
        locationTrackingEnabled: Bool? = nil,
        locationPermissionState: String? = nil
    ) {
        self.generatedAt = generatedAt
        self.sourceSnapshotUpdatedAt = sourceSnapshotUpdatedAt
        self.sourceFingerprint = sourceFingerprint
        self.viewportStart = viewportStart
        self.viewportEnd = viewportEnd
        self.displayCenterDate = displayCenterDate
        self.displayDuration = displayDuration
        self.displayResolutionLabel = displayResolutionLabel
        self.items = items
        self.catStyle = catStyle
        self.hidesSensitiveContent = hidesSensitiveContent
        self.weatherSymbolName = weatherSymbolName
        self.temperatureCelsius = temperatureCelsius
        self.reducesMotion = reducesMotion
        self.locationTrackingEnabled = locationTrackingEnabled
        self.locationPermissionState = locationPermissionState
    }
}
