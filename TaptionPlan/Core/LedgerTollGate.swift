import Foundation
import TaptionPlanCore

/// 기기에 둔 영업소 목록. 7일마다 새로 받고, 받지 못하면 있던 것을 쓰고 1시간 뒤 다시 본다.
/// 앱에 넣어 둔 바닥 목록(`TollUnitBundled`, TOL1123A03)을 늘 합친다: 같은 코드면 서버 값이 앞서고, 바닥에만 있는 영업소는 더한다.
@MainActor
enum TollUnitStore {
    nonisolated static let maximumUnits = 3_000
    nonisolated static let maximumBytes = 1_000_000
    static let refreshAfter: TimeInterval = 7 * 86_400
    static let retryAfter: TimeInterval = 60 * 60
    private static var lastAttempt = Date.distantPast
    private static var memory: Saved?

    struct Saved: Codable {
        var savedAt: Date
        var units: [TollUnit]
    }

    static var file: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("toll-units.json")
    }

    static func units(now: Date = .now, env: AssistantRegistration.Environment = .live) async -> [TollUnit] {
        TollUnitCorrections.apply(await serverUnits(now: now, env: env).map { merged($0, TollUnitBundled.units) } ?? TollUnitBundled.units)
    }

    /// 서버 목록 위에 바닥 목록을 합친다. 코드가 같으면 서버 값(좌표·이름)을 쓴다.
    nonisolated static func merged(_ server: [TollUnit], _ bundled: [TollUnit]) -> [TollUnit] {
        let codes = Set(server.map(\.code))
        return Array((server + bundled.filter { !codes.contains($0.code) }).prefix(maximumUnits))
    }

    private static func serverUnits(now: Date, env: AssistantRegistration.Environment) async -> [TollUnit]? {
        let saved = memory ?? read()
        memory = saved
        if let saved, now.timeIntervalSince(saved.savedAt) < refreshAfter { return saved.units }
        guard now.timeIntervalSince(lastAttempt) >= retryAfter else { return saved?.units }
        lastAttempt = now
        guard let fresh = await fetch(env: env) else { return saved?.units }
        let next = Saved(savedAt: now, units: fresh)
        memory = next
        if let data = try? JSONEncoder().encode(next), data.count <= maximumBytes { try? data.write(to: file, options: .atomic) }
        return fresh
    }

    /// 서버 응답을 읽는다. 비었거나 모양이 다르면 nil.
    nonisolated static func decode(_ data: Data) -> [TollUnit]? {
        struct Reply: Decodable { var units: [TollUnit] }
        guard data.count <= maximumBytes, let units = try? JSONDecoder().decode(Reply.self, from: data).units else { return nil }
        let valid = units.filter { !$0.code.isEmpty && abs($0.lat) <= 90 && abs($0.lng) <= 180 }
        return valid.isEmpty ? nil : Array(valid.prefix(maximumUnits))
    }

    private static func read() -> Saved? {
        guard let data = try? Data(contentsOf: file), data.count <= maximumBytes else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }

    private static func fetch(env: AssistantRegistration.Environment) async -> [TollUnit]? {
        guard let token = await AssistantRegistration.searchToken(),
              case .success(200, let data) = await RelayCall("/ex/units", method: "GET", timeout: 20).send(token: token, env: env) else { return nil }
        return decode(data)
    }
}

/// 영업소 사이 요금. 영업소 코드와 차종(1~5종)만 보낸다. 받은 값은 30일(없다는 답은 1일) 기기에 둔다.
@MainActor
enum LedgerTollFareStore {
    static let key = "ledgerTollGateFares"
    static let limit = 300

    struct Saved: Codable {
        var fare: Stored
        var savedAt: Date
    }

    enum Stored: Codable, Equatable {
        case known(Double, Double?), ambiguous(Double, Double?), missing

        var fare: LedgerTollGate.Fare {
            switch self {
            case let .known(normal, km): .known(normal: normal, distanceKm: km)
            case let .ambiguous(normal, km): .ambiguous(normal: normal, distanceKm: km)
            case .missing: .missing
            }
        }

        init(_ fare: LedgerTollGate.Fare) {
            switch fare {
            case let .known(normal, km): self = .known(normal, km)
            case let .ambiguous(normal, km): self = .ambiguous(normal, km)
            case .missing: self = .missing
            }
        }
    }

    /// 차종마다 따로 둔다(1종은 예전 열쇠 그대로).
    nonisolated static func cacheName(from: String, to: String, car: Int) -> String { "\(from)|\(to)|\(car)" }

    /// 묻지 못하면(키 없음·네트워크) nil.
    static func fare(from: String, to: String, car: Int = 1, now: Date = .now, defaults: UserDefaults = .standard,
                     env: AssistantRegistration.Environment = .live) async -> LedgerTollGate.Fare? {
        let car = (1...5).contains(car) ? car : 1
        let name = cacheName(from: from, to: to, car: car)
        var saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Saved].self, from: $0) } ?? [:]
        if let hit = saved[name], now.timeIntervalSince(hit.savedAt) < (hit.fare == .missing ? 86_400 : 30 * 86_400) { return hit.fare.fare }
        let query = [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to), URLQueryItem(name: "car", value: String(car))]
        guard let token = await AssistantRegistration.searchToken(),
              case .success(200, let data) = await RelayCall("/ex/fare", method: "GET", query: query).send(token: token, env: env),
              let fare = LedgerTollGate.fare(data, from: from, to: to) else { return nil }
        saved[name] = Saved(fare: Stored(fare), savedAt: now)
        if saved.count > limit {
            for old in saved.sorted(by: { $0.value.savedAt < $1.value.savedAt }).prefix(saved.count - limit) { saved[old.key] = nil }
        }
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: key) }
        return fare
    }
}

