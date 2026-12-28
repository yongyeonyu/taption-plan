import BOKKIBYOA
import CryptoKit
import Foundation
import Security
import TaptionLedgerCore
import UIKit

extension AgentGrantDuration {
    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .day: language.text("1일", "1 day")
        case .week: language.text("7일", "7 days")
        case .month: language.text("30일", "30 days")
        case .year: language.text("1년", "1 year")
        case .unlimited: language.text("만료 없음", "No expiry")
        }
    }

    func expiry(from now: Date = .now) -> Date? {
        switch self {
        case .day: now.addingTimeInterval(86_400)
        case .week: now.addingTimeInterval(7 * 86_400)
        case .month: now.addingTimeInterval(30 * 86_400)
        case .year: now.addingTimeInterval(365 * 86_400)
        case .unlimited: nil
        }
    }

    var keyPeriod: AssistantKeyPeriod {
        switch self {
        case .day, .week, .month: .month
        case .year: .year
        case .unlimited: .never
        }
    }
}

extension AssistantKeyScope {
    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .read: language.text("읽기만", "Read only")
        case .write: language.text("수정 가능", "Can edit")
        }
    }
}

extension AssistantKeyPeriod {
    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .month: language.text("30일", "30 days")
        case .quarter: language.text("90일", "90 days")
        case .year: language.text("1년", "1 year")
        case .never: language.text("만료 없음", "No expiry")
        }
    }
}

/// `POST /keys`·`GET /keys`·`DELETE /keys`(SEC1110A01). 모두 주 키로 부른다.
extension TripRelay {
    enum KeyCreation: Equatable {
        case created(AssistantScopedKey, token: String)
        case refused(AssistantServerRefusal)
        case failed
    }

    /// 새 연결 키를 만들어 PIN과 함께 서버에 올리고, 키는 키체인·이름·기간·AI는 기기 설정에 둔다(SEC1110A02).
    /// `existing`을 주면 그 키를 그대로 다시 올려 권한·기간만 바꾼다. 예전 권한의 키가 따로 남지 않는다(REV1110A06).
    @MainActor
    static func registerScopedKey(
        label: String, scope: AssistantKeyScope, period: AssistantKeyPeriod, pin: String, provider: AssistantAIProvider? = nil,
        existing: String? = nil, now: Date = .now, customExpiresAt: Date?? = nil, env: AssistantRegistration.Environment = .live
    ) async -> KeyCreation {
        guard let token = existing ?? randomToken(), let master = env.secrets.read(.master) else { return .failed }
        let expiresAt = customExpiresAt ?? expiry(for: period, from: now)
        let body = keysBody(token: token, scope: scope, expiresAt: expiresAt, pin: pin)
        let request = relayRequest("/keys", method: "POST", body: body, token: master, host: env.host, client: env.client())
        guard let (http, data) = await sendResponse(request, session: env.session) else { return .failed }
        guard (200..<300).contains(http.statusCode) else {
            let refusal = AssistantServerRefusal.parse(status: http.statusCode, data: data, retryAfterHeader: http.value(forHTTPHeaderField: "Retry-After"))
            return refusal.map(KeyCreation.refused) ?? .failed
        }
        guard existing != nil || env.saveConnection(token) else { return .failed }
        let key = AssistantScopedKey(id: AssistantKeyStore.keyID(token), scope: scope, expiresAt: expiresAt, source: "rest")
        AssistantKeyLabels.save(key.id, label: label, period: period, defaults: env.defaults)
        if let provider { AssistantKeyProviders.save(key.id, provider: provider, defaults: env.defaults) }
        return .created(key, token: token)
    }

