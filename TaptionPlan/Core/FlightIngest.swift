import Foundation
import Observation
import TaptionRouteEngine
import TaptionPlanStore

/// 항공 알림 한 건을 읽어 여행 일정 칸에 반영한다(FLT1119A01). 읽기만 하고 결제·예약·취소는 하지 않는다.
/// 모호하면(후보 2개 이상) 자동으로 붙이지 않고 묻는다. 이름·예약번호는 기기 안에서만 쓰고 로그·오류 문구에 남기지 않는다.
enum FlightIngest {
    nonisolated static func isMarketing(_ text: String) -> Bool {
        FlightAlertText.isMarketing(text)
    }

    /// 한 번 처리한 결과.
    enum Reply: Equatable {
        /// 카드를 만들거나 기존 카드에 붙였다.
        case attached(created: Int, merged: Int)
        /// 어느 카드에 붙일지 사용자가 골라야 한다.
        case needsConfirmation(Confirmation)
        /// 항공편 알림으로 읽지 못했다.
        case unreadable
        /// 그 날짜에 맞는 여행이 없다. 글은 기기 안 보관함에 두었다가 여행이 생기면 다시 시도한다.
        case noTrip
        /// 붙일 카드가 없어 보류했다(체크인·현장 안내·지연 글은 새 카드를 만들지 않는다).
        case deferred
        /// 편명으로 조회하려 했지만 시간표를 받지 못했다.
        case lookupFailed
        /// 여행 부가 예약(eSIM·숙소·면세점)을 준비물 카드로 넣었다.
        case prepAdded(created: Int, updated: Int)
        /// 항공편이 아닌 공유 글을 기기 안에서 읽어 일정으로 넣었다.
        case planAdded
        /// 기기에서 못 읽어 연결된 AI에게 맡겼다.
        case sentToAI
        /// AI 연결이 없어 메모로 남겼다.
        case savedAsMemo
        /// 기차·버스·배 카드를 만들거나(created) 기존 카드의 시각·상태를 고쳤다(TRN1120A01). `kind`는 `train`·`bus`·`ferry`.
        case rideAttached(kind: String, created: Bool)
        /// 불확실한 지상·해상 이동 알림을 기기 안에 보관했다.
        case rideNeedsReview
        /// 숙소 칸을 만들거나(created) 상태를 고쳤다(STAY1120A01). `cancelled`면 취소로 표시했다.
        case stayAttached(created: Bool, cancelled: Bool)
    }

    struct Candidate: Equatable, Identifiable {
        var cardID: String
        var title: String
        var dateText: String
        var id: String { cardID }
    }

    /// 사용자에게 묻는 내용. `text`는 원문이라 다시 처리할 때만 쓰고 화면·로그에 보이지 않는다.
    struct Confirmation: Equatable, Identifiable {
        var id = UUID()
        var text: String
        var candidates: [Candidate]
        /// 새 카드로 만들 수 있는가(안내형은 만들 수 없다).
        var allowsNew: Bool
        var receivedAt: Date? = nil
    }

    /// 계획 결과(순수 계산): 새로 만들 카드, 바뀐 카드, 엔진이 돌려준 결과들.
    struct Plan: Equatable {
        var newCards: [FlightCard]
        var updatedCards: [FlightCard]
        var outcomes: [FlightMergeOutcome]
    }

    nonisolated static let newPrefix = "new-"

    /// 글 → 반영할 것. `onlyCards`가 있으면 그 카드들만 후보로 본다(확인 팝업에서 고른 뒤 다시 처리할 때, 빈 배열이면 새로 만든다).
    nonisolated static func plan(
        alert: FlightAlert, items: [TravelTripItem], onlyCards: [String]? = nil, receivedAt: Date, calendar: Calendar, source: FlightFieldSource
    ) -> Plan {
        let all = items.compactMap(FlightCardMapping.card(from:))
        let cards = onlyCards.map { ids in all.filter { ids.contains($0.id) } } ?? all
        var counter = 0
        let result = FlightAlertMerge.apply(alert, to: cards, receivedAt: receivedAt, calendar: calendar, source: source, makeID: {
            counter += 1
            return newPrefix + String(counter)
        })
        let before = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        let newCards = result.cards.filter { before[$0.id] == nil }
        let updated = result.cards.filter { card in before[card.id].map { $0 != card } ?? false }
        return Plan(newCards: newCards, updatedCards: updated, outcomes: result.outcomes)
    }

    /// 후보 카드를 화면에 보일 글로.
    nonisolated static func candidates(_ ids: [String], items: [TravelTripItem]) -> [Candidate] {
        ids.compactMap { id in
            guard let split = FlightCardMapping.split(cardID: id),
                  let item = items.first(where: { $0.tripID == split.tripID && $0.itemID == split.itemID }), let card = FlightCardMapping.card(from: item) else { return nil }
            return Candidate(cardID: id, title: item.title, dateText: card.date ?? "")
        }
    }

