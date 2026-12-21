import Foundation
import os
@_exported import TaptionRules

/// 지금 쓸 수 있는 규칙의 사본(AIX1114A01 P3). 가계부 분류·영수증 판정처럼 메인 액터 밖에서도 읽으므로 잠금으로 지킨다.
/// 서버 규칙 묶음의 기기 사본과 동기화. 서버가 정본이고, 앱은 같은 버전을 받아 1차 판단에 쓴다.
/// 사용자가 앱에서 끄거나 지운 것은 보낼 것(outbox)에 두었다가 서버에 올린다.
@MainActor
enum AssistantRuleStore {
    struct Op: Codable, Equatable {
        /// enable, disable, delete, put
        var op: String
        var id: String
        var rule: Rule?
    }

    static let setKey = "assistantRuleSet"
    static let outboxKey = "assistantRuleOutbox"
    static let ackedKey = "assistantRuleAcked"
    static let migratedKey = "assistantRulesMigrated"
    static let mirroredKey = "assistantRuleMirroredPaymentRules"
    /// 이 빌드가 실제로 판단에 쓰는 종류. 나머지는 읽을 수는 있어도 쓰지 않으므로 서버에 「건너뜀」으로 알린다.
    nonisolated static let appliedTypes: Set<RuleType> = [.paymentText, .skipWord, .textIgnore, .internalTransfer, .ownAccount, .sourceSwitch,
                                              .merchantCategory, .receiptHint, .calendarTitle, .rideLine, .placePairMode]

    static func stored(_ defaults: UserDefaults = .standard) -> RuleSet {
        defaults.data(forKey: setKey).flatMap { try? JSONDecoder().decode(RuleSet.self, from: $0) } ?? RuleSet()
    }

    static func outbox(_ defaults: UserDefaults = .standard) -> [Op] {
        defaults.data(forKey: outboxKey).flatMap { try? JSONDecoder().decode([Op].self, from: $0) } ?? []
    }