    @MainActor
    static func scopedKeys(env: AssistantRegistration.Environment = .live) async -> [AssistantScopedKey]? {
        guard let master = env.secrets.read(.master),
              let reply = await RelayCall("/keys", method: "GET").send(token: master, env: env).reply else { return nil }
        let keys: [AssistantScopedKey]? = reply.status == 204 ? [] : (reply.status == 200 ? parseKeys(reply.data) : nil)
        // 서버가 아는 연결 수를 적어 둔다. Claude처럼 OAuth로 붙은 연결은 기기에 이름표가 없다(OAC1113A01).
        if let keys {
            env.defaults.set(keys.count, forKey: AssistantKeyLabels.serverCountKey)
            AssistantKeyLabels.saveClients(keys, defaults: env.defaults)
        }
        return keys
    }

    static func revokeScopedKey(_ id: String, session: URLSession = .shared) async -> Bool {
        let reply = await send(relayRequest("/keys", method: "DELETE", query: [URLQueryItem(name: "id", value: id)], client: .live), session: session)
        guard let reply, (200..<300).contains(reply.status) else { return false }
        AssistantKeyStore.remove(id)
        AssistantKeyLabels.remove(id)
        AssistantKeyProviders.remove(id)
        return true
    }

    /// 「새 키로 바꾸기」. 새 주 키를 먼저 등록하고 예전 키로 서버 자료를 지운 뒤 바꾼다(SEC1110A02).
    /// 하나라도 서버에 닿지 못하면 바꾸지 않는다. 실패하면 nil.
    @MainActor
    static func rotateMasterKey() async -> String? {
        await AssistantRegistration.rotate(.live) ? key : nil
    }
}

/// BYOA 중앙 Worker(`/v1/app/plan-link`)에 이 등록 전용 Plan 에이전트 키를 예치·조회·해제한다(BYO1223A01).
/// BYOA OAuth 토큰과 Plan 주 키를 서로 넘기지 않고, 기기 복사 키체인에서도 평문 사본을 지운다.
enum PlanBYOALink {
    typealias Transport = @Sendable (URLRequest) async throws -> (Int, Data)
    typealias Revoker = @MainActor @Sendable (String) async -> Bool

    enum Failure: Error, Equatable {
        case invalidEndpoint
        case keyCreationFailed(String?)
        case revocationFailed
        case rejected(Int)
        case invalidResponse
    }

    struct Status: Codable, Equatable, Sendable {
        let linked: Bool
        let scope: AssistantKeyScope?
        let keyId: String?
        let expires: Int?
        let tools: Int?
    }

