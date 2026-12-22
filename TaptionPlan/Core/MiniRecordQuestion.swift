import Foundation
import TaptionAssistantKit

/// 짧고 명확한 한국어 기록 질문을 기기 기록 조회 조건으로 바꾼다.
/// 질문으로 확정할 수 없는 말은 nil로 남겨 기존 명령(특히 쓰기·여행 계획)으로 흘려보낸다.
enum MiniRecordQuestion {
    static func parse(_ text: String, now: Date, calendar: Calendar) -> AssistantRecordQuery? {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        let value = source.lowercased()
        let lookupWords = ["보여", "찾아", "찾아줘", "알려", "뭐였", "언제", "얼마", "몇", "있어", "기록", "목록", "조회"]
        let writeWords = ["추가", "등록", "저장", "남겨", "만들", "짜 줘", "짜줘", "계획해"]
        guard !writeWords.contains(where: value.contains) else { return nil }

        let date = { (offset: Int) -> String in
            let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            let f = DateFormatter(); f.calendar = calendar; f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: day)
        }
        var from: String?
        var to: String?
        var relative: AssistantRecordQuery.Relative?
        if value.contains("오늘") || value.contains("today") { relative = .today }
        else if value.contains("어제") || value.contains("yesterday") { relative = .yesterday }
        else if value.contains("내일") || value.contains("tomorrow") { from = date(1); to = date(1) }
        else if value.contains("모레") { from = date(2); to = date(2) }

        if value.contains("걸음") || value.contains("걸었") || value.contains("걸은") {
            return AssistantRecordQuery(kind: .activity, metric: .steps, aggregation: .sum, from: from, to: to, relative: relative)
        }
        if value.contains("수면") || value.contains("잠") {
            return AssistantRecordQuery(kind: .activity, metric: .sleepMinutes, aggregation: .sum, from: from, to: to, relative: relative)
        }
        if value.contains("메모") || value.contains("note") {
            guard lookupWords.contains(where: value.contains) else { return nil }
            let keyword = recordKeyword(source, removing: ["메모", "보여줘", "보여 줘", "찾아줘", "찾아 줘", "기록"])
            return AssistantRecordQuery(kind: .memos, aggregation: .list, from: from, to: to, relative: relative, keyword: keyword)
        }
        if value.contains("여행") && (value.contains("목록") || value.contains("기록") || value.contains("언제") || value.contains("다녀")) {
            return AssistantRecordQuery(kind: .trips, aggregation: .list, from: from, to: to, relative: relative)
        }
        if (value.contains("일정") || value.contains("약속") || value.contains("할 일") || value.contains("스케줄")), lookupWords.contains(where: value.contains) {
            return AssistantRecordQuery(kind: .schedule, aggregation: .list, from: from, to: to, relative: relative)
        }
        return nil
    }

    private static func recordKeyword(_ text: String, removing words: [String]) -> String? {
        var result = text
        for word in words { result = result.replacingOccurrences(of: word, with: "", options: .caseInsensitive) }
        let cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : String(cleaned.prefix(40))
    }
}