    /// 날짜(`YYYY-MM-DD`)를 덮는 여행 하나. 앞뒤 하루는 봐 준다(밤 비행·시차). 여럿이면 가장 먼저 시작하는 것, 없으면 nil.
    nonisolated static func trip(on date: String?, in trips: [TravelTrip]) -> TravelTrip? {
        guard let date, TravelTripDay.components(date) != nil else { return nil }
        let covering = trips.filter { trip in
            guard TravelTripDay.components(trip.startDay) != nil, TravelTripDay.components(trip.endDay) != nil else { return false }
            let before = TravelTripDay.days(from: trip.startDay, to: date) ?? -99
            let after = TravelTripDay.days(from: date, to: trip.endDay) ?? -99
            return before >= -1 && after >= -1
        }
        return covering.sorted { $0.startDay < $1.startDay }.first
    }

    /// 시간표를 물을 공항과 방향. 출발 공항의 출발편을 먼저, 그다음 도착 공항의 도착편. 모르는 공항은 묻지 않는다.
    nonisolated static func lookupQueries(origin: String?, destination: String?) -> [(airport: String, direction: FlightLookup.Direction)] {
        var queries: [(airport: String, direction: FlightLookup.Direction)] = []
        if let origin { queries.append((origin, .dep)) }
        if let destination { queries.append((destination, .arr)) }
        return queries
    }

    /// 알림 글이 항공·기차·버스·배 알림(또는 여행 부가 예약)으로 읽히는가. 붙여넣기 경로가 여행 JSON 가져오기와 가르는 데 쓴다.
    /// 기차·버스·배는 `RideParser`가 읽는다(TRN1120A01 D-3-4: 이름·시그니처는 그대로).
    static func looksLikeFlightAlert(_ text: String, now: Date = .now) -> Bool {
        if RideParser.parse(text) != nil || RideParser.looksLikeNotice(text) { return true }
        if StayParser.parse(text) != nil { return true }
        if case .alert = FlightAlertParser.parse(text, receivedAt: now) { return true }
        return false
    }

    // MARK: 결과 문구(단축어 답변·붙여넣기 안내)

    static func message(for reply: Reply, language: MapHomeLanguage = .current) -> String {
        switch reply {
        case .attached(let created, let merged):
            if created > 0, merged > 0 { return language.text("항공편 카드를 만들고 붙였어요.", "Created and attached the flight cards.") }
            return created > 0 ? language.text("항공편 카드를 만들었어요.", "Created the flight card.") : language.text("카드에 붙였어요.", "Attached to the card.")
        case .needsConfirmation: return language.text("어느 카드인지 확인해 주세요.", "Please confirm which card this belongs to.")
        case .unreadable: return language.text("항공편 알림으로 읽지 못했어요.", "Could not read this as a flight notice.")
        case .noTrip: return language.text("그 날짜의 여행이 없어요. 여행을 만든 뒤 다시 열면 이어서 붙일게요.", "No trip covers that date. Create the trip and reopen the app to attach it.")
        case .deferred: return language.text("붙일 카드가 없어 보류했어요.", "No card to attach it to, so it is on hold.")
        case .lookupFailed: return language.text("편명으로 시간표를 찾지 못했어요. 직접 넣어 주세요.", "Could not find the timetable for that flight. Please add it manually.")
        case .prepAdded: return language.text("여행 준비물 카드로 넣었어요.", "Added it as a trip prep card.")
        case .planAdded: return language.text("일정으로 넣었어요.", "Added it to your schedule.")
        case .sentToAI: return language.text("AI에게 일정으로 만들어 달라고 맡겼어요. 메모 › AI에서 볼 수 있어요.", "Asked your AI to turn it into a plan. See Memo › AI.")
        case .savedAsMemo: return language.text("AI 연결이 없어 메모로 남겼어요.", "No AI connection, so it was saved as a memo.")
        case .rideNeedsReview:
            return language.text("이동 알림을 기기에 보관했어요. 예약 내용과 출발 시각을 확인한 뒤 여행에 넣어 주세요.", "The transport notice is saved on this device. Check the booking and departure time before adding it to your trip.")
        case .rideAttached(let kind, let created):
            let name = TripImportItem.Kind(rawValue: kind)?.planName ?? kind
            return created ? language.text("\(name) 카드를 만들었어요.", "Created the \(name.lowercased()) card.")
                : language.text("\(name) 카드의 시각·상태를 고쳤어요.", "Updated the \(name.lowercased()) card.")
        case .stayAttached(let created, let cancelled):
            if cancelled { return language.text("숙소 예약을 취소로 표시했어요.", "Marked the stay as canceled.") }
            return created ? language.text("숙소 일정을 만들었어요.", "Created the stay in your plan.") : language.text("숙소 일정을 고쳤어요.", "Updated the stay.")
        }
    }
}

