import CryptoKit
import Foundation
import TaptionPlanCore
import TaptionPlanStore

/// 하루 기록에 더하는 루틴·여행·수면 칸(AIR1110A03). 공유 수준이 「보내지 않음」이면 하루 기록째 보내지 않는다.
/// 좌표·주소는 넣지 않는다.
extension AssistantActivityDay {
    /// 그날에 걸친 루틴. `id`로 `updateGoal`·`deleteGoal`을 고른다. 날짜는 끝 날짜를 포함한다.
    struct Goal: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var start: String
        var end: String
    }

    struct Trip: Codable, Equatable, Sendable {
        struct Item: Codable, Equatable, Sendable {
            var stopId: String?
            var itemId: String?
            var title: String
            var order: Int?
            var start: String?
            var end: String?
            var status: String
        }

        /// 직접 만든 여행 일정은 null.
        var tripId: String?
        var items: [Item]
    }

    /// 수면 기록. `recordId`로 `updateSleep`을 고른다.
    struct Sleep: Codable, Equatable, Sendable {
        var recordId: String
        var start: String
        var end: String
        var minutes: Int
        var source: String
    }

    /// 가계부 기록(LED1110A01). 금액과 통화, 원화 환산. 장소·낸 사람·메모는 보내지 않는다.
    struct Expense: Codable, Equatable, Sendable {
        var id: String
        var time: String
        var title: String
        var category: String
        var kind: String
        var amount: Double
        var currency: String
        var amountKRW: Double?
    }

    /// 이 달 예산과 지금까지 쓴 돈(PLN1111A01 제안 4, T0 읽기). 오늘 날짜에만 싣는다.
    struct Budget: Codable, Equatable, Sendable {
        var month: String
        var amountKRW: Double
        var spentKRW: Double
    }

    /// 앱이 분류하지 못한 시간(아무 기록도 덮지 않은 틈). `classifyUnconfirmed`가 그 시각으로 채운다. 10분 넘는 것만.
    struct Unconfirmed: Codable, Equatable, Sendable {
        var start: String
        var end: String
        var minutes: Int
    }
}

extension AssistantActivityBuilder {
    static let goalLimit = 50
    static let tripLimit = 100

    static func addExtras(to result: inout AssistantActivityDay, _ input: AssistantActivityInput, day: TimeSpan, stamp: Stamp) {
        let goals = input.goals
            .filter { GoalRecordPolicy.isGoal($0) && $0.span.end > day.start && $0.span.start < day.end }
            .sorted { $0.span.start < $1.span.start }
            .prefix(goalLimit)
            .map { plan in
                AssistantActivityDay.Goal(
                    id: plan.id.uuidString, title: String(plan.title.prefix(200)),
                    start: stamp.date(plan.span.start), end: stamp.date(plan.span.end.addingTimeInterval(-1))
                )
            }
        if !goals.isEmpty { result.goals = Array(goals) }
        let trips = tripGroups(input, day: day, stamp: stamp)
        if !trips.isEmpty { result.trips = trips }
        let sleep = input.actuals
            .filter { $0.categoryID == "sleep" && $0.endedAt != nil }
            .compactMap { actual -> AssistantActivityDay.Sleep? in
                guard let span = actual.span(asOf: input.now).intersection(with: day), span.duration >= 60 else { return nil }
                let whole = actual.span(asOf: input.now)
                return AssistantActivityDay.Sleep(
                    recordId: actual.id.uuidString, start: stamp.instant(whole.start), end: stamp.instant(whole.end),
                    minutes: Int((whole.duration / 60).rounded()), source: isUserRecord(actual) ? "user" : "auto"
                )
            }
            .sorted { $0.start < $1.start }
        if !sleep.isEmpty { result.sleep = sleep }
        let expenses = input.ledger
            .filter { $0.occurredAt >= day.start && $0.occurredAt < day.end }
            .sorted { $0.occurredAt < $1.occurredAt }
            .prefix(memoLimit)
            .map {
                AssistantActivityDay.Expense(
                    id: $0.id.uuidString, time: stamp.instant($0.occurredAt), title: String($0.title.prefix(60)), category: $0.category.rawValue,
                    kind: $0.kind.rawValue, amount: $0.amount, currency: $0.currency, amountKRW: $0.amountKRW
                )
            }
        if !expenses.isEmpty { result.expenses = Array(expenses) }
        if let budget = input.budget, input.calendar.isDate(input.day, inSameDayAs: input.now) { result.budget = budget }
        // 아무 기록도 덮지 않은 틈만(화면의 미확인과 같은 계산). 사용자가 가린 기록은 기록이 있는 시간이라 틈이 아니다.
        let until = min(day.end, input.now)
        if until > day.start {
            let unconfirmed = ReviewCoverageEngine.unconfirmedRecords(actuals: input.actuals, in: [TimeSpan(start: day.start, end: until)], asOf: input.now)
                .compactMap { gap -> AssistantActivityDay.Unconfirmed? in
                    let span = gap.span(asOf: input.now)
                    guard span.duration >= unconfirmedMinimum else { return nil }
                    return AssistantActivityDay.Unconfirmed(
                        start: stamp.instant(span.start), end: stamp.instant(span.end), minutes: Int((span.duration / 60).rounded())
                    )
                }
                .sorted { $0.start < $1.start }
                .prefix(goalLimit)
            if !unconfirmed.isEmpty { result.unconfirmed = Array(unconfirmed) }
        }
    }

    static let unconfirmedMinimum: TimeInterval = 10 * 60

    /// 그날의 여행 핀과, 핀 없이 시간만 있는 여행 일정을 여행 번호로 묶는다.
    private static func tripGroups(_ input: AssistantActivityInput, day: TimeSpan, stamp: Stamp) -> [AssistantActivityDay.Trip] {
        let stops = TravelPlanSchedule.stops(on: day.start, in: input.tripStops, calendar: input.calendar)
        var groups: [String?: [AssistantActivityDay.Trip.Item]] = [:]
        var order: [String?] = []
        func add(_ tripID: String?, _ item: AssistantActivityDay.Trip.Item) {
            if groups[tripID] == nil { order.append(tripID) }
            groups[tripID, default: []].append(item)
        }
        var covered = Set<String>()
        for stop in stops.prefix(tripLimit) {
            let linked = input.tripItems.first { $0.tripID == stop.tripID && $0.itemID == stop.itemID && stop.itemID != nil }
            if let itemID = stop.itemID, let tripID = stop.tripID { covered.insert("\(tripID)|\(itemID)") }
            add(stop.tripID, .init(
                stopId: stop.id.uuidString, itemId: stop.itemID, title: String(stop.title.prefix(200)), order: stop.order,
                start: linked.map { stamp.instant($0.start) }, end: linked.map { stamp.instant($0.end) },
                status: TripItemStatus(raw: stop.status).rawValue
            ))
        }
        for item in input.tripItems where item.end > day.start && item.start < day.end && !covered.contains("\(item.tripID)|\(item.itemID)") {
            add(item.tripID, .init(
                stopId: nil, itemId: item.itemID, title: String(item.title.prefix(200)), order: nil,
                start: stamp.instant(item.start), end: stamp.instant(item.end), status: TripItemStatus(raw: item.status).rawValue
            ))
        }
        return order.map { AssistantActivityDay.Trip(tripId: $0, items: Array((groups[$0] ?? []).prefix(tripLimit))) }
    }
}

