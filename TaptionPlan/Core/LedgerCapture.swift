import Foundation
import Vision

/// 영수증 사진의 글자를 기기에서 읽어 합계를 찾는다(Vision). 사진·글은 남기지 않는다.
enum LedgerReceiptReader {
    static let totalWords = LedgerMessageParser.receiptTotalWords

    static func isTotalLine(_ line: String) -> Bool {
        let upper = line.uppercased()
        return totalWords.contains(where: line.contains) && !upper.contains("SUBTOTAL") && !upper.contains("SUB TOTAL") && !line.contains("소계")
    }

    /// 글자 속 통화 표시. 없으면 원.
    static func currency(_ lines: [String]) -> String {
        let text = lines.joined(separator: " ")
        if text.contains("¥") || text.contains("円") || text.contains("合計") { return "JPY" }
        if text.contains("€") { return "EUR" }
        if text.contains("$") || text.contains("USD") { return "USD" }
        if text.contains("合计") || text.contains("元") { return "CNY" }
        return "KRW"
    }

    static func recognize(_ image: CGImage) async -> [String] {
        // perform은 동기라 끝나면 결과가 request에 있다. 완료 처리기 없이 읽어 이어 받기를 한 번만 한다.
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US", "ja-JP", "zh-Hans"]
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return [] }
        return request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
    }

    /// 합계 줄의 금액(그 줄에 없으면 다음 줄). 합계 줄이 없으면 가장 큰 금액. 가게 이름은 첫 글자 줄.
    static func draft(_ lines: [String]) -> LedgerMessageParser.Draft? {
        var total: Double?
        for (index, line) in lines.enumerated() where isTotalLine(line) {
            let candidates = [line] + (lines.indices.contains(index + 1) ? [lines[index + 1]] : [])
            if let value = candidates.lazy.compactMap(largestNumber).first { total = value; break }
        }
        // 합계 줄이 없으면 「원」이 붙은 금액 가운데 가장 큰 것만. 승인 번호·사업자 번호·날짜를 금액으로 잡지 않는다.
        let fallback = lines.compactMap { line in line.firstMatch(of: /([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\s*원/).flatMap { LedgerMessageParser.number(String($0.1)) } }.max()
        guard let amount = total ?? fallback, amount > 0 else { return nil }
        let merchant = lines.first { line in
            let heading = line.filter { $0.isLetter }.lowercased()
            guard !["영수증", "매출전표", "현금영수증", "거래명세서", "신용카드매출전표", "receipt"].contains(heading) else { return false }
            return line.count >= 2 && line.count <= 30 && line.contains(where: \.isLetter) && !line.contains(where: \.isNumber)
        }
        return .init(amount: amount, currency: currency(lines), merchant: merchant, card: nil, occurredAt: nil, isCancel: false)
    }

    static func largestNumber(_ line: String) -> Double? {
        // 소수 둘째 자리 금액(45.99)도 읽는다. 아홉 자리 넘는 번호는 금액이 아니다.
        line.matches(of: /[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]{2})?|[0-9]{1,8}\.[0-9]{2}|[0-9]{3,8}/)
            .compactMap { LedgerMessageParser.number(String($0.output)) }.max()
    }
}

/// 결제 화면 캡처(카드 앱 이용 내역·결제 문자 캡처)의 글자를 읽는다(OCR1112A01, 제안 8-10).
/// 합계 줄이 있으면 영수증, 날짜·시각이 붙은 금액 줄이 둘 이상이면 내역 목록, 아니면 결제 문자 규칙, 끝으로 영수증 규칙.
enum LedgerScreenshotReader {
    typealias Draft = LedgerMessageParser.Draft
    /// 결제 한 건이 아닌 금액 줄.
    static let skipWords = ["누적", "잔액", "합계", "총액", "총 ", "포인트", "적립", "한도", "청구", "예정", "할인", "이용금액"]
    private static let statusWords = ["승인", "일시불", "할부", "체크", "취소", "결제완료", "결제", "이용내역", "사용"]

