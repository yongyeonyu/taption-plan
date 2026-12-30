import XCTest
import TaptionAssistantKit
import TaptionLedgerCore
import TaptionPlanCore
@testable import TaptionPlan

/// QTA1124A01 5-1·5-2·5-4: 미니 채팅의 정해진 명령은 기기에서 끝내고, 기기에서 못 해도 서버로 올리지 않는다. 값은 모두 가짜다.
@MainActor
final class MapHomeAIOnDeviceTests: XCTestCase {
    private let seoul = TimeZone(identifier: "Asia/Seoul")!
    /// 2026-11-24 10:00 KST
    private let now = Date(timeIntervalSince1970: 1_795_482_000)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        return calendar
    }

    private func outcome(_ text: String, summary: AssistantDaySummary? = nil) -> MapHomeAIOnDevice.Outcome? {
        guard let reason = MapHomeAIOnDevice.onDeviceReason(for: text) else { return nil }
        return MapHomeAIOnDevice.outcome(text, reason: reason, summary: summary, now: now, calendar: calendar, language: .korean)
    }

    /// 기기 몫 말은 처리하지 못해도 기기 안에서 끝난다(서버로 가는 결과가 없다).
    func testOnDeviceKindsStayOnDeviceEvenWhenTheHandlerFails() {
        let cases: [(String, AssistantRequestRoute.Reason)] = [
            ("지출 기록해 줘", .expense), ("일정 하나 넣어줘", .plan), ("말풍선 바꿔줘", .bubble), ("버스로 고쳐", .classify),
        ]
        for (text, reason) in cases {
            XCTAssertEqual(MapHomeAIOnDevice.onDeviceReason(for: text), reason, text)
            XCTAssertEqual(AssistantRequestRoute.reason(for: text).decision, .onDevice, text)
            guard case .unsupported(let line)? = outcome(text) else { return XCTFail("기기에서 끝나야 한다: \(text)") }
            XCTAssertFalse(line.isEmpty)
        }
        for reason in AssistantRequestRoute.Reason.allCases where reason.decision == .onDevice {
            let result = MapHomeAIOnDevice.outcome("가짜", reason: reason, summary: nil, now: now, calendar: calendar, language: .korean)
            switch result {
            case .propose, .answer, .unsupported: break
            }
        }
    }

    func testDayMovementQuestionsStayOnDevice() {
        for text in ["어제 이동거리는 얼마야", "어제 이동 시간 알려줘", "어제 몇 시간 걸었어", "오늘 몇 km 이동했어", "How far did I go yesterday?"] {
            XCTAssertEqual(MapHomeAIOnDevice.onDeviceReason(for: text), .shortSummary, text)
        }
        for text in ["오늘 몸무게 몇 키로야", "How far is Busan today", "어제 택시 몇 km 타고 12000원 썼어",
                     "오늘 6시에 이동 시간 확인 알려줘", "어제보다 오늘 이동 거리 늘었어?"] {
            XCTAssertFalse(AssistantRequestRoute.asksDayMovement(text), text)
        }
        XCTAssertFalse(AssistantRequestRoute.asksDayMovement("지난주 이동 거리 알려줘"))
        XCTAssertFalse(AssistantRequestRoute.asksDayMovement("내일 얼마나 이동해야 해"))
    }

    func testEightLiveMovementQuestionsKeepMetricAndPeriodTyped() {
        let cases: [(String, LiveMovementIntent.Metric, LiveMovementIntent.Period)] = [
            ("오늘 이동 거리 알려줘", .distance, .today),
            ("오늘 이동 거리 보여줘", .distance, .today),
            ("오늘 이동 시간 알려줘", .time, .today),
            ("오늘 이동 시간 보여줘", .time, .today),
            ("어제 이동 거리 알려줘", .distance, .yesterday),
            ("어제 이동 거리 보여줘", .distance, .yesterday),
            ("어제 이동 시간 알려줘", .time, .yesterday),
            ("어제 이동 시간 보여줘", .time, .yesterday)
        ]
        for (text, metric, period) in cases {
            XCTAssertEqual(LiveMovementIntent.parse(text), .init(metric: metric, period: period), text)
            XCTAssertNil(MiniRecordQuestion.parse(text, now: now, calendar: calendar), "일반 기록 요약으로 낮추지 않음: \(text)")
            XCTAssertEqual(MapHomeAIOnDevice.onDeviceReason(for: text), .shortSummary, text)
        }
    }

    func testLiveMovementIntentRejectsAmbiguousOrNonDayQuestions() {
        for text in [
            "오늘 이동 거리 늘었어?", "오늘과 어제 이동 거리 비교해줘", "지난주 이동 거리 알려줘",
            "내일 이동 시간 보여줘", "오늘 이동 거리와 이동 시간 알려줘", "오늘 요약 보여줘",
            "오늘 몸무게 몇 키로야"
        ] {
            XCTAssertNil(LiveMovementIntent.parse(text), text)
        }
    }

    func testMovementSentenceSumsTheDayByMode() {
        let start = calendar.startOfDay(for: now)
        let day = TimeSpan(start: start, end: start.addingTimeInterval(86_400))
        func leg(_ mode: TravelMode, hour: Double, minutes: Double, meters: Double) -> TravelSegment {
            let begin = start.addingTimeInterval(hour * 3_600)
            return TravelSegment(
                mode: mode, span: TimeSpan(start: begin, end: begin.addingTimeInterval(minutes * 60)),
                distanceMeters: meters, confidence: .high, evidence: []
            )
        }
        let travel = [leg(.walking, hour: 9, minutes: 30, meters: 2_000), leg(.subway, hour: 10, minutes: 60, meters: 21_700),
                      leg(.walking, hour: -2, minutes: 30, meters: 900)]
        let movements = MapHomeAIOnDevice.movements(travel, day: day)
        XCTAssertEqual(movements.reduce(0) { $0 + $1.meters }, 23_700)
        let line = MapHomeAIOnDevice.movementSentence(movements, movingSeconds: 229 * 60, yesterday: true, language: .korean)
        XCTAssertTrue(line.hasPrefix("어제: 이동 시간 "), line)
        let distance = MapHomeAIOnDevice.movementSentence(movements, movingSeconds: 229 * 60, yesterday: false, language: .korean, metric: .distance)
        XCTAssertTrue(distance.hasPrefix("오늘: 이동 거리 "), distance)
        XCTAssertTrue(line.contains("49분"), line)
        XCTAssertTrue(line.contains(AppRegion.current.distanceText(meters: 23_700)), line)
        XCTAssertEqual(MapHomeAIOnDevice.movementSentence([], movingSeconds: 0, yesterday: false, language: .korean), "오늘 이동 기록이 아직 없어요.")
    }

    func testServerKindsAreNotTakenOnDevice() {
        XCTAssertNil(MapHomeAIOnDevice.onDeviceReason(for: "오늘 기분이 좀 그래"))
        XCTAssertNil(MapHomeAIOnDevice.onDeviceReason(for: "가짜 도시 여행 코스 짜 줘"))
        XCTAssertNil(MapHomeAIOnDevice.onDeviceReason(for: "지난달 지출 전부 알려줘"))
    }

    func testSpokenKoreanExpenseIsRoutedLocallyAndSiriUsesSameAmount() throws {
        let cases: [(String, Double, String, String)] = [
            ("커피 사천오백 원", 4500, "KRW", "커피"),
            ("방금 택시 이만 삼천오백 원 썼어", 23500, "KRW", "택시"),
            ("점심 만 이천 원", 12000, "KRW", "점심"),
            ("간식 4천5백 원", 4500, "KRW", "간식"),
            ("버스 1만2천원 결제했어", 12000, "KRW", "버스"),
            ("커피 십이 달러", 12, "USD", "커피"),
            ("숙소 1.5만원", 15000, "KRW", "숙소"),
            ("공원 커피 오천원", 5000, "KRW", "공원 커피")
        ]
        for (text, amount, currency, title) in cases {
            XCTAssertEqual(AssistantRequestRoute.reason(for: text), .expense, text)
            guard case .propose(let command, _)? = outcome(text),
                  case .addExpense(let entry) = command.action else { XCTFail("지출 제안 없음: \(text)"); continue }
            XCTAssertEqual(entry.amount, amount, text)
            XCTAssertEqual(entry.currency, currency, text)
            XCTAssertEqual(entry.title, title, text)
            let siri = try XCTUnwrap(AddExpenseIntent.makeEntry(amount: 0, title: text, at: now))
            XCTAssertEqual(siri.amount, entry.amount)
            XCTAssertEqual(siri.currency, entry.currency)
            XCTAssertEqual(siri.title, entry.title)
        }
        for text in ["커피 삼천원과 빵 이천원", "오천원 이상 쓴 날", "커피 약 사천원", "택시 오천원 정도", "택시 오천원쯤", "커피 오천원가량", "택시 10000원부터 20000원까지", "커피 1,00원", "일정 내일 오전 3시"] {
            XCTAssertNil(AddExpenseIntent.makeEntry(amount: 0, title: text, at: now), text)
        }
        XCTAssertEqual(AddExpenseIntent.makeEntry(amount: 4500, title: "커피", at: now)?.amount, 4500)
    }

    func testExpenseProposesAnExpenseForConfirmation() throws {
        guard case .propose(let command, let question)? = outcome("커피 4500원") else { return XCTFail("지출 제안이어야 한다") }
        guard case .addExpense(let entry) = command.action else { return XCTFail("addExpense여야 한다") }
        XCTAssertEqual(entry.amount, 4_500)
        XCTAssertEqual(entry.currency, "KRW")
        XCTAssertEqual(entry.kind, .expense)
        XCTAssertEqual(entry.title, "커피")
        XCTAssertEqual(entry.source, .assistant)
        XCTAssertEqual(command.source, "ai_command")
        XCTAssertTrue(question.contains("4,500원"), question)
    }

    func testPlanProposesAScheduleForConfirmation() throws {
        guard case .propose(let command, _)? = outcome("내일 오후 3시 치과 일정 넣어줘") else { return XCTFail("일정 제안이어야 한다") }
        guard case .addSchedule(let title, let start, let end, _, _) = command.action else { return XCTFail("addSchedule여야 한다") }
        XCTAssertTrue(title.contains("치과"), title)
        XCTAssertFalse(title.contains("넣어"), title)
        let parts = calendar.dateComponents([.day, .hour, .minute], from: start)
        XCTAssertEqual(parts.day, 25)
        XCTAssertEqual(parts.hour, 15)
        XCTAssertEqual(parts.minute, 0)
        XCTAssertGreaterThan(try XCTUnwrap(end), start)
    }

    func testShortSummaryAnswersFromNumbersOnly() {
        let summary = AssistantDaySummary(steps: 4_321, expenseKRW: 12_000, sleepMinutes: 420,
                                          categories: [.init(id: "meal", title: "식사", minutes: 40)])
        guard case .answer(let line)? = outcome("오늘 요약해줘", summary: summary) else { return XCTFail("요약 답이어야 한다") }
        XCTAssertTrue(line.hasPrefix("오늘:"), line)
        XCTAssertTrue(line.contains("걸음 4,321"), line)
        XCTAssertTrue(line.contains("지출 12,000원"), line)
        XCTAssertTrue(line.contains("잠 7시간"), line)
        XCTAssertTrue(line.contains("식사 40분"), line)
        XCTAssertEqual(outcome("오늘 요약해줘"), .answer("아직 정리할 기록이 없어요."))
        XCTAssertTrue(MapHomeAIOnDevice.asksYesterday("어제 요약해줘"))
    }

    /// 요금·한도로 막힌 응답만 `server_blocked`로 세고, 체험 종료에만 대체 동작 칩을 보인다.
    func testServerBlocksAndAlternatives() {
        XCTAssertTrue(MapHomeAIOnDevice.blocksServer(.proRequired(reason: "trial_expired")))
        XCTAssertTrue(MapHomeAIOnDevice.blocksServer(.quotaExceeded(resetAt: nil)))
        XCTAssertTrue(MapHomeAIOnDevice.blocksServer(.lifetimeExceeded))
        XCTAssertTrue(MapHomeAIOnDevice.blocksServer(.budgetPaused))
        XCTAssertFalse(MapHomeAIOnDevice.blocksServer(.network))
        XCTAssertFalse(MapHomeAIOnDevice.blocksServer(.notConnected))
        XCTAssertTrue(MapHomeAIOnDevice.offersAlternatives(.proRequired(reason: nil)))
        XCTAssertFalse(MapHomeAIOnDevice.offersAlternatives(.quotaExceeded(resetAt: nil)))
    }
}