/// 마지막 처리 결과를 화면에 알리는 곳(붙여넣기 배너가 보여 준다). 원문은 들고 있지 않는다.
@MainActor
@Observable
final class FlightAlertCenter {
    static let shared = FlightAlertCenter()
    private(set) var message: String?
    private(set) var hasRideReview = false
    var confirmation: FlightIngest.Confirmation?
    /// 편명 없는 항공권 결제(확신도 ②). 사용자가 고르기 전에는 일정에 아무것도 넣지 않는다. 메모리에만 둔다.
    var draft: FlightFareDraft?

    func offer(_ draft: FlightFareDraft) { self.draft = draft }

    func say(_ text: String) { message = text; hasRideReview = false }

    func show(_ reply: FlightIngest.Reply) {
        hasRideReview = reply == .rideNeedsReview
        if case .needsConfirmation(let request) = reply { confirmation = request; message = nil; return }
        message = FlightIngest.message(for: reply)
    }

    func clearMessage() { message = nil; hasRideReview = false }
}

extension AppModel {
    /// 항공 알림 글을 반영한다. `onlyCards`는 확인 팝업에서 고른 카드(빈 배열 = 새로 만들기).
    @MainActor
    func ingestFlightAlert(
        _ raw: String, source: FlightFieldSource = .paste, onlyCards: [String]? = nil, now: Date = .now, calendar: Calendar = .autoupdatingCurrent, reviewingRide: Bool = false
    ) async -> FlightIngest.Reply {
        // 기차·버스·배 예약이면 그쪽으로(열차 번호·버스·여객선 낱말이 있을 때만 — 항공 알림은 여기서 걸리지 않는다).
        if let ride = RideParser.parse(raw) { return await ingestRide(ride, raw: raw, onlyCards: onlyCards, now: now, calendar: calendar, reviewing: reviewingRide) }
        if RideParser.looksLikeNotice(raw) {
            FlightInbox.stash(raw, now: now, needsRideReview: true)
            return .rideNeedsReview
        }
        // 숙박 예약(체크인~체크아웃)이면 일정의 숙소 칸으로(STAY1120A01). 날짜를 못 읽은 숙소 글은 전처럼 준비물 카드로 간다.
        if let stay = StayParser.parse(raw), StayParser.period(stay, now: now, calendar: calendar) != nil {
            return await ingestStay(stay, raw: raw, now: now, calendar: calendar)
        }
        guard case .alert(let alert) = FlightAlertParser.parse(raw, receivedAt: now) else { return .unreadable }
        if alert.kind == .travelExtra { return await applyTravelExtra(alert, now: now, calendar: calendar, raw: raw) }
        return await ingestParsedFlightAlert(alert, raw: raw, source: source, onlyCards: onlyCards, stashesWithoutTrip: true, now: now, calendar: calendar)
    }

    /// 읽은 알림을 반영한다. 결제 문자에서 만든 알림은 원문을 다시 읽으면 승인 날짜가 탑승일로 잡히므로 보관함에 넣지 않는다.
    @MainActor
    func ingestParsedFlightAlert(
        _ alert: FlightAlert, raw: String, source: FlightFieldSource, onlyCards: [String]? = nil, stashesWithoutTrip: Bool,
        now: Date, calendar: Calendar
    ) async -> FlightIngest.Reply {
        let items = snapshot.settings.travelTripItems ?? []
        let plan = FlightIngest.plan(alert: alert, items: items, onlyCards: onlyCards, receivedAt: now, calendar: calendar, source: source)
        // 모호하면 아무것도 바꾸지 않고 묻는다.
        for outcome in plan.outcomes {
            if case .needsConfirmation(let ids) = outcome {
                let allowsNew = alert.kind == .bookingNotice || alert.kind == .itinerary || alert.kind == .airlineNameBody
                return .needsConfirmation(.init(text: raw, candidates: FlightIngest.candidates(ids, items: items), allowsNew: allowsNew))
            }
        }
        var created = 0, merged = 0, noTrip = false, lookupFailed = false
        for card in plan.newCards {
            if await createTripFlight(card: card) { created += 1 } else { noTrip = true }
        }
        for card in plan.updatedCards where await updateTripFlight(card: card) { merged += 1 }
        for outcome in plan.outcomes {
            guard case .lookupNeeded(let flight, let date, let origin, let destination) = outcome else { continue }
            if await createFromLookup(flight: flight, date: date, origin: origin, destination: destination) { created += 1 } else { lookupFailed = true }
        }
        if created + merged > 0 {
            // 지연 글이면 예약 갱신 뒤 바로 알린다(앱을 닫아 두었을 때도 단축어로 알림이 온다).
            let delayedCards = plan.updatedCards.filter { $0.currentDelayMinutes > 0 }
            if !delayedCards.isEmpty, snapshot.settings.notificationsEnabled { await flightBriefingTask?.value }
            for card in delayedCards where snapshot.settings.notificationsEnabled {
                guard let ids = FlightCardMapping.split(cardID: card.id),
                      let item = (snapshot.settings.travelTripItems ?? []).first(where: { $0.tripID == ids.tripID && $0.itemID == ids.itemID }),
                      let briefing = FlightBriefingPolicy.delayBriefing(item: item, delayMinutes: card.currentDelayMinutes, now: now) else { continue }
                await FlightBriefingScheduler.shared.notifyDelay(briefing)
            }
            return .attached(created: created, merged: merged)
        }
        if noTrip {
            if stashesWithoutTrip { FlightInbox.stash(raw, now: now) }
            return .noTrip
        }
        if lookupFailed { return .lookupFailed }
        return .deferred
    }

