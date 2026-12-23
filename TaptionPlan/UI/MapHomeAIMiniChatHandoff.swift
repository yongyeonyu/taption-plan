import SwiftUI
import TaptionPlanCore

extension MapHomeAIMiniChat {
    // MARK: 연결 AI에게 맡기기 (BYO1223A01)

    static let byoaConnectionID = "bokki-byoa"

    struct PendingHandoff: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let connection: Connection
    }

    /// BOKKI BYOA 세션 또는 서버에 등록된 수정 가능·미만료 연결. 이름은 기기 이름표 → AI 이름 → OAuth 앱 이름 순.
    static func loadConnections(now: Date = .now) async -> [Connection] {
        let hasBYOA = PlanDeviceIdentity.hasSavedSession(now: now)
        let keys = await TripRelay.scopedKeys() ?? []
        return connections(from: keys, hasBYOA: hasBYOA, now: now) {
            AssistantConnectionName.name(keyID: $0.id, source: $0.source) ?? $0.client
        }
    }

    static func connections(
        from keys: [AssistantScopedKey],
        hasBYOA: Bool = false,
        now: Date,
        name: (AssistantScopedKey) -> String?
    ) -> [Connection] {
        var result: [Connection] = []
        if hasBYOA { result.append(Connection(id: byoaConnectionID, name: "BOKKI BYOA")) }
        let keyLinks = keys.filter { $0.scope == .write && ($0.expiresAt.map { $0 > now } ?? true) }
            .map { Connection(id: $0.id, name: name($0).flatMap { $0.isEmpty ? nil : String($0.prefix(20)) } ?? "AI \($0.id.prefix(4))") }
        result.append(contentsOf: keyLinks)
        return result
    }

    /// 사용자 승인 없이는 개인 문맥을 절대 보내지 않는다. 포함 승인 시에도 좌표는 없다.
    static func approvedHandoffContext(
        includeContext: Bool,
        day: AssistantActivityDay?,
        base: AssistantConverse.Context,
        weather: [WeatherContext] = [],
        timeZone: TimeZone = .current,
        now: Date = .now
    ) -> [String: String] {
        guard includeContext else { return [:] }
        var context = MapHomeAICommandContext.make(day: day, base: base, timeZone: timeZone, now: now)
        context.weather = MapHomeAICommandContext.weather(weather, timeZone: timeZone, now: now)
        return MapHomeAICommandContext.taskContext(context)
    }

    @ViewBuilder func handoffDialogActions(_ item: PendingHandoff) -> some View {
        Button(language.text("질문만 보내기", "Send question only")) {
            performHandOff(item, includeContext: false)
        }
        if AssistantShareLevel.current(.standard) != .off {
            Button(language.text("오늘 요약 포함해 보내기", "Send with today's summary")) {
                performHandOff(item, includeContext: true)
            }
        }
        Button(language.text("취소", "Cancel"), role: .cancel) {
            pendingHandoff = nil
        }
    }

    /// 외부 AI로 보내기 전 반드시 사용자 승인 다이얼로그를 연다.
    func handOff(_ text: String, to connection: Connection) {
        pendingHandoff = PendingHandoff(text: text, connection: connection)
    }

    func performHandOff(_ item: PendingHandoff, includeContext: Bool) {
        pendingHandoff = nil
        fallbackText = nil
        let context = Self.approvedHandoffContext(
            includeContext: includeContext,
            day: day,
            base: base(),
            weather: model.snapshot.weather,
            timeZone: .current,
            now: .now
        )
        let target: String? = item.connection.id == Self.byoaConnectionID ? nil : item.connection.id
        let id = UUID().uuidString
        guard AITaskQueue.enqueue(.miniChat, text: item.text, day: model.selectedDate, context: context, target: target, id: id) else {
            offerMemo(item.text, because: .notConnected)
            return
        }
        handedOff[id] = item.connection.name
        // 연결 AI는 서버 큐를 주기적으로 가져가서 바로 답하지 않는다(대표 지시 2026-11-23, MCH1123A03).
        say(language.text("\(item.connection.name)에게 보냈어요. 확인하고 반영하면 여기서 알려 드릴게요. (최대 5분 정도 걸릴 수 있어요)",
                          "Sent to \(item.connection.name). I'll tell you here when it's done. (May take up to 5 minutes)"))
        startWatchingHandOffs()
    }

    static func nextHour(after date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let hour = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        return hour.addingTimeInterval(3_600)
    }

    /// 엔터 한 번이 입력 끝에 들어왔으면 그 줄바꿈을 뺀 글. 붙여 넣기·중간 줄바꿈은 nil(그대로 둔다).
    static func returnPressed(old: String, new: String) -> String? {
        guard new.hasSuffix("\n"), new.count == old.count + 1, new.hasPrefix(old) else { return nil }
        return old
    }

    /// AI 답 기다린 시간을 `perf`로(RVQ1208A02).
    static func noteWait(_ operation: String, since started: TimeInterval, ok: Bool) {
        let ms = Int((ProcessInfo.processInfo.systemUptime - started) * 1_000)
        PlanAnalytics.perf(operation, milliseconds: ms, outcome: ok ? .ok : .fail)
    }

    /// 서버를 못 쓸 때: 하던 말을 메모로 남길 수 있게 한다(기기 안 처리).
    func offerMemo(_ text: String, because failure: AssistantCommandGateway.Failure) {
        fallbackText = text
        say(message(for: failure) + " " + language.text("메모로 남겨 둘까요?", "Save it as a memo?"))
    }

    /// 서버 AI를 거절했다: 메모로 남길 수 있게 하고, 마음이 바뀌면 켤 칩을 둔다.
    func declinedCloud(_ text: String) {
        fallbackText = text
        offersConsent = true
        say(language.text("서버 AI를 쓰지 않기로 해서 기기 안에서만 처리해요. 메모로 남겨 둘까요?",
                          "You chose not to use server AI, so this stays on the device. Save it as a memo?"))
    }

    /// 열 때(MCH1123A02): 닫혀 있는 동안 끝난 맡긴 일의 답을 바로 채팅에 보이고, 남은 일이 있으면 계속 확인한다.
    func resumeHandOffs() async {
        guard !handedOff.isEmpty else { return }
        await checkHandOffs()
        if !handedOff.isEmpty { startWatchingHandOffs() }
    }

    private func startWatchingHandOffs() {
        guard handOffWatcher == nil else { return }
        let id = UUID()
        handOffWatcherID = id
        handOffWatcher = Task {
            await watchHandOffs()
            // 지금 작업일 때만 참조를 비운다. (DBG1212A02)
            guard handOffWatcherID == id else { return }
            handOffWatcher = nil
            handOffWatcherID = nil
        }
    }

    /// 채팅이 열려 있는 동안 맡긴 일이 모두 끝날 때까지 8초마다 확인한다. 닫으면 멈추고, 다음에 열 때 이어 확인한다.
    private func watchHandOffs() async {
        while !handedOff.isEmpty, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.handOffInterval))
            guard !Task.isCancelled else { return }
            await checkHandOffs()
        }
    }

    static let handOffInterval: TimeInterval = 8

    /// 서버 작업 목록을 한 번 읽어 끝난 일의 답을 채팅에 더하고 기다림에서 뺀다.
    private func checkHandOffs() async {
        guard !handedOff.isEmpty, let tasks = await AITaskQueue.refresh() else { return }
        let resolved = MapHomeAIMiniChatStore.resolve(tasks, handOffs: handedOff, language: language)
        handedOff = resolved.remaining
        resolved.messages.forEach(say)
    }

    func message(for failure: AssistantCommandGateway.Failure) -> String {
        switch failure {
        case .notConnected: language.text("AI 연결이 아직 없어요.", "No AI connection yet.")
        case .quotaExceeded, .lifetimeExceeded, .proRequired, .budgetPaused:
            ServerAIQuotaText.failure(failure, language: language, weekly: AssistantQuotaStore.shared.load()?.quota.isWeekly == true) ?? ""
        case .unavailable: language.text("서버 AI가 아직 켜져 있지 않아요.", "The server AI isn't on yet.")
        case .limited: language.text("AI가 바빠요.", "The AI is busy.")
        case .duplicate: language.text("이미 보낸 말이에요.", "Already sent.")
        case .rejected: language.text("너무 길어요. 짧게 나눠 말해 주세요.", "Too long. Please say it in shorter parts.")
        case .network: language.text("인터넷 연결을 확인해 주세요.", "Check your internet connection.")
        case .timeout: language.text("AI 답이 늦어지고 있어요.", "The AI is taking too long.")
        case .server: language.text("AI가 답하지 못했어요.", "The AI couldn't answer.")
        }
    }
}
