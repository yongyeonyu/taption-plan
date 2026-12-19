import ActivityKit
import AppIntents
import SwiftUI
import TaptionPlanCore
import WidgetKit

struct TaptionPlanLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TaptionActivityAttributes.self) { context in
            TaptionLiveActivityLockScreenView(context: context)
                .activityBackgroundTint(
                    Color(red: 0.08, green: 0.08, blue: 0.09)
                )
                .activitySystemActionForegroundColor(.white)
                .environment(
                    \.locale,
                    AppLanguagePreference.current.resolvedLanguage.locale
                )
        } dynamicIsland: { context in
            DynamicIsland {
            DynamicIslandExpandedRegion(.leading) {
                VStack(alignment: .leading, spacing: 4) {
                    TaptionLiveActivityCat(
                        categoryID: context.state.compactActivityCategoryID ?? context.state.majorCategoryID,
                        title: context.state.compactActivityTitle ?? context.state.majorCategoryTitle,
                        style: context.state.catStyle,
                        frame: context.state.compactAnimationFrame ?? 0
                    )
                    .frame(width: 30, height: 27)
                    Text(context.state.compactActivityTitle ?? context.state.majorCategoryTitle)
                        .font(.caption2)
                        .foregroundStyle(Color(red: 0.90, green: 0.90, blue: 0.92))
                        .lineLimit(1)
                }
            }
            DynamicIslandExpandedRegion(.trailing) {
                // 시즌 팩 아이콘(SPL1120A01). 팩이 꺼져 있으면 비운다.
                if let icon = TaptionSeasonArt.image(.icon) {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 26, height: 26)
                        .accessibilityHidden(true)
                }
            }
            DynamicIslandExpandedRegion(.center) {
                Text(context.state.compactActivityTitle ?? context.state.majorCategoryTitle)
                    .font(.headline)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        ProgressView(
                            timerInterval: context.state.startedAt...max(context.state.startedAt, context.state.endsAt),
                            countsDown: false
                        )
                        .tint(Color(red: 0.48, green: 0.37, blue: 0.65))
                        Button(
                            intent: TaptionLiveActivityStopIntent(
                                planID: context.attributes.planID.uuidString
                            )
                        ) {
                            Text(AppLanguagePreference.text("종료", "Stop"))
                                .font(.caption.bold())
                                .foregroundStyle(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } compactLeading: {
                TaptionLiveActivityCat(
                    categoryID: context.state.compactActivityCategoryID ?? context.state.majorCategoryID,
                    title: context.state.compactActivityTitle ?? context.state.majorCategoryTitle,
                    style: context.state.catStyle,
                    frame: context.state.compactAnimationFrame ?? 0
                )
                .frame(width: 32, height: 26)
            } compactTrailing: {
                Text(context.state.compactActivityTitle ?? context.state.majorCategoryTitle)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: 72)
            } minimal: {
                TaptionLiveActivityCat(
                        categoryID: context.state.compactActivityCategoryID ?? context.state.majorCategoryID,
                        title: context.state.compactActivityTitle ?? context.state.majorCategoryTitle,
                        style: context.state.catStyle,
                        frame: context.state.compactAnimationFrame ?? 0
                    )
                .frame(width: 26, height: 26)
            }
            .keylineTint(Color(red: 0.48, green: 0.37, blue: 0.65))
        }
    }
}

