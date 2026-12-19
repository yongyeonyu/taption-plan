import CoreTransferable
import SwiftUI
import TaptionPlanStore
import UIKit
import UniformTypeIdentifiers

// MARK: - 계획표 보내기(TPT1204A01)

/// 여행 계획을 남에게 보낼 표(그림·파일·글)로 만든다. 서버를 거치지 않고 기기의 공유 시트로만 나간다.
/// 표에 들어가는 칸은 `TravelPlanSheet`가 정한다(메모·예약 번호·좌표·실제 기록은 없음).
enum TravelPlanSheetExport {
    static func labels(_ language: MapHomeLanguage) -> TravelPlanSheet.Labels {
        TravelPlanSheet.Labels(
            day: { number, day in
                guard let number else { return day }
                return language.text("\(number)일차 · \(day)", "Day \(number) · \(day)")
            },
            move: { mode, minutes in
                let name = TripLegMode(raw: mode)?.label(language)
                let time = minutes.map { language.text("\($0)분", "\($0) min") }
                let parts = [name, time].compactMap { $0 }
                return parts.isEmpty ? nil : parts.joined(separator: " ")
            },
            money: { won($0) },
            header: [
                language.text("날", "Day"), language.text("시작", "Start"), language.text("끝", "End"),
                language.text("일정", "Plan"), language.text("이동", "Travel"), language.text("예상 금액(원)", "Planned cost (KRW)"),
            ],
            total: language.text("예상 합계", "Planned total")
        )
    }

    /// `₩12,000`. 표는 받는 사람 기기에서도 같게 보여야 해 기기 지역 설정을 따르지 않는다.
    static func won(_ value: Double) -> String {
        let digits = String(Int(abs(value).rounded()))
        var grouped = ""
        for (index, digit) in digits.reversed().enumerated() {
            if index > 0, index % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
        }
        return (value < 0 ? "-₩" : "₩") + String(grouped.reversed())
    }

    static func fileName(_ trip: TravelTrip, ext: String) -> String {
        let safe = trip.title.map { "/\\:*?\"<>|\n\r".contains($0) ? "-" : $0 }
        let name = String(safe).trimmingCharacters(in: .whitespaces)
        return (name.isEmpty ? "trip" : String(name.prefix(40))) + "." + ext
    }

    /// 표 그림(PNG). 길면 배율을 낮춰 한 장에 담는다.
    @MainActor
    static func png(trip: TravelTrip, days: [TravelPlanSheet.Day], language: MapHomeLanguage) -> Data? {
        let rowCount = days.reduce(0) { $0 + $1.rows.count }
        let renderer = ImageRenderer(content: TravelPlanSheetCard(trip: trip, days: days, labels: labels(language)))
        renderer.scale = rowCount > 160 ? 1 : (rowCount > 70 ? 2 : 3)
        renderer.isOpaque = true
        return renderer.uiImage?.pngData()
    }
}