    /// 새 카드를 그 날짜의 여행에 넣는다. 맞는 여행이 없거나 일정 칸을 만들 수 없으면 false.
    @MainActor
    private func createTripFlight(card: FlightCard) async -> Bool {
        guard let trip = FlightIngest.trip(on: card.date, in: snapshot.settings.travelTrips ?? []), let schedule = FlightCardMapping.schedule(for: card) else { return false }
        guard let itemID = await addTripItem(
            tripID: trip.id, kind: .flight, title: FlightCardMapping.title(for: card), start: schedule.start, end: schedule.end,
            offsetSeconds: schedule.startOffsetSeconds, endOffsetSeconds: schedule.endOffsetSeconds, place: card.destination.flatMap(FlightPlacement.arrivalPlace)
        ) else { return false }
        var items = snapshot.settings.travelTripItems ?? []
        guard let index = items.firstIndex(where: { $0.tripID == trip.id && $0.itemID == itemID }) else { return true }
        FlightCardMapping.apply(card, to: &items[index])
        snapshot.settings.travelTripItems = items
        return await persist()
    }

    /// 기존 일정 칸에 카드 값을 쓴다. 시각이 바뀌었으면 시작·끝(길이는 유지)과 일상 쪽 계획 기록도 함께 옮긴다.
    @MainActor
    @discardableResult
    func updateTripFlight(card: FlightCard) async -> Bool {
        guard acceptsDataMutation(), let ids = FlightCardMapping.split(cardID: card.id) else { return false }
        var items = snapshot.settings.travelTripItems ?? []
        guard let index = items.firstIndex(where: { $0.tripID == ids.tripID && $0.itemID == ids.itemID }) else { return false }
        FlightCardMapping.apply(card, to: &items[index])
        if card.time != nil, let schedule = FlightCardMapping.schedule(for: card), schedule.start != items[index].start {
            let length = items[index].end.timeIntervalSince(items[index].start)
            items[index].start = schedule.start
            items[index].end = schedule.start.addingTimeInterval(max(60, length))
            items[index].startOffsetSeconds = schedule.startOffsetSeconds
        }
        snapshot.settings.travelTripItems = items
        let item = items[index]
        return await updateTripItem(tripID: item.tripID, itemID: item.itemID, kind: .flight, title: item.title, start: item.start, end: item.end)
    }

    /// 편명·날짜와 글에 적힌 공항으로 시간표를 찾아 카드를 만든다. 공항을 모르거나 못 찾으면 false.
    @MainActor
    private func createFromLookup(flight: String, date: String, origin: String?, destination: String?) async -> Bool {
        for query in FlightIngest.lookupQueries(origin: origin, destination: destination) {
            let direction = query.direction
            guard case .found(let result) = await FlightLookup.fetch(.schedule, airport: query.airport, day: date, direction: direction, flight: flight),
                  let row = result.flights.first(where: { $0.flight == flight }),
                  let draft = FlightPlacement.draft(from: row, day: date, direction: direction),
                  let trip = FlightIngest.trip(on: date, in: snapshot.settings.travelTrips ?? []) else { continue }
            let id = await addTripItem(
                tripID: trip.id, kind: .flight, title: draft.title, start: draft.start, end: draft.end,
                offsetSeconds: draft.startOffsetSeconds, endOffsetSeconds: draft.endOffsetSeconds, place: draft.arrivalPlace, flight: draft.fields
            )
            if id != nil { return true }
        }
        return false
    }

    /// 확인 팝업에서 고른 뒤 다시 처리한다. `cardID`가 nil이면 새 카드로 만든다.
    @MainActor
    func resolveFlightConfirmation(_ request: FlightIngest.Confirmation, attachTo cardID: String?) async -> FlightIngest.Reply {
        await ingestFlightAlert(request.text, source: .paste, onlyCards: cardID.map { [$0] } ?? [], now: request.receivedAt ?? .now)
    }
}

