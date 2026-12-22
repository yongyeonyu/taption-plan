import Foundation
import TaptionAssistantKit
import TaptionLedgerCore
import TaptionPlanCore

/// 미니 채팅에서 기기가 맡는 정해진 명령(QTA1124A01 5-1·5-2, 대표 결정 2026-11-24 「지금 켜기」).
/// - 판단은 `AssistantRequestRoute` 한 곳에서만 한다. 여기서는 그 결과가 `on_device`일 때 기기에 있는 조각으로 처리한다.
/// - 기기에서 못 하면 기기 안에서 끝낸다(`unsupported` → 메모 저장 제안). 서버로 올리는 결과는 이 타입에 없다(자동 승격 없음).
/// - 지출은 `LedgerMemoAmount`, 일정은 `ShareScheduleParser`, 짧은 요약은 이미 가진 하루 요약 숫자로 만든다. 모델을 부르지 않는다.
enum MapHomeAIOnDevice {
    enum Outcome: Equatable {
        /// [적용]/[수정]/[취소] 칩으로 확인받을 명령.
        case propose(AssistantCommand, question: String)
        /// 기기에서 바로 답한 한 줄(짧은 요약).
        case answer(String)
        /// 기기에서 못 했다. 이 문장과 함께 메모 저장을 제안한다.
        case unsupported(String)
    }

    /// 기기가 맡을 말이면 그 사유, 서버 몫이면 nil.
    static func onDeviceReason(for text: String) -> AssistantRequestRoute.Reason? {
        let reason = AssistantRequestRoute.reason(for: text)
        return reason.decision == .onDevice ? reason : nil
    }

    /// 서버가 요금·한도로 막은 응답인지(체험 종료·주/평생 한도·월 예산). 이것만 `server_blocked`로 센다(5-3).
    static func blocksServer(_ failure: AssistantCommandGateway.Failure) -> Bool {
        switch failure {
        case .proRequired, .quotaExceeded, .lifetimeExceeded, .budgetPaused: true
        default: false
        }
    }

    /// 체험 종료 뒤에는 기기에서 되는 대체 동작 칩을 함께 보인다(5-4).
    static func offersAlternatives(_ failure: AssistantCommandGateway.Failure) -> Bool {
        if case .proRequired = failure { return true }
        return false
    }

    /// 「어제 요약」처럼 어제를 묻는지.
    static func asksYesterday(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("어제") || lower.contains("yesterday")
    }

    /// 기기에서 처리한 결과. `summary`는 짧은 요약일 때만 쓴다(부른 쪽이 오늘·어제 숫자를 넘긴다).
    static func outcome(_ text: String, reason: AssistantRequestRoute.Reason, summary: AssistantDaySummary?, now: Date,
                        calendar: Calendar = .autoupdatingCurrent, language: MapHomeLanguage) -> Outcome {
        switch reason {
        case .expense: return expense(text, now: now, language: language)
        case .plan: return plan(text, now: now, calendar: calendar, language: language)
        case .shortSummary: return .answer(sentence(summary, yesterday: asksYesterday(text), language: language))
        default: return .unsupported(language.text("이건 기기에서 바로 하지 못해요.", "This can't be done on the device yet."))
        }
    }

    // MARK: 지출

    static func expense(_ text: String, now: Date, language: MapHomeLanguage) -> Outcome {
        let found: LedgerMemoAmount.Found?
        switch LedgerSpokenExpense.parse(text) {
        case .found(let draft):
            found = .init(amount: draft.amount, currency: draft.currency, kind: draft.kind, title: draft.title)
        case .ambiguous:
            return .unsupported(language.text("한 결제의 금액과 내용을 정확하게 말해 주세요.", "Tell me one payment and its exact amount."))
        case .unrecognized:
            found = LedgerMemoAmount.find(cleaned(text))
        }
        guard let found else {
            return .unsupported(language.text("기기에서는 금액을 읽지 못했어요. 「커피 4500원」처럼 말해 주세요.",
                                              "Couldn't read the amount on this device. Try \"coffee 4,500 won\"."))
        }
        let category: LedgerCategory = found.kind == .income ? .other : LedgerCategory.guess(found.title)
        let entry = LedgerEntry(occurredAt: now, amount: found.amount, currency: found.currency, kind: found.kind, category: category,
                                title: found.title, source: .assistant)
        let command = AssistantCommand(id: "app-\(UUID().uuidString.prefix(12))", action: .addExpense(entry), source: "ai_command")
        let amount = amountText(found.amount, currency: found.currency, language: language)
        let title = found.title
        let question = found.kind == .income
            ? language.text("「\(title)」 \(amount) 수입으로 넣을까요?", "Add \"\(title)\" \(amount) as income?")
            : language.text("「\(title)」 \(amount) 지출로 넣을까요?", "Add \"\(title)\" \(amount) as an expense?")
        return .propose(command, question: question)
    }

    static func amountText(_ amount: Double, currency: String, language: MapHomeLanguage) -> String {
        let number = amount.rounded() == amount ? Int(saturating: amount).formatted() : amount.formatted(.number.precision(.fractionLength(0...2)))
        guard currency == "KRW" else { return "\(number) \(currency)" }
        return language.text("\(number)원", "₩\(number)")
    }

    // MARK: 일정

