import EventKit
import Foundation
import TaptionPlanCore

// MARK: - Calendar


@MainActor
final class AppleCalendarService {
    private let eventStore: EKEventStore

    init(eventStore: EKEventStore = EKEventStore()) {
        self.eventStore = eventStore
    }

    func permissionState() -> PermissionState {
        Self.permissionState()
    }

    /// 메인 밖에서 묻는다. 기기 권한 서비스를 거쳐 메인에서는 몇 ms 걸렸다(PRF1213A07).
    @concurrent nonisolated static func permissionStateInBackground() async -> PermissionState {
        permissionState()
    }

    /// 기기 권한 서비스에 묻는다. 어느 스레드에서 불러도 된다.
    nonisolated static func permissionState() -> PermissionState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted, .writeOnly:
            return .denied
        case .fullAccess, .authorized:
            return .authorized
        @unknown default:
            return .unavailable
        }
    }

    func requestFullAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToEvents()
    }

    func calendars() -> [(id: String, title: String)] {
        eventStore.calendars(for: .event)
            .map { ($0.calendarIdentifier, $0.title) }
            .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    func events(
        in span: TimeSpan,
        selectedCalendarIDs: Set<String>
    ) async -> [CalendarRecord]? {
        let start = span.start
        let end = span.end
        let selected = selectedCalendarIDs
        return await Task.detached(priority: .utility) {
            let eventStore = EKEventStore()
            let calendars = eventStore.calendars(for: .event).filter {
                selected.isEmpty || selected.contains($0.calendarIdentifier)
            }
            let available = Set(calendars.map(\.calendarIdentifier))
            guard CalendarSyncPolicy.hasCompleteSelection(
                selected: selected,
                live: available
            ) else {
                return nil
            }
            let predicate = eventStore.predicateForEvents(
                withStart: start,
                end: end,
                calendars: calendars
            )
            let dateComponents: Set<Calendar.Component> = [
                .era, .year, .month, .day, .hour, .minute, .second,
                .nanosecond,
            ]
            return eventStore.events(matching: predicate).map { event in
                var eventCalendar = Calendar.autoupdatingCurrent
                if let timeZone = event.timeZone {
                    eventCalendar.timeZone = timeZone
                }
                let originalStartDateComponents = eventCalendar.dateComponents(
                    dateComponents,
                    from: event.startDate
                )
                let originalEndDateComponents = eventCalendar.dateComponents(
                    dateComponents,
                    from: event.endDate
                )
                let stableID = event.eventIdentifier ?? [
                    event.calendar.calendarIdentifier,
                    event.calendarItemExternalIdentifier
                        ?? event.calendarItemIdentifier,
                    String(event.startDate.timeIntervalSinceReferenceDate),
                ].joined(separator: "|")
                return CalendarRecord(
                    id: stableID,
                    calendarID: event.calendar.calendarIdentifier,
                    title: event.title ?? "제목 없는 일정",
                    span: TimeSpan(start: event.startDate, end: event.endDate),
                    isAllDay: event.isAllDay,
                    calendarTitle: event.calendar.title,
                    calendarColorHex: Self.hex(event.calendar.cgColor),
                    sourceTitle: event.calendar.source.title,
                    sourceIdentifier: event.calendar.source.sourceIdentifier,
                    timeZoneIdentifier: event.timeZone?.identifier,
                    isFloatingTime: !event.isAllDay && event.timeZone == nil,
                    originalStartDateComponents: originalStartDateComponents,
                    originalEndDateComponents: originalEndDateComponents,
                    externalIdentifier: event.calendarItemExternalIdentifier,
                    recurrenceIdentifier: Self.recurrenceIdentifier(
                        for: event.recurrenceRules
                    ),
                    occurrenceDate: event.occurrenceDate,
                    notes: CalendarNotesText.plain(event.notes),
                    attendeeCount: event.attendees?.count,
                    isCancelled: event.status == .canceled
                ).normalizedForDisplay()
            }
        }.value
    }

    private nonisolated static func recurrenceIdentifier(
        for rules: [EKRecurrenceRule]?
    ) -> String? {
        guard let rules, !rules.isEmpty else { return nil }
        return rules.map { rule in
            let recurrenceEnd: String
            if let endDate = rule.recurrenceEnd?.endDate {
                recurrenceEnd = String(
                    endDate.timeIntervalSinceReferenceDate
                )
            } else {
                recurrenceEnd = "count:\(rule.recurrenceEnd?.occurrenceCount ?? 0)"
            }
            let daysOfTheWeek = rule.daysOfTheWeek?.map {
                "\($0.dayOfTheWeek.rawValue):\($0.weekNumber)"
            }.joined(separator: ",") ?? ""
            let daysOfTheMonth = rule.daysOfTheMonth?
                .map(String.init)
                .joined(separator: ",") ?? ""
            let monthsOfTheYear = rule.monthsOfTheYear?
                .map(String.init)
                .joined(separator: ",") ?? ""
            let weeksOfTheYear = rule.weeksOfTheYear?
                .map(String.init)
                .joined(separator: ",") ?? ""
            let daysOfTheYear = rule.daysOfTheYear?
                .map(String.init)
                .joined(separator: ",") ?? ""
            let setPositions = rule.setPositions?
                .map(String.init)
                .joined(separator: ",") ?? ""
            let values = [
                String(rule.frequency.rawValue),
                String(rule.interval),
                String(rule.firstDayOfTheWeek),
                daysOfTheWeek,
                daysOfTheMonth,
                monthsOfTheYear,
                weeksOfTheYear,
                daysOfTheYear,
                setPositions,
                recurrenceEnd,
            ]
            return values.joined(separator: "|")
        }.joined(separator: ";")
    }

    /// 일정을 넣을 수 있는지. 쓰기 전용 허락(iOS 17)도 넣기에는 충분하다(CAL1123A01).
    func canWriteEvents() -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized, .writeOnly: true
        default: false
        }
    }

    /// 일정 하나를 기기(애플) 캘린더에 넣는다. 고른 캘린더가 쓸 수 없으면 기본 캘린더, 그것도 읽기 전용이면 쓸 수 있는 첫 캘린더.
    func createEvent(
        title: String, start: Date, end: Date, notes: String?, calendarID: String?
    ) throws -> (eventID: String, calendarID: String) {
        guard canWriteEvents() else { throw AppleCalendarWriteError.notAllowed }
        let writable = eventStore.calendars(for: .event).filter(\.allowsContentModifications)
        let fallback = eventStore.defaultCalendarForNewEvents.flatMap { $0.allowsContentModifications ? $0 : nil }
        guard let target = calendarID.flatMap({ id in writable.first { $0.calendarIdentifier == id } }) ?? fallback ?? writable.first
        else { throw AppleCalendarWriteError.noWritableCalendar }
        let event = EKEvent(eventStore: eventStore)
        event.title = title
        event.startDate = start
        event.endDate = max(end, start)
        event.notes = notes
        event.calendar = target
        try eventStore.save(event, span: .thisEvent, commit: true)
        guard let eventID = event.eventIdentifier else { throw AppleCalendarWriteError.saveFailed }
        return (eventID, target.calendarIdentifier)
    }

    func addPlan(
        _ plan: PlanRecord,
        to calendarID: String? = nil
    ) throws -> String {
        let event = EKEvent(eventStore: eventStore)
        event.title = plan.title
        event.startDate = plan.span.start
        event.endDate = plan.span.end
        event.calendar = calendarID.flatMap { id in
            eventStore.calendars(for: .event).first {
                $0.calendarIdentifier == id
            }
        } ?? eventStore.defaultCalendarForNewEvents
        try eventStore.save(event, span: .thisEvent, commit: true)
        return event.eventIdentifier
    }

    private nonisolated static func hex(_ color: CGColor) -> String? {
        guard let components = color.components else { return nil }
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        if components.count >= 3 {
            red = components[0]
            green = components[1]
            blue = components[2]
        } else if let gray = components.first {
            red = gray
            green = gray
            blue = gray
        } else {
            return nil
        }
        return String(
            format: "#%02X%02X%02X",
            Int(red * 255),
            Int(green * 255),
            Int(blue * 255)
        )
    }
}

enum AppleCalendarWriteError: Error, Equatable {
    /// 캘린더 권한을 허락하지 않았다.
    case notAllowed
    /// 쓸 수 있는 캘린더가 없다(모두 구독·읽기 전용).
    case noWritableCalendar
    case saveFailed
}

enum CalendarNotesText {
    /// 일정 메모의 HTML 태그와 엔티티를 풀어 글자만 남긴다. 비면 nil이다.
    static func plain(_ text: String?) -> String? {
        guard var value = text else { return nil }
        value = value.replacingOccurrences(of: "<(br|/p|/div|/li)[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])
        value = value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            value = value.replacingOccurrences(of: entity, with: character)
        }
        value = value.replacingOccurrences(of: "\n{2,}", with: "\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