/// 앱 상태(ACX1112A01). AI가 `GET /app`(MCP `get_app_state`)으로 읽는다: 설정, 가계부 이 달 합계·예산·최근 기록,
/// 확인 필요, 받은 결제 문자, 결제 문자 규칙. 번호는 가리고, 좌표·백업 비밀번호·연결 키는 담지 않는다.
/// iOS 단축어 자동화가 있는지·켜졌는지는 앱이 알 수 없어 담지 않는다(받은 문자 수와 마지막 시각만).
struct AssistantAppState: Codable, Equatable, Sendable {
    struct Settings: Codable, Equatable, Sendable {
        var language: String
        var theme: String?
        var mapStyle: String
        var display: [String: Bool]
        var shareLevel: String
        var retentionDays: Int
        var aiConnections: Int
        /// 사용자가 꺼 둔 AI 동작.
        var actionsOff: [String]
        /// 앱에 「BOKKI 결제」 자동화 링크가 들어 있는가.
        var paymentShortcutLink: Bool
        var paymentTexts: Int
        var lastPaymentTextAt: String?
        /// NTF1112A01: 결제 앱 알림 자동화 링크가 있는가, 문자 자동화가 넘기는 낱말(하나라도 들면 넘어옴).
        var paymentAlertLink: Bool?
        var paymentTriggerWords: [String]?
        /// ACB1112A01: 통행료 차종과 급여 방식(정했을 때만).
        var tollVehicle: String?
        var salaryMode: String?
        /// ACC1112A01: `setSetting`으로 바꿀 수 있는 설정의 지금 값. 급여 금액도 담는다(PAY1112A01).
        var values: [String: String]?
        /// ACT1114A07: 결제 알림을 보낸 앱마다의 스위치, 넣지 않을 낱말, 직접 넣은 환율(1단위 = 원). 없으면 칸째 뺀다.
        var paymentSources: [PaymentSource]?
        var skipWords: [String]?
        var fxRates: [String: Double]?
        /// ACT1114A09: 내 정류장(장소 이름 공유 수준에서만, 좌표 없음), 하루 카드 항목·알림 시각, 켜 둔 알림, 화랑이 장식. 없으면 칸째 뺀다.
        var myStops: [MyStop]?
        var dayCard: DayCard?
        var alertsOn: [String]?
        var outfit: Outfit?
        /// RMN1114A22: 지도 활동마다의 지금 색(기본 분류 id + 사용자 분류 UUID). `setMapActivityColor`의 대상이다.
        var mapColors: [MapColor]?
        /// SET1204A01: 사용자가 「AI에게 맡긴 일」에서 켠 일(`AssistantAIJob`). 주기 실행 때 이것만 한다.
        var aiJobs: [String]? = nil
    }

    struct MapColor: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var color: String
        var custom: Bool
    }

    struct MyStop: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: String
        var floor: Int?
    }

    struct DayCard: Codable, Equatable, Sendable {
        var items: [String]
        var time: String
    }

    struct Outfit: Codable, Equatable, Sendable {
        var owned: [String]
        var worn: [String]
    }

    struct PaymentSource: Codable, Equatable, Sendable {
        var name: String
        var expense: Bool
        var income: Bool
    }

    struct Entry: Codable, Equatable, Sendable {
        var id: String
        var time: String
        var title: String
        var category: String
        var kind: String
        var amount: Double
        var currency: String
        var amountKRW: Double?
        var canceled: Bool
        var source: String
        /// 여행 장부에 든 기록이면 그 장부 id(ACT1114A07).
        var tripId: String?
        /// 여행 지출의 환불로 이은 수입이면 원래 지출 id(TRP1214A01). 없으면 칸째 뺀다.
        var refundOf: String? = nil
        /// 결제 수단(cash|card, TRP1215A01). 지정된 값만 싣는다.
        var paymentMethod: String? = nil
    }

    struct Ledger: Codable, Equatable, Sendable {
        var month: String
        var budgetKRW: Double?
        var spentKRW: Double
        var incomeKRW: Double
        var ownAccounts: [String]
        var entries: [Entry]
        /// TBG1112A01: 여행 장부. 동행 이름은 담지 않는다. 없으면 칸째 뺀다.
        var trips: [TripLedger]?
    }

    struct TripLedger: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var start: String
        var end: String
        var budgetKRW: Double?
        /// 내 몫(지금까지 든 돈).
        var myCostKRW: Double
        /// 정산하면 일상으로 돌아올 돈(−면 더 보낼 돈).
        var leftoverKRW: Double
        var ended: Bool
    }

    struct Review: Codable, Equatable, Sendable {
        var id: String
        var reason: String
        var receivedAt: String
        var time: String
        var title: String
        var category: String
        var kind: String
        var amount: Double
        var currency: String
    }

    struct Inbox: Codable, Equatable, Sendable {
        var id: String
        var receivedAt: String
        var outcome: String
        var message: String
        var text: String
    }

    struct Rule: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: String
        var pattern: String
    }

    /// 등록한 장소(ACA1112A01). 좌표·주소는 담지 않고 자리가 정해졌는지만 알린다.
    struct Place: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: String
        var radius: Int
        var autoRecord: Bool
        var located: Bool
        /// 정해 둔 층(ACT1114A09). 없으면 칸째 뺀다.
        var floor: Int?
    }

    /// 여행 하나(ACB1112A01). 날짜를 정하지 않은 여행은 `wishDays`만 있다. 좌표는 담지 않는다.
    struct Trip: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var start: String?
        var end: String?
        var wishDays: Int?
        var country: String?
        var region: String?
        var currency: String?
    }

    struct Category: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var color: String
        var icon: String
        var hidden: Bool
        var custom: Bool
    }

    var format = "bokki-app"
    var version = 1
    var retentionDays: Int
    var updatedAt: String?
    var timeZone: String
    var settings: Settings
    var ledger: Ledger
    var review: [Review]
    var inbox: [Inbox]
    var rules: [Rule]
    /// 비면 칸째 뺀다. 장소는 「머문 곳 이름과 시각」 공유 수준에서만.
    var places: [Place]?
    var categories: [Category]?
    var trips: [Trip]?
    /// 여행별 전체 계획(TAR1204A01). 비면 칸째 뺀다. `get_trip`이 하나씩 내준다.
    var tripPlans: [TripPlan]? = nil
    /// HND1112A01: 앱이 등록을 제안하는 자리(장소 이름 공유 수준에서만, 좌표 없음)와 차 오디오 기기 이름.
    var placeSuggestion: PlaceSuggestion?
    var carAudio: CarAudio?

    struct PlaceSuggestion: Codable, Equatable, Sendable {
        var id: String
        var name: String?
        var visits: Int
    }

    struct CarAudio: Codable, Equatable, Sendable {
        var registered: [String]
        var pending: [String]
    }

    /// ACT1114A07: 답을 기다리는 탑승 후보(장소 이름 공유 수준에서만). 역·정류장 이름과 시각만, 좌표는 담지 않는다.
    var boarding: [Boarding]?

    struct Boarding: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: String
        var mode: String
        var start: String
        var end: String
    }
}