extension MapHomeAIOnDeviceTests {
    // 외부 연결과 이전 방문 문맥이 없는 첫 질문. 서버 후보는 전송하지 않는다.
    func testKoreanMiniChatRoutingSurvey() {
        let samples = """
        나 오늘 얼마 썼어
        나 저번 주에 총 얼마 썼어
        오늘 얼마 썼어?
        오늘얼마썼어
        오늘 얼마 썼지
        오늘 지출 합계 알려줘
        오늘 쓴 돈이 얼마야
        어제 총 얼마 결제했어
        저번주에 얼마 썼어
        지난주에 얼마 썼어
        지난 주에 얼마 썼어
        이번 주 얼마 썼어
        이번 달 얼마 썼어
        이번달 지출 합계
        지난달 총 지출은?
        최근 7일 동안 얼마 썼어
        오늘 밥값 얼마 썼어
        이번 달 교통비 얼마야
        어제 커피에 얼마 썼어
        오늘 수입 얼마야
        오늘 어제보다 더 썼어?
        오늘 커피 4500원 결제했어?
        오늘 5만원 넘게 썼어?
        5만원 이상 쓴 날
        하루에 10만 원 이상 지출한 날짜 알려줘
        가람에 언제 갔어
        나 가람 언제 다녀왔지?
        가람에서 얼마 썼어
        가람에서 메모 보여줘
        그날 얼마 썼어?
        그때 메모 보여줘
        그날 점심 어디서 먹었어?
        오늘 하루 요약해 줘
        어제 요약
        오늘 얼마나 걸었어
        어제 이동 거리 알려줘
        오늘 몇 걸음 걸었어?
        어제 몇 시간 잤어
        오늘 일정 뭐야?
        내일 약속 알려줘
        어제 쓴 메모 보여줘
        주말 여행 코스 짜줘
        커피 4500원
        오늘 점심 9000원 썼어
        택시비 만 이천 원 결제했어
        내일 3시 치과
        메모: 우유 사기
        빵 사기 메모해줘
        """.split(separator: "\n").map(String.init)
        XCTAssertEqual(Set(samples).count, 48)
        let controls = [
            24: "지출일검색-50000", 25: "지출일검색-100000", 26: "방문일-가람", 27: "방문일-가람",
            28: "장소조회-spending", 29: "장소조회-memo", 30: "장소필요-spending", 31: "장소필요-memo",
            32: "장소필요-food", 33: "하루요약", 34: "하루요약", 35: "지표확인", 36: "기기조회-activity-sum",
            43: "입력제안-expense", 44: "입력제안-expense", 45: "입력제안-expense",
            46: "입력제안-plan", 47: "메모저장", 48: "메모저장"
        ]
        for (index, text) in samples.enumerated() {
            let result = surveyRoute(text)
            if let expected = controls[index + 1] { XCTAssertEqual(result, expected, text) }
            if index < 23 || (36...40).contains(index) {
                XCTAssertTrue(result.hasPrefix("기기조회-"), text + " " + result)
            }
            print("QRY1222", index + 1, result)
        }
    }

