import Foundation

/// 미니 채팅 대화와 연결 AI에게 맡기고 기다리는 일을 기기에 남긴다(MCH1123A01).
/// 시트를 닫거나 앱을 껐다 켜도 이어진다. 대화는 최근 200줄까지, 기기 밖으로 보내지 않는다.
enum MapHomeAIMiniChatStore {
    static let linesKey = "miniChatLines.v1"
    static let handOffsKey = "miniChatHandOffs.v1"
    static let lineLimit = 200

    static func lines(_ defaults: UserDefaults = .standard) -> [MapHomeAIMiniChat.Line] {
        defaults.data(forKey: linesKey).flatMap { try? JSONDecoder().decode([MapHomeAIMiniChat.Line].self, from: $0) } ?? []
    }

    static func saveLines(_ lines: [MapHomeAIMiniChat.Line], _ defaults: UserDefaults = .standard) {
        guard !lines.isEmpty else {
            defaults.removeObject(forKey: linesKey)
            AssistantCommandGateway.SessionTracker.clear(in: defaults)
            return
        }
        var recent = Array(lines.suffix(lineLimit))
        for index in recent.indices.dropLast() { recent[index].visit = nil }
        if let data = try? JSONEncoder().encode(recent) { defaults.set(data, forKey: linesKey) }
    }

    static func activeSessionID(now: Date = .now, _ defaults: UserDefaults = .standard) -> String? {
        AssistantCommandGateway.SessionTracker.activeSessionID(in: defaults, now: now)
    }

    static func acceptSession(_ session: AssistantCommandGateway.Session?, now: Date = .now, _ defaults: UserDefaults = .standard) {
        AssistantCommandGateway.SessionTracker.accept(session, in: defaults, now: now)
    }

    /// 맡긴 일: 작업 id → 연결 이름.
    static func handOffs(_ defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: handOffsKey) as? [String: String] ?? [:]
    }

    static func saveHandOffs(_ handOffs: [String: String], _ defaults: UserDefaults = .standard) {
        if handOffs.isEmpty { defaults.removeObject(forKey: handOffsKey) } else { defaults.set(handOffs, forKey: handOffsKey) }
    }

    /// 서버 작업 목록에서 맡긴 일의 결과를 골라 채팅에 보일 말로 바꾼다. 끝난 일은 기다림에서 뺀다.
    /// 아직 기다리는(대기·처리 중) 일은 남긴다. 서버 목록에 없는 일도 남긴다(다음 확인에서 다시 본다).
    static func resolve(_ tasks: [AITaskQueue.Task], handOffs: [String: String],
                        language: MapHomeLanguage) -> (messages: [String], remaining: [String: String]) {
        var remaining = handOffs
        var messages: [String] = []
        for task in tasks {
            guard let name = remaining[task.id] else { continue }
            switch task.status {
            case .done:
                messages.append(task.result.map { "\(name): \($0)" } ?? language.text("\(name)가 처리했어요.", "\(name) handled it."))
            case .failed, .expired:
                messages.append(language.text("\(name)가 처리하지 못했어요.", "\(name) couldn't handle it.") + (task.reason.map { " (\($0))" } ?? ""))
            case .asked:
                messages.append(language.text("\(name)가 물어볼 게 있어요. AI 탭에서 답해 주세요.", "\(name) has a question. Answer it in the AI tab."))
            case .waiting, .processing, .unknown:
                continue
            }
            remaining[task.id] = nil
        }
        return (messages, remaining)
    }
}

extension MapHomeAIMiniChat {
    /// 미니 채팅에서 고를 수 있는 연결 AI(수정 가능 연결만: 일을 맡고 끝낼 수 있다).
    struct Connection: Identifiable, Equatable {
        let id: String
        let name: String
    }

    /// 대화 한 줄. 기기에 남겨 다음에 열어도 이어진다(MCH1123A01).
    struct Line: Identifiable, Equatable, Codable {
        var id = UUID()
        var role: AssistantConverse.Role
        var text: String
        var visit: AssistantRecordQueryEngine.VisitContext?
        var endsLocalLookup: Bool?

        static func serverTurns(_ lines: [Self]) -> [AssistantCommandGateway.Turn] {
            let recent = lines.suffix(AssistantCommandGateway.maxTurns)
            let start = recent.lastIndex { $0.endsLocalLookup == true }.map { $0 + 1 } ?? recent.startIndex
            return recent[start...].map { AssistantCommandGateway.Turn(role: $0.role, text: $0.text) }
        }
    }

    /// 확인을 기다리는 제안.
    struct Pending {
        var original: String
        var question: String
        var batch: AssistantCommandBatch
        var draftTrip: String?
    }
}