/// 앱 상태를 중계 서버에 올린다. 하루 기록을 올린 뒤 함께 돌고, 바뀌었을 때만(또는 20시간마다) 보낸다.
@MainActor
enum AssistantAppStateSync {
    static let hashKey = "assistantAppStateHash"
    private static let awaitingDeletion = "pending-clear"

    private static func clearState(master: String, defaults: UserDefaults, env: AssistantRegistration.Environment) async -> Bool {
        guard let previous = defaults.string(forKey: hashKey) else { return true }
        guard env.secrets.read(.master) == master,
              await RelayCall("/app", method: "DELETE").send(token: master, env: env).isSuccess,
              env.secrets.read(.master) == master, defaults.string(forKey: hashKey) == previous else { return false }
        defaults.removeObject(forKey: hashKey)
        defaults.removeObject(forKey: sentAtKey)
        return true
    }
    static let sentAtKey = "assistantAppStateSentAt"
    static let entryLimit = 100
    static let inboxTextLimit = 300
    static let bodyLimit = 60_000
    static let resendAfter: TimeInterval = 20 * 3_600

    /// 재료. 앱에서 모으고, 시험은 직접 만든다.
    struct Input {
        var now: Date
        var calendar: Calendar
        var language: String
        var mapStyle: MapDisplayStyle
        var display: [String: Bool]
        var shareLevel: AssistantShareLevel
        var retentionDays: Int
        var aiConnections: Int
        var actionsOff: [AssistantActionKind]
        var paymentShortcutLink: Bool
        var paymentAlertLink: Bool = false
        /// 이체 짝 기록을 뺀 가계부 기록.
        var entries: [LedgerEntry]
        var budgetKRW: Double?
        var spentKRW: Double
        var incomeKRW: Double
        var ownAccounts: [String]
        var review: [LedgerReviewStore.Item]
        /// 여행 장부(TBG1112A01). `entries`와 함께 정산을 계산한다.
        var ledgerTrips: [LedgerTrip] = []
        /// 여행 장부의 정산에 쓰는 기록 전체(이체 짝 기록 포함).
        var tripEntries: [LedgerEntry] = []
        /// 지갑 요약(`get_trip` spend)에 쓰는 환전·되팔기 기록(TAR1215A01).
        var exchanges: [LedgerExchange] = []
        var exchangeSales: [LedgerExchangeSale] = []
        var inbox: [PaymentInbox.Item]
        var rules: [LedgerMessageRules.Rule]
        var places: [FrequentPlace] = []
        var categories: [CategoryDefinition] = []
        var trips: [TravelTrip] = []
        /// 여행 일정 전체(TAR1204A01). 여행별 계획을 만든다.
        var tripItems: [TravelTripItem] = []
        /// 일정마다 실제 기록과 견준 결과(`AssistantTripPlans.results`).
        var tripResults: [String: String] = [:]
        /// 여행별 계획에 없던 방문(`AssistantTripPlans.compare`).
        var tripUnplanned: [String: [AssistantAppState.TripPlan.Unplanned]] = [:]
        /// 이동 수단이 실제 기록과 다른 일정 열쇠(`AssistantTripPlans.modeDiffers`, TAR1215A02).
        var tripModeDiffers: Set<String> = []
        var placeSuggestion: FrequentPlaceSuggestion?
        var registeredCarAudio: [String] = []
        var pendingCarAudio: [String] = []
        var tollVehicle: String?
        var salaryMode: String?
        var settingValues: [String: String] = [:]
        var paymentSources: [PaymentAlertSources.Source] = []
        var skipWords: [String] = []
        var fxRates: [String: Double] = [:]
        var boarding: [TransitBoardingCandidate] = []
        var myStops: [UserTransitLocation] = []
        var dayCard: AssistantAppState.DayCard?
        var alertsOn: [String]?
        var outfit: AssistantAppState.Outfit?
        var mapColors: [AssistantAppState.MapColor] = []
        var aiJobs: [AssistantAIJob] = AssistantAIJob.allCases.filter(\.startsOn)
    }

    /// REV1117A02: 제안 id에 좌표를 담아 내보내지 않는다. 지금 id는 좌표 해시이고(HOF1118A01), 옛 꼴이면 같은 해시로 바꾼다.
    static func suggestionID(_ id: String) -> String { FrequentPlaceSuggestion.stableID(migrating: id) }