extension AppModel {
    /// 항공권 결제 문자로 비행 카드를 자동으로 만든다(FLT1125A01, C-9-8 ①: 편명 + 탑승일 + 출발 공항).
    /// 그 날을 덮는 여행이 없으면 I절대로 여행을 하나 만든다(설정에서 끌 수 있음). 만든 카드의 (여행, 일정) 번호, 아니면 nil.
    /// 되돌린 결제는 다시 만들지 않는다. 같은 결제가 다시 와도 가격이 붙은 카드가 있으면 `FlightFare.match`가 그 카드를 쓴다.
    @MainActor
    func autoAddFlight(fromPayment text: String, expenseID: String, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) async -> (tripID: String, itemID: String)? {
        await autoAddFlight(fromPayment: [text], expenseID: expenseID, now: now, calendar: calendar)
    }

    /// 같은 결제의 글 여럿(문자+알림)을 합쳐 읽는다(C-9-2).
    @MainActor
    func autoAddFlight(fromPayment texts: [String], expenseID: String, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) async -> (tripID: String, itemID: String)? {
        let text = texts.joined(separator: "\n")
        guard acceptsDataMutation(), !FlightAutoCard.isRejected(expenseID), let boarding = FlightFare.boarding(in: texts),
              let day = boarding.date.resolved(reference: now, calendar: calendar) else { return nil }
        let dayKey = String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
        if FlightIngest.trip(on: dayKey, in: snapshot.settings.travelTrips ?? []) == nil,
           await !extendAutomaticTrip(toDay: dayKey, leavingFrom: FlightAutoCard.cityNames(airport: boarding.origin)) {
            guard FlightAutoCard.autoTripEnabled(), await createAutomaticTrip(day: dayKey, destination: boarding.destination ?? boarding.origin) else { return nil }
        }
        let before = Set((snapshot.settings.travelTripItems ?? []).map { "\($0.tripID)|\($0.itemID)" })
        let segment = FlightAlertSegment(flight: boarding.flight, origin: boarding.origin, destination: boarding.destination,
                                         date: FlightAlertDate(year: day.year, month: day.month, day: day.day), time: boarding.time)
        let alert = FlightAlert(kind: .itinerary, segments: [segment])
        guard case .attached = await ingestParsedFlightAlert(alert, raw: text, source: .message, stashesWithoutTrip: false, now: now, calendar: calendar) else { return nil }
        let created = (snapshot.settings.travelTripItems ?? []).first { $0.isFlight && !before.contains("\($0.tripID)|\($0.itemID)") }
            ?? (snapshot.settings.travelTripItems ?? []).first { $0.isFlight && $0.flightNumber?.uppercased() == boarding.flight && $0.fareExpenseID == nil }
        return created.map { ($0.tripID, $0.itemID) }
    }

    /// 돌아오는 편이면 자동 여행의 기간을 늘린다(I-2-1, 늘리기만 한다). 앱이 만든 여행(`nameIsAutomatic` 있음) 가운데
    /// 그 도시(`regionName`)에서 떠나는 날보다 먼저 시작하고 30일 안이며 아직 그날까지 덮지 않는 것. 자동 이름이면 박·일을 다시 센다.
    /// 사용자가 이름을 고친 여행은 기간만 늘리고 이름은 그대로. 늘렸으면 true.
    @MainActor
    func extendAutomaticTrip(toDay day: String, leavingFrom cityNames: [String]) async -> Bool {
        guard acceptsDataMutation(), FlightAutoCard.autoTripEnabled(), !cityNames.isEmpty else { return false }
        var trips = snapshot.settings.travelTrips ?? []
        let candidates = trips.indices.filter { index in
            let trip = trips[index]
            guard trip.nameIsAutomatic != nil, let region = trip.regionName, cityNames.contains(region),
                  let sinceStart = TravelTripDay.days(from: trip.startDay, to: day), (1...30).contains(sinceStart),
                  let beyondEnd = TravelTripDay.days(from: trip.endDay, to: day), beyondEnd > 0 else { return false }
            return true
        }
        // 가장 늦게 시작한 여행(가까운 것)에 붙인다.
        guard let index = candidates.max(by: { trips[$0].startDay < trips[$1].startDay }) else { return false }
        return await stretchAutomaticTrip(trips[index].id, toDay: day)
    }

    /// 앱이 만든 여행의 끝 날을 늘린다(줄이지 않음). 자동 이름이면 박·일을 다시 센다. 늘렸으면 true.
    @MainActor
    @discardableResult
    func stretchAutomaticTrip(_ tripID: String, toDay day: String) async -> Bool {
        var trips = snapshot.settings.travelTrips ?? []
        guard acceptsDataMutation(), let index = trips.firstIndex(where: { $0.id == tripID }), trips[index].nameIsAutomatic != nil,
              (TravelTripDay.days(from: trips[index].endDay, to: day) ?? 0) > 0 else { return false }
        trips[index].endDay = day
        if trips[index].nameIsAutomatic == true, let region = trips[index].regionName, let nights = TravelTripDay.days(from: trips[index].startDay, to: day) {
            let others = trips.enumerated().filter { $0.offset != index }.map(\.element.title)
            trips[index].title = FlightAutoCard.tripTitle(city: region, nights: nights, existing: others, language: .current)
        }
        snapshot.settings.travelTrips = trips
        let saved = await persist()
        if saved { TaptionDiagnosticsLog.record("auto_trip_extended", fields: [:]) }
        return saved
    }