    static func plan(_ text: String, now: Date, calendar: Calendar, language: MapHomeLanguage) -> Outcome {
        guard let draft = ShareScheduleParser.parse(cleaned(text), now: now, calendar: calendar) else {
            return .unsupported(language.text("기기에서는 날짜와 시각을 읽지 못했어요. 「내일 3시 치과 일정」처럼 말해 주세요.",
                                              "Couldn't read the date and time on this device. Try \"dentist plan tomorrow at 3\"."))
        }
        let title = draft.title.isEmpty ? language.text("일정", "Plan") : draft.title
        let end = draft.start.addingTimeInterval(TimeInterval(draft.durationMinutes * 60))
        let command = AssistantCommand(id: "app-\(UUID().uuidString.prefix(12))", action: .addSchedule(title: title, start: draft.start, end: end, note: nil),
                                       source: "ai_command")
        var format = Date.FormatStyle(date: .abbreviated, time: .shortened)
        format.timeZone = calendar.timeZone
        let when = draft.start.formatted(format)
        return .propose(command, question: language.text("「\(title)」을 \(when)에 일정으로 넣을까요?", "Add \"\(title)\" to your plan at \(when)?"))
    }

    /// 명령 말꼬리(「기록해 줘」·「넣어 줘」·「추가해 줘」)를 떼서 이름에 남지 않게 한다.
    static func cleaned(_ text: String) -> String {
        var out = text
        for tail in ["기록해 줘", "기록해줘", "넣어 줘", "넣어줘", "추가해 줘", "추가해줘", "등록해 줘", "등록해줘", "알려 줘", "알려줘"] {
            out = out.replacingOccurrences(of: tail, with: " ")
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: 짧은 요약

    /// 숫자만으로 만든 한 줄: 걸음·지출·수입·잠·많이 한 대분류 3개.
    static func sentence(_ summary: AssistantDaySummary?, yesterday: Bool, language: MapHomeLanguage) -> String {
        guard let summary, !summary.isEmpty else {
            return language.text("아직 정리할 기록이 없어요.", "Nothing recorded to sum up yet.")
        }
        var parts: [String] = []
        if let steps = summary.steps { parts.append(language.text("걸음 \(steps.formatted())", "\(steps.formatted()) steps")) }
        if let spent = summary.expenseKRW { parts.append(language.text("지출 \(spent.formatted())원", "Spent ₩\(spent.formatted())")) }
        if let income = summary.incomeKRW { parts.append(language.text("수입 \(income.formatted())원", "Income ₩\(income.formatted())")) }
        if let sleep = summary.sleepMinutes { parts.append(language.text("잠 \(duration(sleep, language: language))", "Sleep \(duration(sleep, language: language))")) }
        parts += summary.categories.prefix(3).map { "\($0.title) \(duration($0.minutes, language: language))" }
        let head = yesterday ? language.text("어제", "Yesterday") : language.text("오늘", "Today")
        return "\(head): " + parts.joined(separator: " · ")
    }

    /// 수단 하나의 하루 이동.
    struct Movement: Equatable {
        var mode: TravelMode
        var meters: Double
        var seconds: TimeInterval
    }

    /// 거리는 하루 카드와 같은 합계, 시간은 그날 안에 걸친 이동 구간을 수단별로 더한 값.
    static func movements(_ travel: [TravelSegment], day: TimeSpan) -> [Movement] {
        var seconds: [TravelMode: TimeInterval] = [:]
        for segment in travel {
            let overlap = min(segment.span.end, day.end).timeIntervalSince(max(segment.span.start, day.start))
            if overlap > 0 { seconds[segment.mode, default: 0] += overlap }
        }
        let inDay = travel.filter { $0.span.start < day.end && $0.span.end > day.start }
        return MapHomeDayTravelSummary.entries(from: inDay).map {
            Movement(mode: $0.mode, meters: $0.meters, seconds: seconds[$0.mode] ?? 0)
        }
    }

    static func movementSentence(_ movements: [Movement], movingSeconds: TimeInterval, yesterday: Bool, language: MapHomeLanguage, metric: LiveMovementIntent.Metric? = nil) -> String {
        let head = yesterday ? language.text("어제", "Yesterday") : language.text("오늘", "Today")
        let meters = movements.reduce(0) { $0 + $1.meters }
        guard meters > 0 || movingSeconds >= 60 else {
            return language.text("\(head) 이동 기록이 아직 없어요.", "\(head): no movement recorded yet.")
        }
        var parts: [String] = []
        if movingSeconds >= 60 {
            let time = duration(Int(movingSeconds / 60), language: language)
            parts.append(language.text("이동 시간 \(time)", "Moving \(time)"))
        }
        if meters > 0 {
            let distance = AppRegion.current.distanceText(meters: meters)
            parts.append(language.text("이동 거리 \(distance)", "Distance \(distance)"))
        }
        if metric == .distance, parts.count == 2 { parts.reverse() }
        let modes = movements.map { movement in
            let title = language.runtimeText(movement.mode.summaryKoreanTitle, movement.mode.summaryEnglishTitle)
            let distance = AppRegion.current.distanceText(meters: movement.meters)
            return movement.seconds >= 60
                ? "\(title) \(distance) \(duration(Int(movement.seconds / 60), language: language))"
                : "\(title) \(distance)"
        }
        let detail = modes.isEmpty ? "" : " (\(modes.joined(separator: ", ")))"
        return "\(head): " + parts.joined(separator: " · ") + detail
    }

    static func duration(_ minutes: Int, language: MapHomeLanguage) -> String {
        let hours = minutes / 60, rest = minutes % 60
        guard hours > 0 else { return language.text("\(rest)분", "\(rest)m") }
        return rest == 0 ? language.text("\(hours)시간", "\(hours)h") : language.text("\(hours)시간 \(rest)분", "\(hours)h \(rest)m")
    }
}
