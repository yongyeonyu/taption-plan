import CoreLocation
import SwiftUI
import TaptionPlanCore

// TOL1123A07(대표 지시 2026-11-23): 가계부 「확인 필요」 건 가운데 자리를 아는 것(톨게이트·정류장·역·항구·공항)을
// 보고 있는 날 지도에서 그 자리 위에 띄운다. 누르면 「확인 필요」 목록이 열린다.
extension MapHomeView {
    /// 보고 있는 날의 자리 있는 「확인 필요」 건.
    var ledgerReviewPins: [LedgerReviewStore.Item] {
        let calendar = Calendar.autoupdatingCurrent
        return LedgerReviewStore.shared.items.filter {
            $0.point != nil && calendar.isDate($0.entry.occurredAt, inSameDayAs: model.selectedDate)
        }
    }

    var ledgerReviewMarkers: [MapHomeVectorMarker] {
        ledgerReviewPins.compactMap { item in
            item.point.map { MapHomeVectorMarker(id: vectorLedgerReviewMarkerID(item.id), coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) }
        }
    }

    func vectorLedgerReviewMarkerID(_ id: UUID) -> String { "ledger-review-\(id.uuidString)" }

    /// 지도를 누른 자리에 「확인 필요」 핀이 있으면 목록을 연다.
    func handleLedgerReviewTap(_ hit: (String) -> Bool) -> Bool {
        guard ledgerReviewPins.contains(where: { hit(vectorLedgerReviewMarkerID($0.id)) }) else { return false }
        isLedgerReviewSheetPresented = true
        return true
    }

    @ViewBuilder
    func ledgerReviewPinLayer(viewport: MapHomeVectorViewport?) -> some View {
        ForEach(ledgerReviewPins) { item in
            if let point = vectorPoint(in: viewport, for: vectorLedgerReviewMarkerID(item.id)) {
                MapHomeProjectedAnnotation(point: point, anchor: .bottom) {
                    MapHomeLedgerReviewPin(item: item, language: language)
                        .fixedSize()
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

/// 「확인 필요 · 900원」 말풍선과 그 자리의 탈것 아이콘.
struct MapHomeLedgerReviewPin: View {
    let item: LedgerReviewStore.Item
    let language: MapHomeLanguage

    var body: some View {
        let money = LedgerMoney.text(item.entry.amount, currency: item.entry.currency, language: language)
        VStack(spacing: 4) {
            MapHomeMarkerLabel(title: language.text("확인 필요 · \(money)", "Review · \(money)"), color: Color.tpWarning)
            Image(systemName: Self.symbol(item))
                .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.tpWarning, in: Circle())
                .overlay { Circle().stroke(.white, lineWidth: 1.5) }
                .taptionShadow(.floating)
        }
        .accessibilityLabel(language.text("\(item.entry.title) \(money) 확인 필요", "\(item.entry.title) \(money) needs review"))
    }

    /// 톨게이트·버스 정류장·지하철역·기차역·항구·공항.
    static func symbol(_ item: LedgerReviewStore.Item) -> String {
        if let kind = item.placeKind { return kind.systemImage }
        return item.reason == .toll ? LedgerReviewStore.PlaceKind.tollPlaza.systemImage : LedgerReviewStore.PlaceKind.busStop.systemImage
    }
}
