import Foundation

/// 여행 계획을 남에게 보낼 간단한 표로 만든다(TPT1204A01, 대표 지시 2026-12-04).
///
/// 표에는 날짜·시각·제목·이동·예상 금액만 넣는다. 메모·예약 번호·좌표·실제 기록은 넣지 않는다(받는 사람에게 넘어가는 글이다).
public enum TravelPlanSheet {
    public struct Row: Equatable, Sendable {
        /// 그곳 달력의 날(`2026-11-19`)과 시각(`09:00`).
        public var day: String
        public var start: String
        public var end: String
        /// 끝이 시작한 날보다 뒤(밤을 넘기는 숙소·야간 이동).
        public var endsLater: Bool
        public var title: String
        public var kind: String
        /// 다른 일정에 딸린 세부 일정.
        public var isDetail: Bool
        /// 앞 일정에서 오는 이동 수단(저장된 이름 그대로)과 분.
        public var moveMode: String?
        public var moveMinutes: Int?
        public var plannedSpendKRW: Double?
    }

    public struct Day: Equatable, Sendable {
        public var day: String
        /// 여행 첫날이 1. 첫날을 모르면(언젠가 갈 여행) nil.
        public var number: Int?
        public var rows: [Row]
    }

    /// 표에 쓰는 말. 앱이 화면 언어로 채운다.
    public struct Labels: Sendable {
        public var day: @Sendable (Int?, String) -> String
        public var move: @Sendable (String?, Int?) -> String?
        public var money: @Sendable (Double) -> String
        public var header: [String]
        /// 예상 금액 합계 줄의 이름.
        public var total: String

        public init(day: @escaping @Sendable (Int?, String) -> String, move: @escaping @Sendable (String?, Int?) -> String?,
                    money: @escaping @Sendable (Double) -> String, header: [String], total: String) {
            self.day = day
            self.move = move
            self.money = money
            self.header = header
            self.total = total
        }
    }

    /// 그 여행의 일정을 시각 순서로 날마다 묶는다. 제목이 빈 일정은 뺀다.
    public static func days(trip: TravelTrip, items: [TravelTripItem]) -> [Day] {
        var mine: [TravelTripItem] = []
        for item in items where item.tripID == trip.id && !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            mine.append(item)
        }
        mine.sort { $0.start == $1.start ? $0.itemID < $1.itemID : $0.start < $1.start }
        var result: [Day] = []
        for item in mine {
            let startParts = local(item.start, offsetSeconds: item.startOffsetSeconds)
            let endParts = local(item.end, offsetSeconds: item.endOffsetSeconds)
            var title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.kind == "flight", let from = item.originCode, let to = item.destinationCode, !from.isEmpty, !to.isEmpty {
                title += " (\(from)→\(to))"
            }
            let spend = item.plannedSpendKRW.flatMap { $0 > 0 ? $0 : nil }
            let minutes = item.travelMinutes.flatMap { $0 > 0 ? $0 : nil }
            let row = Row(
                day: startParts.day, start: startParts.time, end: endParts.time, endsLater: endParts.day > startParts.day, title: title, kind: item.kind,
                isDetail: item.parentItemID != nil, moveMode: item.travelMode, moveMinutes: minutes, plannedSpendKRW: spend
            )
            if let last = result.indices.last, result[last].day == row.day {
                result[last].rows.append(row)
            } else {
                result.append(Day(day: row.day, number: dayNumber(row.day, first: trip.startDay), rows: [row]))
            }
        }
        return result
    }

    /// 메신저에 그대로 붙일 수 있는 글 표.
    public static func text(trip: TravelTrip, days: [Day], labels: Labels) -> String {
        var lines: [String] = [trip.title]
        if !trip.startDay.isEmpty, !trip.endDay.isEmpty {
            lines.append(trip.startDay == trip.endDay ? trip.startDay : "\(trip.startDay) ~ \(trip.endDay)")
        }
        for day in days {
            lines.append("")
            lines.append("[\(labels.day(day.number, day.day))]")
            for row in day.rows {
                if let move = labels.move(row.moveMode, row.moveMinutes) { lines.append("   ↓ \(move)") }
                var line = (row.isDetail ? "   · " : "") + timeText(row) + "  " + row.title
                if let spend = row.plannedSpendKRW { line += "  " + labels.money(spend) }
                lines.append(line)
            }
        }
        let total = plannedTotal(days)
        if total > 0 {
            lines.append("")
            lines.append("\(labels.total)  \(labels.money(total))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 표에 적힌 예상 금액의 합(원).
    public static func plannedTotal(_ days: [Day]) -> Double {
        var total = 0.0
        for day in days {
            for row in day.rows { total += row.plannedSpendKRW ?? 0 }
        }
        return total
    }

    /// 표 계산 앱에서 열 파일. 엑셀이 한글을 읽게 BOM을 붙인다.
    public static func csv(days: [Day], labels: Labels) -> String {
        var lines = [labels.header.map(cell).joined(separator: ",")]
        for day in days {
            for row in day.rows {
                let cells = [
                    labels.day(day.number, day.day), row.start, row.end, row.title,
                    labels.move(row.moveMode, row.moveMinutes) ?? "",
                    row.plannedSpendKRW.map { String(Int($0.rounded())) } ?? "",
                ]
                lines.append(cells.map(cell).joined(separator: ","))
            }
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    public static func timeText(_ row: Row) -> String {
        if row.start == row.end, !row.endsLater { return row.start }
        return "\(row.start)–\(row.end)" + (row.endsLater ? "+1" : "")
    }

    /// 쉼표·따옴표·줄바꿈이 든 칸은 따옴표로 감싸고, 계산식으로 열릴 글머리(= + - @)는 '로 막는다.
    static func cell(_ value: String) -> String {
        var text = value
        if let first = text.first, "=+-@".contains(first), Double(text) == nil { text = "'" + text }
        guard text.contains(where: { ",\"\n\r".contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func local(_ date: Date, offsetSeconds: Int) -> (day: String, time: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date.addingTimeInterval(TimeInterval(offsetSeconds)))
        return (
            String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 1, parts.day ?? 1),
            String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        )
    }

    /// `first`가 1일차. 형식이 다르거나 첫날보다 앞이면 nil.
    static func dayNumber(_ day: String, first: String) -> Int? {
        guard let from = date(first), let to = date(day) else { return nil }
        let number = Int((to.timeIntervalSince(from) / 86_400).rounded()) + 1
        return number >= 1 ? number : nil
    }

    private static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