/// 같은 길 통행료보다 먼저 돈다. 넣었거나 「확인 필요」에 올린 이동의 열쇠(같은 길 쪽이 다시 넣지 않게)와
/// 영업소는 알지만 요금이 0건인 이동의 열쇠(같은 길 쪽이 「확인 필요」로 올리게)를 돌려준다.
@MainActor
enum LedgerTollGateRunner {
    static func run(
        drives: [LedgerTollRepeat.Drive], existing: [LedgerEntry], handled: Set<String>, now: Date,
        vehicle: LedgerTollDiscount.Vehicle, isOffDay: @escaping (Date) -> Bool, calendar: Calendar, language: MapHomeLanguage,
        direction: (LedgerTollRepeat.Drive) -> LedgerTollGate.Direction? = { _ in nil }
    ) async -> (done: [String], unknownFare: Set<String>, outcomes: [String: String]) {
        var done: [String] = []
        var unknownFare = Set<String>()
        // 이동마다 어디서 멈췄는지(TOL1123A01 진단 기록). 좌표는 담지 않는다.
        var outcomes: [String: String] = [:]
        for candidate in LedgerTollGate.candidates(drives: drives, existing: existing, handled: handled, now: now) {
            let codes = candidate.trip.codes
            // 민자 고정 요금이 있으면 서버에 묻지 않는다(도로공사 요금표에 없다, TOL1123A07).
            let fixed = TollUnitCorrections.fixedFare(candidate.trip, fareClass: vehicle.fareClass)
            let asked = fixed == nil ? await LedgerTollFareStore.fare(from: codes.from, to: codes.to, car: vehicle.fareClass, now: now) : nil
            guard let fare = fixed ?? asked else {
                outcomes[candidate.drive.key] = "fare_error"
                continue
            }
            if fare == .missing {
                unknownFare.insert(candidate.drive.key)
                outcomes[candidate.drive.key] = "fare_missing"
            }
            let way = direction(candidate.drive)
            guard let addition = LedgerTollGate.addition(trip: candidate.trip, fare: fare, vehicle: vehicle, isOffDay: isOffDay,
                                                         calendar: calendar, language: language, direction: way) else { continue }
            let confirmedAmount = LedgerTollGate.repeatedCommuteAmount(trip: candidate.trip, entries: existing, direction: way,
                                                                       language: language, calendar: calendar)
            let confirmed = confirmedAmount == addition.entry.amount
            let certain = LedgerTollGate.isCertain(addition, fixedFare: fixed != nil, confirmedAmount: confirmedAmount)
            // 대표 결정: 확실하면 바로 넣고, 아니면 「확인 필요」에 올린다(지하철 요금과 같은 방식). 확인 건은 지도에서 그 톨게이트 위에 뜬다.
            if certain {
                await LedgerBook.shared.save(addition.entry)
            } else {
                LedgerReviewStore.shared.add(addition.entry, reason: .toll, now: now, point: LedgerTollGate.paidPoint(candidate.trip))
            }
            outcomes[candidate.drive.key] = certain ? (addition.certain ? "added" : "added_confirmed") : "review"
            done.append(candidate.drive.key)
            TaptionPlanDiagnosticsLogger.shared.record("ledger_toll_gate_added", fields: [
                "amount": String(Int(addition.entry.amount)), "certain": certain ? "1" : "0",
                "confirmed": confirmed ? "1" : "0", "fixed": fixed == nil ? "0" : "1",
            ])
        }
        return (done, unknownFare, outcomes)
    }
}

/// 같은 길 통행료 다음에 돈다. 「확인 필요」에 올린 이동의 열쇠를 돌려준다.
@MainActor
enum LedgerTollKakaoRunner {
    /// 묻지 못하면(키 없음·한도·네트워크) 1시간 쉰다.
    private static var pausedUntil = Date.distantPast
    /// 한 번 돌 때 묻는 이동 수.
    static let perRun = 3

    static func run(
        drives: [LedgerTollRepeat.Drive], existing: [LedgerEntry], handled: Set<String>, now: Date,
        defaults: UserDefaults = .standard, language: MapHomeLanguage, env: AssistantRegistration.Environment = .live
    ) async -> [String] {
        guard now >= pausedUntil else { return [] }
        var asked = defaults.stringArray(forKey: LedgerTollKakao.askedKey) ?? []
        var done: [String] = []
        let candidates = LedgerTollKakao.candidates(drives: drives, existing: existing, handled: handled, asked: Set(asked), now: now)
        for drive in candidates.prefix(perRun) {
            guard let body = LedgerTollKakao.body(drive.points) else { continue }
            guard let token = await AssistantRegistration.searchToken(),
                  case .success(200, let data) = await RelayCall("/kakao/directions", method: "POST", body: body).send(token: token, env: env),
                  let route = LedgerTollKakao.decode(data) else {
                pausedUntil = now.addingTimeInterval(60 * 60)
                break
            }
            // 통행료가 없던 이동도 다시 묻지 않는다.
            asked.append(drive.key)
            guard let entry = LedgerTollKakao.entry(drive: drive, route: route, language: language) else { continue }
            LedgerReviewStore.shared.add(entry, reason: .toll, now: now)
            done.append(drive.key)
            TaptionPlanDiagnosticsLogger.shared.record("ledger_toll_kakao_review", fields: ["amount": String(Int(entry.amount))])
        }
        defaults.set(Array(asked.suffix(200)), forKey: LedgerTollKakao.askedKey)
        return done
    }
}
