import Foundation

/// AI에게 맡긴 일(대표 결정 2026-12-06, SET1204A01 9절). 연결한 AI가 주기적으로 돌 때 무엇을 할지 사용자가 고른다.
/// 앱은 고른 목록을 앱 상태(`settings.aiJobs`)로 알릴 뿐이고, 실제로 하는 것은 연결한 AI다.
public enum AssistantAIJob: String, CaseIterable, Identifiable, Codable, Sendable {
    case bubble
    case recordFix
    case ledger
    case tripShare
    case goalCoach
    case dayCard
    case memoPolish
    case remindPlan
    case remindNote
    case remindTodo

    public var id: String { rawValue }

    /// 리마인드(일정·노트·할 일)는 화면에서 따로 묶는다.
    public var isReminder: Bool {
        switch self {
        case .remindPlan, .remindNote, .remindTodo: true
        default: false
        }
    }

    /// 값을 정하지 않았을 때 켜 두는 일.
    public var startsOn: Bool {
        switch self {
        case .bubble, .recordFix, .ledger, .remindPlan, .remindTodo: true
        default: false
        }
    }

    public static func key(_ job: Self) -> String { "assistantAIJob.\(job.rawValue)" }

    public static func isOn(_ job: Self, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key(job)) as? Bool ?? job.startsOn
    }

    public static func set(_ job: Self, on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: key(job))
    }

    /// 지금 켜 둔 일(정한 순서대로).
    public static func enabled(_ defaults: UserDefaults = .standard) -> [Self] {
        allCases.filter { isOn($0, defaults: defaults) }
    }
}
