import Foundation
import TaptionRouteEngine
import TaptionPlanStore
import UserNotifications

/// 출발 전 브리핑 알림 계획(FLT1119A01): 출발 전날 저녁 8시, 출발 4시간 전, 지연 글을 받은 즉시.
/// 로컬 알림만 쓴다(서버 푸시 APNs는 AI 비서용 길이라 쓰지 않는다). 순수 계산이라 시험할 수 있고, 예약된 알림은 `flight-` 접두어로 관리한다.
struct FlightBriefing: Equatable, Identifiable, Sendable {
    enum Kind: String, Sendable { case eve, fourHours, delay }

    var kind: Kind
    var tripID: String
    var itemID: String
    var fireAt: Date
    var title: String
    var body: String
    var id: String { "\(FlightBriefingPolicy.identifierPrefix)\(kind.rawValue)-\(tripID)-\(itemID)" }
}

enum FlightBriefingPolicy {
    static let identifierPrefix = "flight-"
    /// 출발 전날 저녁 알림 시각(그 공항의 현지 시각).
    static let eveHour = 20
    static let leadHours = 4
    /// 한 번에 예약해 두는 비행 수(시스템 알림 한도 64건 안에서 다른 알림과 나눠 쓴다).
    static let maximumFlights = 8

    /// 앞으로 출발할 비행 일정마다 알림 계획을 만든다. 이미 지난 시각은 뺀다.
    static func briefings(items: [TravelTripItem], now: Date, language: MapHomeLanguage = .current) -> [FlightBriefing] {
        let upcoming = items.filter { $0.isFlight && $0.start > now }.sorted { $0.start < $1.start }.prefix(maximumFlights)
        var out: [FlightBriefing] = []
        for item in upcoming {
            guard let arrive = arriveBy(item) else { continue }
            let body = language.text("공항에 \(clock(arrive, item))까지 도착하세요.", "Arrive at the airport by \(clock(arrive, item)).")
            if let eve = eveTime(item), eve > now {
                out.append(FlightBriefing(kind: .eve, tripID: item.tripID, itemID: item.itemID, fireAt: eve, title: language.text("내일 출발 \(item.title)", "Departing tomorrow \(item.title)"), body: body))
            }
            let four = item.start.addingTimeInterval(-Double(leadHours) * 3_600)
            if four > now {
                out.append(FlightBriefing(kind: .fourHours, tripID: item.tripID, itemID: item.itemID, fireAt: four, title: language.text("곧 출발 \(item.title)", "Departing soon \(item.title)"), body: body))
            }
        }
        return out
    }

    /// 지연 글을 받은 즉시 알림. 이미 출발한 비행이거나 지연이 없으면 nil.
    static func delayBriefing(item: TravelTripItem, delayMinutes: Int, now: Date, language: MapHomeLanguage = .current) -> FlightBriefing? {
        guard item.isFlight, delayMinutes > 0, item.start.addingTimeInterval(Double(delayMinutes) * 60) > now else { return nil }
        let local = localClock(item.start, offset: item.startOffsetSeconds)
        return FlightBriefing(
            kind: .delay, tripID: item.tripID, itemID: item.itemID, fireAt: now.addingTimeInterval(2),
            title: language.text("\(item.title) 지연 알림", "\(item.title) delay notice"),
            body: language.text("\(delayMinutes)분 지연, 새 출발 시각 \(local)", "Delayed \(delayMinutes) min, new departure \(local)")
        )
    }

