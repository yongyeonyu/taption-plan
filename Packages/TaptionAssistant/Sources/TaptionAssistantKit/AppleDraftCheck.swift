import Foundation

/// Apple 모델(기기·PCC)이 뽑은 지출·일정 초안을 원문과 맞춰 본다(PCC1118A01, 대표 결정 2026-11-29 「기기 모델로 지금 연결」).
/// 모델이 지어낸 값은 받지 않는다: 금액은 원문에 그 숫자가 있어야, 가게 이름은 원문에 그 글자가 있어야,
/// 날짜·시각은 원문에 그 날·시 숫자(또는 「내일」 같은 말)가 있어야 쓴다. 맞지 않으면 nil이고, 앱은 예전 길(중계 큐)로 간다.
public enum AppleDraftCheck {
    public struct Payment: Equatable, Sendable {
        public var amount: Double
        public var merchant: String?
        public var isCancel: Bool
    }

    public struct Schedule: Equatable, Sendable {
        public var title: String
        public var start: Date
        public var durationMinutes: Int
    }

    public static let maximumMerchant = 40
    public static let maximumTitle = 40
    public static let durationRange = 5...720
    public static let defaultDuration = 60

    /// 결제 초안. 금액이 0 이하이거나 원문에 없으면 nil.
    public static func payment(isPayment: Bool, amount: Int, merchant: String, isCancel: Bool, text: String) -> Payment? {
        // 원화만 받는다. 외화(「USD 12.50」)는 정수 금액이 틀어지기 쉬워 예전 길로 보낸다.
        guard isPayment, amount > 0, amount < 100_000_000, isWon(text), appears(amount, in: text) else { return nil }
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let usable = !name.isEmpty && name.count <= maximumMerchant && squeezed(text).contains(squeezed(name))
        return Payment(amount: Double(amount), merchant: usable ? name : nil, isCancel: isCancel)
    }

    /// 일정 초안. `date`는 `yyyy-MM-dd`, `time`은 `HH:mm`. 지난 하루보다 오래되었거나 400일 넘게 뒤면 nil.
    public static func schedule(
        isSchedule: Bool, title: String, date: String, time: String, minutes: Int,
        text: String, now: Date, calendar: Calendar
    ) -> Schedule? {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSchedule, !name.isEmpty, name.count <= maximumTitle,
              let day = day(date, calendar: calendar), let (hour, minute) = clock(time),
              let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
              start >= now.addingTimeInterval(-86_400),
              start <= now.addingTimeInterval(400 * 86_400) else { return nil }
        let dayNumber = calendar.component(.day, from: day)
        guard mentionsDay(dayNumber, day: day, in: text, now: now, calendar: calendar), mentionsHour(hour, in: text) else { return nil }
        let duration = durationRange.contains(minutes) ? minutes : defaultDuration
        return Schedule(title: name, start: start, durationMinutes: duration)
    }

    // MARK: 원문 맞춰 보기

    static func isWon(_ text: String) -> Bool {
        let upper = text.uppercased()
        let foreign = ["USD", "US$", "EUR", "JPY", "CNY", "달러", "유로", "엔화", "위안", "$", "€", "¥"]
        return (text.contains("원") || upper.contains("KRW") || text.contains("₩")) && !foreign.contains(where: upper.contains)
    }

    /// 「12,500」「12500」「1만 2,500」처럼 적힌 금액이 원문에 있는지.
    static func appears(_ amount: Int, in text: String) -> Bool {
        let digits = numbers(in: text)
        if digits.contains(amount) { return true }
        // 「1만2500원」·「3만원」
        let man = amount / 10_000, rest = amount % 10_000
        guard man > 0 else { return false }
        let compact = squeezed(text).replacingOccurrences(of: ",", with: "")
        return compact.contains("\(man)만\(rest == 0 ? "" : String(rest))")
    }

    /// 원문의 숫자들(쉼표 묶음 포함).
    static func numbers(in text: String) -> [Int] {
        guard let regex = try? NSRegularExpression(pattern: #"\d{1,3}(?:,\d{3})+|\d+"#) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).flatMap { Int(text[$0].replacingOccurrences(of: ",", with: "")) }
        }
    }

    static let relativeDayWords = ["오늘", "내일", "모레", "글피", "이번 주", "다음 주", "다음주", "이번주", "today", "tomorrow", "tonight", "next "]
    static let weekdayWords = ["월요일", "화요일", "수요일", "목요일", "금요일", "토요일", "일요일", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    static func mentionsDay(_ dayNumber: Int, day: Date, in text: String, now: Date, calendar: Calendar) -> Bool {
        let lower = text.lowercased()
        if numbers(in: text).contains(dayNumber) { return true }
        // 날짜 숫자가 없으면 「내일」·「다음 주 화요일」처럼 말로 적힌 때만, 그리고 2주 안일 때만.
        guard day <= now.addingTimeInterval(15 * 86_400) else { return false }
        return relativeDayWords.contains(where: lower.contains) || weekdayWords.contains(where: lower.contains)
    }

    static func mentionsHour(_ hour: Int, in text: String) -> Bool {
        let values = Set(numbers(in: text))
        if values.contains(hour) || values.contains(hour % 12) || (hour % 12 == 0 && values.contains(12)) { return true }
        // 「1430」·「14:30」처럼 붙여 쓴 시각.
        return values.contains { $0 >= 100 && $0 / 100 == hour && $0 % 100 < 60 }
    }

    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        var components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        components.calendar = calendar
        guard let date = calendar.date(from: components), calendar.component(.day, from: date) == parts[2] else { return nil }
        return calendar.startOfDay(for: date)
    }

    static func clock(_ text: String) -> (Int, Int)? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }

    private static func squeezed(_ text: String) -> String {
        text.replacingOccurrences(of: " ", with: "").lowercased()
    }
}
