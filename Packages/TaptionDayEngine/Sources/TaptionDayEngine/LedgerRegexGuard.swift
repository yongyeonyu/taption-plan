import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 결제 문자 규칙 정규식의 위험 검사와 시간 상한(S4). 서버 `server/trip-relay/src/rules.js`의 `patternRisk`와 같은 검사이고,
/// 둘은 `server/trip-relay/test/fixtures/regex-guard.json` 견본으로 맞춘다. 바꾸면 둘 다 바꾼다.
/// 서버를 거치지 않고 들어오는 규칙(기기에 남은 예전 규칙·백업 복원·공통 규칙 묶음)도 앱이 다시 본다.
public enum LedgerRegexGuard: Sendable {
    public static let maxChars = 300
    public static let maxGroups = 12
    /// 넓은 글자(`.`·`\S`·`[^...]` 등)에 끝없는 반복이 붙은 것의 수. 나란한 반복은 다항 시간이다.
    public static let maxWide = 4
    public static let maxCount = 1_000
    /// `{n,m}`의 m이 이보다 크면 끝없는 반복으로 센다.
    public static let boundedLimit = 50
    /// 규칙 하나를 글 하나에 맞춰 보는 시간 상한. 넘으면 맞지 않은 것으로 본다.
    public static let matchBudget: TimeInterval = 0.1

    /// 위험하면 그 까닭(`length`·`groups`·`backref`·`syntax`·`count`·`nested`·`wide`), 아니면 nil.
    public static func risk(_ pattern: String) -> String? {
        let v = Array(pattern.utf16)
        guard (1...maxChars).contains(v.count) else { return "length" }
        if count(#"\((?!\?[:=!])"#, in: pattern) > maxGroups { return "groups" }
        if [#"\(\?<[=!]"#, #"\\[1-9]"#, #"\\k[<{']"#].contains(where: { count($0, in: pattern) > 0 }) { return "backref" }
        // ICU만 아는 꼴: `\Q...\E` 따옴, `(?#...)` 주석, `(?x)` 띄어 쓰기는 아래 훑기와 다르게 읽히므로 받지 않는다.
        if [#"\\Q"#, #"\(\?#"#, #"\(\?[a-zA-Z-]*x"#].contains(where: { count($0, in: pattern) > 0 }) { return "syntax" }
        return scan(v)
    }

    public static func isSafe(_ pattern: String) -> Bool { risk(pattern) == nil }

    /// 첫 맞춤. `matchBudget`을 넘기면 멈추고 nil이다(ICU가 긴 맞춤 도중 부르는 진행 알림에서 멈춘다).
    public static func firstMatch(_ regex: NSRegularExpression, in text: String, budget: TimeInterval = matchBudget) -> NSTextCheckingResult? {
        let deadline = Date().addingTimeInterval(budget)
        var found: NSTextCheckingResult?
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { result, _, stop in
            if let result {
                found = result
                stop.pointee = true
            } else if Date() > deadline {
                stop.pointee = true
            }
        }
        return found
    }

    private static func count(_ expression: String, in text: String) -> Int {
        (try? NSRegularExpression(pattern: expression))?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
    }

    private enum Atom { case plain, wide, group, quantifier }
    private final class Group { var risky = false }

    private static func ascii(_ c: Character) -> UInt16 { c.utf16.first ?? 0 }
    private static let backslash = ascii("\\"), open = ascii("("), close = ascii(")"), bracketOpen = ascii("["), bracketClose = ascii("]")
    private static let caret = ascii("^"), dot = ascii("."), plus = ascii("+"), star = ascii("*"), question = ascii("?"), bar = ascii("|")
    private static let braceOpen = ascii("{"), braceClose = ascii("}"), comma = ascii(",")
    private static let wideEscapes = Set("SDWwXpPR".utf16), bracedEscapes = Set("pPxN".utf16)

    private static func isDigit(_ c: UInt16) -> Bool { (48...57).contains(c) }

    /// 서버 `patternRisk`의 훑기와 한 줄씩 같다.
    private static func scan(_ v: [UInt16]) -> String? {
        var stack: [Group] = []
        var closed: Group?
        var atom: Atom? = nil
        var wide = 0
        var i = 0
        while i < v.count {
            defer { i += 1 }
            let c = v[i]
            let justClosed = closed, before = atom
            closed = nil
            atom = .plain
            if c == backslash {
                i += 1
                guard i < v.count else { return "syntax" }
                let e = v[i]
                if bracedEscapes.contains(e), i + 1 < v.count, v[i + 1] == braceOpen {
                    guard let end = v[(i + 1)...].firstIndex(of: braceClose) else { return "syntax" }
                    i = end
                }
                if wideEscapes.contains(e) { atom = .wide }
                continue
            }
            if c == bracketOpen {
                let negated = i + 1 < v.count && v[i + 1] == caret
                var ended = false
                i += 1
                while i < v.count {
                    if v[i] == backslash { i += 2; continue }
                    if v[i] == bracketOpen { return "syntax" }
                    if v[i] == bracketClose { ended = true; break }
                    i += 1
                }
                guard ended else { return "syntax" }
                atom = negated ? .wide : .plain
                continue
            }
            if c == dot { atom = .wide; continue }
            if c == open { stack.append(Group()); atom = nil; continue }
            if c == close {
                closed = stack.popLast() ?? Group()
                atom = .group
                continue
            }
            var repeats = false, unbounded = false, optional = false
            if c == plus || c == star { repeats = true; unbounded = true }
            else if c == question { optional = true }
            else if c == braceOpen, let brace = braces(v, from: i) {
                if brace.low > maxCount || (brace.high ?? 0) > maxCount { return "count" }
                if let high = brace.high, high <= 1 { optional = high == 1 && brace.low == 0 }
                else { repeats = true; unbounded = brace.high.map { $0 > boundedLimit } ?? true }
                i = brace.end
                if !repeats && !optional { atom = before; continue }
            }
            if repeats || optional {
                if before == nil || before == .quantifier { atom = before; continue }
                atom = .quantifier
            } else if c == bar { atom = nil }
            if repeats, justClosed?.risky == true { return "nested" }
            if unbounded, before == .wide {
                wide += 1
                if wide > maxWide { return "wide" }
            }
            if repeats || optional || c == bar { stack.forEach { $0.risky = true } }
            // 닫힌 묶음이 위험했다면 그 바깥 묶음도 위험하다.
            if justClosed?.risky == true { stack.forEach { $0.risky = true } }
            if repeats, justClosed != nil { stack.forEach { $0.risky = true } }
        }
        return nil
    }

    /// `{n}`·`{n,}`·`{n,m}`·`{,m}`. 숫자가 하나도 없거나 닫히지 않으면 글자 `{`다.
    private static func braces(_ v: [UInt16], from start: Int) -> (low: Int, high: Int?, end: Int)? {
        var i = start + 1
        func number() -> String {
            var digits = ""
            while i < v.count, isDigit(v[i]) { digits.append(Character(UnicodeScalar(UInt8(v[i])))); i += 1 }
            return digits
        }
        let low = number()
        var hasComma = false
        if i < v.count, v[i] == comma { hasComma = true; i += 1 }
        let high = number()
        guard i < v.count, v[i] == braceClose, !(low.isEmpty && high.isEmpty) else { return nil }
        let lowValue = Int(low.prefix(7)) ?? 0
        let highValue: Int? = hasComma ? (high.isEmpty ? nil : Int(high.prefix(7)) ?? 0) : lowValue
        return (lowValue, highValue, i)
    }
}
