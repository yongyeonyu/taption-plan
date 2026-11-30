import SwiftUI
import UIKit

enum MapHomeUnconfirmedQuickCategoryLayout {
    static let columnCount = 4

    static func rows(
        from categories: [MapHomeSidebarMajorCategory]
    ) -> [[MapHomeSidebarMajorCategory]] {
        stride(from: 0, to: categories.count, by: columnCount).map { start in
            Array(categories[start..<min(start + columnCount, categories.count)])
        }
    }
}

struct MapHomeUnconfirmedReviewSheet: View {
    let date: Date
    let segments: [MapHomeTimeRailSegment]
    let focusedSegment: MapHomeTimeRailSegment?
    let recentDates: [Date]
    let language: MapHomeLanguage
    let onDateSelect: (Date) -> Void
    let onSelect: (MapHomeTimeRailSegment) -> Void
    let onQuickConfirm: (MapHomeTimeRailSegment, MapHomeSidebarMajorCategory) async -> Bool
    @State private var savingSegmentID: String?
    @State private var saveFailedSegmentID: String?
    @State private var hasAdvanced = false
    @State private var nextFocusedSegment: MapHomeTimeRailSegment?
    @State private var confirmedSegmentIDs: Set<String> = []

    private var quickCategories: [MapHomeSidebarMajorCategory] { MapHomeUnconfirmedBatch.quickCategories }

    private var quickCategoryRows: [[MapHomeSidebarMajorCategory]] {
        MapHomeUnconfirmedQuickCategoryLayout.rows(from: quickCategories)
    }

    private var unconfirmedSegments: [MapHomeTimeRailSegment] {
        if hasAdvanced, nextFocusedSegment == nil { return [] }
        return MapHomeUnconfirmedReviewPolicy.reviewTargets(
            from: segments.filter { !confirmedSegmentIDs.contains($0.id) },
            focusingOn: hasAdvanced ? nextFocusedSegment : focusedSegment,
            for: date
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !recentDates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recentDates, id: \.self) { day in
                                let selected = Calendar.autoupdatingCurrent.isDate(day, inSameDayAs: date)
                                Button {
                                    hasAdvanced = false
                                    nextFocusedSegment = nil
                                    confirmedSegmentIDs.removeAll()
                                    saveFailedSegmentID = nil
                                    onDateSelect(day)
                                } label: {
                                    Text(day.formatted(Date.FormatStyle().month().day().locale(language.locale)))
                                        .font(.taptionFixed(size: 12, weight: .semibold))
                                        .foregroundStyle(selected ? Color.white : Color.tpInk)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 34)
                                        .background(
                                            selected ? Color.tpAccent : Color.tpSurface,
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(savingSegmentID != nil)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
                if !unconfirmedSegments.isEmpty {
                    Text(language.text(
                        "활동을 누르면 바로 저장됩니다. 시간을 누르면 자세히 편집할 수 있습니다.",
                        "Tap an activity to save it, or tap the time to edit details."
                    ))
                    .font(.taptionFixed(size: 12))
                    .foregroundStyle(Color.tpSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                }
                Group {
                    if unconfirmedSegments.isEmpty {
                        ContentUnavailableView(
                            language.text("미확인 구간이 없습니다", "No unconfirmed intervals"),
                            systemImage: "checkmark.circle",
                            description: Text(language.text(
                                "이날의 활동이 모두 확인되었습니다.",
                                "All activity for this day is confirmed."
                            ))
                        )
                    } else {
                        List(unconfirmedSegments) { segment in
Group {
                            VStack(alignment: .leading, spacing: 10) {
                                Button {
                                    onSelect(segment)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "questionmark.circle.fill")
                                            .foregroundStyle(Color.tpSecondary)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("\(time(segment.startMinute))–\(time(segment.endMinute))")
                                                .font(.taptionStyle(.headline).monospacedDigit())
                                                .foregroundStyle(Color.tpInk)
                                            Text(language.text(
                                                "\(duration(segment.endMinute - segment.startMinute)) 미확인",
                                                "\(duration(segment.endMinute - segment.startMinute)) unconfirmed"
                                            ))
                                            .font(.taptionFixed(size: 15))
                                            .foregroundStyle(Color.tpSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.taptionStyle(.caption, weight: .semibold))
                                            .foregroundStyle(Color.tpSecondary.opacity(0.7))
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(language.text("시간을 자세히 편집합니다", "Edit this time interval"))
                                VStack(spacing: 6) {
                                    ForEach(Array(quickCategoryRows.enumerated()), id: \.offset) { _, row in
                                        HStack(spacing: 6) {
                                            ForEach(row) { category in
                                                Button {
                                                    guard savingSegmentID == nil else { return }
                                                    savingSegmentID = segment.id
                                                    saveFailedSegmentID = nil
                                                    let candidates = MapHomeUnconfirmedReviewPolicy.segments(
                                                        from: segments,
                                                        for: date
                                                    ).filter { !confirmedSegmentIDs.contains($0.id) }
                                                    Task { @MainActor in
                                                        let saved = await onQuickConfirm(segment, category)
                                                        if !saved {
                                                            saveFailedSegmentID = segment.id
                                                        } else {
                                                            confirmedSegmentIDs.insert(segment.id)
                                                            nextFocusedSegment = MapHomeUnconfirmedReviewPolicy.nextSegment(
                                                                after: segment,
                                                                in: candidates
                                                            )
                                                            hasAdvanced = true
                                                        }
                                                        savingSegmentID = nil
                                                    }
                                                } label: {
                                                    Label(category.localizedTitle(language), systemImage: category.systemImage)
                                                        .font(.system(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .semibold))
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.72)
                                                        .frame(maxWidth: .infinity, minHeight: 44)
                                                        .background(category.tint.opacity(0.18), in: Capsule())
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(savingSegmentID != nil)
                                            }
                                        }
                                    }
                                }
                                if saveFailedSegmentID == segment.id {
                                    Text(language.text(
                                        "저장하지 못했습니다. 다시 시도해 주세요.",
                                        "Could not save. Please try again."
                                    ))
                                    .font(.taptionFixed(size: 12))
                                    .foregroundStyle(Color.tpDanger)
                                }
                            }
                            .padding(.vertical, 6)
                        
}
.listRowBackground(Color.tpSurface)
}
.tpListStyle()
                        .listStyle(.plain)
                    }
                }
            }
            .navigationTitle(language.text("미확인 활동", "Unconfirmed activity"))
            .navigationBarTitleDisplayMode(.inline)
        }
        // 아래로 내리는 핸들 제스처로 닫는다. 저장 중에만 막는다.
        .interactiveDismissDisabled(savingSegmentID != nil)
    }

    private func time(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    private func duration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return language.text("\(remainder)분", "\(remainder)m") }
        return remainder == 0
            ? language.text("\(hours)시간", "\(hours)h")
            : language.text("\(hours)시간 \(remainder)분", "\(hours)h \(remainder)m")
    }
}