    /// 기간을 따로 고르지 않은 권한 변경은 기존 절대 만료 시각을 보존한다.
    static func expiry(duration: AgentGrantDuration?, previous: Status?, now: Date) throws -> Date? {
        if let duration { return duration.expiry(from: now) }
        guard let previous, previous.linked, previous.keyId?.isEmpty == false else { throw Failure.invalidResponse }
        guard let expires = previous.expires else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(expires))
        guard date.timeIntervalSince(now) > 60 else { throw Failure.invalidResponse }
        return date
    }

    struct Deposit: Encodable, Equatable, Sendable {
        let token: String
        let scope: String
        let keyId: String
        let expires: Int?

        enum CodingKeys: String, CodingKey { case token, scope, keyId, expires }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(token, forKey: .token)
            try container.encode(scope, forKey: .scope)
            try container.encode(keyId, forKey: .keyId)
            try container.encode(expires, forKey: .expires)
        }
    }

    private struct SessionPayload: Decodable {
        let token: String
        let host: String
        let expires: Int
    }

    static func bearerToken(for hub: BYOAHub, now: Date = .now) throws -> String {
        guard hub.session.expires > Int(now.timeIntervalSince1970) else { throw BYOAHub.Failure.expired }
        let payload: SessionPayload
        do {
            let encoded = try JSONEncoder().encode(hub.session)
            payload = try JSONDecoder().decode(SessionPayload.self, from: encoded)
        } catch {
            throw Failure.invalidResponse
        }
        guard payload.host == hub.connection.host, !payload.token.isEmpty else {
            throw Failure.invalidResponse
        }
        return payload.token
    }

    static let liveTransport: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else { throw Failure.invalidResponse }
        return (http.statusCode, data)
    }

    static func endpoint(for hub: BYOAHub) -> URL? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = hub.connection.host
        parts.path = "/v1/app/plan-link"
        return parts.url
    }

    private static func makeRequest(hub: BYOAHub, method: String, body: Data? = nil) throws -> URLRequest {
        guard let url = endpoint(for: hub) else { throw Failure.invalidEndpoint }
        var request = TripRelay.bearerRequest(url, token: try bearerToken(for: hub), timeout: 10)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    static func status(hub: BYOAHub, transport: Transport = liveTransport) async throws -> Status {
        let (code, data) = try await transport(makeRequest(hub: hub, method: "GET"))
        guard (200..<300).contains(code) else { throw Failure.rejected(code) }
        do { return try JSONDecoder().decode(Status.self, from: data) }
        catch { throw Failure.invalidResponse }
    }

    static func deposit(
        hub: BYOAHub,
        token: String,
        scope: AssistantKeyScope,
        keyID: String,
        expires: Int?,
        transport: Transport = liveTransport
    ) async throws -> Status {
        let payload = Deposit(token: token, scope: scope.rawValue, keyId: keyID, expires: expires)
        let body = try JSONEncoder().encode(payload)
        let (code, data) = try await transport(makeRequest(hub: hub, method: "PUT", body: body))
        guard (200..<300).contains(code) else { throw Failure.rejected(code) }
        let decoded: Status
        do { decoded = try JSONDecoder().decode(Status.self, from: data) }
        catch { throw Failure.invalidResponse }
        guard decoded.linked, decoded.keyId == keyID, decoded.scope == scope else { throw Failure.invalidResponse }
        return decoded
    }

    static let rememberedKeyDefaults = "byoaLinkedPlanKeyID"

    @MainActor
    static func rememberLinkedKeyID(_ id: String?, defaults: UserDefaults = .standard) {
        if let id, !id.isEmpty { defaults.set(id, forKey: rememberedKeyDefaults) }
        else { defaults.removeObject(forKey: rememberedKeyDefaults) }
    }

    @MainActor
    static func rememberedLinkedKeyID(defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: rememberedKeyDefaults)
    }

    private static let pendingRevocations = "byoaPendingPlanRevocations"

    /// 네트워크 오류로 폐기하지 못한 키 번호만 보존한다. 재진입 중 다른 폐기 결과를 덮어쓰지 않는다.
    @MainActor
    private static func revokeOrDefer(_ id: String, defaults: UserDefaults, revoke: Revoker) async -> Bool {
        let success = await revoke(id)
        var pending = defaults.stringArray(forKey: pendingRevocations) ?? []
        if success {
            if pending.contains(id) {
                pending.removeAll { $0 == id }
                defaults.set(pending, forKey: pendingRevocations)
            }
        } else if !pending.contains(id) {
            defaults.set(pending + [id], forKey: pendingRevocations)
        }
        return success
    }

    @MainActor
    static func link(
        hub: BYOAHub,
        scope: AssistantKeyScope,
        duration: AgentGrantDuration?,
        pin: String,
        previous: Status?,
        now: Date = .now,
        env: AssistantRegistration.Environment = .live,
        transport: Transport = liveTransport,
        revoke: Revoker = { id in await TripRelay.revokeScopedKey(id) }
    ) async throws -> Status {
        let created: (AssistantScopedKey, String)
        let previousKeyID = previous?.keyId
        let expiryDate = try expiry(duration: duration, previous: previous, now: now)
        let period = duration?.keyPeriod ?? (expiryDate == nil ? .never : .month)
        switch await TripRelay.registerScopedKey(
            label: "BOKKI BYOA", scope: scope, period: period, pin: pin,
            now: now, customExpiresAt: .some(expiryDate), env: env
        ) {
        case let .created(key, token): created = (key, token)
        case let .refused(refusal): throw Failure.keyCreationFailed(refusal.text(.korean))
        case .failed: throw Failure.keyCreationFailed(nil)
        }
        let key = created.0
        let token = created.1
        AssistantKeyStore.remove(key.id)
        let expires = key.expiresAt.map { Int($0.timeIntervalSince1970) }
        do {
            let result = try await deposit(hub: hub, token: token, scope: scope, keyID: key.id, expires: expires, transport: transport)
            rememberLinkedKeyID(key.id, defaults: env.defaults)
            if let previousKeyID, previousKeyID != key.id {
                _ = await revokeOrDefer(previousKeyID, defaults: env.defaults, revoke: revoke)
            }
            return result
        } catch {
            _ = await revokeOrDefer(key.id, defaults: env.defaults, revoke: revoke)
            throw error
        }
    }

    @MainActor
    static func unlink(
        hub: BYOAHub,
        keyID: String?,
        defaults: UserDefaults = .standard,
        transport: Transport = liveTransport,
        revoke: Revoker = { id in await TripRelay.revokeScopedKey(id) }
    ) async throws -> Status {
        let saved = rememberedLinkedKeyID(defaults: defaults)
        let revokeID = keyID ?? saved
        let (code, data) = try await transport(makeRequest(hub: hub, method: "DELETE"))
        guard (200..<300).contains(code) else { throw Failure.rejected(code) }
        let decoded: Status
        do { decoded = try JSONDecoder().decode(Status.self, from: data) }
        catch { throw Failure.invalidResponse }
        guard !decoded.linked else { throw Failure.invalidResponse }
        if let revokeID, !(await revokeOrDefer(revokeID, defaults: defaults, revoke: revoke)) {
            throw Failure.revocationFailed
        }
        guard rememberedLinkedKeyID(defaults: defaults) == saved else { throw Failure.invalidResponse }
        if saved == revokeID { rememberLinkedKeyID(nil, defaults: defaults) }
        return decoded
    }

    /// 앱이 전면에서 위임 상태를 확인했는데 서버가 `linked: false` 또는 401이면 기억해 둔 Plan 위임 키를 폐기한다.
    @MainActor
    static func syncRevocationIfNeeded(
        hub: BYOAHub,
        defaults: UserDefaults = .standard,
        transport: Transport = liveTransport,
        revoke: Revoker = { id in await TripRelay.revokeScopedKey(id) }
    ) async -> Status? {
        let saved = rememberedLinkedKeyID(defaults: defaults)
        let current: Status?
        do {
            current = try await status(hub: hub, transport: transport)
        } catch Failure.rejected(401) {
            current = nil
        } catch {
            return nil
        }

        // 조회 중 재연결했다면 이전 응답으로 새 위임을 변경하지 않는다.
        guard !Task.isCancelled, rememberedLinkedKeyID(defaults: defaults) == saved else { return nil }
        let active = current?.linked == true ? current?.keyId : nil
        if current?.linked == true {
            guard let active, !active.isEmpty else { return nil }
            rememberLinkedKeyID(active, defaults: defaults)
        }
        var pending = defaults.stringArray(forKey: pendingRevocations) ?? []
        if active == nil, let saved, !pending.contains(saved) { pending.append(saved) }
        for id in pending where id != active {
            guard !Task.isCancelled, rememberedLinkedKeyID(defaults: defaults) == (active ?? saved) else { return nil }
            let revoked = await revokeOrDefer(id, defaults: defaults, revoke: revoke)
            if id == saved && !revoked { return nil }
        }
        guard rememberedLinkedKeyID(defaults: defaults) == (active ?? saved) else { return nil }
        if active == nil { rememberLinkedKeyID(nil, defaults: defaults) }
        return current
    }
}