    /// 서버 사본에 아직 못 올린 사용자 편집을 얹은 것. 화면과 판단은 이것을 쓴다.
    nonisolated static func applying(_ ops: [Op], to set: RuleSet) -> RuleSet {
        var rules = set.rules
        for op in ops {
            switch op.op {
            case "delete": rules.removeAll { $0.id == op.id }
            case "enable", "disable":
                if let index = rules.firstIndex(where: { $0.id == op.id }) { rules[index].enabled = op.op == "enable" }
            case "put":
                guard let rule = op.rule else { continue }
                if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule } else { rules.append(rule) }
            default: continue
            }
        }
        return RuleSet(version: set.version, rules: rules)
    }

    static func effective(_ defaults: UserDefaults = .standard) -> RuleSet { applying(outbox(defaults), to: stored(defaults)) }

    /// 쓸 규칙과 못 쓰는 규칙. 못 쓰는 것: 이 앱이 못 읽는 것 + 읽지만 아직 판단에 쓰지 않는 종류.
    nonisolated static func split(_ set: RuleSet) -> (rules: [Rule], skipped: [String]) {
        let (usable, unreadable) = RuleEngine.usable(set)
        let applied = usable.filter { RuleType(rawValue: $0.type).map(appliedTypes.contains) ?? false }
        let unused = usable.filter { !(RuleType(rawValue: $0.type).map(appliedTypes.contains) ?? false) }.map(\.id)
        return (applied, unreadable + unused)
    }

    /// 사본이 바뀌면 판단에 쓰는 사본과, 결제 문자 읽기 규칙(정규식)을 맞춘다.
    static func refreshSnapshot(_ defaults: UserDefaults = .standard) {
        let rules = split(effective(defaults)).rules
        // 공통 규칙(SRL1116A01)은 내 규칙·내 AI 규칙 뒤에, 승인된 복희 AI 가맹점 규칙(AIG1122A01)은 맨 뒤에 붙인다. 결제 문자 정규식은 아래 거울에 넣지 않고 읽을 때 따로 더한다.
        AssistantRuleSnapshot.set(rules + SharedRuleStore.active(defaults).filter { RuleType(rawValue: $0.type).map(appliedTypes.contains) ?? false }
            + AIMerchantRuleStore.stored(defaults))
        mirrorPaymentRules(rules, defaults: defaults)
    }

    /// 서버의 결제 문자 규칙을 기존 정규식 읽기(`LedgerMessageRules`)에 맞춘다: 새로 온 것은 넣고, 꺼지거나 지워진 것은 뺀다.
    private static func mirrorPaymentRules(_ rules: [Rule], defaults: UserDefaults) {
        var mirrored = (defaults.dictionary(forKey: mirroredKey) as? [String: String]) ?? [:]
        var wanted: [String: UUID] = [:]
        for item in RuleEngine.paymentTextRules(rules: rules) {
            guard let kind = LedgerMessageRules.Kind(rawValue: item.kind) else { continue }
            let localID = UUID(uuidString: item.rule.id) ?? mirrored[item.rule.id].flatMap(UUID.init(uuidString:)) ?? UUID()
            wanted[item.rule.id] = localID
            guard !LedgerMessageRules.rules(defaults).contains(where: { $0.id == localID }),
                  case let .success(rule) = LedgerMessageRules.validated(name: item.name ?? "", pattern: item.pattern, sample: item.sample, kind: kind) else { continue }
            var copy = rule
            copy.id = localID
            LedgerMessageRules.add(copy, defaults: defaults)
        }
        for (serverID, localID) in mirrored where wanted[serverID] == nil {
            if let id = UUID(uuidString: localID) { LedgerMessageRules.remove(id, defaults: defaults) }
        }
        mirrored = wanted.mapValues(\.uuidString)
        defaults.set(mirrored, forKey: mirroredKey)
    }

    // MARK: 사용자가 고침

    private static func push(_ op: Op, defaults: UserDefaults) {
        var list = outbox(defaults).filter { !($0.id == op.id && $0.op != "put" && op.op != "put") }
        list.append(op)
        if let data = try? JSONEncoder().encode(Array(list.suffix(100))) { defaults.set(data, forKey: outboxKey) }
        refreshSnapshot(defaults)
    }

    static func setEnabled(_ id: String, _ on: Bool, defaults: UserDefaults = .standard) { push(Op(op: on ? "enable" : "disable", id: id), defaults: defaults) }
    static func delete(_ id: String, defaults: UserDefaults = .standard) { push(Op(op: "delete", id: id), defaults: defaults) }
    static func put(_ rule: Rule, defaults: UserDefaults = .standard) { push(Op(op: "put", id: rule.id, rule: rule), defaults: defaults) }

    // MARK: 동기화

    private struct OpsBody: Encodable { let baseVersion: Int; let ops: [Op]; var strictVersion: Bool? }
    private struct OpsReply: Decodable { let version: Int?; let error: String? }
    /// 서버 `/rules/ops`가 한 번에 받는 수.
    static let opsPerRequest = 50
    private struct AckBody: Encodable { let version: Int; let engine: Int; let skipped: [String] }

    /// 보낼 것을 올리고, 서버 버전이 다르면 받아 오고, 받은 버전을 서버에 알린다. 연결된 AI가 없으면 하지 않는다.
    @discardableResult
    static func sync(env: AssistantRegistration.Environment = .live, logFile: URL? = nil) async -> Bool {
        let defaults = env.defaults
        var uploaded = Set<String>()
        guard MemoPolishQueue.hasConnection(defaults), let master = env.secrets.read(.master) else { return false }
        migrateIfNeeded(defaults)
        // 서버와 맞춘 뒤(어느 길로 끝나든) 동의한 사용자의 새 AI 규칙을 공통 규칙 후보로 올린다(SRL1116A01).
        defer { Task { await SharedRuleStore.uploadCandidates(env: env) } }
        // 서버는 한 번에 50개까지 받는다. 그보다 많으면 나눠 올린다(REV1117A02).
        var uploadVersion = stored(defaults).version
        var conflicted = false
        for _ in 0..<20 {
            let pending = Array(outbox(defaults).prefix(opsPerRequest))
            if pending.isEmpty { break }
            let body = try? JSONEncoder().encode(OpsBody(baseVersion: uploadVersion, ops: pending, strictVersion: true))
            let call = body.map { RelayCall("/rules/ops", method: "POST", body: $0) }
            guard let response = await call?.send(token: master, env: env).reply else { return false }
            let result: OpsReply?
            do {
                result = try JSONDecoder().decode(OpsReply.self, from: response.data)
            } catch {
                // 버전 본문이 없던 이전 서버의 성공 응답도 허용한다.
                guard (200..<300).contains(response.status) else { return false }
                result = nil
            }
            if response.status == 409, result?.error == "stale_version" {
                // 최신 사본 위에 미전송 편집을 유지하고 다음 동기화에서 다시 보낸다.
                conflicted = true
                defaults.set(-1, forKey: ackedKey)
                break
            }
            guard (200..<300).contains(response.status) else { return false }
            if let next = result?.version { uploadVersion = next }
            // 올리는 사이에 더해진 것은 남긴다.
            uploaded.formUnion(pending.filter { $0.op == "put" }.map(\.id))
            let rest = outbox(defaults).filter { !pending.contains($0) }
            if let data = try? JSONEncoder().encode(rest) { defaults.set(data, forKey: outboxKey) }
            defaults.set(true, forKey: migratedKey)
            // 올린 뒤에는 서버 것을 다시 받는다(버전이 올랐다).
            defaults.set(-1, forKey: ackedKey)
        }
        let version = stored(defaults).version
        let since = defaults.data(forKey: setKey) == nil || defaults.integer(forKey: ackedKey) < 0 ? nil : String(version)
        let query = since.map { [URLQueryItem(name: "since", value: $0)] } ?? []
        guard let reply = await RelayCall("/rules", method: "GET", query: query).send(token: master, env: env).reply else { return false }
        if reply.status == 200, let set = try? JSONDecoder().decode(RuleSet.self, from: reply.data), defaults.data(forKey: setKey) != nil,
           set.version < stored(defaults).version {
            // 버전은 오르기만 하므로 낮아졌으면 새 서버 자리(키를 바꾼 뒤)다. 빈 목록으로 덮어 기기 규칙·결제 문자 정규식을
            // 지우지 않고, 가진 규칙을 다시 올릴 것으로 둔 뒤 그 버전부터 다시 센다(REV1117A02).
            let local = stored(defaults)
            let requeued = local.rules.map { Op(op: "put", id: $0.id, rule: $0) } + outbox(defaults)
            if let data = try? JSONEncoder().encode(requeued) { defaults.set(data, forKey: outboxKey) }
            if let data = try? JSONEncoder().encode(RuleSet(version: set.version, rules: local.rules)) { defaults.set(data, forKey: setKey) }
            defaults.set(-1, forKey: ackedKey)
            refreshSnapshot(defaults)
            return true
        } else if reply.status == 200, let set = try? JSONDecoder().decode(RuleSet.self, from: reply.data), let data = try? JSONEncoder().encode(set) {
            // 처음 받는 사본은 적지 않는다(연결하기 전부터 있던 규칙이 한꺼번에 쌓이지 않게).
            let known = defaults.data(forKey: setKey) == nil ? nil : Set(stored(defaults).rules.map(\.id)).union(uploaded)
            defaults.set(data, forKey: setKey)
            if let known, let file = logFile ?? (defaults.isAppSettings ? AssistantActionLog.url : nil) {
                AssistantActionLog.append(AssistantRuleLog.entries(for: set.rules.filter { !known.contains($0.id) }, defaults: defaults), to: file)
            }
        } else if reply.status != 304 {
            return false
        }
        refreshSnapshot(defaults)
        guard !conflicted else { return false }
        let current = stored(defaults)
        let skipped = split(effective(defaults)).skipped
        let signature = current.version * 1_000 + skipped.count
        guard defaults.integer(forKey: ackedKey) != signature else { return true }
        let ack = try? JSONEncoder().encode(AckBody(version: current.version, engine: RuleEngine.version, skipped: skipped))
        if let call = ack.map({ RelayCall("/rules/ack", method: "POST", body: $0) }), await call.send(token: master, env: env).isSuccess {
            defaults.set(signature, forKey: ackedKey)
        }
        return true
    }

    /// 주 키 바꾸기(AIF1118A01, 대표 결정 2026-11-18): 예전 자리의 규칙(아직 못 올린 내 편집을 얹어)을 새 키로 올리고,
    /// 다 올린 뒤에만 예전 자리에서 지운다. 하나라도 실패하면 false — 예전 자리는 그대로이고 바꾸기는 다음에 다시 돈다.
    static func move(from old: String, to fresh: String, env: AssistantRegistration.Environment) async -> Bool {
        let defaults = env.defaults
        guard let reply = await RelayCall("/rules", method: "GET").send(token: old, env: env).reply,
              reply.status == 200, let listed = try? JSONDecoder().decode(RuleSet.self, from: reply.data) else { return false }
        let rules = applying(outbox(defaults), to: listed).rules
        guard !rules.isEmpty || !listed.rules.isEmpty else { return true }
        var version = 0
        for start in stride(from: 0, to: rules.count, by: opsPerRequest) {
            let ops = rules[start..<min(start + opsPerRequest, rules.count)].map { Op(op: "put", id: $0.id, rule: $0) }
            let body = try? JSONEncoder().encode(OpsBody(baseVersion: version, ops: Array(ops)))
            guard let call = body.map({ RelayCall("/rules/ops", method: "POST", body: $0) }),
                  let reply = await call.send(token: fresh, env: env).reply, (200..<300).contains(reply.status) else { return false }
            version = ((try? JSONSerialization.jsonObject(with: reply.data)) as? [String: Any])?["version"] as? Int ?? version
        }
        let oldIDs = listed.rules.map(\.id)
        for start in stride(from: 0, to: oldIDs.count, by: opsPerRequest) {
            let ids = oldIDs[start..<min(start + opsPerRequest, oldIDs.count)].joined(separator: ",")
            guard await RelayCall("/rules", method: "DELETE", query: [URLQueryItem(name: "ids", value: ids)]).send(token: old, env: env).isSuccess else { return false }
        }
        // 기기 사본은 새 자리 버전부터 센다. 올린 것이 곧 서버 것이라 다시 올릴 것은 없다.
        if let data = try? JSONEncoder().encode(RuleSet(version: version, rules: rules)) { defaults.set(data, forKey: setKey) }
        defaults.removeObject(forKey: outboxKey)
        defaults.set(-1, forKey: ackedKey)
        refreshSnapshot(defaults)
        return true
    }

    /// 처음 한 번: 기기에만 있던 결제 문자 규칙·넣지 않을 낱말·내 계좌 이름을 서버에 올릴 것으로 둔다.
    /// 올리기가 성공한 뒤에야 끝난 것으로 적는다(`sync`).
    static func migrateIfNeeded(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: migratedKey), outbox(defaults).isEmpty else { return }
        var ops: [Op] = []
        for rule in LedgerMessageRules.rules(defaults) {
            var result: [String: RuleValue] = ["kind": .text(rule.kind.rawValue)]
            if !rule.name.isEmpty { result["name"] = .text(rule.name) }
            let made = Rule(id: rule.id.uuidString, type: RuleType.paymentText.rawValue, match: ["pattern": .text(rule.pattern), "sample": .text(rule.sample)],
                            result: result, source: .init(by: "ai"))
            if RuleShape.isValid(made) { ops.append(Op(op: "put", id: made.id, rule: made)) }
        }
        for word in PaymentAlertSources.skipWords(defaults) {
            let made = Rule(id: "skip-" + stableID(word), type: RuleType.skipWord.rawValue, match: ["word": .text(word)], source: .init(by: "user"))
            if RuleShape.isValid(made) { ops.append(Op(op: "put", id: made.id, rule: made)) }
        }
        for name in LedgerOwnAccounts.names(defaults) {
            let made = Rule(id: "own-" + stableID(name), type: RuleType.ownAccount.rawValue, match: ["name": .text(name)], source: .init(by: "user"))
            if RuleShape.isValid(made) { ops.append(Op(op: "put", id: made.id, rule: made)) }
        }
        guard !ops.isEmpty else { return defaults.set(true, forKey: migratedKey) }
        if let data = try? JSONEncoder().encode(Array(ops.prefix(50))) { defaults.set(data, forKey: outboxKey) }
    }

    /// 같은 글이면 같은 id가 되게 한다(다시 올려도 겹치지 않는다).
    nonisolated static func stableID(_ text: String) -> String {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 36)
    }
}

