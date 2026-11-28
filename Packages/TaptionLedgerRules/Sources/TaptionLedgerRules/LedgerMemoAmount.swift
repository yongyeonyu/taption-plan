import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionDayEngine
import TaptionRules
import TaptionAssistantProtocol
import TaptionWatchSync

/// 메모와 가계부를 한 입력으로(LED1111A03, 대표 결정: 화면만 합치기·금액은 자동으로 지출).
/// 메모 글에서 금액을 알아보면 그 메모에 이어진 가계부 기록을 만들거나 고친다. 저장은 가계부 기록 그대로다.
public enum LedgerMemoAmount: Sendable {
    public struct Found: Equatable, Sendable {
        public var amount: Double
        public var currency: String
        public var kind: LedgerEntry.Kind
        public var title: String

        public init(
            amount: Double,
            currency: String,
            kind: LedgerEntry.Kind,
            title: String
        ) {
            self.amount = amount
            self.currency = currency
            self.kind = kind
            self.title = title
        }
    }

    private static let currencyCodes = ["USD", "JPY", "EUR", "CNY", "TWD", "HKD", "THB", "VND", "SGD", "PHP", "IDR", "GBP", "AUD", "CAD"]
    /// 숫자 뒤에 붙으면 금액이 아니다(시각·차례·층·사람 수·거리 등).
    /// 이 낱말이 있으면 통화 표시 없는 숫자를 금액으로 보지 않는다.
    private static let notMoneyWords = ["비번", "비밀번호", "번호", "코드", "계좌", "주문", "인증", "우편", "사번", "학번", "버스", "호선", "출구", "좌석", "게이트"]
    /// 늘 숫자가 금액이 아닌 낱말(비번·코드·계좌 등). 「주문」·「버스」는 둥근 값이면 금액으로 본다(「커피 주문 4500」·「버스비 1500」).
    private static let codeWords = ["비번", "비밀번호", "번호", "코드", "계좌", "인증", "우편", "사번", "학번", "호선", "출구", "좌석", "게이트"]
    private static let notMoneyUnits = ["시", "분", "초", "번", "층", "호", "명", "개", "살", "세", "km", "m", "kg", "g", "%", "일", "월", "년", "차", "회", "점", "등", "위", "cm", "mm", "ml", "l", "보", "걸음", "kcal", "칼로리", "장", "권", "곡", "편", "p"]

    /// 「수입」 뒤에 한글이 바로 붙으면 수입이 아니다(「수입맥주」「수입과자」). 「수입 30만원」「이번 달 수입」은 수입이다(RVW1124A02).
    public static func hasIncomeWord(_ line: String) -> Bool {
        var search = line.startIndex..<line.endIndex
        while let found = line.range(of: "수입", range: search) {
            let next = found.upperBound < line.endIndex ? line[found.upperBound] : nil
            let isHangul = next.map { $0.unicodeScalars.allSatisfy { (0xAC00...0xD7A3).contains($0.value) } } ?? false
            if !isHangul { return true }
            search = found.upperBound..<line.endIndex
        }
        return false
    }

