import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionDiagnostics
import TaptionWatchSync

public enum TaptionWidgetPayloadFactory {
    private static func stableUUID(for text: String) -> UUID {
        var a: UInt64 = 0xcbf29ce484222325
        var b: UInt64 = 0x84222325cbf29ce4
        for byte in text.utf8 {
            a = (a ^ UInt64(byte)) &* 0x100000001b3
            b = (b &+ UInt64(byte)) &* 0x100000001b3 ^ (b >> 29)
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8(truncatingIfNeeded: a >> (8 * UInt64(i)))
            bytes[8 + i] = UInt8(truncatingIfNeeded: b >> (8 * UInt64(i)))
        }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5],
            bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// 메인 스레드 밖에서 만든다(PRF1202A01).
    @concurrent public static func makeInBackground(
        from snapshot: TaptionDataSnapshot, now: Date, calendar: Calendar
    ) async -> TaptionWidgetPayload {
        make(from: snapshot, now: now, calendar: calendar, hidesSensitiveContent: false)
    }

    public static func make(
        from snapshot: TaptionDataSnapshot,
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        hidesSensitiveContent: Bool = false
    ) -> TaptionWidgetPayload {
        let dayStart = calendar.startOfDay(for: now)
        let widgetStart = calendar.date(
            byAdding: .day,
            value: -1,
            to: dayStart
        ) ?? dayStart.addingTimeInterval(-86_400)
        let widgetEnd = calendar.date(
            byAdding: .day,
            value: 8,
            to: dayStart
        ) ?? dayStart.addingTimeInterval(8 * 86_400)
        let widgetSpan = TimeSpan(start: widgetStart, end: widgetEnd)
        let categoriesByID = Dictionary(
            snapshot.categories.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Goals are containers, not executable timeline items. Including a
        // root goal together with its generated/repeating child made the
        // widget draw two bars in the same action lane, which looked like an
        // overlapping duplicate. The widget should show only actionable
        // plans; the goal dashboard remains the place for goal summaries.
        let planItems: [TaptionWidgetItem]
        if TaptionProductScope.automaticLoggingOnly {
            planItems = []
        } else {
            planItems = snapshot.plans
                .filter { $0.status != .completed && $0.status != .skipped }
                .filter { !GoalRecordPolicy.isGoal($0) }
                .filter { $0.span.intersection(with: widgetSpan) != nil }
                .sorted { $0.span.start < $1.span.start }
                .map { plan in
                    let category = categoriesByID[plan.categoryID]
                    return TaptionWidgetItem(
                        id: plan.id,
                        title: plan.title,
                        categoryID: plan.categoryID,
                        startsAt: plan.span.start,
                        endsAt: plan.span.end,
                        status: plan.status.rawValue,
                        isFixed: plan.isFixed,
                        categoryName: category?.name,
                        categoryHex: category?.lightHex,
                        lane: .action
                    )
                }
        }

        let calendarItems = snapshot.calendarEvents
            .filter { $0.span.intersection(with: widgetSpan) != nil }
            .map { event in
                TaptionWidgetItem(
                    id: UUID(uuidString: event.id) ?? Self.stableUUID(for: event.id),
                    title: event.title,
                    categoryID: "calendar",
                    startsAt: event.span.start,
                    endsAt: event.span.end,
                    status: PlanStatus.planned.rawValue,
                    isFixed: true,
                    categoryName: "캘린더",
                    categoryHex: "#BEDAE3",
                    lane: .schedule
                )
            }

        let locationItems = snapshot.places
            .filter { $0.span.intersection(with: widgetSpan) != nil }
            .map { place in
                TaptionWidgetItem(
                    id: place.id,
                    title: TaptionWidgetContentPolicy.locationTitle(
                        displayName: place.displayName,
                        floor: place.floor
                    ),
                    categoryID: "location",
                    startsAt: place.span.start,
                    endsAt: place.span.end,
                    status: "recorded",
                    isFixed: true,
                    categoryName: "위치",
                    categoryHex: "#BEDAE3",
                    lane: .location
                )
            }

        let inferredMovementItems = snapshot.travel
            .filter { $0.span.intersection(with: widgetSpan) != nil }
            .map { travel in
                TaptionWidgetItem(
                    id: travel.id,
                    title: MovementPresentation.title(for: travel.mode),
                    categoryID: "movement",
                    startsAt: travel.span.start,
                    endsAt: travel.span.end,
                    status: "recorded",
                    isFixed: true,
                    categoryName: "이동",
                    categoryHex: "#D2AE76",
                    lane: .movement
                )
            }

        let automaticItems = RestSleepDisplayEngine.visibleActuals(
            MovementDisplayEngine.visibleActuals(
                AutomaticRecordTimelineEngine.activities(
                    from: snapshot.actuals,
                    inside: widgetSpan,
                    asOf: now
                ),
                travel: snapshot.travel,
                asOf: now
            ),
            asOf: now
        )
        // 위 엔진이 열린 기록의 끝을 지금으로 잘라 두므로, 열려 있던 것은 원본에서 고른다.
        let openActualIDs = Set(snapshot.actuals.lazy.filter { $0.endedAt == nil }.map(\.id))
        let movementItems = automaticItems
            .filter { $0.categoryID == "movement" }
            .map { actual in
                TaptionWidgetItem(
                    id: actual.id,
                    title: MovementPresentation.title(for: actual),
                    categoryID: "movement",
                    startsAt: actual.startedAt,
                    endsAt: actual.endedAt ?? now,
                    status: "recorded",
                    isFixed: true,
                    categoryName: "이동",
                    categoryHex: "#D2AE76",
                    lane: .movement,
                    isOpenEnded: openActualIDs.contains(actual.id) ? true : nil
                )
            }
        let sleepItems = automaticItems
            .filter(AutomaticRecordTimelineEngine.isSleep)
            .map { actual in
                TaptionWidgetItem(
                    id: actual.id,
                    // 휴대폰 근거로 잡은 수면은 위젯에서도 「추정」으로 드러낸다(SLP1210A01).
                    title: SleepProvenance.displayTitle(for: actual),
                    categoryID: "sleep",
                    startsAt: actual.startedAt,
                    endsAt: actual.endedAt ?? now,
                    status: "recorded",
                    isFixed: true,
                    categoryName: "수면",
                    categoryHex: "#C9D6E5",
                    lane: .sleep,
                    isOpenEnded: openActualIDs.contains(actual.id) ? true : nil
                )
            }
        let activityItems = automaticItems
            .filter {
                !AutomaticRecordTimelineEngine.isSleep($0)
                    && $0.categoryID != "movement"
                    && $0.categoryID != "appUsage"
            }
            .map { actual in
                TaptionWidgetItem(
                    id: actual.id,
                    title: actual.title,
                    categoryID: actual.categoryID,
                    startsAt: actual.startedAt,
                    endsAt: actual.endedAt ?? now,
                    status: "recorded",
                    isFixed: true,
                    categoryName: "활동",
                    categoryHex: "#7CA980",
                    lane: .activity,
                    isOpenEnded: openActualIDs.contains(actual.id) ? true : nil
                )
            }

        let appUsageItems = automaticItems
            .filter { $0.categoryID == "appUsage" }
            .map { actual in
                TaptionWidgetItem(
                    id: actual.id,
                    title: actual.title,
                    categoryID: "appUsage",
                    startsAt: actual.startedAt,
                    endsAt: actual.endedAt ?? now,
                    status: "recorded",
                    isFixed: true,
                    categoryName: "어플",
                    categoryHex: "#8C7AB8",
                    lane: .appUsage,
                    isOpenEnded: openActualIDs.contains(actual.id) ? true : nil
                )
            }

        let weather = snapshot.weather.min {
            abs($0.observedAt.timeIntervalSince(now))
                < abs($1.observedAt.timeIntervalSince(now))
        }
        let items = (
            planItems
                + calendarItems
                + locationItems
                + inferredMovementItems
                + movementItems
                + sleepItems
                + activityItems
                + appUsageItems
        )
        .sorted { $0.startsAt < $1.startsAt }

        let visibleItems = hidesSensitiveContent ? [] : items
        return TaptionWidgetPayload(
            generatedAt: now,
            sourceSnapshotUpdatedAt: snapshot.updatedAt,
            sourceFingerprint: TaptionWidgetSyncFingerprint.make(
                items: visibleItems
            ),
            viewportStart: widgetStart,
            viewportEnd: widgetEnd,
            displayCenterDate: now,
            displayDuration: TaptionWidgetPlaybackEngine.defaultWindowDuration,
            displayResolutionLabel: TaptionWidgetPlaybackEngine.defaultResolutionLabel,
            items: visibleItems,
            catStyle: snapshot.settings.catStyle.rawValue,
            hidesSensitiveContent: hidesSensitiveContent,
            weatherSymbolName: hidesSensitiveContent ? nil : weather?.symbolName,
            temperatureCelsius: hidesSensitiveContent
                ? nil
                : weather?.temperatureCelsius,
            reducesMotion: snapshot.settings.reduceMotion,
            locationTrackingEnabled: snapshot.settings.locationEnabled,
            locationPermissionState:
                snapshot.settings.permissions[.location]?.rawValue
        )
    }

}
