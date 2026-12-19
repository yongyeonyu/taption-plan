import Foundation
import TaptionLedgerCore

/// AI 요청 종류 → 처리 자리(QTA1124A01 5-1). 모델을 부르지 않고 판단만 한다.
/// 기기에서 실패해도 서버로 올리지 않는다(5-2): 이 표는 요청 **종류**로만 정해지고, 실패 여부를 입력으로 받지 않는다.
public enum AssistantRequestRoute {
    public enum Decision: String, Equatable, Sendable { case onDevice = "on_device", server }

    public enum Reason: String, CaseIterable, Equatable, Sendable {
        case expense, bubble, plan, classify
        case shortSummary = "short_summary"
        case parse, normalize, freeform, travel
        case longContext = "long_context"
        case crossApp = "cross_app"
        case other

        public var decision: Decision {
            switch self {
            case .expense, .bubble, .plan, .classify, .shortSummary, .parse, .normalize: .onDevice
            case .freeform, .travel, .longContext, .crossApp, .other: .server
            }
        }
    }

    /// 오늘·어제의 이동 거리·이동 시간·걸은 시간을 묻는 말. 숫자는 기기 기록으로만 답한다(서버에 넘기는 요약에는 거리가 없다).
    /// 지출·알림·일정 말과, 오늘과 어제를 함께 견주는 말은 아니다.
    public static func asksDayMovement(_ text: String) -> Bool {
        let lower = text.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { lower.contains($0) } }
        func matches(_ pattern: String) -> Bool { lower.range(of: pattern, options: .regularExpression) != nil }
        let today = has(["오늘", "today"]), yesterday = has(["어제", "yesterday"])
        guard today != yesterday else { return false }
        // 「3시에 …」「15:00」은 알림·일정이다(「몇 시간」은 아니다).
        guard !has(["지출", "결제", "썼어", "샀어", "일정", "약속", "리마인", "remind", "schedule", "spent"]),
              !matches(#"\d[\d,.]*\s*(천|만)?\s*(원|₩|krw)"#), !matches(#"\d{1,2}\s*(시(?!간)|:\d{2})"#) else { return false }
        if has(["이동 거리", "이동거리", "이동 시간", "이동시간", "걸은 시간", "걸은시간", "걸은 거리", "걸은거리",
                "시간 걸었", "얼마나 걸었", "얼마나 이동",
                "how far did i", "how far have i", "how far i ", "how far i've","how long did i walk"]) { return true }
        // 「몇 키로」는 몸무게에도 쓰므로 움직였다는 말이 함께 있어야 한다.
        if has(["몇 키로", "몇 킬로", "몇 km", "몇km"]) { return has(["이동", "걸었", "걸은", "걷", "달렸", "달린", "뛰었", "뛴"]) }
        return has(["distance"]) && has(["did i", "my ", "walk", "travel", "moved"])
    }

    /// 말 한 줄의 종류를 낱말로 어림한다. 모르면 `freeform`(자유 대화)이다.
    public static func reason(for text: String) -> Reason {
        let lower = text.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { lower.contains($0) } }
        // 여러 날·여러 기록을 가로지르는 요약이 짧은 요약보다 먼저다.
        if has(["여행", "코스", "일정 짜", "계획 짜", "trip", "itinerary"]) { return .travel }
        if has(["지난주", "지난달", "이번 달", "올해", "몇 번", "전부", "모두 합", "last week", "last month", "this month"]) { return .crossApp }
        if has(["요약", "정리해", "summary", "summarize"]) {
            return has(["며칠", "일주일", "여러", "week", "days"]) ? .longContext : .shortSummary
        }
        if asksDayMovement(text) { return .shortSummary }
        if has(["말풍선", "bubble"]) { return .bubble }
        if LedgerSpokenExpense.parse(text) != .unrecognized { return .expense }
        if lower.range(of: #"\d[\d,.]*\s*(천|만)?\s*(원|₩|krw)"#, options: .regularExpression) != nil || has(["지출", "결제", "샀어", "썼어", "수입", "expense", "spent"]) {
            return .expense
        }
        if has(["일정", "약속", "할 일", "할일", "알려 줘", "알려줘", "리마인", "schedule", "remind"]) { return .plan }
        // 「내일 3시 치과」처럼 날짜 낱말 + 시각이면 일정이다.
        let dayWord = has(["오늘", "내일", "모레", "다음 주", "다음주", "월요일", "화요일", "수요일", "목요일", "금요일", "토요일", "일요일", "tomorrow"])
        if dayWord, lower.range(of: #"\d{1,2}\s*(시|:\d{2})"#, options: .regularExpression) != nil { return .plan }
        if has(["걸어서", "버스", "지하철", "운전", "택시", "이동수단", "분류"]) { return .classify }
        return .freeform
    }

    /// `/ai/command` 본문의 `route` 칸(5-3). 서버로 가는 요청에만 싣는다. 내용 없이 사유 코드만.
    public static func serverField(for text: String) -> [String: String] {
        ["decided": Decision.server.rawValue, "reason": reason(for: text).rawValue]
    }
}