// MARK: BYO1224A01 — 2-1 BYOA 위임 키 쓰기 승인 규칙 & 2-3 깨우기 조회 클라이언트

extension PlanBYOALink {
    /// 이 연결 키가 BOKKI BYOA 위임 키인지 확인한다.
    @MainActor
    static func isDelegatedKey(_ keyID: String?, defaults: UserDefaults = .standard) -> Bool {
        guard let keyID, !keyID.isEmpty else { return false }
        return keyID == rememberedLinkedKeyID(defaults: defaults)
            || AssistantKeyLabels.label(keyID, defaults: defaults) == "BOKKI BYOA"
    }
}

/// BYO1224A01 (대표 결정 2026-12-24):
/// BYOA 위임 키(write)로 들어온 일반 기록 추가·수정은 자동 반영하고,
/// 삭제·제거·공유/보관 확대·되돌릴 수 없는 동작·기록 합치기는 매번 Plan에서 승인 카드로 확인한다.
enum AssistantBYOAWritePolicy {
    static func requiresActionApproval(_ action: AssistantCommand.Action) -> Bool {
        switch action {
        case .deleteSchedule, .deleteMemo, .deleteGoal, .deleteTripStop,
             .deletePaymentRule, .removeOwnAccount, .deleteInboxItem,
             .deletePlace, .deleteTrip, .mergeRecords:
            return true
        case let .updateExpense(_, change):
            return change.delete
        case let .resolveReview(_, add):
            return !add
        case let .operation(parsed):
            if AssistantOperations.spec(parsed.name)?.deletes == true { return true }
            if parsed.name == "raiseShareLevel" || parsed.name == "extendRetention" || parsed.name == "stopTracking" {
                return true
            }
            if let source = parsed.operation as? AssistantOperations.SetPaymentSource {
                return source.removes
            }
            return false
        default:
            return false
        }
    }