    static func make(_ input: Input) -> AssistantAppState {
        let stamp = AssistantActivityBuilder.Stamp(calendar: input.calendar)
        let mask = { (text: String, limit: Int) in String(AITaskQueue.mask(text).prefix(limit)) }
        var state = AssistantAppState(
            retentionDays: input.retentionDays, timeZone: input.calendar.timeZone.identifier,
            settings: .init(
                language: input.language, theme: AssistantCommandParser.themes.first { $0.style == input.mapStyle }?.name,
                mapStyle: input.mapStyle.rawValue, display: input.display, shareLevel: input.shareLevel.rawValue,
                retentionDays: input.retentionDays, aiConnections: input.aiConnections, actionsOff: input.actionsOff.map(\.rawValue),
                paymentShortcutLink: input.paymentShortcutLink, paymentTexts: input.inbox.count,
                lastPaymentTextAt: input.inbox.map(\.receivedAt).max().map(stamp.instant),
                paymentAlertLink: input.paymentAlertLink, paymentTriggerWords: input.paymentShortcutLink ? BokkiPaymentShortcut.triggerWords : nil,
                tollVehicle: input.tollVehicle, salaryMode: input.salaryMode,
                values: input.settingValues.isEmpty ? nil : input.settingValues,
                paymentSources: input.paymentSources.isEmpty ? nil : input.paymentSources.prefix(PaymentAlertSources.sharedLimit).map {
                    .init(name: mask($0.name, 40), expense: $0.expense, income: $0.income)
                },
                skipWords: input.skipWords.isEmpty ? nil : input.skipWords.prefix(PaymentAlertSources.skipWordLimit).map { mask($0, 20) },
                fxRates: input.fxRates.isEmpty ? nil : input.fxRates,
                myStops: input.shareLevel == .visits && !input.myStops.isEmpty ? input.myStops.prefix(AssistantCatalogLimits.places).map {
                    .init(id: $0.id.uuidString, name: mask($0.name, AssistantCatalogLimits.placeName), kind: $0.kind.rawValue, floor: $0.floor)
                } : nil,
                dayCard: input.dayCard, alertsOn: input.alertsOn, outfit: input.outfit,
                mapColors: input.mapColors.isEmpty ? nil : input.mapColors.map { .init(id: $0.id, name: mask($0.name, 20), color: $0.color, custom: $0.custom) },
                aiJobs: input.aiJobs.map(\.rawValue)
            ),
            ledger: .init(
                month: LedgerBook.monthKey(input.now, calendar: input.calendar), budgetKRW: input.budgetKRW,
                spentKRW: input.spentKRW, incomeKRW: input.incomeKRW, ownAccounts: input.ownAccounts.prefix(LedgerOwnAccounts.limit).map { mask($0, 30) },
                entries: input.entries.sorted { $0.occurredAt > $1.occurredAt }.prefix(entryLimit).map {
                    .init(
                        id: $0.id.uuidString, time: stamp.instant($0.occurredAt), title: mask($0.title, 60), category: $0.category.rawValue,
                        kind: $0.kind.rawValue, amount: $0.amount, currency: $0.currency, amountKRW: $0.amountKRW,
                        canceled: $0.canceledAt != nil, source: $0.source.rawValue, tripId: $0.tripID, refundOf: $0.refundOf?.uuidString,
                        paymentMethod: $0.paymentMethod?.rawValue
                    )
                },
                trips: input.ledgerTrips.isEmpty ? nil : input.ledgerTrips.prefix(AssistantCatalogLimits.places).map { trip in
                    let sheet = LedgerTripMath.sheet(trip, entries: input.tripEntries)
                    return .init(
                        id: trip.id, name: mask(trip.name, AssistantSetting.tripTitleLimit), start: stamp.date(trip.start), end: stamp.date(trip.end),
                        budgetKRW: trip.budgetKRW, myCostKRW: sheet.myCost, leftoverKRW: sheet.leftover,
                        ended: trip.hasEnded(asOf: input.now, calendar: input.calendar)
                    )
                }
            ),
            review: input.review.suffix(LedgerReviewStore.limit).map {
                .init(
                    id: $0.id.uuidString, reason: $0.reason.rawValue, receivedAt: stamp.instant($0.receivedAt), time: stamp.instant($0.entry.occurredAt),
                    title: mask($0.entry.title, 60), category: $0.entry.category.rawValue, kind: $0.entry.kind.rawValue,
                    amount: $0.entry.amount, currency: $0.entry.currency
                )
            },
            inbox: input.inbox.suffix(PaymentInbox.limit).map {
                .init(
                    id: $0.id.uuidString, receivedAt: stamp.instant($0.receivedAt), outcome: $0.outcome.rawValue,
                    // 받은 글 원문은 가장 높은 공유 수준(장소 이름까지)에서만 올린다(ACX1112A01, 대표 결정 2026-12-14).
                    message: mask($0.message, 200), text: input.shareLevel == .visits ? mask($0.text, inboxTextLimit) : ""
                )
            },
            rules: input.rules.suffix(LedgerMessageRules.limit).map {
                .init(id: $0.id.uuidString, name: mask($0.name, 40), kind: $0.kind.rawValue, pattern: mask($0.pattern, 300))
            },
            places: input.shareLevel == .visits && !input.places.isEmpty ? input.places.prefix(AssistantCatalogLimits.places).map {
                .init(
                    id: $0.id.uuidString, name: AssistantActivityBuilder.hasCoordinates($0.displayName) ? "" : mask($0.displayName, AssistantCatalogLimits.placeName), kind: $0.kind.rawValue,
                    radius: Int($0.radiusMeters.rounded()), autoRecord: $0.isAutomaticRecordingEnabled, located: $0.point != nil, floor: $0.floor
                )
            } : nil,
            categories: input.categories.isEmpty ? nil : input.categories.filter { $0.id != "unconfirmed" }.prefix(AssistantCatalogLimits.places).map {
                .init(id: $0.id, name: mask($0.name, 40), color: $0.lightHex, icon: $0.icon.rawValue, hidden: $0.isHidden, custom: !$0.isBuiltIn)
            },
            trips: input.trips.isEmpty ? nil : input.trips.prefix(AssistantCatalogLimits.places).map {
                .init(
                    id: $0.id, title: mask($0.title, AssistantSetting.tripTitleLimit), start: $0.startDay.isEmpty ? nil : $0.startDay,
                    end: $0.endDay.isEmpty ? nil : $0.endDay, wishDays: $0.isWish ? $0.wishDays : nil, country: $0.countryCode,
                    region: $0.regionName.map { mask($0, 40) }, currency: $0.currencyCode
                )
            },
            placeSuggestion: input.shareLevel == .visits ? input.placeSuggestion.map {
                .init(
                    id: Self.suggestionID($0.id), name: $0.suggestedName.flatMap { AssistantActivityBuilder.isAddressLike($0) ? nil : mask($0, AssistantCatalogLimits.placeName) },
                    visits: $0.visitCount
                )
            } : nil,
            carAudio: input.registeredCarAudio.isEmpty && input.pendingCarAudio.isEmpty ? nil
                : .init(registered: input.registeredCarAudio.prefix(20).map { mask($0, 60) }, pending: input.pendingCarAudio.prefix(20).map { mask($0, 60) }),
            boarding: input.shareLevel == .visits && !input.boarding.isEmpty ? input.boarding.prefix(AssistantBoardingCandidates.limit).map {
                .init(
                    id: AssistantBoardingCandidates.publicID($0), name: mask($0.name, 40), kind: $0.kind.rawValue,
                    mode: AssistantActivityBuilder.mode($0.mode), start: stamp.instant($0.span.start), end: stamp.instant($0.span.end)
                )
            } : nil
        )
        let plans = AssistantTripPlans.make(
            trips: input.trips, items: input.tripItems, today: stamp.date(input.now), results: input.tripResults,
            unplanned: input.tripUnplanned, modeDiffers: input.tripModeDiffers,
            ledgerTrips: input.ledgerTrips, entries: input.tripEntries,
            exchanges: input.exchanges, exchangeSales: input.exchangeSales, calendar: input.calendar, mask: mask
        )
        if !plans.isEmpty { state.tripPlans = plans }
        return state
    }

    /// 서버의 64KB 제한 안에 들도록 덜 급한 여행 계획부터 하나씩, 그다음 오래된 가계부 기록을 절반씩 덜어 낸다.
    static func body(_ state: AssistantAppState, limit: Int = bodyLimit) -> Data? {
        var value = state
        while true {
            guard let data = try? AssistantActivityUploadGate.encoder.encode(value) else { return nil }
            if data.count <= limit { return data }
            if var plans = value.tripPlans, !plans.isEmpty {
                plans.removeLast()
                value.tripPlans = plans.isEmpty ? nil : plans
                continue
            }
            guard !value.ledger.entries.isEmpty else { return nil }
            value.ledger.entries = Array(value.ledger.entries.prefix(value.ledger.entries.count / 2))
        }
    }

