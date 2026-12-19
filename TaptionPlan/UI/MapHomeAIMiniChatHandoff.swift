import SwiftUI
import TaptionPlanCore

extension MapHomeAIMiniChat {
    // MARK: 연결 AI에게 맡기기

    /// 서버에 등록된 연결 중 수정 가능하고 만료되지 않은 것. 이름은 기기 이름표 → AI 이름 → OAuth 앱 이름 순.
    static func loadConnections(now: Date = .now) async -> [Connection] {
        guard let keys = await TripRelay.scopedKeys() else { return [] }
        return connections(from: keys, now: now) { AssistantConnectionName.name(keyID: $0.id, source: $0.source) ?? $0.client }
    }

    static func connections(from keys: [AssistantScopedKey], now: Date, name: (AssistantScopedKey) -> String?) -> [Connection] {
        keys.filter { $0.scope == .write && ($0.expiresAt.map { $0 > now } ?? true) }
            .map { Connection(id: $0.id, name: name($0).flatMap { $0.isEmpty ? nil : String($0.prefix(20)) } ?? "AI \($0.id.prefix(4))") }
    }

    /// 말과 문맥(오늘 날짜·장소 이름·최근 활동·일정·메모·날씨, 좌표 없음)을 고른 연결의 작업 큐에 넣는다.
    func handOff(_ text: String, to connection: Connection) {
        fallbackText = nil
        var context = MapHomeAICommandContext.make(day: day, base: base(), timeZone: .current, now: .now)
        context.weather = MapHomeAICommandContext.weather(model.snapshot.weather, timeZone: .current, now: .now)
        let id = UUID().uuidString
        guard AITaskQueue.enqueue(.miniChat, text: text, day: model.selectedDate, context: MapHomeAICommandContext.taskContext(context), target: connection.id, id: id) else {
            offerMemo(text, because: .notConnected)
            return
        }
        handedOff[id] = connection.name
        // 연결 AI는 서버 큐를 주기적으로 가져가서 바로 답하지 않는다(대표 지시 2026-11-23, MCH1123A03).
        say(language.text("\(connection.name)에게 보냈어요. 확인하고 반영하면 여기서 알려 드릴게요. (최대 5분 정도 걸릴 수 있어요)",
                          "Sent to \(connection.name). I'll tell you here when it's done. (May take up to 5 minutes)"))
        startWatchingHandOffs()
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