    @MainActor
    static func requiresApproval(_ command: AssistantCommand, defaults: UserDefaults = .standard) -> Bool {
        PlanBYOALink.isDelegatedKey(command.keyID, defaults: defaults) && requiresActionApproval(command.action)
    }

    @MainActor
    static func containsApprovalRequired(_ batch: AssistantCommandBatch, defaults: UserDefaults = .standard) -> Bool {
        batch.commands.contains { requiresApproval($0, defaults: defaults) }
    }
}

struct DeviceRecordQueryRequest: Codable, Equatable, Sendable {
    struct Spec: Codable, Equatable, Sendable {
        let kind: String
        let aggregation: String
        let from: String
        let to: String
        let metric: String?
        let query: String?
        let categoryId: String?
        let income: Bool?
        let limit: Int?
        let offset: Int?

        func toAssistantQuery() -> AssistantRecordQuery? {
            guard let kind = AssistantRecordQuery.Kind(rawValue: kind) else { return nil }
            let agg = AssistantRecordQuery.Aggregation(rawValue: aggregation) ?? .list
            let met = metric.flatMap(AssistantRecordQuery.Metric.init(rawValue:))
            return AssistantRecordQuery(
                kind: kind, metric: met, aggregation: agg,
                from: from, to: to, relative: nil,
                keyword: query, categoryID: categoryId, amount: nil, income: income == true
            )
        }
    }

    let id: String
    let createdAt: String
    let query: Spec
}

struct DeviceRecordQuerySubmission: Encodable, Equatable, Sendable {
    struct Payload: Encodable, Equatable, Sendable {
        struct Item: Encodable, Equatable, Sendable {
            let date: String
            let time: String?
            let title: String
            let place: String?
            let amountKRW: Double?
            let value: Double?
        }

        let kind: String
        let aggregation: String
        let from: String?
        let to: String?
        let total: Int
        let value: Double?
        let unit: String?
        let nextOffset: Int?
        let note: String?
        let byMonth: [String: Double]?
        let byCategory: [String: Double]?
        let items: [Item]
    }