    public static func find(_ text: String) -> Found? {
        let line = text.split(separator: "\n").first.map(String.init) ?? text
        guard line.count <= 200 else { return nil }
        let income = line.hasPrefix("+") || ["월급", "급여", "용돈 받"].contains(where: line.contains) || hasIncomeWord(line)
        // 1) 통화 표시가 붙은 금액
        if let match = line.firstMatch(of: /([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\s*원/), let value = LedgerMessageParser.number(String(match.1)), value > 0 {
            return found(value, "KRW", income, line, String(match.0))
        }
        if let match = line.firstMatch(of: /₩\s*([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)/), let value = LedgerMessageParser.number(String(match.1)), value > 0 {
            return found(value, "KRW", income, line, String(match.0))
        }
        if let match = line.firstMatch(of: /\$\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)/), let value = LedgerMessageParser.number(String(match.1)), value > 0 {
            return found(value, "USD", income, line, String(match.0))
        }
        // 「1200엔」·「12달러」·「9유로」·「¥1200」·「€9」(PLN1111A01 제안 7-3). 낱말 속 글자(「엔진」)는 단위가 아니다.
        if let match = line.firstMatch(of: /([0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*(엔|달러|유로)/), let value = LedgerMessageParser.number(String(match.1)), value > 0,
           Self.endsUnit(line[match.range.upperBound...]) {
            return found(value, ["엔": "JPY", "달러": "USD", "유로": "EUR"][String(match.2)] ?? "KRW", income, line, String(match.0))
        }
        if let match = line.firstMatch(of: /([¥€])\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)/), let value = LedgerMessageParser.number(String(match.2)), value > 0 {
            return found(value, match.1 == "¥" ? "JPY" : "EUR", income, line, String(match.0))
        }
        // 글자 단위 정규식 하나로 「USD 12」·「1200 JPY」를 찾는다(글자를 칠 때마다 정규식을 새로 만들지 않게).
        for match in line.matches(of: /([A-Z]{3})\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)|([0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*([A-Z]{3})/) {
            guard let code = (match.1 ?? match.4).map(String.init), currencyCodes.contains(code),
                  let digits = (match.2 ?? match.3).map(String.init), let value = LedgerMessageParser.number(digits), value > 0 else { continue }
            return found(value, code, income, line, String(match.0))
        }
        // 2) 통화 표시 없는 숫자: 1,000 이상이고 날짜·시각·전화번호·단위가 아닌 낱말 하나
        // 전화번호가 든 글에서는 통화 표시 없는 숫자를 금액으로 보지 않는다.
        if line.contains(/01[016789][ \-]?[0-9]{3,4}[ \-]?[0-9]{4}/) { return nil }
        let joiners: Set<Character> = [":", "/", ".", "-"]
        for match in line.matches(of: /[0-9]{1,3}(?:,[0-9]{3})+|[0-9]{3,}/) {
            // 앞뒤가 숫자·:·/·.·-로 이어지면 시각·날짜·전화번호다.
            let before = match.range.lowerBound > line.startIndex ? line[line.index(before: match.range.lowerBound)] : " "
            let next = match.range.upperBound < line.endIndex ? line[match.range.upperBound] : " "
            guard !joiners.contains(before), !joiners.contains(next), !before.isNumber, match.output.count <= 13 else { continue }
            // 단위는 숫자에 붙어 있을 때만 본다(「4500 시원한 커피」·「4500 latte」는 금액). 영문 단위는 낱말이 끝나야 단위다.
            let after = line[match.range.upperBound...].lowercased()
            let isUnit = notMoneyUnits.contains { unit in
                guard after.hasPrefix(unit) else { return false }
                guard unit.first?.isASCII == true, let next = after.dropFirst(unit.count).first else { return true }
                return !next.isLetter
            }
            guard !isUnit else { continue }
            // 번호·비번·코드·계좌 같은 낱말이 숫자 바로 앞(여덟 글자 안)에 있으면 금액이 아니다(「현관 비번 482915」).
            // 낱말이 멀리 있으면 금액이다(「커피 주문 4500」은 주문 뒤에 바로 숫자가 와도 원 단위 값이라 아래에서 다시 본다).
            let lead = String(line[..<match.range.lowerBound].suffix(8)).lowercased()
            if notMoneyWords.contains(where: lead.contains), !match.output.contains(","),
               !(match.output.count <= 6 && (LedgerMessageParser.number(String(match.output)) ?? 1).truncatingRemainder(dividingBy: 100) == 0 && !Self.codeWords.contains(where: lead.contains)) { continue }
            guard let value = LedgerMessageParser.number(String(match.output)), value >= 1_000, value <= 1e10 else { continue }
            // 쉼표 없는 숫자는 원 단위 값처럼 10으로 나눠떨어지고 일곱 자리 이하일 때만 금액이다(편의점 4950은 금액, 7016·482915·연도 2026은 아님).
            if !match.output.contains(",") {
                guard value.truncatingRemainder(dividingBy: 10) == 0, value < 10_000_000, !(1_900...2_100).contains(value) else { continue }
            }
            return found(value, "KRW", income, line, String(match.0))
        }
        return nil
    }

    /// 단위 뒤가 비었거나 한글이 아니거나 조사면 단위가 맞다(「1200엔에」·「12달러짜리」). 「엔진」·「엔드」는 낱말이다.
    private static func endsUnit(_ rest: Substring) -> Bool {
        guard let next = rest.first, ("가"..."힣").contains(next) else { return true }
        return ["을", "를", "에", "이", "은", "는", "도", "만", "짜리", "어치", "으로", "입니다"].contains { rest.hasPrefix($0) }
    }

    private static func found(_ amount: Double, _ currency: String, _ income: Bool, _ line: String, _ token: String) -> Found? {
        var title = line.replacingOccurrences(of: token, with: " ")
        if title.hasPrefix("+") { title.removeFirst() }
        title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard !title.isEmpty else { return nil }
        return Found(amount: amount, currency: currency, kind: income ? .income : .expense, title: String(title.prefix(60)))
    }
}

/// 메모마다 「메모로만」을 고른 것. 기기에만 둔다.
public enum LedgerMemoOptOut: Sendable {
    public static let key = "ledgerMemoOptOut"

    public static func contains(_ id: UUID, defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: key) ?? []).contains(id.uuidString)
    }

    /// 편집 중에 누른 칩의 값. 저장할 때만 반영하고, 취소하면 버린다(리뷰: 취소해도 남던 것).
    @MainActor public static var pending: [UUID: Bool] = [:]

    @MainActor public static func commitPending(_ id: UUID, defaults: UserDefaults = .standard) {
        guard let value = pending.removeValue(forKey: id) else { return }
        set(id, optedOut: value, defaults: defaults)
    }

    public static func set(_ id: UUID, optedOut: Bool, defaults: UserDefaults = .standard) {
        var ids = Set(defaults.stringArray(forKey: key) ?? [])
        if optedOut { ids.insert(id.uuidString) } else { ids.remove(id.uuidString) }
        defaults.set(Array(ids).sorted(), forKey: key)
    }
}
