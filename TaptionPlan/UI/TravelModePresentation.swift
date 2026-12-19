import SwiftUI
import TaptionPlanStore

extension TravelModeView {
    func today() -> String {
        let parts = Calendar.autoupdatingCurrent.dateComponents([.year, .month, .day], from: .now)
        return TravelTripDay.string(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    func highlight(_ destination: TravelModeDestination?) -> Set<String> {
        guard let destination else { return [] }
        if let province = destination.province { return [province.code] }
        return destination.country.map { [$0.code] } ?? []
    }

    func pins(_ destination: TravelModeDestination?) -> [TravelGlobeRenderer.Pin] {
        (destination?.stops ?? []).enumerated().map { .init(longitude: $1.longitude, latitude: $1.latitude, label: "\($0 + 1)", id: $1.itemID ?? "") }
    }

    // MARK: 글

    func tag(_ entry: TravelTripDirectory.Entry) -> String {
        switch entry.state {
        case .active: language.text("여행 중", "On trip")
        case .upcoming: "D-\(entry.daysUntilStart ?? 0)"
        case .past: language.text("지난 여행", "Past")
        case .someday: language.text("언젠가", "Someday")
        }
    }

    func length(_ entry: TravelTripDirectory.Entry) -> String {
        entry.isDayTrip
            ? language.text("당일", "Day trip")
            : language.text("\(entry.nights)박 \(entry.dayCount)일", "\(entry.nights) nights, \(entry.dayCount) days")
    }

    func title(_ entry: TravelTripDirectory.Entry) -> String {
        entry.trip.title.isEmpty ? language.text("이름 없는 여행", "Untitled trip") : entry.trip.title
    }

    func footerButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).frame(height: TaptionControl.primary)
                .background(TravelInk.panel, in: Capsule())
                .overlay { Capsule().stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
        }
        .buttonStyle(.plain)
        .foregroundStyle(TravelInk.plan)
    }

    /// 보낼 일정이 하나라도 있는지(계획표 보내기 단추).
    func planSheetHasRows(_ entry: TravelTripDirectory.Entry) -> Bool {
        (model.settings.travelTripItems ?? []).contains { $0.tripID == entry.id }
    }
}
