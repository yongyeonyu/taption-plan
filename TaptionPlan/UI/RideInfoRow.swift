import SwiftUI
import TaptionPlanStore

/// 기차·버스·배 카드의 편·좌석·시각·상태 한 줄(TRN1120A01 D-5-2). 배는 「승선 10:10 · 출항 10:30」처럼 나란히 보인다.
/// 예약번호는 보이지 않는다(기기 안에만 둔다).
struct RideInfoRow: View {
    let ride: TravelRideFields
    let language: MapHomeLanguage

    var body: some View {
        if let text = Self.text(ride, language: language) {
            Label(text, systemImage: Self.symbol(ride))
                .font(.footnote.weight(.medium))
                .foregroundStyle(ride.status == "cancelled" ? TravelInk.actual : TravelInk.plan)
                .lineLimit(2)
                .accessibilityIdentifier("travelEntryRideInfo")
        }
    }

    static func symbol(_ ride: TravelRideFields) -> String {
        switch ride.vehicleKind {
        case "train": "train.side.front.car"
        case "ferry": "ferry.fill"
        default: "bus.fill"
        }
    }

    static func text(_ ride: TravelRideFields, language: MapHomeLanguage) -> String? {
        var parts: [String] = []
        if ride.status == "cancelled" { parts.append(language.text("결항·취소", "Cancelled")) }
        if ride.status == "changed" { parts.append(language.text("변경됨", "Changed")) }
        if let number = ride.serviceNumber, ride.vehicleKind == "train" || ride.vehicleKind == "ferry" { parts.append(number) }
        if ride.vehicleKind != "train", let name = ride.serviceName { parts.append(name) }
        if let car = ride.carNumber { parts.append(language.text("\(car)호차", "Car \(car)")) }
        if let seat = ride.seatNumber { parts.append(language.text("좌석 \(seat)", "Seat \(seat)")) }
        if let boarding = ride.boardingTime { parts.append(language.text("승선 \(boarding)", "Boarding \(boarding)")) }
        if let departure = ride.departureTime {
            parts.append(ride.vehicleKind == "ferry" ? language.text("출항 \(departure)", "Departs \(departure)") : language.text("출발 \(departure)", "Departs \(departure)"))
        } else {
            parts.append(ride.vehicleKind == "ferry" ? language.text("출항 시각 확인 필요", "Check departure time") : language.text("출발 시각 확인 필요", "Check departure time"))
        }
        if let arrival = ride.arrivalTime { parts.append(language.text("도착 \(arrival)", "Arrives \(arrival)")) }
        if let fare = ride.fareAmount {
            let currency = ride.fareCurrency ?? "KRW"
            parts.append(currency == "KRW" ? "₩\(fare.formatted())" : "\(currency) \(fare.formatted())")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
