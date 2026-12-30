import Foundation
import Observation
import SwiftUI
import TaptionPlanCore

enum WBSActivityProjection {
    // 자유 입력 제목, 메모, 위치, 결제·건강 정보와 센서 증거는 이 경계를 넘지 않는다.
    static let names = [
        "movement": "이동", "activity": "활동", "project": "프로젝트", "work": "업무",
        "exercise": "운동", "study": "학습", "hobby": "취미", "routine": "일과",
        "rest": "휴식", "travel": "여행", "event": "이벤트", "food": "식생활",
        "family": "가족", "creative": "창작", "career": "커리어", "exam": "수험"
    ]
    private static func canShare(_ record: ActualRecord) -> Bool {
        switch record.source {
        case .manual, .timer:
            return true
        case .motion:
            // .motion에는 장소·수면 등 복합 추론도 있다. 검토한 Core Motion 생성 경로만 허용한다.
            guard record.modelVersion == "classifier-v1/motion",
                  record.categoryID == "movement" || record.categoryID == "activity",
                  record.routeID == nil, record.sensorChunkID == nil,
                  record.evidence.first == "iPhone Core Motion" else { return false }
            return record.evidence.dropFirst().allSatisfy { value in
                value == "짧은 끊김 이어 붙임" ||
                value.wholeMatch(of: #/행동 구간 [0-9]+초|짧은 멈춤 [0-9]+곳 합침/#) != nil
            }
        default:
            return false
        }
    }

    static func make(_ records: [ActualRecord], now: Date = .now, calendar: Calendar = .current) -> PlanWBSExchange.Actuals {
        let from = calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now))!
        let items = records.compactMap { record -> PlanWBSExchange.Activity? in
            guard canShare(record),
                  !["health", "sleep", "pregnancy", "finance", "photo", "location"].contains(record.categoryID),
                  record.startedAt <= now, record.endedAt.map({ $0 > from && $0 > record.startedAt }) ?? true
            else { return nil }
            return .init(id: record.id, start: max(from, record.startedAt), end: record.endedAt,
                         category: names[record.categoryID] ?? "활동",
                         source: record.source.rawValue, corrected: record.manuallyCorrected)
        }.sorted { $0.start != $1.start ? $0.start < $1.start : $0.id.uuidString < $1.id.uuidString }
        return .init(updated: now, from: from, zone: calendar.timeZone.identifier, items: items)
    }
}

@MainActor @Observable
final class PlanWBSConnection {
    static let shared = PlanWBSConnection()
    private static let key = "PlanWBS.planToken.v1"
    private let defaults: UserDefaults
    private(set) var token: UUID?
    private(set) var state: PlanWBSExchange.State?
    private(set) var failed = false
    private(set) var busy = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var serial = UInt64(0)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        token = defaults.string(forKey: Self.key).flatMap(UUID.init(uuidString:))
    }

    private func remember(_ value: UUID?) {
        token = value
        defaults.set(value?.uuidString, forKey: Self.key)
        state = nil
        failed = false
    }

    func connect(model: AppModel) async {
        guard !busy, token == nil, !model.isAppLocked, model.acceptsDataMutation(), model.hasLoadedFullSnapshot else { return }
        busy = true
        defer { busy = false }
        let id = UUID()
        do {
            let joined = try await Self.join(id)
            remember(id)
            state = joined
            refresh(model: model)
        } catch { failed = true }
    }

    @discardableResult
    func disconnect() async -> Bool {
        guard !busy else { return false }
        guard let id = token else { return true }
        busy = true
        defer { busy = false }
        serial &+= 1
        pending?.cancel()
        do {
            try await Self.leave(id)
        } catch PlanWBSExchange.Failure.disconnected {
            // 상대 앱이 이미 해제했다.
        } catch { failed = true; return false }
        remember(nil)
        return true
    }

    func refresh(model: AppModel) {
        guard token != nil, !model.isAppLocked, model.acceptsDataMutation(), model.hasLoadedFullSnapshot else { return }
        let repository = model.repository
        queue { try await repository.load().actuals }
    }

    // repository.save가 수락한 값만 전달한다. 센서 콜백마다 디스크를 다시 읽지 않는다.
    func committed(_ records: [ActualRecord]) {
        guard token != nil else { return }
        queue { records }
    }

    private func queue(_ read: @escaping @Sendable () async throws -> [ActualRecord]) {
        guard let id = token else { return }
        serial &+= 1
        let request = serial
        pending?.cancel()
        pending = Task {
            do {
                try await Task.sleep(for: .milliseconds(300))
                let records = try await read()
                try Task.checkCancellation()
                let next = try await Self.publish(records, token: id)
                guard serial == request else { return }
                state = next
                failed = false
            } catch PlanWBSExchange.Failure.disconnected {
                if serial == request { remember(nil) }
            } catch {
                if serial == request { failed = true }
            }
        }
    }

    @concurrent private static func join(_ id: UUID) async throws -> PlanWBSExchange.State {
        try PlanWBSExchange.live().join(.plan, token: id)
    }

    @concurrent private static func leave(_ id: UUID) async throws {
        try PlanWBSExchange.live().leave(.plan, token: id)
    }

    @concurrent private static func publish(_ records: [ActualRecord], token: UUID) async throws -> PlanWBSExchange.State {
        let snapshot = WBSActivityProjection.make(records)
        try Task.checkCancellation()
        return try PlanWBSExchange.live().publish(snapshot, token: token)
    }
}

