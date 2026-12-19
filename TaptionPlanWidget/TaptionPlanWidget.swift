import ActivityKit
import AppIntents
import OSLog
import SwiftUI
import TaptionPlanCore
import WidgetKit

@main
struct TaptionPlanWidgetBundle: WidgetBundle {
    init() {
        TaptionPlanSharedContainer.configure(
            provider: FixedTaptionPlanAppGroupProvider(
                identifier: TaptionPlanSharedContainer.defaultAppGroupIdentifier
            )
        )
    }

    var body: some Widget {
        TaptionScheduleWidget()
        TaptionPlanLiveActivity()
        SensorCollectionLiveActivity()
        TravelBudgetLiveActivity()
    }
}

struct TaptionScheduleEntry: TimelineEntry {
    var date: Date
    /// 항목 수백 개가 한 payload를 나눠 쓰도록 원본만 들고, 열린 기록은 그릴 때 늘린다(A3).
    var basePayload: TaptionWidgetPayload

    var payload: TaptionWidgetPayload {
        basePayload.extendingOpenEndedItems(to: date)
    }
}

struct TaptionScheduleProvider: TimelineProvider {
    private static let logger = Logger(
        subsystem: "com.taption.plan",
        category: "WidgetSync"
    )

    func placeholder(in context: Context) -> TaptionScheduleEntry {
        TaptionScheduleEntry(date: .now, basePayload: .placeholder)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (TaptionScheduleEntry) -> Void
    ) {
        UITextPack.reloadSelection()
        completion(
            TaptionScheduleEntry(
                date: .now,
                basePayload: context.isPreview
                    ? .placeholder
                    : groundTruthPayload()
            )
        )
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<TaptionScheduleEntry>) -> Void
    ) {
        // 앱에서 바꾼 언어를 위젯 프로세스가 오래 살아 있어도 다시 읽는다.
        UITextPack.reloadSelection()
        let now = Date.now
        let payload = groundTruthPayload(at: now)
        // 몇 시간치 항목을 미리 만들어 갱신 예산이 바닥나도 화면이 넘어가게 하고,
        // 다시 묻는 시각은 전과 같은 15분 뒤로 둔다(A3).
        let plan = TaptionWidgetTimelinePlanner.plan(
            for: payload.items,
            from: now,
            reducesMotion: payload.reducesMotion == true
        )
        let entries = plan.entryDates.map {
            TaptionScheduleEntry(date: $0, basePayload: payload)
        }
        completion(Timeline(entries: entries, policy: .after(plan.refreshDate)))
    }

    private func groundTruthPayload(
        at date: Date = .now
    ) -> TaptionWidgetPayload {
        // 앱이 쓴 새 payload를 먼저 읽는다(REV1110A04).
        let payload = TaptionWidgetSharedStore.readWidgetPayload(now: date)
        let locationCount = payload.items.filter {
            $0.resolvedLane == .location
        }.count
        let movementCount = payload.items.filter {
            $0.resolvedLane == .movement
        }.count
        Self.logger.notice(
            "Widget ground-truth read: sourceUpdated=\(payload.sourceSnapshotUpdatedAt?.timeIntervalSince1970 ?? 0, privacy: .public), fingerprint=\(payload.sourceFingerprint ?? "none", privacy: .public), items=\(payload.items.count, privacy: .public), locations=\(locationCount, privacy: .public), movements=\(movementCount, privacy: .public), reducesMotion=\(payload.reducesMotion ?? false, privacy: .public)"
        )
        return payload
    }
}

struct TaptionScheduleWidget: Widget {
    let kind = TaptionWidgetKind.schedule

    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: kind,
            provider: TaptionScheduleProvider()
        ) { entry in
            TaptionScheduleWidgetView(entry: entry)
                .unredacted()
                .containerBackground(.white, for: .widget)
                .environment(
                    \.locale,
                    AppLanguagePreference.current.resolvedLanguage.locale
                )
        }
        .configurationDisplayName("BOKKI 시간표")
        .description("현재선 중심의 시간표에서 계획을 바로 처리합니다.")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

extension Color {
    init(widgetHex value: String) {
        let normalized = value
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var number: UInt64 = 0
        guard Scanner(string: normalized).scanHexInt64(&number) else {
            self.init(red: 0.5, green: 0.5, blue: 0.5)
            return
        }
        let red: UInt64
        let green: UInt64
        let blue: UInt64
        switch normalized.count {
        case 3:
            red = ((number >> 8) & 0xF) * 17
            green = ((number >> 4) & 0xF) * 17
            blue = (number & 0xF) * 17
        case 8:
            red = (number >> 16) & 0xFF
            green = (number >> 8) & 0xFF
            blue = number & 0xFF
        default:
            red = (number >> 16) & 0xFF
            green = (number >> 8) & 0xFF
            blue = number & 0xFF
        }
        self.init(
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255
        )
    }
}