/// 공유 시트에 넘기는 표 그림. 누를 때 만든다.
struct TravelPlanSheetImageFile: Transferable {
    let name: String
    let make: @MainActor @Sendable () -> Data?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { file in
            SentTransferredFile(try await file.write())
        }
    }

    @MainActor
    func write() throws -> URL {
        guard let data = make() else { throw CocoaError(.fileWriteUnknown) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// 표 그림 한 장. 밝은 바탕에 고정 색으로 그려 어느 화면 모드에서 보내도 같다.
struct TravelPlanSheetCard: View {
    let trip: TravelTrip
    let days: [TravelPlanSheet.Day]
    let labels: TravelPlanSheet.Labels

    private static let ink = Color(red: 0.11, green: 0.14, blue: 0.22)
    private static let soft = Color(red: 0.42, green: 0.46, blue: 0.55)
    private static let band = Color(red: 0.93, green: 0.95, blue: 0.99)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: trip.title).font(.system(size: 20, weight: .bold))
                if !trip.startDay.isEmpty, !trip.endDay.isEmpty {
                    Text(verbatim: trip.startDay == trip.endDay ? trip.startDay : "\(trip.startDay) ~ \(trip.endDay)")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Self.soft)
                }
            }
            ForEach(days, id: \.day) { day in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: labels.day(day.number, day.day))
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Self.band)
                    ForEach(Array(day.rows.enumerated()), id: \.offset) { _, row in
                        self.row(row)
                        Rectangle().fill(Self.band).frame(height: 1)
                    }
                }
                .overlay { Rectangle().stroke(Self.band, lineWidth: 1) }
            }
            if TravelPlanSheet.plannedTotal(days) > 0 {
                HStack {
                    Text(verbatim: labels.total).font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text(verbatim: labels.money(TravelPlanSheet.plannedTotal(days))).font(.system(size: 13, weight: .bold, design: .monospaced))
                }
                .padding(.horizontal, 10)
            }
            Text(verbatim: "BOKKI Plan").font(.system(size: 10, weight: .semibold)).foregroundStyle(Self.soft)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .frame(width: 390, alignment: .leading)
        .foregroundStyle(Self.ink)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private func row(_ row: TravelPlanSheet.Row) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: TravelPlanSheet.timeText(row))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Self.soft)
                .frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let move = labels.move(row.moveMode, row.moveMinutes) {
                    Text(verbatim: "↓ " + move).font(.system(size: 10, weight: .medium)).foregroundStyle(Self.soft)
                }
                Text(verbatim: (row.isDetail ? "· " : "") + row.title)
                    .font(.system(size: row.isDetail ? 12 : 13, weight: row.isDetail ? .regular : .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, row.isDetail ? 12 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let spend = row.plannedSpendKRW {
                Text(verbatim: labels.money(spend)).font(.system(size: 11, weight: .medium, design: .monospaced))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }
}

/// 여행 이름 줄의 「계획표 보내기」 단추. 그림·파일·글 가운데 골라 공유 시트로 보낸다.
struct TravelPlanSheetShareMenu: View {
    let trip: TravelTrip
    let items: [TravelTripItem]
    let language: MapHomeLanguage
    /// 더보기 메뉴 안의 한 줄로 쓸 때(TUX1206A01). 아니면 둥근 단추.
    var isRow = false

    var body: some View {
        let trip = self.trip
        let items = self.items
        let language = self.language
        Menu {
            ShareLink(
                item: TravelPlanSheetImageFile(name: TravelPlanSheetExport.fileName(trip, ext: "png")) {
                    TravelPlanSheetExport.png(trip: trip, days: TravelPlanSheet.days(trip: trip, items: items), language: language)
                },
                preview: SharePreview(trip.title)
            ) { Label(language.text("표 그림으로 보내기", "Send as picture"), systemImage: "photo") }
            ShareLink(
                item: LedgerTableFile(name: TravelPlanSheetExport.fileName(trip, ext: "csv")) {
                    TravelPlanSheet.csv(days: TravelPlanSheet.days(trip: trip, items: items), labels: TravelPlanSheetExport.labels(language))
                },
                preview: SharePreview(trip.title)
            ) { Label(language.text("표 파일로 보내기(CSV)", "Send as file (CSV)"), systemImage: "tablecells") }
            ShareLink(
                item: TravelPlanSheet.text(
                    trip: trip, days: TravelPlanSheet.days(trip: trip, items: items), labels: TravelPlanSheetExport.labels(language)
                )
            ) { Label(language.text("글로 보내기", "Send as text"), systemImage: "text.alignleft") }
        } label: {
            if isRow {
                Label(language.text("계획표 보내기", "Send plan table"), systemImage: "square.and.arrow.up")
            } else {
                TravelRoundButtonLabel(symbol: "square.and.arrow.up", fill: TravelInk.land)
            }
        }
        .accessibilityLabel(language.text("계획표 보내기", "Send plan table"))
        .accessibilityIdentifier("travelTripPlanSheetShare")
    }
}


@MainActor
@Observable
final class TravelAIHighlight {
    static let shared = TravelAIHighlight()
    private struct Key: Hashable {
        let trip: String
        let item: String
    }
    private var active: [Key: UUID] = [:]

    func contains(trip: String, item: String) -> Bool {
        active[Key(trip: trip, item: item)] != nil
    }

    func show(trip: String, item: String) {
        let key = Key(trip: trip, item: item), token = UUID()
        active[key] = token
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            if self?.active[key] == token { self?.active[key] = nil }
        }
    }
}
