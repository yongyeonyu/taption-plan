import Foundation

/// 서버 `/buses/schedule` 한 줄(TRN1120A01 D-7). 버스는 열차번호가 없어 `serviceNumber`가 「출발시각 터미널→터미널」이다.
/// `fare`는 조회 시점 **공식 운임**이고 카드 금액의 정본은 여전히 가계부 지출이다.
struct BusListing: Decodable, Equatable, Identifiable, Sendable {
    var type: String
    var serviceNumber: String
    var serviceName: String?
    var origin: String?
    var destination: String?
    var departureTime: String
    var arrivalTime: String?
    var durationMinutes: Int?
    var dayOffset: Int
    var fare: Int?
    var grade: String?

    var id: String { "\(serviceNumber)|\(grade ?? "")" }
}

enum BusLookup {
    enum Kind: String, Sendable { case express, intercity }

    struct Result: Equatable, Sendable {
        var buses: [BusListing]
        /// 시외버스는 오늘 배차만 준다. 다른 날이면 false(실패가 아니라 정상 상태 — 예약 알림의 시각을 쓴다).
        var isAvailable: Bool
        var isTodayOnly: Bool
        var resolved: Bool
        var candidates: RideCandidates?
    }

    enum Outcome: Equatable, Sendable {
        case found(Result)
        case unavailable(FlightLookup.Failure)
    }

    nonisolated static func query(from: String, to: String, day: String, kind: Kind) -> [URLQueryItem] {
        [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to), URLQueryItem(name: "date", value: day), URLQueryItem(name: "type", value: kind.rawValue)]
    }

    nonisolated static func decode(_ data: Data, status: Int) -> Outcome {
        if let failure = TrainLookup.failure(status) { return .unavailable(failure) }
        struct Reply: Decodable {
            var available: Bool?
            var resolved: Bool?
            var note: String?
            var candidates: RideCandidates?
            var buses: [BusListing]
        }
        guard data.count <= FlightLookup.maximumBytes, let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return .unavailable(.failed) }
        let valid = reply.buses.filter { FlightLookup.clockMinute($0.departureTime) != nil && ($0.arrivalTime.map { FlightLookup.clockMinute($0) != nil } ?? true) }
        return .found(Result(buses: valid, isAvailable: reply.available ?? true, isTodayOnly: reply.note == "intercity_today_only",
                             resolved: reply.resolved ?? true, candidates: reply.candidates))
    }

    @MainActor
    static func fetch(from: String, to: String, day: String, kind: Kind, env: AssistantRegistration.Environment = .live) async -> Outcome {
        guard env.host != nil else { return .unavailable(.noServer) }
        guard let token = await AssistantRegistration.searchToken(),
              let reply = await RelayCall("/buses/schedule", method: "GET", query: query(from: from, to: to, day: day, kind: kind), timeout: 20)
                  .send(token: token, env: env).reply else { return .unavailable(.failed) }
        return decode(reply.data, status: reply.status)
    }
}