    let id: String
    let status: String
    let reason: String?
    let result: Payload?
}

extension TripRelay {
    private struct DeviceQueryListEnvelope: Decodable {
        let queries: [DeviceRecordQueryRequest]
    }

    @MainActor
    static func fetchDeviceQueries(env: AssistantRegistration.Environment = .live) async -> [DeviceRecordQueryRequest]? {
        guard let master = env.secrets.read(.master),
              let reply = await RelayCall("/device-queries", method: "GET").send(token: master, env: env).reply else { return nil }
        if reply.status == 204 { return [] }
        guard reply.status == 200 else { return nil }
        do { return try JSONDecoder().decode(DeviceQueryListEnvelope.self, from: reply.data).queries }
        catch { return nil }
    }

    @MainActor
    static func postDeviceQueryResult(_ submission: DeviceRecordQuerySubmission, env: AssistantRegistration.Environment = .live) async -> Bool {
        guard let master = env.secrets.read(.master) else { return false }
        let body: Data
        do { body = try JSONEncoder().encode(submission) }
        catch { return false }
        return await RelayCall("/device-queries/result", method: "POST", body: body).send(token: master, env: env).isSuccess
    }
}

/// BYO1224A01 (2-3): 푸시(k: "query") 또는 전면 WebSocket 신호로 깨어난 뒤 온디바이스 SQLite에서
/// 전체 기간 질의를 풀어 좌표 없는 결과(총액·월별/분류별 합계·페이지네이션)를 중계 서버에 돌려준다.
@MainActor
enum DeviceRecordQueryRunner {
    static func answer(
        request: DeviceRecordQueryRequest,
        sources: AssistantRecordQueryEngine.Sources,
        shareLevel: AssistantShareLevel,
        isLocked: Bool,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> DeviceRecordQuerySubmission {
        guard shareLevel != .off else {
            return .init(id: request.id, status: "failed", reason: "sharing_off", result: nil)
        }
        guard !isLocked else {
            return .init(id: request.id, status: "locked", reason: "privacy_lock", result: nil)
        }
        guard let query = request.query.toAssistantQuery() else {
            return .init(id: request.id, status: "failed", reason: "bad_query", result: nil)
        }
        if query.kind == .activity && query.metric == nil && shareLevel != .visits {
            return .init(id: request.id, status: "failed", reason: "visits_sharing_required", result: nil)
        }
        let limit = min(100, max(1, request.query.limit ?? 50))
        let offset = max(0, request.query.offset ?? 0)
        let fetchLimit = min(10_000, offset + limit)
        let full = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar, limit: fetchLimit)
        let sliceStart = min(offset, full.items.count)
        let sliceEnd = min(full.items.count, sliceStart + limit)
        let pageItems = full.items[sliceStart..<sliceEnd].map { item in
            DeviceRecordQuerySubmission.Payload.Item(
                date: item.date,
                time: item.time,
                title: item.title,
                place: shareLevel == .visits ? item.place : nil,
                amountKRW: item.amountKRW,
                value: item.value
            )
        }
        let nextOffset = sliceEnd < full.total ? sliceEnd : nil
        var byMonth: [String: Double]?
        var byCategory: [String: Double]?
        if query.kind == .ledger {
            let entries = AssistantRecordQueryEngine.spendingDays(query, sources: sources, now: now, calendar: calendar)
            if !entries.isEmpty {
                var months: [String: Double] = [:]
                for row in entries {
                    let key = String(AssistantRecordQueryEngine.dayText(row.date, calendar).prefix(7))
                    months[key, default: 0] += row.amount
                }
                byMonth = months.mapValues { max(0, $0.rounded()) }
            }
            let span = AssistantRecordQueryEngine.range(query, now: now, calendar: calendar)
            let keys = MapHomeRecordSearch.tokens(query.keyword ?? "")
            let kind: LedgerEntry.Kind = query.income ? .income : .expense
            let shares = sources.ledger.contains { $0.tripID != nil }
                ? LedgerTripRollups.shares(trips: sources.ledgerTrips, entries: sources.ledger) : [:]
            var cats: [String: Double] = [:]
            for entry in sources.ledger where entry.canceledAt == nil && entry.transfer == nil && entry.occurredAt <= now {
                if let start = span.start, entry.occurredAt < start { continue }
                if let end = span.end, entry.occurredAt >= end { continue }
                if !keys.isEmpty && !MapHomeRecordSearch.matches(keys, [entry.title, entry.place, entry.note]) { continue }
                if let catFilter = query.categoryID, entry.category.rawValue != catFilter { continue }
                let amount: Double?
                if let share = shares[entry.id] { amount = kind == .expense && share != 0 ? share : nil }
                else { amount = entry.kind == kind ? AssistantRecordQueryEngine.krw(entry) : nil }
                guard let amount, amount.isFinite else { continue }
                cats[entry.category.rawValue, default: 0] += amount
            }
            if !cats.isEmpty { byCategory = cats.mapValues { max(0, $0.rounded()) } }
        }
        return .init(
            id: request.id,
            status: "completed",
            reason: nil,
            result: .init(
                kind: full.kind.rawValue,
                aggregation: full.aggregation.rawValue,
                from: full.from,
                to: full.to,
                total: full.total,
                value: full.value,
                unit: full.unit,
                nextOffset: nextOffset,
                note: full.note,
                byMonth: byMonth,
                byCategory: byCategory,
                items: pageItems
            )
        )
    }

