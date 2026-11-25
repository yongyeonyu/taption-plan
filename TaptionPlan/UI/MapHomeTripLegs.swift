import CoreLocation
import Foundation
import TaptionPlanCore
import TaptionPlanStore

/// 여행 일정 사이를 어떻게 옮기는가(TRP1125A01).
enum TripLegMode: String, CaseIterable, Sendable {
    case walk, transit, subway, bus, train, taxi, car, flight

    init?(raw: String?) {
        guard let value = raw?.trimmingCharacters(in: .whitespaces).lowercased() else { return nil }
        self.init(rawValue: value)
    }

    /// 이동 일정의 제목에서 읽는다. 구체적인 것이 먼저다(「공항버스」는 버스). 영문은 낱말 단위라 Busan은 bus가 아니다.
    static func fromTitle(_ title: String) -> Self? {
        let text = title.lowercased()
        let words = Set(text.split { !($0.isASCII && $0.isLetter) }.map(String.init))
        return titleWords.first { entry in
            entry.korean.contains { text.contains($0) } || !words.isDisjoint(with: entry.english)
        }?.mode
    }

    private static let titleWords: [(mode: Self, korean: [String], english: Set<String>)] = [
        (.bus, ["버스"], ["bus"]),
        (.subway, ["지하철", "전철"], ["subway", "metro", "mrt"]),
        (.train, ["기차", "열차", "신칸센"], ["train", "ktx", "srt"]),
        (.taxi, ["택시"], ["taxi", "uber", "grab"]),
        (.walk, ["도보", "걸어"], ["walk"]),
        (.car, ["렌터카", "렌트카", "자동차"], ["drive", "car"]),
        (.flight, ["항공", "비행"], ["flight"])
    ]

    var symbol: String {
        switch self {
        case .walk: "figure.walk"
        case .transit: "tram.fill"
        case .subway: "tram.tunnel.fill"
        case .bus: "bus.fill"
        case .train: "train.side.front.car"
        case .taxi: "car.side.fill"
        case .car: "car.fill"
        case .flight: "airplane"
        }
    }

    func label(_ language: MapHomeLanguage) -> String {
        switch self {
        case .walk: language.text("도보", "Walk")
        case .transit: language.text("대중교통", "Transit")
        case .subway: language.text("지하철", "Subway")
        case .bus: language.text("버스", "Bus")
        case .train: language.text("기차", "Train")
        case .taxi: language.text("택시", "Taxi")
        case .car: language.text("자동차", "Car")
        case .flight: language.text("항공", "Flight")
        }
    }

    var colorHex: String {
        switch self {
        case .walk: "#4F7F52"
        case .transit, .subway: "#35619E"
        case .bus: "#237A7A"
        case .train: "#5D4FA8"
        case .taxi: "#A86F0F"
        case .car: "#7D5340"
        case .flight: "#5F656E"
        }
    }

    /// 화랑이 장면에 쓰는 앱의 이동 종류.
    var travelMode: TravelMode {
        switch self {
        case .walk: .walking
        case .transit, .bus: .bus
        case .subway: .subway
        case .train: .train
        case .taxi: .taxi
        case .car: .car
        case .flight: .airplane
        }
    }
}

/// 일정 핀 둘 사이의 구간.
struct MapHomeTripLeg: Equatable {
    var from: TravelPlanStop
    var to: TravelPlanStop
    var mode: TripLegMode?
    /// 받아 둔 길을 찾는 열쇠(자리·이동 수단).
    var routeKey: String
}

enum MapHomeTripLegs {
    static func id(_ stop: TravelPlanStop) -> String { "\(stop.tripID ?? "")|\(stop.itemID ?? "")" }

    static func index(_ items: [TravelTripItem]) -> [String: TravelTripItem] {
        Dictionary(items.map { ("\($0.tripID)|\($0.itemID)", $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 모든 핀의 시각을 알면 시각 순서, 하나라도 모르면 받은 순서(코스 번호)를 쓴다.
    static func inTimeOrder(_ stops: [TravelPlanStop], items: [TravelTripItem]) -> [TravelPlanStop] {
        let byID = index(items)
        let timed = stops.compactMap { stop in byID[id(stop)].map { (stop, $0.start) } }
        return timed.count == stops.count ? timed.sorted { $0.1 < $1.1 }.map(\.0) : stops
    }

    /// 앞뒤에 곳이 있는 이동 일정의 핀은 머무는 곳이 아니라 지나가는 구간이다.
    static func waypoints(_ ordered: [TravelPlanStop], items: [TravelTripItem]) -> [TravelPlanStop] {
        let byID = index(items)
        let isMove = ordered.map { byID[id($0)]?.kind == "transfer" }
        return ordered.indices.filter { position in
            !isMove[position] || !isMove[..<position].contains(false) || !isMove[(position + 1)...].contains(false)
        }.map { ordered[$0] }
    }

    /// `previous`에서 `next`로 가는 수단과 분. 사이에 이동 일정이 있으면 그 일정(제목이 먼저), 항공편이면 항공, 아니면 가져온 값.
    static func travel(from previous: TravelTripItem?, to next: TravelTripItem, items: [TravelTripItem]) -> (mode: TripLegMode?, minutes: Int?) {
        let between = previous.flatMap { previous in
            items.filter {
                $0.kind == "transfer" && $0.tripID == next.tripID && $0.itemID != next.itemID && $0.itemID != previous.itemID
                    && $0.start >= previous.start && $0.start < next.start
            }.max { $0.start < $1.start }
        }
        if let between {
            let minutes = Int((between.end.timeIntervalSince(between.start) / 60).rounded())
            return (
                TripLegMode.fromTitle(between.title) ?? TripLegMode(raw: between.travelMode) ?? TripLegMode(raw: next.travelMode),
                minutes > 0 ? minutes : nil
            )
        }
        if next.kind == "flight" { return (.flight, next.travelMinutes) }
        return (TripLegMode(raw: next.travelMode), next.travelMinutes)
    }

    static func legs(_ stops: [TravelPlanStop], items: [TravelTripItem]) -> [MapHomeTripLeg] {
        let byID = index(items)
        let points = waypoints(inTimeOrder(stops, items: items), items: items)
        return zip(points, points.dropFirst()).map { from, to in
            let mode = byID[id(to)].flatMap { travel(from: byID[id(from)], to: $0, items: items).mode }
            return MapHomeTripLeg(from: from, to: to, mode: mode, routeKey: routeKey(from: from, to: to, mode: mode))
        }
    }

    static func routeKey(from: TravelPlanStop, to: TravelPlanStop, mode: TripLegMode?) -> String {
        String(format: "%.4f,%.4f>%.4f,%.4f|", from.longitude, from.latitude, to.longitude, to.latitude) + (mode?.rawValue ?? "")
    }
}
