import Foundation

/// 서버 `/trains/schedule` 한 줄(TRN1120A01 D-2). 앱은 역 이름(또는 역 ID)·날짜·열차번호만 보낸다 — 예약번호·이름·좌석은 보내지 않는다.
struct TrainListing: Decodable, Equatable, Identifiable, Sendable {
    var trainNumber: String
    var trainType: String?
    var serviceNumber: String?
    var origin: String?
    var destination: String?
    var departureTime: String
    var arrivalTime: String?
    var durationMinutes: Int?
    var dayOffset: Int
    var fare: Int?

    var id: String { "\(trainNumber)|\(departureTime)" }
}

/// 역·터미널 이름이 하나로 좁혀지지 않았을 때의 후보(고르면 그 ID로 다시 묻는다).
struct RideStopCandidate: Decodable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var cityName: String?
}

struct RideCandidates: Decodable, Equatable, Sendable {
    var from: [RideStopCandidate]
    var to: [RideStopCandidate]
}

/// `FlightLookup`을 복제하지 않고 같은 모양(요청 인자·`Failure` 5종·600KB·404는 「라우트 없음」)으로 최소만 둔다.
enum TrainLookup {
    struct Result: Equatable, Sendable {
        var trains: [TrainListing]
        var source: String
        /// 역을 하나로 정하지 못했으면 false이고 `candidates`를 보인다(실패가 아니라 선택).
        var resolved: Bool
        var candidates: RideCandidates?
    }

    enum Outcome: Equatable, Sendable {
        case found(Result)
        case unavailable(FlightLookup.Failure)
    }

    nonisolated static func query(from: String, to: String, day: String, train: String? = nil) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to), URLQueryItem(name: "date", value: day)]
        if let digits = train?.filter(\.isNumber), !digits.isEmpty { items.append(URLQueryItem(name: "train", value: digits)) }
        return items
    }

    nonisolated static func decode(_ data: Data, status: Int) -> Outcome {
        if let failure = failure(status) { return .unavailable(failure) }
        struct Reply: Decodable {
            var source: String
            var resolved: Bool?
            var candidates: RideCandidates?
            var trains: [TrainListing]
        }
        guard data.count <= FlightLookup.maximumBytes, let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return .unavailable(.failed) }
        let valid = reply.trains.filter { FlightLookup.clockMinute($0.departureTime) != nil && ($0.arrivalTime.map { FlightLookup.clockMinute($0) != nil } ?? true) }
        return .found(Result(trains: valid, source: reply.source, resolved: reply.resolved ?? true, candidates: reply.candidates))
    }

    /// 상태 코드 → 실패 이유(항공과 같다). 200이면 nil.
    nonisolated static func failure(_ status: Int) -> FlightLookup.Failure? {
        switch status {
        case 200: nil
        case 400, 422: .outOfRange
        case 404: .routeMissing
        case 429: .limited
        case 503: .keyMissing
        default: .failed
        }
    }

    @MainActor
    static func fetch(from: String, to: String, day: String, train: String? = nil, env: AssistantRegistration.Environment = .live) async -> Outcome {
        guard env.host != nil else { return .unavailable(.noServer) }
        guard let token = await AssistantRegistration.searchToken(),
              let reply = await RelayCall("/trains/schedule", method: "GET", query: query(from: from, to: to, day: day, train: train), timeout: 20)
                  .send(token: token, env: env).reply else { return .unavailable(.failed) }
        return decode(reply.data, status: reply.status)
    }
}