private struct TaptionLiveActivityLockScreenView: View {
    let context: ActivityViewContext<TaptionActivityAttributes>

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TaptionLiveActivityCat(
                    categoryID: context.state.compactActivityCategoryID ?? context.state.majorCategoryID,
                    title: context.state.compactActivityTitle ?? context.state.majorCategoryTitle,
                    style: context.state.catStyle,
                    frame: context.state.compactAnimationFrame ?? 0
                )
                .frame(width: 52, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.compactActivityTitle ?? context.state.majorCategoryTitle)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 0.87, green: 0.87, blue: 0.88))
                        .lineLimit(1)
                    Text(context.state.title)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                }
                Spacer()
                if let icon = TaptionSeasonArt.image(.icon) {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                }
                // 남은 시간은 시스템 타이머로 그려 갱신 없이 줄어든다(REV1110A04).
                Text(
                    timerInterval: context.state.startedAt...max(context.state.startedAt, context.state.endsAt),
                    countsDown: true
                )
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 64, alignment: .trailing)
                    .foregroundStyle(
                        Color(red: 0.78, green: 0.78, blue: 0.80)
                    )
            }

            ProgressView(
                timerInterval:
                    context.state.startedAt...max(context.state.startedAt, context.state.endsAt),
                countsDown: false
            )
            .progressViewStyle(.linear)
            .tint(Color(red: 0.48, green: 0.37, blue: 0.65))
            .padding(.vertical, 13)

            HStack {
                Text(timeLabel)
                    .font(.system(size: 11))
                    .monospacedDigit()
                Spacer()
                Button(
                    intent: TaptionLiveActivityStopIntent(
                        planID: context.attributes.planID.uuidString
                    )
                ) {
                    Text(AppLanguagePreference.text("종료", "End"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(WidgetPalette.ink)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            .white,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .widgetURL(
            URL(
                string:
                    "taptionplan://plan/\(context.attributes.planID.uuidString)"
            )
        )
    }

    private var timeLabel: String {
        let start = context.state.startedAt.formatted(
            date: .omitted,
            time: .shortened
        )
        let end = context.state.endsAt.formatted(
            date: .omitted,
            time: .shortened
        )
        return "\(start) → \(end)"
    }
}

#if DEBUG
#Preview(as: .systemMedium) {
    TaptionScheduleWidget()
} timeline: {
    TaptionScheduleEntry(date: .now, basePayload: .placeholder)
}

#Preview(as: .systemLarge) {
    TaptionScheduleWidget()
} timeline: {
    TaptionScheduleEntry(date: .now, basePayload: .placeholder)
}

#Preview(as: .systemExtraLarge) {
    TaptionScheduleWidget()
} timeline: {
    TaptionScheduleEntry(date: .now, basePayload: .placeholder)
}
#endif

/// 여행 예산 Live Activity는 간단한 세 금액만 표시한다.
struct TravelBudgetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TravelBudgetActivityAttributes.self) { context in
            let state = visible(context.state)
            VStack(alignment: .leading, spacing: 10) {
                Label(AppLanguagePreference.text("여행 예산", "Trip budget"), systemImage: "wallet.bifold.fill")
                    .font(.headline)
                HStack {
                    metric(AppLanguagePreference.text("오늘", "Today"), state.todayKRW)
                    metric(AppLanguagePreference.text("누적", "Total"), state.totalKRW)
                    metric(AppLanguagePreference.text("남은 예산", "Remaining"), state.remainingKRW)
                }
                if state.incomplete || context.isStale {
                    Text(state.incomplete ? AppLanguagePreference.text("확인 중인 환율이 있어요", "Some exchange rates are pending")
                         : AppLanguagePreference.text("앱을 열어 갱신해 주세요", "Open the app to update"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .privacySensitive()
            .activityBackgroundTint(Color(red: 0.08, green: 0.08, blue: 0.09))
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            let state = visible(context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    metric(AppLanguagePreference.text("오늘", "Today"), state.todayKRW)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    metric(AppLanguagePreference.text("남은 예산", "Remaining"), state.remainingKRW)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    metric(AppLanguagePreference.text("누적", "Total"), state.totalKRW)
                }
            } compactLeading: {
                Image(systemName: "wallet.bifold.fill")
            } compactTrailing: {
                Text(compact(state.remainingKRW)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).privacySensitive()
            } minimal: {
                Image(systemName: "wallet.bifold.fill")
            }
        }
    }

    private func visible(_ state: TravelBudgetActivityAttributes.ContentState) -> TravelBudgetActivityAttributes.ContentState {
        TaptionExternalPrivacyStore.isLocked ? .concealed : state
    }

    private func compact(_ value: Int?) -> String {
        guard let value else { return "—" }
        if abs(value) >= 10_000 { return (Double(value) / 10_000).formatted(.number.precision(.fractionLength(0...1))) + AppLanguagePreference.text("만", "×10k") }
        return value.formatted()
    }

    private func metric(_ title: String, _ amount: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(amount.map { $0.formatted(.currency(code: "KRW").precision(.fractionLength(0))) } ?? "—")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle((amount ?? 0) < 0 && title == AppLanguagePreference.text("남은 예산", "Remaining") ? Color.orange : Color.white)
                .privacySensitive()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