    /// 공항에 도착해야 하는 시각: 국제선 180분·국내선 60분 전(현장 안내가 있으면 그 값).
    static func arriveBy(_ item: TravelTripItem) -> Date? {
        guard let origin = item.originCode, let destination = item.destinationCode else { return nil }
        let wall = Int(item.start.timeIntervalSince1970) + item.startOffsetSeconds
        let day = ((wall % 86_400) + 86_400) % 86_400
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: TimeInterval(wall - day)))
        guard let year = parts.year, let month = parts.month, let dayOfMonth = parts.day else { return nil }
        let leg = FlightLeg(
            origin: origin, destination: destination,
            departure: FlightLocalTime(year: year, month: month, day: dayOfMonth, hour: day / 3_600, minute: day % 3_600 / 60)
        )
        let onsite = FlightCardMapping.log(of: item).onsiteArrive
        return FlightAirportArrival.recommendation(for: leg, onsiteGuidanceLeadMinutes: onsite)?.arriveBy
    }

    /// 출발 공항 현지 달력으로 출발 전날 저녁 `eveHour`시.
    static func eveTime(_ item: TravelTripItem) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: item.startOffsetSeconds) ?? .gmt
        guard let previous = calendar.date(byAdding: .day, value: -1, to: item.start) else { return nil }
        return calendar.date(bySettingHour: eveHour, minute: 0, second: 0, of: previous)
    }

    private static func clock(_ date: Date, _ item: TravelTripItem) -> String { localClock(date, offset: item.startOffsetSeconds) }

    private static func localClock(_ date: Date, offset: Int) -> String {
        let local = Int(date.timeIntervalSince1970) + offset
        let minute = ((local % 86_400) + 86_400) % 86_400 / 60
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}

/// 저장이 반복되어도 항공 알림에 영향이 없는 변경은 중계하지 않는다.
struct FlightBriefingSyncState {
    private(set) var items: [TravelTripItem]?
    private var notificationsEnabled: Bool?
    private(set) var revision: UInt64 = 0

    mutating func shouldSynchronize(items: [TravelTripItem], enabled: Bool, revision: UInt64, force: Bool) -> Bool {
        guard revision >= self.revision else { return false }
        self.revision = revision
        defer {
            self.items = items
            notificationsEnabled = enabled
        }
        if force || notificationsEnabled != enabled { return true }
        guard self.items != items else { return false }
        return self.items?.filter(\.isFlight) != items.filter(\.isFlight)
    }
}