    private func surveyRoute(_ text: String) -> String {
        typealias Engine = AssistantRecordQueryEngine
        if case .quickMemo = AssistantConverseRouter.intent(text, isFirstTurn: true) { return "메모저장" }
        let follow = Engine.VisitFollowUp(text, context: nil, selected: now, calendar: calendar)
        switch follow.question {
        case .expenseDates: return "금액별날짜"
        case .minimum(let n): return "지출일검색-\(Int(n))"
        case .related(let place, let kind): return (place == nil ? "장소필요" : "장소조회") + "-\(kind)"
        case nil: break
        }
        if let place = Engine.visitKeyword(text) { return "방문일-\(place)" }
        if let lookup = MiniChatLookup.parse(text, now: now, calendar: calendar) {
            return "기기조회-\(lookup.query.kind.rawValue)-\(lookup.query.aggregation.rawValue)"
        }
        if SpokenRecordQuestion.needsMetricChoice(text) { return "지표확인" }
        let reason = AssistantRequestRoute.reason(for: text)
        guard let action = outcome(text) else { return "서버후보-\(reason.rawValue)" }
        switch action {
        case .unsupported(let message): return "입력실패-\(reason.rawValue)-\(message.prefix(14))"
        case .propose: return "입력제안-\(reason.rawValue)"
        case .answer: return AssistantRequestRoute.asksDayMovement(text) ? "이동" : "하루요약"
        }
    }
}