    static func run(
        model: AppModel,
        defaults: UserDefaults = .standard,
        env: AssistantRegistration.Environment = .live
    ) async {
        guard env.host != nil, AssistantRegistration.isReady(env) else { return }
        guard let pending = await TripRelay.fetchDeviceQueries(env: env), !pending.isEmpty else { return }
        let shareLevel = AssistantShareLevel.current(defaults)
        if shareLevel == .off {
            for request in pending {
                _ = await TripRelay.postDeviceQueryResult(
                    .init(id: request.id, status: "failed", reason: "sharing_off", result: nil), env: env
                )
            }
            return
        }
        guard let keys = await TripRelay.scopedKeys(env: env), !AssistantKeyFilter.activeIDs(keys).isEmpty else {
            for request in pending {
                _ = await TripRelay.postDeviceQueryResult(
                    .init(id: request.id, status: "failed", reason: "revoked", result: nil), env: env
                )
            }
            return
        }
        let locked = model.isAppLocked || !UIApplication.shared.isProtectedDataAvailable
        if locked {
            for request in pending {
                _ = await TripRelay.postDeviceQueryResult(
                    .init(id: request.id, status: "locked", reason: "privacy_lock", result: nil), env: env
                )
            }
            return
        }
        let loaded = await model.waitForFullHistory()
        let needsLedger = pending.contains { $0.query.kind == "ledger" }
        if loaded && needsLedger { await LedgerBook.shared.load() }
        let snapshot = model.snapshot
        let sources = AssistantRecordQueryEngine.Sources(
            sealedDays: Array(model.sealedDays.values),
            stays: snapshot.places,
            plans: snapshot.plans,
            calendarEvents: snapshot.calendarEvents,
            memos: snapshot.memos,
            ledger: LedgerBook.shared.entries,
            trips: snapshot.settings.travelTrips ?? [],
            ledgerTrips: LedgerBook.shared.trips
        )
        for request in pending {
            let reply = loaded
                ? answer(request: request, sources: sources, shareLevel: shareLevel, isLocked: false)
                : .init(id: request.id, status: "failed", reason: "records_unavailable", result: nil)
            _ = await TripRelay.postDeviceQueryResult(reply, env: env)
        }
    }
}
