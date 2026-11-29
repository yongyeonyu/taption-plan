import Foundation
import TaptionPlanStore

/// 이동편 찾기(TRN1120A01 D 조회 화면, 대표 결정 2026-11-29 「C 섞어서 보기」): 두 도시를 고르면 국내선·기차·고속버스를
/// 한 목록에 출발 시각 순으로 섞는다. 화면 없는 계산만 둔다.
enum TransportSearch {
    enum Mode: String, CaseIterable, Sendable { case flight, train, bus }

    enum Payload: Equatable, Sendable {
        case flight(FlightSearch.Row)
        case train(TrainListing)
        case bus(BusListing)
    }

    struct Row: Identifiable, Equatable, Sendable {
        var mode: Mode
        /// 「KE 1101」「KTX 101」「우등」
        var service: String
        var departureMinute: Int
        var arrivalMinute: Int?
        var durationMinutes: Int?
        var fare: Int?
        var payload: Payload

        var id: String { "\(mode.rawValue)|\(service)|\(departureMinute)" }
    }

    /// 도시 → 국내선 공항(인천 제외 — 인천은 국제선이라 국내선 조회가 없다). 공항이 없는 도시는 항공을 묻지 않는다.
    static let airports: [String: String] = [
        "서울": "GMP", "부산": "PUS", "제주": "CJU", "대구": "TAE", "광주": "KWJ", "청주": "CJJ", "여수": "RSU", "순천": "RSU",
        "울산": "USN", "포항": "KPO", "경주": "KPO", "진주": "HIN", "목포": "MWX", "속초": "YNY", "강릉": "YNY",
    ]

    /// 고를 수 있는 도시(가나다 순).
    static var cities: [String] { RidePlaceCatalog.cities.keys.sorted() }

    static func airport(for city: String) -> String? { airports[city] }

    /// 두 도시 모두 공항이 있고 서로 다른 공항일 때만 항공을 묻는다.
    static func flightAirports(from: String, to: String) -> (from: String, to: String)? {
        guard let origin = airports[from], let destination = airports[to], origin != destination else { return nil }
        return (origin, destination)
    }

    /// `HH:mm` → 그날 분. 못 읽으면 nil.
    static func minute(_ clock: String?) -> Int? {
        guard let clock else { return nil }
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    static func merged(flights: [FlightSearch.Row], trains: [TrainListing], buses: [BusListing]) -> [Row] {
        var rows: [Row] = []
        for flight in flights {
            guard let departure = flight.departureMinute else { continue }
            rows.append(Row(mode: .flight, service: flight.listing.flight, departureMinute: departure, arrivalMinute: flight.arrivalMinute,
                            durationMinutes: flight.durationMinutes, fare: nil, payload: .flight(flight)))
        }
        for train in trains {
            guard let departure = minute(train.departureTime) else { continue }
            let service = train.serviceNumber ?? [train.trainType, train.trainNumber].compactMap { $0 }.joined(separator: " ")
            rows.append(Row(mode: .train, service: service, departureMinute: departure, arrivalMinute: minute(train.arrivalTime),
                            durationMinutes: train.durationMinutes, fare: train.fare, payload: .train(train)))
        }
        for bus in buses {
            guard let departure = minute(bus.departureTime) else { continue }
            rows.append(Row(mode: .bus, service: bus.grade ?? bus.serviceName ?? "고속", departureMinute: departure, arrivalMinute: minute(bus.arrivalTime),
                            durationMinutes: bus.durationMinutes, fare: bus.fare, payload: .bus(bus)))
        }
        let order: [Mode: Int] = [.flight: 0, .train: 1, .bus: 2]
        return rows.sorted { ($0.departureMinute, order[$0.mode] ?? 0, $0.service) < ($1.departureMinute, order[$1.mode] ?? 0, $1.service) }
    }

    /// 기차·버스 한 줄을 카드 칸으로. 예약이 아니라 계획이라 상태는 `planned`, 요금은 조회한 공식 운임(`schedule`).
    static func rideFields(_ row: Row, from: String, to: String) -> TravelRideFields? {
        switch row.payload {
        case .flight: return nil
        case .train(let train):
            return TravelRideFields(
                vehicleKind: "train", serviceNumber: row.service, serviceName: train.trainType, originName: train.origin ?? from, destinationName: train.destination ?? to,
                fareAmount: train.fare, fareCurrency: train.fare == nil ? nil : "KRW", fareSource: train.fare == nil ? nil : "schedule",
                departureTime: train.departureTime, arrivalTime: train.arrivalTime, status: "planned"
            )
        case .bus(let bus):
            return TravelRideFields(
                vehicleKind: bus.type == "intercity" ? "intercityBus" : "expressBus", serviceNumber: bus.serviceNumber, serviceName: bus.grade ?? bus.serviceName,
                originName: bus.origin ?? from, destinationName: bus.destination ?? to,
                fareAmount: bus.fare, fareCurrency: bus.fare == nil ? nil : "KRW", fareSource: bus.fare == nil ? nil : "schedule",
                departureTime: bus.departureTime, arrivalTime: bus.arrivalTime, status: "planned"
            )
        }
    }

    /// 카드 제목: 「KTX 101 서울→부산」「우등 서울→부산」.
    static func title(_ row: Row, from: String, to: String) -> String { "\(row.service) \(from)→\(to)" }

    /// 기본 길이(분): 소요가 없으면 도착−출발, 그것도 없으면 기차 150·버스 180.
    static func duration(_ row: Row) -> Int {
        if let minutes = row.durationMinutes, minutes > 0 { return minutes }
        if let arrival = row.arrivalMinute {
            let minutes = arrival - row.departureMinute
            return minutes > 0 ? minutes : minutes + 1_440
        }
        return row.mode == .bus ? 180 : 150
    }
}