/// 예약된 항공 알림을 계획에 맞춘다. 알림 권한이 이미 허용된 때만 예약하고 권한을 묻지 않는다.
actor FlightBriefingScheduler {
    static let shared = FlightBriefingScheduler()
    private let center = UNUserNotificationCenter.current()
    private var pendingTask: Task<Void, Never>?
    private var isEnabled = true

    /// 알림은 출발 공항에서 계산한 절대 시각에 울린다. 기기 시간대가 바뀌어도 같은 순간이다.
    nonisolated static func triggerComponents(_ date: Date) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        components.calendar = calendar
        components.timeZone = .gmt
        return components
    }

    nonisolated static func matches(_ request: UNNotificationRequest, briefing: FlightBriefing) -> Bool {
        guard let trigger = request.trigger as? UNCalendarNotificationTrigger, !trigger.repeats else { return false }
        return request.identifier == briefing.id && request.content.title == briefing.title && request.content.body == briefing.body
            && trigger.dateComponents == triggerComponents(briefing.fireAt)
    }

    nonisolated static func allowsNotifications(enabled: Bool, authorization: UNAuthorizationStatus) -> Bool {
        enabled && [.authorized, .provisional, .ephemeral].contains(authorization)
    }

    nonisolated static func managesRequest(_ identifier: String, notificationsAllowed: Bool) -> Bool {
        identifier.hasPrefix(FlightBriefingPolicy.identifierPrefix)
            && (!notificationsAllowed || !identifier.hasPrefix(FlightBriefingPolicy.identifierPrefix + "delay-"))
    }

    func synchronize(items: [TravelTripItem], enabled: Bool, now: Date = .now) async {
        await enqueue { await self.reconcile(items: items, enabled: enabled, now: now) }
    }

    private func enqueue(_ operation: @escaping @Sendable () async -> Void) async {
        let previous = pendingTask
        let task = Task {
            await previous?.value
            await operation()
        }
        pendingTask = task
        await task.value
    }

    private func reconcile(items: [TravelTripItem], enabled: Bool, now: Date) async {
        let authorization: UNAuthorizationStatus
        if enabled {
            authorization = await center.notificationSettings().authorizationStatus
        } else {
            authorization = .denied
        }
        let allowed = Self.allowsNotifications(enabled: enabled, authorization: authorization)
        isEnabled = allowed
        let desired = allowed ? FlightBriefingPolicy.briefings(items: items, now: now) : []
        let wanted = Set(desired.map(\.id))
        let pending = await center.pendingNotificationRequests().filter {
            Self.managesRequest($0.identifier, notificationsAllowed: allowed)
        }
        let obsolete = pending.map(\.identifier).filter { !wanted.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        let existing = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for briefing in desired {
            if let request = existing[briefing.id], Self.matches(request, briefing: briefing) { continue }
            await schedule(briefing, now: now)
        }
    }

    func notifyDelay(_ briefing: FlightBriefing) async {
        await enqueue { await self.notifyDelayIfEnabled(briefing) }
    }

    private func notifyDelayIfEnabled(_ briefing: FlightBriefing) async {
        guard TravelFeature.isEnabled, isEnabled else { return }
        let settings = await center.notificationSettings()
        guard Self.allowsNotifications(enabled: isEnabled, authorization: settings.authorizationStatus) else {
            await reconcile(items: [], enabled: false, now: .now)
            return
        }
        await schedule(briefing, now: .now)
    }

    private func schedule(_ briefing: FlightBriefing, now: Date) async {
        let content = UNMutableNotificationContent()
        content.title = briefing.title
        content.body = briefing.body
        content.sound = .default
        content.userInfo = ["tripID": briefing.tripID, "itemID": briefing.itemID]
        let trigger: UNNotificationTrigger
        if briefing.kind == .delay {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, briefing.fireAt.timeIntervalSince(now)), repeats: false)
        } else {
            trigger = UNCalendarNotificationTrigger(dateMatching: Self.triggerComponents(briefing.fireAt), repeats: false)
        }
        try? await center.add(UNNotificationRequest(identifier: briefing.id, content: content, trigger: trigger))
    }
}

extension AppModel {
    /// 처음 열 때 현재 저장본을 기준으로 알림을 맞춘다.
    @MainActor
    func syncFlightBriefings(now: Date = .now) async {
        scheduleFlightBriefings(items: snapshot.settings.travelTripItems ?? [], enabled: snapshot.settings.notificationsEnabled,
                                revision: snapshotRevision, force: true, now: now)
        await flightBriefingTask?.value
    }

    /// 권한 변경은 저장 대기와 무관하게 최근 확정된 여행 일정에 적용한다.
    @MainActor
    func refreshFlightBriefingPermission() {
        scheduleFlightBriefings(items: flightBriefingSyncState.items ?? snapshot.settings.travelTripItems ?? [],
                                enabled: snapshot.settings.notificationsEnabled,
                                revision: flightBriefingSyncState.revision, force: true)
    }

    @MainActor
    func scheduleFlightBriefings(items: [TravelTripItem], enabled: Bool, revision: UInt64, force: Bool = false, now: Date = .now) {
        let items = TravelFeature.isEnabled ? items : []
        let enabled = TravelFeature.isEnabled && enabled
        guard hasLoadedFullSnapshot, hasCurrentDataGeneration,
              flightBriefingSyncState.shouldSynchronize(items: items, enabled: enabled, revision: revision, force: force) else { return }
        let previous = flightBriefingTask
        let generation = dataDeletionGeneration
        flightBriefingTaskSequence &+= 1
        let sequence = flightBriefingTaskSequence
        flightBriefingTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, generation == self.dataDeletionGeneration, self.hasCurrentDataGeneration,
                  sequence == self.flightBriefingTaskSequence else { return }
            FlightBubble.sync(items: items, now: now)
            await FlightBriefingScheduler.shared.synchronize(items: items, enabled: enabled, now: now)
        }
    }
}