    /// 예약으로 여행을 만든다(I-1·I-2): 「도착지 당일」, 기간은 탑승일 하루(끝 미정 — 사용자가 늘릴 수 있다). 이름은 자동 표시.
    @MainActor
    func createAutomaticTrip(day: String, destination: String) async -> Bool {
        guard let airport = FlightAirportCatalog.airport(destination) else { return false }
        let language = MapHomeLanguage.current
        let full = language == .korean ? airport.nameKo : airport.nameEn
        let city = full.split(separator: " ").first.map(String.init) ?? full
        let trips = snapshot.settings.travelTrips ?? []
        var trip = TravelTrip(
            id: UUID().uuidString, title: FlightAutoCard.tripTitle(city: city, nights: 0, existing: trips.map(\.title), language: language),
            startDay: day, endDay: day, countryCode: airport.country, regionName: city,
            latitude: airport.latitude, longitude: airport.longitude, timeZoneID: airport.timeZone
        )
        trip.nameIsAutomatic = true
        let saved = await saveTravelTrip(trip)
        if saved { TaptionDiagnosticsLog.record("flight_auto_trip", fields: ["country": airport.country]) }
        return saved
    }

    /// 자동으로 넣은 카드를 한 번에 되돌린다(C-9-6): 일정 칸을 지우고 그 결제는 다시 자동으로 넣지 않는다. 지출은 남는다.
    @MainActor
    func undoAutomaticFlight(_ item: TravelTripItem) async -> Bool {
        guard FlightAutoCard.isAutomatic(item) else { return false }
        if let expense = item.fareExpenseID { FlightAutoCard.reject(expense) }
        return await deleteTripItem(tripID: item.tripID, itemID: item.itemID)
    }
}

/// 여행이 아직 없어 붙이지 못한 알림 글을 기기 안에 잠깐 둔다(최대 20건, 30일). 서버·백업으로 가지 않는다.
enum FlightInbox {
    static let key = "flightInboxPending"
    static let maximum = 20
    static let lifetime: TimeInterval = 30 * 86_400

    struct Entry: Codable, Equatable {
        var text: String
        var at: Date
        var needsRideReview: Bool? = nil
    }

    static func pending(_ defaults: UserDefaults = .standard) -> [Entry] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    static func stash(_ text: String, now: Date = .now, defaults: UserDefaults = .standard, needsRideReview: Bool = false) {
        var list = pending(defaults).filter { now.timeIntervalSince($0.at) < lifetime }
        let existing = list.first(where: { $0.text == text })
        list.removeAll { $0.text == text }
        list.append(Entry(text: text, at: existing?.needsRideReview == true ? (existing?.at ?? now) : now,
                          needsRideReview: needsRideReview || existing?.needsRideReview == true ? true : nil))
        store(Array(list.suffix(maximum)), defaults: defaults)
    }

    private static func store(_ entries: [Entry], defaults: UserDefaults) {
        if entries.isEmpty { defaults.removeObject(forKey: key) }
        else if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
    }

    static func remove(_ text: String, defaults: UserDefaults = .standard) {
        let list = pending(defaults)
        let remaining = list.filter { $0.text != text }
        guard remaining.count != list.count else { return }
        store(remaining, defaults: defaults)
    }

    /// 앱이 열릴 때 다시 시도한다. 붙은 글은 지우고, 아직 여행이 없는 글은 남긴다.
    @MainActor
    static func drain(into model: AppModel, now: Date = .now, defaults: UserDefaults = .standard) async {
        guard model.isBootstrapped else { return }
        let list = pending(defaults).filter { now.timeIntervalSince($0.at) < lifetime }
        defaults.removeObject(forKey: key)
        guard !list.isEmpty else { return }
        var review: FlightIngest.Reply?
        for entry in list {
            if entry.needsRideReview == true {
                stash(entry.text, now: entry.at, defaults: defaults, needsRideReview: true)
                review = FlightShareIntake.better(review, .rideNeedsReview)
                continue
            }
            // 같은 글이 다시 못 붙으면 `ingestFlightAlert`가 보관함에 다시 넣는다.
            let reply = await model.ingestFlightAlert(entry.text, source: .intent, now: entry.at)
            if case .needsConfirmation = reply { review = FlightShareIntake.better(review, reply) }
            if case .rideNeedsReview = reply { review = FlightShareIntake.better(review, reply) }
        }
        if let review { FlightAlertCenter.shared.show(review) }
    }
}

