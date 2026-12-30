// PlanWBS v1. 두 독립 저장소의 본 앱에 같은 파일을 포함한다.
import Foundation
import Darwin

struct PlanWBSExchange: Sendable {
    static let group = "group.com.mojosoft.bokki.planwbs"
    enum Side: String, Sendable { case plan, wbs }
    enum Failure: Error { case unavailable, disconnected, invalid, changed }
    struct Activity: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let start: Date
        let end: Date?
        let category: String
        let source: String
        let corrected: Bool
    }
    struct Work: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let title: String
        let category: String
        let start: Date
        let end: Date
        let allDay: Bool
    }
    struct Allocation: Codable, Equatable, Sendable {
        let row: UUID
        let start: Date
        let end: Date
    }
    struct Decision: Codable, Equatable, Sendable {
        let activity: Activity
        // 빈 배열은 사용자가 명시적으로 제외한 기록이다.
        let parts: [Allocation]
    }
    struct Actuals: Codable, Equatable, Sendable {
        let updated: Date
        let from: Date
        let zone: String
        let items: [Activity]
    }
    struct Schedule: Codable, Equatable, Sendable {
        let updated: Date
        let project: UUID
        let document: UUID
        let zone: String
        let items: [Work]
    }
    struct State: Codable, Equatable, Sendable {
        var version = 1
        var revision = UUID()
        var plan: UUID?
        var wbs: UUID?
        var actuals: Actuals?
        var schedule: Schedule?
        var decisions: [UUID: Decision] = [:]
        var connected: Bool { plan != nil && wbs != nil }
        func token(_ side: Side) -> UUID? { side == .plan ? plan : wbs }

        func validate() throws {
            guard version == 1, plan != nil || actuals == nil, wbs != nil || schedule == nil,
                  actuals.map({ TimeZone(identifier: $0.zone) != nil }) ?? true,
                  schedule.map({ TimeZone(identifier: $0.zone) != nil }) ?? true
            else { throw Failure.invalid }
            var records = [UUID: Activity]()
            for item in actuals?.items ?? [] {
                guard records.updateValue(item, forKey: item.id) == nil, item.end.map({ $0 > item.start }) ?? true,
                      item.category.count <= 80 else { throw Failure.invalid }
            }
            var rows = Set<UUID>()
            for work in schedule?.items ?? [] {
                guard rows.insert(work.id).inserted, work.end >= work.start,
                      work.title.count <= 256, work.category.count <= 80 else { throw Failure.invalid }
            }
            for (id, d) in decisions {
                guard connected, records[id] == d.activity, let end = d.activity.end else { throw Failure.invalid }
                var last = d.activity.start
                for part in d.parts {
                    guard rows.contains(part.row), part.start >= last, part.end <= end, part.end > part.start
                    else { throw Failure.invalid }
                    last = part.end
                }
            }
        }
    }
    let directory: URL
    init(directory: URL) { self.directory = directory }
    static func live() throws -> Self {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw Failure.unavailable }
        return Self(directory: root.appendingPathComponent("PlanWBS/v1", isDirectory: true))
    }

    // 잠금 파일은 교체하지 않는다. 두 앱이 같은 세대를 읽고 각각 덮어쓰는 것을 방지한다.
    private func transaction(_ edit: (inout State) throws -> Void) throws -> State {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        try folder.setResourceValues(resource)
        let fd = open(directory.appendingPathComponent("exchange.lock").path, O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { throw Failure.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw Failure.unavailable }
        defer { flock(fd, LOCK_UN) }
        let file = directory.appendingPathComponent("exchange.json")
        var state = State()
        do {
            let data = try Data(contentsOf: file)
            state = try JSONDecoder().decode(State.self, from: data)
            try state.validate()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // 아직 연결하지 않은 새 폴더. 잠긴 파일이나 읽기 실패는 빈 데이터로 취급하지 않는다.
        }
        try Task.checkCancellation()
        let old = state
        try edit(&state)
        if state != old {
            try state.validate()
            state.revision = UUID()
            let data = try JSONEncoder().encode(state)
            #if os(iOS)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: file, options: .atomic)
            #endif
        }
        return state
    }

    func join(_ side: Side, token: UUID) throws -> State {
        try transaction { state in
            if state.token(side) != nil && state.token(side) != token { state = State() }
            if side == .plan { state.plan = token } else { state.wbs = token }
        }
    }

    private func update(_ side: Side, _ token: UUID, _ edit: (inout State) throws -> Void) throws -> State {
        try transaction { state in
            guard state.token(side) == token else { throw Failure.disconnected }
            try edit(&state)
        }
    }

    func leave(_ side: Side, token: UUID) throws {
        _ = try update(side, token) { $0 = State() }
    }

    func read(_ side: Side, token: UUID) throws -> State {
        try update(side, token) { _ in }
    }

    func publish(_ actuals: Actuals, token: UUID) throws -> State {
        try update(.plan, token) { state in
            guard state.connected else {
                state.actuals = nil
                return
            }
            if let previous = state.actuals, previous.from == actuals.from,
               previous.zone == actuals.zone, previous.items == actuals.items,
               abs(actuals.updated.timeIntervalSince(previous.updated)) < 60 { return }
            let byID = Dictionary(actuals.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            state.decisions = state.decisions.filter { byID[$0.key] == $0.value.activity }
            state.actuals = actuals
        }
    }

    func publish(_ schedule: Schedule, token: UUID) throws -> State {
        try update(.wbs, token) { state in
            if let previous = state.schedule, previous.project == schedule.project, previous.document == schedule.document,
               previous.zone == schedule.zone, previous.items == schedule.items { return }
            if state.schedule?.project != schedule.project || state.schedule?.document != schedule.document {
                state.decisions = [:]
            }
            let ids = Set(schedule.items.map(\.id))
            state.decisions = state.decisions.filter { $0.value.parts.allSatisfy { ids.contains($0.row) } }
            state.schedule = schedule
        }
    }

    func decide(_ activity: Activity, parts: [Allocation]?, token: UUID, revision: UUID) throws -> State {
        try update(.wbs, token) { state in
            guard state.connected, state.revision == revision,
                  state.actuals?.items.contains(activity) == true else { throw Failure.changed }
            state.decisions[activity.id] = parts.map { Decision(activity: activity, parts: $0) }
        }
    }
}
