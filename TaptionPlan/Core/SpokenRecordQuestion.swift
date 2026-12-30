import Foundation
import TaptionAssistantKit
import TaptionLedgerCore

/// 받아쓰기와 글 질문에 공통으로 쓰는 읽기 전용 규칙. 원문과 저장 명령은 바꾸지 않는다.
enum SpokenRecordQuestion {
    typealias Query = AssistantRecordQuery

    /// 단위 바로 앞에서만 수사를 읽는다. '일', '이'가 들어간 활동 이름은 그대로 둔다.
    private static let native: [String: Int] = {
        var result: [String: Int] = [:]
        let tens = ["", "열", "스물", "서른", "마흔", "쉰", "예순", "일흔", "여든", "아흔"]
        let digits = ["", "한", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉"]
        for i in 1...99 { result[tens[i / 10] + digits[i % 10]] = i }
        result["스무"] = 20
        return result
    }()

    static func integer(_ text: Substring) -> Int? {
        let word = String(text)
        return native[word] ?? LedgerSpokenExpense.wonValue(word).map { Int($0) }
    }

    static func takeDuration(_ s: inout String) -> MiniActivityQuestion.Limit? {
        guard let m = s.firstMatch(of: #/(?:([0-9]{1,3}|[일이삼사오육칠팔구십백]{1,5}|[한두세네다섯여일곱덟아홉열스무물서른마흔쉰예순든]{1,6})시간(반|[0-9일이삼사오육칠팔구십]{1,4}분)?|([0-9]{1,4}|[일이삼사오육칠팔구십백천]{1,8}|[한두세네다섯여일곱덟아홉열스무물서른마흔쉰예순든]{1,6})분|반시간)(이상|이하|미만으로|미만|초과|이?넘(?:게|긴|는|은|도록)|이내|안되게|보다길게|보다짧게|보다짧은)/#) else { return nil }
        let minutes: Int
        if let hour = m.1 {
            guard let h = integer(hour), h <= 999 else { return nil }
            var extra = 0
            if let part = m.2 {
                if part == "반" { extra = 30 }
                else {
                    guard let n = integer(part.dropLast()), n < 60 else { return nil }
                    extra = n
                }
            }
            minutes = h * 60 + extra
        } else if let part = m.3 {
            guard let n = integer(part), n <= 9999 else { return nil }
            minutes = n
        } else { minutes = 30 }
        s.removeSubrange(m.range)
        return .init(seconds: minutes * 60, comparison: String(m.4))
    }

    static func normalize(_ input: String) -> String {
        var s = input
        if let lead = s.prefixMatch(of: #/^(?:(?:저기|혹시|그러면|그럼|그렇다면|제가|저는|나는|내가|있잖아)[,，]?){1,3}/#) {
            s.removeFirst(lead.0.count)
        }
        if let end = s.firstMatch(of: #/(?:좀)?(?:알려주세요|알려줄수있어|알려줄래요?|보여주세요|찾아주세요|조회해주세요|알려주실래요)$/#) {
            s.replaceSubrange(end.range, with: "알려줘")
        }
        if let range = s.prefixMatch(of: #/^(최근|지난)?(하루|이틀|사흘|나흘|닷새|일주일)(전)?/#),
           let count = ["하루": 1, "이틀": 2, "사흘": 3, "나흘": 4, "닷새": 5, "일주일": 7][String(range.2)] {
            if range.1 == nil && range.3 != nil { s.replaceSubrange(range.range, with: "\(count)일전") }
            if range.1 != nil && range.3 == nil { s.replaceSubrange(range.range, with: "최근\(count)일") }
        }
        if let m = s.prefixMatch(of: #/^(최근|지난)([일이삼사오육칠팔구십한두세네다섯여일곱덟아홉열스무물서른]{1,6})(일|주일|주)(?!(?:간격|마다))/#),
           let number = integer(m.2), number <= 365 {
            s.replaceSubrange(m.range, with: "최근\(number)" + (m.3 == "일" ? "일" : "주"))
        }
        if let date = s.firstMatch(of: #/(?:오늘|어제|이번주|지난주|이번달|지난달)(?:은|는|에는|에)?/#),
           date.range.lowerBound != s.startIndex,
           s[..<date.range.lowerBound].wholeMatch(of: #/(?:이동거리|이동시간|걸음수|수면시간|잠|지출|식비)(?:는|은|이|가|을|를)?/#) != nil {
            let front = String(date.0)
            s.removeSubrange(date.range)
            s = front + s
        }
        return s
    }

    static func needsMetricChoice(_ text: String) -> Bool {
        let s = AssistantRecordQueryEngine.LocalQuestion.compact(text)
        guard s.count <= 150, !s.contains(#/등록|추가|기록해|메모|삭제|저장|수정|설정|일정|예약|알람|타이머|계획/#) else { return false }
        if s.wholeMatch(of: #/(?:오늘|어제|이번주|지난주)?(?:얼마나걸었어|얼마나이동했어|걸은양은|이동량은)/#) != nil { return true }
        return s.contains(#/이동거리|걸음수|이동시간|걸은거리|운전거리/#) && s.contains(#/얼마|몇|언제|알려|보여|어때/#)
    }

    /// 메모·약속·기록된 날씨. 나머지 단어를 무시해서 엉뚱한 키워드나 쓰기 명령을 조회하지 않는다.
    static func records(_ input: String, now: Date, calendar: Calendar) -> Query? {
        guard input.contains(#/메모|노트|일정|약속|할일|스케줄|날씨/#) else { return nil }
        var s = input
        guard let p = MiniActivityQuestion.Period(&s, now: now, calendar: calendar) else { return nil }
        func query(_ kind: Query.Kind, _ aggregation: Query.Aggregation, _ keyword: String? = nil) -> Query {
            Query(kind: kind, aggregation: aggregation, from: p.from, to: p.to,
                  relative: p.from == nil ? p.relative ?? .today : nil, keyword: keyword)
        }
        if s.wholeMatch(of: #/(?:기록된|기록한)?날씨(?:기록)?(?:가|는|를)?(?:어땠어|어땠지|알려줘|보여줘)/#) != nil,
           p.specified, p.relative != .today { return query(.weather, .list) }
        guard let m = s.wholeMatch(of: #/(?:(?:내가)?(?:쓴|작성한|기록한|저장한|내))?(?:([가-힣A-Za-z0-9]{1,24})(?:관련|에관한|이들어간|가들어간))?(메모|노트|일정|약속|스케줄|할일)(?:이|가|은|는|을|를)?(몇(?:건|개)(?:이야|야|지|있어|있었어|였어|썼어|인지알려줘)?|개수알려줘|보여줘|찾아줘|알려줘|뭐야|뭐있어|뭐가있어|있어|목록보여줘)/#) else { return nil }
        let kind: Query.Kind = m.2 == "메모" || m.2 == "노트" ? .memos : .schedule
        return query(kind, m.3.hasPrefix("몇") || m.3.hasPrefix("개수") ? .count : .list, m.1.map(String.init))
    }
}