/// 항공권 결제 문자에서 탑승편을 읽는다(FLT1125A01, C-9-3·C-9-8 ①). 승인 날짜는 탑승일이 아니다:
/// 편명 **뒤에** 처음 나오는 날짜만 탑승일로 보고, 없으면 nil(지출일로 대신하지 않는다). 공항은 코드(GMP)나 도시 이름(김포)으로.
extension FlightFare {
    struct Boarding: Equatable, Sendable {
        var flight: String
        var date: FlightAlertDate
        var time: FlightAlertTime?
        var origin: String
        var destination: String?
    }

    /// 편명·탑승일·출발 공항이 다 있으면 자동 카드를 만들 수 있다(확신도 ①). 하나라도 없으면 nil.
    static func boarding(in text: String) -> Boarding? { boarding(in: [text]) }

    /// 같은 결제가 문자와 앱 알림으로 따로 온 글들(C-9-2). 칸마다 처음 읽힌 값을 쓰고 빈 칸만 다른 글로 채운다.
    /// 탑승일은 편명이 든 글에서 편명 뒤 날짜만(편명 없는 글의 날짜는 승인일일 수 있다). 공항은 편명 든 글이 먼저.
    static func boarding(in texts: [String]) -> Boarding? {
        var flight: String?, date: FlightAlertDate?, time: FlightAlertTime?
        var anchored: [String] = [], loose: [String] = []
        for text in texts {
            guard let number = flightNumber(in: text), let range = flightRange(in: text, flight: number) else {
                for code in airports(in: text) where !loose.contains(code) { loose.append(code) }
                continue
            }
            let tail = String(text[range.upperBound...])
            if flight == nil { flight = number }
            guard number == flight else { continue }
            if date == nil, let (found, after) = firstDate(in: tail) { date = found; time = firstTime(in: after) }
            for code in airports(in: tail) where !anchored.contains(code) { anchored.append(code) }
        }
        let route = anchored.count >= 2 ? anchored : anchored + loose.filter { !anchored.contains($0) }
        guard let flight, let date, let origin = route.first else { return nil }
        return Boarding(flight: flight, date: date, time: time, origin: origin, destination: route.dropFirst().first)
    }

    /// 원문에서 편명이 놓인 자리(`KE1201`·`KE 1201`).
    static func flightRange(in text: String, flight: String) -> Range<String.Index>? {
        let code = NSRegularExpression.escapedPattern(for: String(flight.prefix(2)))
        let digits = String(flight.dropFirst(2))
        return text.range(of: "(?i)\(code)\\s?\(digits)(?![0-9])", options: .regularExpression)
    }