extension MapHomeAIOnDeviceTests {
    typealias Q5 = AssistantRecordQuery
    private func classified(_ text: String, prior: Q5?) -> String {
        if case .quickMemo = AssistantConverseRouter.intent(text, isFirstTurn: true) { return "memoWrite" }
        typealias E = AssistantRecordQueryEngine
        let follow = E.VisitFollowUp(text, context: nil, selected: now, calendar: calendar)
        switch follow.question {
        case .minimum(let n): return "day.atLeast.\(Int(n))"
        case .expenseDates(let q): return "\(q.target).\(q.comparison).\(Int(q.amount))"
        case .related: return "related"
        case nil: break
        }
        if let place = E.visitKeyword(text) { return "visit." + place }
        if let lookup = MiniChatLookup.parse(text, previous: prior, now: now, calendar: calendar) {
            if let a = lookup.analysis {
                return "analysis.\(a.days).\(a.query.categoryID ?? a.query.keyword ?? "-").\(a.intent.rawValue)"
            }
            if let f = lookup.forecast, lookup.query.aggregation == .avg {
                return "analysis.\(f.days).\(lookup.query.categoryID ?? lookup.query.keyword ?? "-").\(f.horizon.rawValue)"
            }
            if let q = lookup.memoDates, q.target == .day, let relative = q.relative {
                return "memos.\(relative.rawValue).\(q.comparison).\(Int(q.amount))"
            }
            if let review = lookup.review, lookup.query.kind == .ledger, lookup.query.aggregation == .list,
               let keyword = lookup.query.keyword, let amount = lookup.query.amount, text.hasPrefix("\(keyword) \(Int(amount))원 ") {
                return review.rawValue
            }
            return signature(lookup.query)
        }
        if MiniLedgerQuestion.needsClarification(text) { return "clarify" }
        guard let action = outcome(text) else { return "server" }
        switch action {
        case .propose: return "write." + AssistantRequestRoute.reason(for: text).rawValue
        case .answer:
            if AssistantRequestRoute.asksDayMovement(text), let m = LiveMovementIntent.parse(text) {
                return signature(.init(kind: .activity, metric: m.metric == .distance ? .distance : .minutes,
                                       aggregation: .sum, relative: m.isYesterday ? .yesterday : .today))
            }
            return "summary"
        case .unsupported: return "unsupported"
        }
    }