/// 서버에서 새로 들어온 AI 규칙을 「AI가 한 일」에 남긴다(ACT1114A09). 종류는 `rule.<type>`이고, 되돌리기는 그 규칙을 끄는 것이다.
@MainActor
enum AssistantRuleLog {
    nonisolated static let prefix = "rule."

    /// 사용자가 정한 규칙과 꺼진 규칙은 적지 않는다.
    static func entries(for rules: [Rule], at date: Date = .now, defaults: UserDefaults) -> [AssistantLogEntry] {
        rules.filter { !$0.isUserMade && $0.enabled }.map { rule in
            var delta = AssistantEditDelta()
            delta.appChange = AssistantAppChange(ruleID: rule.id)
            return AssistantLogEntry(
                commandID: "rule-\(rule.id)", kind: .operation(prefix + rule.type), appliedAt: date, before: "", after: AssistantRuleListView.summary(rule), delta: delta,
                keyID: rule.source?.keyId, connection: AssistantConnectionName.name(keyID: rule.source?.keyId, source: nil, defaults: defaults), taskID: rule.source?.taskId
            )
        }
    }

    /// 「AI 규칙 받음 · 가게 분류」. 규칙 기록이 아니면 nil.
    nonisolated static func title(_ name: String, _ language: MapHomeLanguage) -> String? {
        guard name.hasPrefix(prefix) else { return nil }
        return language.text("AI 규칙 받음", "AI rule received") + " · " + AssistantRuleListView.title(String(name.dropFirst(prefix.count)), language)
    }
}