struct PlanWBSSettings: View {
    let model: AppModel
    let language: MapHomeLanguage
    private let bridge = PlanWBSConnection.shared
    @Environment(\.scenePhase) private var phase
    @State private var day = Date.now
    @State private var expanded = false
    @State private var confirmDisconnect = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(language.text("두 앱을 모두 연결하면 최근 30일의 수동·타이머·순수 동작 기록에서 시각과 활동 분류를 이 기기의 BOKKI WBS와 공유합니다. 제목·메모·위치 및 건강 기반 추론은 제외됩니다.",
                               "Once both apps connect, WBS on this device receives times and categories for 30 days of manual, timer and motion-only records. Titles, notes and location or health inferences are excluded."))
                .font(.footnote).foregroundStyle(.secondary)
            if bridge.token != nil {
                if let state = bridge.state, state.connected, let schedule = state.schedule {
                    DisclosureGroup(isExpanded: $expanded) {
                        DatePicker(language.text("날짜", "Date"), selection: $day, displayedComponents: .date)
                        let tasks = schedule.items.filter { item in
                            let interval = Calendar.current.dateInterval(of: .day, for: day)!
                            return item.start < interval.end && (item.end > interval.start || interval.contains(item.start))
                        }
                        if tasks.isEmpty { Text(language.text("계획 없음", "No plans")) }
                        ForEach(tasks) { work in
                            VStack(alignment: .leading) {
                                Text(work.title)
                                HStack {
                                    Text(work.allDay ? language.text("하루 종일", "All day") :
                                         work.start.formatted(date: .omitted, time: .shortened) + " – " + work.end.formatted(date: .omitted, time: .shortened))
                                    if state.decisions.values.contains(where: { $0.parts.contains { $0.row == work.id } }) {
                                        Label(language.text("실적 연결", "Linked"), systemImage: "link")
                                    }
                                }.font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } label: { Label(language.text("WBS 계획 보기", "View WBS schedule"), systemImage: "calendar") }
                    Text(schedule.updated, style: .relative).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(language.text("WBS에서 Plan 연결을 켜 주세요.", "Enable Plan in WBS."))
                }
                HStack {
                    Button(language.text("새로고침", "Refresh")) { bridge.refresh(model: model) }
                    Spacer()
                    Button(language.text("연결 해제", "Disconnect"), role: .destructive) {
                        confirmDisconnect = true
                    }.accessibilityIdentifier("plan.wbs.disconnect")
                        .confirmationDialog(
                            language.text("두 앱의 공유 자료와 연결 내역을 지웁니다. 계획과 실제 기록 원본은 유지합니다.",
                                          "Remove shared copies and links from both apps? Original plans and records will be kept."),
                            isPresented: $confirmDisconnect, titleVisibility: .visible
                        ) {
                            Button(language.text("연결 해제", "Disconnect"), role: .destructive) {
                                Task { await bridge.disconnect() }
                            }
                        }
                }
                .buttonStyle(.borderless)
            } else {
                Button(language.text("이 기기에서 WBS 연결", "Connect WBS on this device")) {
                    Task { await bridge.connect(model: model) }
                }.accessibilityIdentifier("plan.wbs.connect")
                .disabled(!model.hasLoadedFullSnapshot || !model.acceptsDataMutation())
            }
            if bridge.failed {
                Text(language.text("공동 폴더 또는 저장 기록을 확인할 수 없습니다. 잠금 해제 후 다시 시도하세요.",
                                   "Shared folder or saved records unavailable. Unlock and retry.")).foregroundStyle(.orange)
            }
        }
        .disabled(bridge.busy || model.isAppLocked)
        .onAppear { bridge.refresh(model: model) }
        .onChange(of: phase) { _, value in if value == .active { bridge.refresh(model: model) } }
    }
}