    static func drafts(_ lines: [String], now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> [Draft] {
        if lines.contains(where: LedgerReceiptReader.isTotalLine), let receipt = LedgerReceiptReader.draft(lines) { return [receipt] }
        let rows = rows(lines, now: now, calendar: calendar)
        if rows.count >= 2 { return rows }
        if let message = LedgerMessageParser.parse(lines.joined(separator: "\n"), now: now, calendar: calendar) { return [message] }
        return rows.isEmpty ? (LedgerReceiptReader.draft(lines).map { [$0] } ?? []) : rows
    }

    /// 내역 목록의 줄들. 날짜 머리줄(「11월 10일」·「11.10」)이나 곁의 시각이 있는 원화 금액만 결제로 본다(영수증 품목 줄과 가른다).
    static func rows(_ lines: [String], now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> [Draft] {
        var day: (month: Int, day: Int)?
        var result: [Draft] = []
        for (index, line) in lines.enumerated() {
            if let found = dayHeader(line) { day = found }
            guard !skipWords.contains(where: line.contains), let amount = LedgerMessageParser.wonAmounts(line).first else { continue }
            let near = [index - 1, index, index + 1].filter(lines.indices.contains).map { lines[$0] }
            let time = near.lazy.compactMap(clock).first
            guard day != nil || time != nil else { continue }
            let above = [index - 1, index - 2].filter(lines.indices.contains).map { lines[$0] }
                .filter { LedgerMessageParser.wonAmounts($0).isEmpty }
            result.append(Draft(
                amount: amount.value, currency: "KRW", merchant: ([line] + above).lazy.compactMap(name).first, card: nil,
                occurredAt: date(day: day, time: time, now: now, calendar: calendar), hasKnownClock: time != nil, isCancel: (near + above).contains(where: LedgerMessageParser.isCancellation)
            ))
        }
        return result
    }

    static func dayHeader(_ line: String) -> (month: Int, day: Int)? {
        let pair: (Substring, Substring)?
        if let match = line.firstMatch(of: /(\d{1,2})월\s*(\d{1,2})일/) { pair = (match.1, match.2) }
        else if let match = line.firstMatch(of: /(?:^|[^\d,.:])(\d{1,2})[\/.](\d{1,2})(?:$|[^\d,:])/) { pair = (match.1, match.2) }
        else { pair = nil }
        guard let pair, let month = Int(pair.0), let day = Int(pair.1), (1...12).contains(month), (1...31).contains(day) else { return nil }
        return (month, day)
    }

    static func clock(_ line: String) -> (hour: Int, minute: Int)? {
        guard let match = line.firstMatch(of: /(?:^|\D)(\d{1,2}):(\d{2})(?:$|\D)/), let hour = Int(match.1), let minute = Int(match.2),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return (hour, minute)
    }

    /// 줄에서 금액·날짜·시각·상태 낱말을 뺀 가게 이름.
    static func name(_ line: String) -> String? {
        var text = LedgerMessageParser.strippingWon(line)
        text = text.replacing(/\d{1,2}월\s*\d{1,2}일|\d{1,2}[\/.]\d{1,2}|\d{1,2}:\d{2}/, with: " ")
        for word in statusWords { text = text.replacingOccurrences(of: word, with: " ") }
        text = text.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(.symbols))
        guard text.count >= 2, text.count <= 30, text.contains(where: \.isLetter), !LedgerMessageParser.startsWithCardName(text) else { return nil }
        return text
    }

    /// 날짜가 없으면 오늘, 시각이 없으면 낮 12시. 내일보다 뒤가 되면 작년으로 본다.
    static func date(day: (month: Int, day: Int)?, time: (hour: Int, minute: Int)?, now: Date, calendar: Calendar) -> Date? {
        var parts = calendar.dateComponents([.year, .month, .day], from: now)
        if let day { parts.month = day.month; parts.day = day.day }
        parts.hour = time?.hour ?? 12
        parts.minute = time?.minute ?? 0
        return LedgerMessageParser.paymentDate(parts, inferYear: true, now: now, calendar: calendar)
    }
}

/// 캡처에서 읽은 여러 건. 이미 가계부에 있는 것으로 보이는 줄(같은 금액·통화·종류가 10분 안, 시각을 못 읽었으면 같은 날)은 꺼 둔다.
struct LedgerCaptureBatch: Identifiable {
    let id = UUID()
    var entries: [LedgerEntry]
    var selected: Set<LedgerEntry.ID>

    init(entries: [LedgerEntry], unknownClockIDs: Set<LedgerEntry.ID>, existing: [LedgerEntry], calendar: Calendar = .autoupdatingCurrent) {
        self.entries = entries
        selected = Set(entries.filter {
            !Self.exists($0, hasKnownClock: !unknownClockIDs.contains($0.id), in: existing, calendar: calendar)
        }.map(\.id))
    }

    static func exists(_ entry: LedgerEntry, hasKnownClock: Bool, in existing: [LedgerEntry], calendar: Calendar = .autoupdatingCurrent) -> Bool {
        return existing.contains { other in
            guard other.amount == entry.amount, other.currency == entry.currency, other.kind == entry.kind else { return false }
            return hasKnownClock ? abs(other.occurredAt.timeIntervalSince(entry.occurredAt)) <= 600
                : calendar.isDate(other.occurredAt, inSameDayAs: entry.occurredAt)
        }
    }
}