    private func signature(_ query: Q5) -> String {
        [query.kind.rawValue, query.relative?.rawValue ?? "-", query.aggregation.rawValue,
         query.metric?.rawValue ?? "-", query.categoryID ?? query.keyword ?? "-", query.income ? "in" : "out",
         query.amount.map { String(Int($0)) } ?? "-"].joined(separator: ".")
    }

    func testTenThousandKoreanQuestions() {
        let periods: [(String, Q5.Relative)] = [
            ("오늘", .today), ("어제", .yesterday), ("이번 주", .thisWeek), ("저번 주", .lastWeek), ("지난주", .lastWeek),
            ("이번 달", .thisMonth), ("지난달", .lastMonth), ("최근 7일", .last7d), ("최근 30일", .last30d), ("올해", .thisYear)
        ]
        let categories = [("식비","food"),("교통비","transport"),("병원비","health"),("쇼핑","shopping"),("생활비","living"),
                          ("문화비","culture"),("여행비","travel"),("숙박비","lodging"),("교육비","education"),("커피","커피")]
        let amounts = [1200, 2300, 3500, 4500, 5200, 6500, 7000, 8500, 9000, 10000, 12500, 15000, 18000, 23000, 25000, 30000, 40000, 50000, 75000, 100000]
        var unique = Set<String>()
        var totals: [String: Int] = [:], correct: [String: Int] = [:]
        func check(_ section: String, _ text: String, _ expected: String, prior: Q5? = nil) {
            let key = (prior.map(signature) ?? "") + ":" + text
            XCTAssertTrue(unique.insert(key).inserted, key)
            let actual = classified(text, prior: prior)
            XCTAssertEqual(actual, expected, text)
            totals[section, default: 0] += 1
            if expected == actual { correct[section, default: 0] += 1 }
            print("QA5ROW|\(section)|\(prior.map(signature) ?? "")|\(text)|\(expected)|\(actual)")
        }
        for item in ["커피", "택시", "점심", "도서", "간식"] {
            for n in amounts {
                let purchase = "\(item) \(n)원"
                check("의도", purchase, "write.expense")
                check("의도", purchase + " 지출 추가해줘", "write.expense")
                check("의도", purchase + " 결제 기록 삭제해줘", "delete")
                check("의도", purchase + " 지출 수정해줘", "edit")
                check("의도", "메모: " + purchase + " 확인하기", "memoWrite")
            }
        }
        for n in amounts {
            for (symbol, op) in [("","equal"),("이상","atLeast"),("이하","atMost"),("초과","over"),("미만","under")] {
                for (target, word) in [("payment","건당"),("day","하루에")] {
                    for end in ["언제냐", "언제였더라", "찾아봐", "있나?", "알려줘"] {
                        check("금액", "\(word) \(n)원 \(symbol) 지출한 날 \(end)", "\(target).\(op).\(n)")
                    }
                }
            }
        }
        for (place, _) in categories.enumerated() {
            for name in ["가람","나래","다솜","누리","미리내"] {
                let token = name + ["전시관","시험관","공원","도서관","산책로","연습장","극장","식당","찻집","상점"][place]
                for end in ["에 언제 갔어", "엔 언제 갔냐고", "에 언제 다녀왔지", " 방문한 날 알려줘", " 갔던 날이 언제야",
                            "에 언제 가봤지", "에 언제 갔었나요", " 언제 방문했어", " 다녀온 날짜 알려줘", "에 언제 갔죠"] {
                    check("장소이동", token + end, "visit." + token)
                }
            }
        }
        let actions: [(String,Q5.Aggregation)] = [("합계 알려줘",.sum),("얼마 썼어?",.sum),("총액 보여줘",.sum),("내역 보여줘",.list),
            ("몇 건이야?",.count),("하루 평균 얼마야",.avg),("가장 많이 쓴 날",.max),("가장 적게 쓴 날",.min),("결제 목록 알려줘",.list),("얼마나 썼지",.sum)]
        for (period, relative) in periods {
            for (category, id) in categories {
                func ledger(_ agg: Q5.Aggregation) -> Q5 {
                    Q5(kind: .ledger, aggregation: agg, relative: relative, keyword: id == "커피" ? id : nil, categoryID: id == "커피" ? nil : id)
                }
                for (question, agg) in actions {
                    check("소비", "\(period) \(category) \(question)", signature(ledger(agg)))
                }
                var prior = ledger(.sum)
                prior.relative = .lastMonth
                for pattern in ["그럼 @는?", "그러면 @는?", "@도 알려줘", "@은 어때", "@도 보여줘"] {
                    let final = ["오늘","어제","이번 달","지난달","최근 7일","최근 30일","올해"].contains(period)
                    let question = pattern.replacingOccurrences(of: "@는", with: final && period != "어제" && period != "올해" ? "@은" : "@는")
                        .replacingOccurrences(of: "@은", with: !final || period == "어제" || period == "올해" ? "@는" : "@은")
                    check("후속", question.replacingOccurrences(of: "@", with: period), signature(ledger(.sum)), prior: prior)
                }
                for tail in ["얼마 썻어", "얼마 썻지", "얼마 썼냐", "얼마 써써", "얼마 썼노", "얼마 썼어유",
                             "얼마 썼나요", "얼마 썼슴", "얼마 썼엉", "얼마 썼슈", "얼마 썻냐", "얼마 썼냐고",
                             "얼마썻어요", "얼마씀", "얼마 썼는디", "총 얼마 썻어", "합게 알려줘", "합계 알랴줘", "합계 보여조", "지출총액 알려주라"] {
                    check("구어", "\(period) \(category) \(tail)", signature(ledger(.sum)))
                }
            }
            let metrics: [(String,Q5.Metric)] = [("이동 거리",.distance),("운전 거리",.driveDistance),("이동 시간",.minutes),("자동차 이동 거리",.driveDistance),("활동 중 이동 시간",.minutes)]
            for (word, metric) in metrics {
                for (end, agg) in [("합계",Q5.Aggregation.sum),("총합",.sum),("보여줘",.sum),("알려줘",.sum),("하루 평균",.avg),("평균 알려줘",.avg),("최대인 날",.max),("최소인 날",.min),("가장 긴 날",.max),("가장 짧은 날",.min)] {
                    check("장소이동", "\(period) \(word) \(end)", signature(.init(kind: .activity, metric: metric, aggregation: agg, relative: relative)))
                }
            }
            for (word, kind) in [("일정",Q5.Kind.schedule),("약속",.schedule),("스케줄",.schedule),("할 일",.schedule),("메모",.memos),("작성한 메모",.memos),("쓴 메모",.memos),("저장한 메모",.memos),("걸음 수",.activity),("수면 시간",.activity)] {
                for end in ["알려줘","보여줘","뭐야","확인해줘","조회해줘","좀 알려줘","좀 보여줘","보여줄래","알려줄래","확인해 봐"] {
                    let metric: Q5.Metric? = kind == .activity ? (word == "걸음 수" ? .steps : .sleepMinutes) : nil
                    check("생활", "\(period) \(word) \(end)", signature(.init(kind: kind, metric: metric, aggregation: metric == nil ? .list : .sum, relative: relative)))
                }
            }
            for word in ["여행 목록","여행 기록","여행 계획 목록","여행 리스트","여행 일정 목록"] {
                for end in ["보여줘","알려줘","확인해줘","찾아줘","조회해줘","좀 보여줘","좀 알려줘","보여줄래","알려줄래","뭐 있어"] {
                    check("여행", "\(period) \(word) \(end)", signature(.init(kind: .trips, relative: relative)))
                }
            }
            for n in amounts {
                for (op, cmp) in [("이상","atLeast"),("이하","atMost"),("초과","over"),("미만","under"),("","equal")] {
                    check("복합", "\(period) 하루에 \(n)원 \(op) 쓴 날 메모 보여줘", "memos.\(relative.rawValue).\(cmp).\(n)")
                }
            }
        }
        for (category, id) in categories {
            for days in [3,5,7,10,14,15,20,21,28,30] {
                for tail in ["월말 예상액 알려줘","다음 달 예상액 알려줘","일주일 예상액 알려줘","내일 예상 지출은?","한 달 예상 지출은?",
                             "얼마나 줄이면 좋을까","지출 이상한 날 찾아줘","평소보다 많이 쓴 날은?","정기 결제 추려줘","가장 아낄 수 있는 항목은?",
                             "예산 추천해줘","주말 소비 패턴 분석해줘","지출 증가 이유 알려줘","다음 주 얼마나 쓸까","다음 달 얼마나 쓸까"] {
                    let horizons = ["얼마나 줄이면 좋을까":"savings", "지출 이상한 날 찾아줘":"unusual", "평소보다 많이 쓴 날은?":"aboveAverage",
                                    "정기 결제 추려줘":"recurring", "가장 아낄 수 있는 항목은?":"largest", "예산 추천해줘":"budget",
                                    "주말 소비 패턴 분석해줘":"weekend", "지출 증가 이유 알려줘":"growth",
                                    "월말 예상액 알려줘":"monthEnd", "다음 달 예상액 알려줘":"nextMonth",
                                    "일주일 예상액 알려줘":"week", "내일 예상 지출은?":"tomorrow", "한 달 예상 지출은?":"month",
                                    "다음 주 얼마나 쓸까":"week", "다음 달 얼마나 쓸까":"nextMonth"]
                    let expected = horizons[tail].map { "analysis.\(days).\(id).\($0)" } ?? "analysis." + tail
                    check("예측", "최근 \(days)일 \(category) 기준으로 \(tail)", expected)
                }
            }
        }
        for key in totals.keys.sorted() { print("QA5TOTAL", key, correct[key, default: 0], totals[key]!) }
        XCTAssertEqual(unique.count, 10_000)
        for (section, count) in totals {
            XCTAssertEqual(correct[section, default: 0], count, section)
        }
    }
}