    /// `updatedAt`은 매번 바뀌므로 빼고 잰다.
    static func hash(_ state: AssistantAppState) -> String {
        var stable = state
        stable.updatedAt = nil
        let data = (try? AssistantActivityUploadGate.encoder.encode(stable)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func input(model: AppModel, preferences: AssistantPreferenceStore, now: Date, calendar: Calendar) async -> Input {
        let defaults = preferences.defaults, book = preferences.ledger
        await book.load()
        let month = LedgerBook.monthKey(now, calendar: calendar)
        let daily = book.entries(inMonth: month, calendar: calendar).filter(book.isDaily)
        // 여행에서 이 달에 쓴 내 몫도 이 달 지출이다(LTR1204A01).
        let monthSpan = calendar.dateInterval(of: .month, for: now)
        let tripSpent = monthSpan.map { book.tripRollups(from: $0.start, to: $0.end).reduce(0) { $0 + $1.amountKRW } } ?? 0
        // 어디에 갔는지에서 나온 값이라 공유 수준이 「방문까지」일 때만 만든다.
        let tripCompare = TravelFeature.isEnabled && AssistantShareLevel.current(defaults) == .visits ? AssistantTripPlans.compare(
            trips: model.snapshot.settings.travelTrips ?? [], items: model.snapshot.settings.travelTripItems ?? [],
            actuals: model.snapshot.actuals, now: now, calendar: calendar
        ) : nil
        return Input(
            now: now, calendar: calendar,
            language: preferences.value(AssistantPreferenceChange.languageKey) ?? AppLanguagePreference.automatic.rawValue,
            mapStyle: model.snapshot.settings.mapDisplayStyle,
            display: Dictionary(uniqueKeysWithValues: AssistantDisplayOption.allCases.map { ($0.rawValue, preferences.value($0.defaultsKey) != "false") }),
            shareLevel: AssistantShareLevel.current(defaults), retentionDays: AssistantRetention.current(defaults).rawValue,
            aiConnections: AssistantKeyLabels.connectionCount(defaults),
            actionsOff: AssistantActionKind.allCases.filter { !TravelFeature.allowsKind($0) || !AssistantActionToggles.isEnabled($0, defaults: defaults) },
            paymentShortcutLink: BokkiPaymentShortcut.hasAutomationLink, paymentAlertLink: BokkiPaymentShortcut.alertLink != nil,
            entries: book.entries.filter { $0.transfer == nil }, budgetKRW: book.budget(for: month)?.amountKRW,
            spentKRW: LedgerBook.total(daily, .expense) + tripSpent, incomeKRW: LedgerBook.total(daily, .income),
            ownAccounts: LedgerOwnAccounts.names(defaults), review: preferences.review.items,
            ledgerTrips: TravelFeature.isEnabled ? book.trips : [], tripEntries: TravelFeature.isEnabled ? book.entries : [],
            exchanges: book.exchanges, exchangeSales: book.exchangeSales,
            inbox: PaymentInbox.items(defaults, now: now), rules: LedgerMessageRules.rules(defaults),
            places: model.snapshot.settings.frequentPlaces, categories: model.snapshot.categories,
            trips: TravelFeature.isEnabled ? model.snapshot.settings.travelTrips ?? [] : [],
            tripItems: TravelFeature.isEnabled ? model.snapshot.settings.travelTripItems ?? [] : [],
            tripResults: tripCompare?.results ?? [:],
            tripUnplanned: tripCompare?.unplanned ?? [:],
            tripModeDiffers: tripCompare != nil ? AssistantTripPlans.modeDiffers(
                items: model.snapshot.settings.travelTripItems ?? [], travel: model.snapshot.travel
            ) : [],
            placeSuggestion: model.frequentPlaceSuggestion,
            registeredCarAudio: model.settings.registeredCarAudioNames,
            pendingCarAudio: model.settings.recentCarAudioNames.filter {
                !model.settings.registeredCarAudioNames.contains($0) && !model.settings.dismissedCarAudioNames.contains($0)
            },
            tollVehicle: AssistantSetting.tollVehicle.read(defaults),
            salaryMode: MapHomeSalaryPolicy.isAILinked(defaults) ? AssistantSetting.salaryMode.read(defaults) : nil,
            settingValues: Dictionary(uniqueKeysWithValues: AssistantSetting.allCases
                .filter { !$0.isSalary || MapHomeSalaryPolicy.isAILinked(defaults) }.compactMap { setting in
                (setting.isModelBacked ? setting.read(model: model) : setting.read(defaults)).map { (setting.rawValue, $0) }
            }),
            paymentSources: PaymentAlertSources.all(defaults), skipWords: PaymentAlertSources.skipWords(defaults),
            // 기한이 지난 직접 환율은 보이지 않는다(FXW1124A01).
            fxRates: LedgerManualRateWindow.active((defaults.dictionary(forKey: LedgerBook.manualRatesKey) as? [String: Double]) ?? [:],
                                                   until: LedgerBook.manualRateUntil(defaults), trips: book.trips, now: now, calendar: .current),
            boarding: AssistantBoardingCandidates.current,
            myStops: model.snapshot.settings.userTransitLocations,
            dayCard: .init(items: MapHomeCardMetricSelection.load(defaults), time: AssistantOperations.dayCardTime(defaults)),
            alertsOn: AssistantOperations.alertsOn(defaults),
            outfit: AssistantOperations.growthHistory(defaults).map { .init(owned: $0.season.accessories, worn: [$0.season.equippedHat, $0.season.equippedScarf, $0.season.equippedRibbon].compactMap { $0 }) },
            mapColors: AssistantOperations.mapColors(model),
            aiJobs: AssistantAIJob.enabled(defaults).filter(TravelFeature.allowsJob)
        )
    }

    static let aiCopiesClearedKey = "assistantAICopiesCleared"

    /// REV1117A02(대표 결정): 공유를 끄거나 사생활을 잠그면 AI 일 목록·메모 다듬기 서버 사본을 한 번 지운다.
    /// 기기의 다듬기 목록과 못 올린 일은 남겨, 다시 켜면 올린다.
    static func syncAICopies(sharing: Bool, master: String, defaults: UserDefaults, env: AssistantRegistration.Environment) async {
        guard !sharing else {
            guard defaults.bool(forKey: aiCopiesClearedKey) else { return }
            defaults.removeObject(forKey: aiCopiesClearedKey)
            await MemoPolishQueue.upload(env: env)
            await AITaskQueue.upload(env: env)
            return
        }
        guard !defaults.bool(forKey: aiCopiesClearedKey) else { return }
        let tasks = await RelayCall("/tasks", method: "DELETE", query: [URLQueryItem(name: "all", value: "1")]).send(token: master, env: env)
        let polish = await RelayCall("/polish", method: "DELETE").send(token: master, env: env)
        guard tasks.isSuccess, polish.isSuccess else { return }
        defaults.set(true, forKey: aiCopiesClearedKey)
        if !MemoPolishQueue.items(defaults).isEmpty { defaults.set(true, forKey: MemoPolishQueue.needsUploadKey) }
    }

    /// 공유를 껐으면 서버 사본을 한 번 지운다. 사생활 잠금 중에는 올리지 않는다.
    static func run(
        model: AppModel, defaults: UserDefaults = .standard, env: AssistantRegistration.Environment = .live, now: Date = .now
    ) async {
        guard let master = env.secrets.read(.master) else { return }
        let sharing = AITaskQueue.isSharing(.init(level: AssistantShareLevel.current(defaults), debug: false, locked: TaptionExternalPrivacyStore.isLocked))
        await syncAICopies(sharing: sharing, master: master, defaults: defaults, env: env)
        if AssistantShareLevel.current(defaults) == .off || defaults.string(forKey: hashKey) == awaitingDeletion {
            guard await clearState(master: master, defaults: defaults, env: env), AssistantShareLevel.current(defaults) != .off else { return }
        }
        let level = AssistantShareLevel.current(defaults)
        let retention = AssistantRetention.current(defaults)
        func permitted() -> Bool {
            !Task.isCancelled && !model.isAppLocked && !TaptionExternalPrivacyStore.isLocked &&
            level != .off && AssistantShareLevel.current(defaults) == level &&
            AssistantRetention.current(defaults) == retention && env.secrets.read(.master) == master &&
            !AssistantServerErase.isPending(defaults) && !defaults.bool(forKey: AssistantActivitySync.pendingClearKey)
        }
        guard permitted() else { return }
        let calendar = Calendar.autoupdatingCurrent
        let preferences: AssistantPreferenceStore = defaults.isAppSettings ? .live : .test(defaults)
        var state = make(await input(model: model, preferences: preferences, now: now, calendar: calendar))
        let tag = hash(state)
        let isFresh = now.timeIntervalSince1970 - defaults.double(forKey: sentAtKey) < resendAfter
        guard defaults.string(forKey: hashKey) != tag || !isFresh else { return }
        state.updatedAt = AssistantActivityBuilder.Stamp(calendar: calendar).instant(now)
        guard let payload = body(state), permitted(), state.settings.shareLevel == level.rawValue,
              state.settings.retentionDays == retention.rawValue else { return }
        let reply = await RelayCall("/app", method: "POST", body: payload).send(token: master, env: env)
        guard env.secrets.read(.master) == master, !AssistantServerErase.isPending(defaults) else { return }
        let reduced = AssistantShareLevel.isDowngrade(from: level, to: AssistantShareLevel.current(defaults))
            || AssistantRetention.current(defaults).rawValue < retention.rawValue
        if reduced {
            // 응답 유실 때도 서버가 이전 범위를 받았을 수 있다. 삭제가 실패하면 다음 동기화에서 재시도한다.
            defaults.set(awaitingDeletion, forKey: hashKey)
            _ = await clearState(master: master, defaults: defaults, env: env)
            return
        }
        guard reply.status == 201, permitted() else {
            if reply.status == 201 { defaults.set("refresh-required", forKey: hashKey) }
            return
        }
        defaults.set(tag, forKey: hashKey)
        defaults.set(now.timeIntervalSince1970, forKey: sentAtKey)
        if let plans = state.tripPlans, !plans.isEmpty {
            AITaskProducer.enqueueTrips(
                plans: plans, trips: model.snapshot.settings.travelTrips ?? [],
                today: AssistantActivityBuilder.Stamp(calendar: calendar).date(now),
                language: MapHomeLanguage.current, defaults: defaults
            )
        }
    }
}

/// AI가 읽는 여행 하나의 전체 계획(TAR1204A01, 대표 결정 2026-12-04 「AI 여행 읽기·부분 수정」).
/// 앱 상태(`AssistantAppState.tripPlans`)에 실어 올리고 서버의 `get_trip`이 하나씩 내준다. 좌표·예약 번호는 담지 않는다.
extension AssistantAppState {
    struct TripPlan: Codable, Equatable, Sendable {
        struct Item: Codable, Equatable, Sendable {
            var itemId: String
            var type: String
            var title: String
            /// 그곳 벽시계와 UTC 차(`2027-08-10T09:00+09:00`).
            var start: String
            var end: String
            var status: String
            /// 앞 일정에서 오는 이동 수단과 분.
            var mode: String?
            var minutes: Int?
            var plannedSpendKRW: Double?
            var parentItemId: String?
            var flightNumber: String?
            var from: String?
            var to: String?
            var note: String?
            /// `manual`이면 사용자가 손으로 넣은 일정이다. AI는 시키지 않으면 건드리지 않는다.
            var source: String?
            /// 실제 기록과 견준 결과(`done`·`late`·`skipped`·`underway`·`pending`). 그날 기록이 기기에 없으면 싣지 않는다.
            /// 계획이 아니라 기록에서 나온 값이라 판 번호(`revision`)에는 넣지 않는다.
            var result: String?
            /// 계획 이동 수단과 실제 이동 수단이 다를 때만 true(TAR1215A02). 판 번호에는 넣지 않는다.
            var modeDiffers: Bool? = nil
        }

        /// 일정에 연결되지 않은 여행 지출(TAR1215A02). 좌표 없이 시각·이름·금액만 싣는다.
        struct UnlinkedExpense: Codable, Equatable, Sendable {
            var entryId: String
            var date: String
            var time: String
            var title: String
            var amount: Double
            var currency: String
            var amountKRW: Double?
        }

        /// 계획에 없던 방문(TAR1204A03). 곳 이름과 시각만 싣고 좌표는 싣지 않는다.
        struct Unplanned: Codable, Equatable, Sendable {
            var date: String
            var start: String
            var end: String
            var title: String
        }

        /// 지갑·예산 요약(TAR1215A01, `LedgerTripWallet` 직결).
        struct Spend: Codable, Equatable, Sendable {
            struct Pocket: Codable, Equatable, Sendable {
                var currency: String
                var remainingCash: Double?
                var remainingCostKRW: Double?
                var spentCash: Double?
                var spentCard: Double?
                var averageRateKRW: Double?
            }

            var budgetKRW: Double?
            var myCostKRW: Double
            var leftoverKRW: Double?
            var cashSpentKRW: Double
            var cardSpentKRW: Double
            var cardRemainingKRW: Double?
            var pockets: [Pocket]?
        }

        /// 날별 빈 시간(TAR1215A01): 08:00~22:00 중 60분 이상 빈 구간.
        struct FreeSlot: Codable, Equatable, Sendable {
            var date: String
            var start: String
            var end: String
            var minutes: Int
        }

        var tripId: String
        /// 일정이 바뀌면 바뀌는 판 번호. AI가 두 번째로 고치기 전에 다시 읽게 한다.
        var revision: String
        var items: [Item]
        /// 기록에서 나온 값이라 판 번호에는 넣지 않는다. 없으면 싣지 않는다.
        var unplanned: [Unplanned]?
        /// 여행 장부 지갑 요약. 판 번호에는 넣지 않는다.
        var spend: Spend? = nil
        /// 날별 빈 시간. 판 번호에는 넣지 않는다.
        var freeSlots: [FreeSlot]? = nil
        /// 일정에 안 붙은 여행 지출(TAR1215A02). 판 번호에는 넣지 않는다.
        var unlinkedExpenses: [UnlinkedExpense]? = nil
    }
}

enum AssistantTripPlans {
    static let tripLimit = 12
    static let itemLimit = 300
    /// 끝난 지 이만큼 지난 여행의 계획은 올리지 않는다.
    static let pastDays = 30
    /// 여행 하나에 싣는 계획에 없던 방문 수.
    static let unplannedLimit = 30
    /// 여행 하나에 싣는 날별 빈 시간 상한.
    static let freeSlotLimit = 40
    /// 여행 하나에 싣는 일정 미연결 지출 상한(TAR1215A02).
    static let unlinkedExpenseLimit = 30

    /// 여행 중 → 다가오는 여행(가까운 것부터) → 최근에 끝난 여행 순서로 `tripLimit`개. 날짜를 정하지 않은 여행과 일정이 없는 여행은 뺀다.
    /// 뒤쪽일수록 덜 급하므로 크기를 줄일 때 뒤에서부터 덜어 낸다(`AssistantAppState.body`).
    static func make(
        trips: [TravelTrip], items: [TravelTripItem], today: String, results: [String: String] = [:],
        unplanned: [String: [AssistantAppState.TripPlan.Unplanned]] = [:],
        modeDiffers: Set<String> = [],
        ledgerTrips: [LedgerTrip] = [], entries: [LedgerEntry] = [],
        exchanges: [LedgerExchange] = [], exchangeSales: [LedgerExchangeSale] = [],
        calendar: Calendar = .autoupdatingCurrent,
        mask: (String, Int) -> String
    ) -> [AssistantAppState.TripPlan] {
        let byTrip: [String: [TravelTripItem]] = Dictionary(grouping: items, by: \.tripID)
        let ledgerByID = Dictionary(ledgerTrips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // (묶음, 날 수): 0 여행 중, 1 다가옴(시작까지), 2 지남(끝난 뒤).
        func rank(_ trip: TravelTrip) -> (group: Int, days: Int) {
            let end: String = max(trip.startDay, trip.endDay)
            if trip.startDay <= today, today <= end { return (0, 0) }
            if trip.startDay > today { return (1, TravelTripDay.days(from: today, to: trip.startDay) ?? 0) }
            return (2, TravelTripDay.days(from: end, to: today) ?? 0)
        }
        struct Ranked {
            let trip: TravelTrip
            let group: Int
            let days: Int
        }
        var ranked: [Ranked] = []
        for trip in trips {
            guard !trip.isWish, TravelTripDay.components(trip.startDay) != nil, byTrip[trip.id]?.isEmpty == false else { continue }
            let value = rank(trip)
            if value.group == 2, value.days > pastDays { continue }
            ranked.append(Ranked(trip: trip, group: value.group, days: value.days))
        }
        ranked.sort { (lhs: Ranked, rhs: Ranked) -> Bool in
            if lhs.group != rhs.group { return lhs.group < rhs.group }
            if lhs.days != rhs.days { return lhs.days < rhs.days }
            return lhs.trip.id < rhs.trip.id
        }
        var plans: [AssistantAppState.TripPlan] = []
        for entry in ranked.prefix(tripLimit) {
            var sorted: [TravelTripItem] = byTrip[entry.trip.id] ?? []
            sorted.sort { (lhs: TravelTripItem, rhs: TravelTripItem) -> Bool in
                lhs.start == rhs.start ? lhs.itemID < rhs.itemID : lhs.start < rhs.start
            }
            var rows: [AssistantAppState.TripPlan.Item] = []
            for row in sorted.prefix(itemLimit) { rows.append(item(from: row, mask: mask)) }
            let planRevision = revision(rows)
            for index in rows.indices {
                let key = resultKey(entry.trip.id, rows[index].itemId)
                rows[index].result = results[key]
                if modeDiffers.contains(key) { rows[index].modeDiffers = true }
            }
            var extra: [AssistantAppState.TripPlan.Unplanned] = []
            for visit in (unplanned[entry.trip.id] ?? []).prefix(unplannedLimit) {
                extra.append(.init(date: visit.date, start: visit.start, end: visit.end, title: mask(visit.title, 60)))
            }
            let spendSummary = ledgerByID[entry.trip.id].map {
                spend(trip: $0, preferredCurrency: entry.trip.currencyCode, entries: entries, exchanges: exchanges, sales: exchangeSales, calendar: calendar)
            }
            let slots = freeSlots(trip: entry.trip, items: sorted)
            let unlinked = unlinkedExpenses(trip: entry.trip, items: sorted, entries: entries, calendar: calendar, mask: mask)
            plans.append(AssistantAppState.TripPlan(
                tripId: entry.trip.id, revision: planRevision, items: rows, unplanned: extra.isEmpty ? nil : extra,
                spend: spendSummary, freeSlots: slots.isEmpty ? nil : slots,
                unlinkedExpenses: unlinked.isEmpty ? nil : unlinked
            ))
        }
        return plans
    }

    static func spend(
        trip: LedgerTrip, preferredCurrency: String?, entries: [LedgerEntry],
        exchanges: [LedgerExchange], sales: [LedgerExchangeSale], calendar: Calendar = .autoupdatingCurrent
    ) -> AssistantAppState.TripPlan.Spend {
        let sheet = LedgerTripMath.sheet(trip, entries: entries)
        let wallet = LedgerTripWallet.make(
            trip: trip, preferredCurrency: preferredCurrency,
            entries: entries, exchanges: exchanges, sales: sales, calendar: calendar
        )
        let pockets: [AssistantAppState.TripPlan.Spend.Pocket] = wallet.pockets.map { pocket in
            .init(
                currency: pocket.currency,
                remainingCash: pocket.remainingCash,
                remainingCostKRW: pocket.remainingCostKRW > 0 ? pocket.remainingCostKRW : nil,
                spentCash: pocket.spentCash > 0 ? pocket.spentCash : nil,
                spentCard: pocket.spentCard > 0 ? pocket.spentCard : nil,
                averageRateKRW: pocket.averageRateKRW.map { ($0 * 100).rounded() / 100 }
            )
        }
        return .init(
            budgetKRW: sheet.budget > 0 ? sheet.budget : nil,
            myCostKRW: sheet.myCost,
            leftoverKRW: sheet.budget > 0 ? sheet.leftover : nil,
            cashSpentKRW: wallet.cashSpentKRW,
            cardSpentKRW: wallet.cardSpentKRW,
            cardRemainingKRW: wallet.cardRemainingKRW,
            pockets: pockets.isEmpty ? nil : pockets
        )
    }

    /// 여행 날짜별 08:00~22:00 사이의 빈 시간(60분 이상, `tentative`·`sleep` 제외).
    static func freeSlots(trip: TravelTrip, items: [TravelTripItem]) -> [AssistantAppState.TripPlan.FreeSlot] {
        guard let startParts = TravelTripDay.components(trip.startDay),
              let daySpan = TravelTripDay.days(from: trip.startDay, to: max(trip.startDay, trip.endDay)),
              daySpan >= 0 else { return [] }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let firstDate = utc.date(from: startParts) else { return [] }
        var busyByDay: [String: [(Int, Int)]] = [:]
        for item in items where item.kind != "sleep" && TripItemStatus(raw: item.status) != .tentative {
            let dayKey = TravelTripDay.string(for: item.start, offsetSeconds: item.startOffsetSeconds)
            let startLocal = item.start.addingTimeInterval(TimeInterval(item.startOffsetSeconds))
            let endLocal = item.end.addingTimeInterval(TimeInterval(item.endOffsetSeconds))
            let sParts = utc.dateComponents([.hour, .minute], from: startLocal)
            let startMin = (sParts.hour ?? 0) * 60 + (sParts.minute ?? 0)
            let durMin = max(1, Int((endLocal.timeIntervalSince(startLocal) / 60).rounded()))
            let clippedStart = max(480, startMin)
            let clippedEnd = min(1_320, startMin + durMin)
            if clippedEnd > clippedStart {
                busyByDay[dayKey, default: []].append((clippedStart, clippedEnd))
            }
        }
        func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
        var result: [AssistantAppState.TripPlan.FreeSlot] = []
        for offset in 0...min(daySpan, 29) {
            guard let date = utc.date(byAdding: .day, value: offset, to: firstDate) else { continue }
            let comps = utc.dateComponents([.year, .month, .day], from: date)
            let dayKey = TravelTripDay.string(year: comps.year ?? 0, month: comps.month ?? 1, day: comps.day ?? 1)
            let intervals = (busyByDay[dayKey] ?? []).sorted { $0.0 < $1.0 }
            var cursor = 480
            for (from, to) in intervals {
                if from - cursor >= 60 {
                    result.append(.init(date: dayKey, start: clock(cursor), end: clock(from), minutes: from - cursor))
                    if result.count >= freeSlotLimit { return result }
                }
                cursor = max(cursor, to)
            }
            if 1_320 - cursor >= 60 {
                result.append(.init(date: dayKey, start: clock(cursor), end: clock(1_320), minutes: 1_320 - cursor))
                if result.count >= freeSlotLimit { return result }
            }
        }
        return result
    }

    static func item(from item: TravelTripItem, mask: (String, Int) -> String) -> AssistantAppState.TripPlan.Item {
        .init(
            itemId: item.itemID, type: item.kind, title: mask(item.title, 80),
            start: instant(item.start, offsetSeconds: item.startOffsetSeconds), end: instant(item.end, offsetSeconds: item.endOffsetSeconds),
            status: TripItemStatus(raw: item.status).rawValue,
            mode: item.travelMode, minutes: item.travelMinutes, plannedSpendKRW: item.plannedSpendKRW,
            parentItemId: item.parentItemID, flightNumber: item.flightNumber, from: item.originCode, to: item.destinationCode,
            note: item.note.flatMap { $0.isEmpty ? nil : mask($0, 200) }, source: item.source
        )
    }

    /// 그 순간을 그곳 벽시계로 적는다.
    static func instant(_ date: Date, offsetSeconds: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date.addingTimeInterval(TimeInterval(offsetSeconds)))
        let minutes = abs(offsetSeconds) / 60
        return String(
            format: "%04d-%02d-%02dT%02d:%02d%@%02d:%02d",
            parts.year ?? 0, parts.month ?? 1, parts.day ?? 1, parts.hour ?? 0, parts.minute ?? 0,
            offsetSeconds < 0 ? "-" : "+", minutes / 60, minutes % 60
        )
    }

    /// 같은 일정이면 같은 값(짧은 해시).
    static func resultKey(_ tripID: String, _ itemID: String) -> String { "\(tripID)|\(itemID)" }

    /// 견줄 날 수의 한도(여행마다, 가까운 날부터).
    static let resultDays = 14

    /// 일정마다 실제 기록과 견준 결과(TAR1204A02). 열쇠는 `resultKey`.
    ///
    /// 이미 시작한 여행의 지난 날과 오늘만 본다. 그날 기록이 하나도 없으면 기기에 그날 자료가 없는 것일 수 있어
    /// 「안 감」으로 단정하지 않고 건너뛴다. 판정은 계획표 화면과 같은 `TravelPlanTableModel.make`를 쓴다.
    @MainActor
    static func results(
        trips: [TravelTrip], items: [TravelTripItem], actuals: [ActualRecord], now: Date, calendar: Calendar
    ) -> [String: String] {
        compare(trips: trips, items: items, actuals: actuals, now: now, calendar: calendar).results
    }

    /// 일정별 결과와, 여행별 계획에 없던 방문(TAR1204A03, 최근 날부터). 이름 없는 머묾과 10분이 안 되는 머묾은 뺀다.
    @MainActor
    static func compare(
        trips: [TravelTrip], items: [TravelTripItem], actuals: [ActualRecord], now: Date, calendar: Calendar
    ) -> (results: [String: String], unplanned: [String: [AssistantAppState.TripPlan.Unplanned]]) {
        var unplanned: [String: [AssistantAppState.TripPlan.Unplanned]] = [:]
        func clock(_ minute: Int) -> String { String(format: "%02d:%02d", min(max(minute, 0), 1439) / 60, min(max(minute, 0), 1439) % 60) }
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let today = TravelTripDay.string(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1)
        var results: [String: String] = [:]
        for trip in trips where !trip.isWish && trip.startDay <= today {
            guard let first = TravelTripDay.components(trip.startDay).flatMap(calendar.date(from:)),
                  let length = TravelTripDay.days(from: trip.startDay, to: min(max(trip.startDay, trip.endDay), today)), length >= 0 else { continue }
            for offset in stride(from: length, through: max(0, length - resultDays + 1), by: -1) {
                guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
                let segments = MapHomeTimeRailSegmentEngine.segments(from: actuals, on: day)
                guard segments.contains(where: { $0.categoryID != "unconfirmed" && $0.endMinute > $0.startMinute }) else { continue }
                let table = TravelPlanTableModel.make(items: items, tripID: trip.id, day: day, actual: segments, now: now, calendar: calendar)
                for block in table.blocks where !block.carriesOver {
                    results[resultKey(trip.id, block.id)] = block.status.rawValue
                }
                let dayParts = calendar.dateComponents([.year, .month, .day], from: day)
                let dayText = TravelTripDay.string(year: dayParts.year ?? 0, month: dayParts.month ?? 1, day: dayParts.day ?? 1)
                for actual in table.actuals where actual.isUnplanned && !actual.isMove && !actual.title.isEmpty
                    && actual.endMinute - actual.startMinute >= 10 {
                    unplanned[trip.id, default: []].append(.init(
                        date: dayText, start: clock(actual.startMinute), end: clock(actual.endMinute), title: actual.title
                    ))
                }
            }
        }
        return (results, unplanned)
    }

    /// 계획 이동 수단(`travelMode`)과 실제 이동 구간(`TravelSegment`) 수단이 다른 일정 열쇠 집합(TAR1215A02).
    static func modeDiffers(items: [TravelTripItem], travel: [TravelSegment]) -> Set<String> {
        let moves = travel.filter { $0.span.duration > 0 }
        guard !moves.isEmpty else { return [] }
        var differs: Set<String> = []
        for item in items {
            guard let planned = item.travelMode, !planned.isEmpty else { continue }
            let windowStart = item.start.addingTimeInterval(-30 * 60)
            let overlapping = moves.filter { $0.span.start < item.end && $0.span.end > windowStart }
            guard let longest = overlapping.max(by: { $0.span.duration < $1.span.duration }) else { continue }
            if !modesMatch(planned: planned, actual: longest.mode) { differs.insert(resultKey(item.tripID, item.itemID)) }
        }
        return differs
    }

    static func modesMatch(planned: String, actual: TravelMode) -> Bool {
        switch planned {
        case "walk": actual == .walking || actual == .running
        case "transit": actual == .subway || actual == .bus || actual == .train
        case "subway": actual == .subway
        case "bus": actual == .bus
        case "train": actual == .train
        case "taxi", "car": actual == .taxi || actual == .car
        case "flight": actual == .airplane
        default: true
        }
    }

    /// 여행 지출 중 어느 일정에도 붙지 않은 항목(TAR1215A02).
    static func unlinkedExpenses(
        trip: TravelTrip, items: [TravelTripItem], entries: [LedgerEntry], calendar: Calendar, mask: (String, Int) -> String
    ) -> [AssistantAppState.TripPlan.UnlinkedExpense] {
        let stamp = AssistantActivityBuilder.Stamp(calendar: calendar)
        return TravelPlanSpend.unlinkedEntries(items: items, tripID: trip.id, entries: entries).prefix(unlinkedExpenseLimit).map { entry in
            let instant = stamp.instant(entry.occurredAt)
            let day = String(instant.prefix(10))
            let time = instant.count >= 16 ? String(instant.dropFirst(11).prefix(5)) : ""
            return .init(
                entryId: entry.id.uuidString, date: day, time: time, title: mask(entry.title, 60),
                amount: entry.amount, currency: entry.currency, amountKRW: entry.amountKRW
            )
        }
    }

    static func revision(_ items: [AssistantAppState.TripPlan.Item]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(items)) ?? Data()
        return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}