    /// 가장 앞의 날짜(`2026-12-20`·`12월 20일`·`12/20`)와 그 뒤 글.
    static func firstDate(in text: String) -> (FlightAlertDate, Substring)? {
        let patterns: [(String, (Substring, Substring, Substring?) -> FlightAlertDate?)] = [
            (#"(\d{4})[-./](\d{1,2})[-./](\d{1,2})"#, { y, m, d in FlightAlertDate(year: Int(y), month: Int(m) ?? 0, day: Int(d ?? "") ?? 0) }),
            (#"(\d{1,2})월\s?(\d{1,2})일"#, { m, d, _ in FlightAlertDate(month: Int(m) ?? 0, day: Int(d) ?? 0) }),
            (#"(?<![\d/])(\d{1,2})/(\d{1,2})(?![\d/])"#, { m, d, _ in FlightAlertDate(month: Int(m) ?? 0, day: Int(d) ?? 0) }),
        ]
        var best: (FlightAlertDate, Range<String.Index>)?
        for (pattern, make) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let whole = Range(match.range, in: text) else { continue }
            func group(_ i: Int) -> Substring? { i < match.numberOfRanges ? Range(match.range(at: i), in: text).map { text[$0] } : nil }
            guard let a = group(1), let b = group(2), let date = make(a, b, group(3)),
                  (1...12).contains(date.month), (1...31).contains(date.day) else { continue }
            if best == nil || whole.lowerBound < best!.1.lowerBound { best = (date, whole) }
        }
        return best.map { ($0.0, text[$0.1.upperBound...]) }
    }

    static func firstTime(in text: Substring) -> FlightAlertTime? {
        let value = String(text)
        guard let range = value.range(of: #"(?<!\d)([01]?\d|2[0-3]):([0-5]\d)(?!\d)"#, options: .regularExpression) else { return nil }
        let parts = value[range].split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? FlightAlertTime(hour: parts[0], minute: parts[1]) : nil
    }

    /// 글에 나오는 공항(코드나 도시 이름) 차례대로, 같은 공항은 한 번.
    static func airports(in text: String) -> [String] {
        var found: [String] = []
        for token in text.components(separatedBy: CharacterSet.letters.inverted) where token.count >= 2 {
            let airport = token.count == 3 && token == token.uppercased() ? FlightAirportCatalog.airport(token) : FlightAirportCatalog.airport(city: token)
            if let code = airport?.code, !found.contains(code) { found.append(code) }
        }
        return found
    }
}

/// 확신도 ② 초안(C-9-8): 편명은 없고 항공사·노선이 읽힌 항공권 결제. 「추가할까요?」에 답하기 전에는 일정에 넣지 않는다.
struct FlightFareDraft: Equatable, Identifiable, Sendable {
    var expenseID: String
    var amount: Int
    var currency: String
    var exactAmount: Double?
    /// 항공사 두 글자(`7C`).
    var airline: String
    var origin: String
    var destination: String
    /// 탑승일로 보이는 날(`YYYY-MM-DD`). 모르면 nil.
    var day: String?
    var id: String { expenseID }
}

extension FlightFare {
    struct DraftRoute: Equatable, Sendable {
        var airline: String
        var origin: String
        var destination: String
        var date: FlightAlertDate?
    }

    /// 편명이 어느 글에도 없고, 항공권 결제로 읽히며 항공사와 공항 둘이 있을 때만(②). 편명이 있으면 ①의 몫이라 nil.
    static func draftRoute(in texts: [String]) -> DraftRoute? {
        guard !texts.isEmpty, texts.allSatisfy({ flightNumber(in: $0) == nil }),
              case let .flight(airline?) = classify(texts.joined(separator: "\n")) else { return nil }
        var route: [String] = []
        for text in texts { for code in airports(in: text) where !route.contains(code) { route.append(code) } }
        guard route.count >= 2 else { return nil }
        return DraftRoute(airline: airline, origin: route[0], destination: route[1], date: texts.lazy.compactMap(boardingGuess(in:)).first)
    }

    /// 편명 없는 글에서 탑승일로 보이는 날. 바로 뒤에 시각이 붙은 날짜(`11/29 10:03`)는 승인 시각이라 건너뛴다.
    static func boardingGuess(in text: String) -> FlightAlertDate? {
        var rest = text
        while let (date, after) = firstDate(in: rest) {
            let head = after.drop { $0 == " " }
            if head.range(of: #"^([01]?\d|2[0-3]):[0-5]\d"#, options: .regularExpression) == nil { return date }
            rest = String(after)
        }
        return nil
    }
}

extension AppModel {
    /// 결제 → ② 초안. 되돌린 결제나 읽지 못한 글이면 nil.
    func flightFareDraft(texts: [String], expense: FlightFare.Expense, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> FlightFareDraft? {
        guard !FlightAutoCard.isRejected(expense.id), let route = FlightFare.draftRoute(in: texts) else { return nil }
        let day = route.date?.resolved(reference: now, calendar: calendar).map { String(format: "%04d-%02d-%02d", $0.year, $0.month, $0.day) }
        return FlightFareDraft(expenseID: expense.id, amount: expense.amount, currency: expense.currency, exactAmount: expense.exactAmount,
                               airline: route.airline, origin: route.origin, destination: route.destination, day: day)
    }

    /// 초안을 넣을 여행: 그 날을 덮는 여행, 없으면 I절대로 자동 여행을 만든다(`created`). 탑승일을 모르면 nil.
    @MainActor
    func tripForFlightDraft(_ draft: FlightFareDraft) async -> (trip: TravelTrip, created: Bool)? {
        guard let day = draft.day else { return nil }
        if let trip = FlightIngest.trip(on: day, in: snapshot.settings.travelTrips ?? []) { return (trip, false) }
        if await extendAutomaticTrip(toDay: day, leavingFrom: FlightAutoCard.cityNames(airport: draft.origin)),
           let trip = FlightIngest.trip(on: day, in: snapshot.settings.travelTrips ?? []) { return (trip, false) }
        let before = Set((snapshot.settings.travelTrips ?? []).map(\.id))
        guard FlightAutoCard.autoTripEnabled(), await createAutomaticTrip(day: day, destination: draft.destination),
              let trip = (snapshot.settings.travelTrips ?? []).first(where: { !before.contains($0.id) }) else { return nil }
        return (trip, true)
    }

    /// 초안에서 고른 편에 결제 금액을 붙인다(출처는 결제 문자, 자동 추가 아님 — 사용자가 골랐다).
    @MainActor
    @discardableResult
    func attachDraftFare(_ draft: FlightFareDraft, tripID: String, itemID: String) async -> Bool {
        await attachFare(tripID: tripID, itemID: itemID, amount: draft.amount, currency: draft.currency, source: "paymentText", expenseID: draft.expenseID,
                         exactAmount: draft.exactAmount)
    }
}
