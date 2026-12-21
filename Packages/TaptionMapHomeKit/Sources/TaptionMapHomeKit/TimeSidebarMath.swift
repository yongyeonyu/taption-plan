import CoreGraphics
import Foundation

/// 지도 시간표의 눈금·확대·드래그·배치 계산(PKG1212A01 B2).
public enum MapHomeTimeSidebarMath {
    public static let fullDayMinutes = 1_440
    public static let zoomDurations = [1_440, 720, 360, 180, 60]
    /// 트랙 위·아래 여백. 아래 여백 안에 원형 연필 단추가 들어가, 안쪽 내용(눈금·트랙)을 28에서 40으로 줄였다(ARC1030A05).
    public static let verticalInset: CGFloat = 40
    public static let reviewMarkerHitHeight: CGFloat = 44
    public static let standardDragSensitivity: CGFloat = 1.6
    public static let precisionDragSensitivity: CGFloat = 0.25
    public static let edgeScrollPointsPerSecond: CGFloat = 192
    public static let rulerNumericColumnWidth: CGFloat = 32
    public static let rulerLabelTrailingInset: CGFloat = 6
    public static let rulerTickWidth: CGFloat = 6
    public static let rulerHourColumnWidth: CGFloat = 12
    public static let rulerMinuteColumnWidth: CGFloat = 12
    public static let rulerColumnSpacing: CGFloat = 2
    public static let minimumRulerLabelSpacing: CGFloat = 24
    public static let selectionTimeBlockWidth: CGFloat = 44
    public static let handleDoubleTapHitScale: CGFloat = 1.5
    public static let selectionTimeBlockHitWidth: CGFloat =
        selectionTimeBlockWidth * handleDoubleTapHitScale
    /// 4pt 움직여야 손잡이 드래그가 시작된다. 그 아래는 탭(한 번 알림·두 번 편집)으로 처리한다(PRF1101A01).
    public static let handleDragMinimumDistance: CGFloat = 4
    public static let handleDragHitHeight: CGFloat = 88
    public static let trailingHandleDragHitHeight: CGFloat = handleDragHitHeight * 1.5
    public static let handleLaneWidth: CGFloat = 69
    public static let activeRailWidth: CGFloat = 7
    public static let handleVisualSize = CGSize(width: 44, height: 44)
    public static let handleRailGap: CGFloat = 4
    public static let weatherDockGap: CGFloat = 4

    public static func selectedTimeCardFrame(
        availableHeight: CGFloat,
        selectedMinute: Int,
        visibleStartMinute: Int,
        visibleDurationMinutes: Int,
        verticalInset: CGFloat = MapHomeTimeSidebarMath.verticalInset
    ) -> CGRect {
        let height = max(0, availableHeight)
        let inset = min(max(0, verticalInset), height / 2)
        let trackHeight = max(1, height - inset * 2)
        let window = visibleWindow(
            startMinute: visibleStartMinute,
            durationMinutes: visibleDurationMinutes,
            centerMinute: selectedMinute
        )
        let center = min(max(selectedMinute, 0), fullDayMinutes - 1)
        let start = max(window.lowerBound, center - 60)
        let end = min(window.upperBound, center + 60)
        let top = inset + trackHeight * position(minute: start, window: window)
        let bottom = inset + trackHeight * position(minute: end, window: window)
        return CGRect(x: 0, y: top, width: 0, height: max(1, bottom - top))
    }

    public static func totalWidth(railWidth: CGFloat) -> CGFloat {
        handleLaneWidth + railWidth
    }

    public static func rulerLabelCenterX(
        railOriginX: CGFloat,
        railWidth: CGFloat,
        numericColumnWidth: CGFloat,
        trailingInset: CGFloat = rulerLabelTrailingInset
    ) -> CGFloat {
        railOriginX + railWidth - numericColumnWidth / 2 - max(0, trailingInset)
    }

    public static func interactionWidth(
        railWidth: CGFloat,
        trailingInteractionWidth: CGFloat = 0
    ) -> CGFloat {
        totalWidth(railWidth: railWidth) + max(0, trailingInteractionWidth)
    }

    public static func trackCenterX(
        railOriginX: CGFloat,
        railWidth: CGFloat,
        numericColumnWidth: CGFloat,
        activeRailWidth: CGFloat
    ) -> CGFloat {
        railOriginX + railWidth - numericColumnWidth - activeRailWidth / 2 - 1
    }

    public static let scheduleBadgeRadius: CGFloat = 11
    public static let scheduleBadgeRailGap: CGFloat = 4
    public static let scheduleBadgeColumnWidth: CGFloat = 26

    /// 일정·메모 표식의 기준 x. 날씨 칩이 있으면 칩 왼쪽 끝에 맞추고, 없으면 사이드바 왼쪽 바깥에 띄운다.
    public static func scheduleBadgeBaseX(hasWeatherChips: Bool) -> CGFloat {
        hasWeatherChips
            ? handleLaneWidth - 41
            : handleLaneWidth - scheduleBadgeRailGap - scheduleBadgeRadius
    }

    /// 날씨 칩이 없을 때 표식이 들어갈 열(0이 사이드바 쪽, 커질수록 왼쪽).
    /// 미확인 아이콘이 0열을 먼저 차지하고, 표식은 위부터 겹치지 않는 가장 오른쪽 열에 놓는다.
    public static func scheduleBadgeColumns(
        badges: [(id: String, y: CGFloat)],
        reviewMarkerYs: [CGFloat],
        minimumGap: CGFloat = 24
    ) -> [String: Int] {
        var occupied: [[CGFloat]] = [reviewMarkerYs]
        var columns: [String: Int] = [:]
        for badge in badges.sorted(by: { ($0.y, $0.id) < ($1.y, $1.id) }) {
            let column = occupied.firstIndex { taken in
                taken.allSatisfy { abs($0 - badge.y) >= minimumGap }
            } ?? occupied.count
            if column == occupied.count { occupied.append([]) }
            occupied[column].append(badge.y)
            columns[badge.id] = column
        }
        return columns
    }

    public static func handleCenterX(
        trackX: CGFloat,
        activeRailWidth: CGFloat
    ) -> CGFloat {
        trackX - activeRailWidth / 2 - handleRailGap - handleVisualSize.width / 2
    }

    public static func handleHitCenterY(
        handleCenterY: CGFloat,
        railHeight: CGFloat,
        hitHeight: CGFloat
    ) -> CGFloat {
        min(max(handleCenterY, hitHeight / 2), railHeight - hitHeight / 2)
    }

    public static func handleDoubleTapHitSize(
        railWidth: CGFloat,
        handleHeight: CGFloat
    ) -> CGSize {
        CGSize(
            width: railWidth * handleDoubleTapHitScale,
            height: handleHeight * handleDoubleTapHitScale
        )
    }

    public static func rulerFontSize(durationMinutes: Int) -> CGFloat {
        10
    }

    public static func rulerColumnWidth(durationMinutes: Int) -> CGFloat {
        min(12, max(10, ceil(rulerFontSize(durationMinutes: durationMinutes) * 1.2)))
    }

    public static func minimumRulerLabelSpacing(durationMinutes: Int) -> CGFloat {
        max(
            minimumRulerLabelSpacing,
            ceil(rulerFontSize(durationMinutes: durationMinutes) + 2)
        )
    }

    public static func rulerLabelsStartX(railWidth: CGFloat) -> CGFloat {
        railWidth - rulerNumericColumnWidth + rulerTickWidth
    }

    public static func selectionTimeBlockCenterX(
        railWidth: CGFloat,
        railOriginX: CGFloat = 0,
        trackX: CGFloat,
        activeRailWidth: CGFloat
    ) -> CGFloat {
        let ideal = trackX + activeRailWidth / 2 + 17
        let halfWidth = selectionTimeBlockWidth / 2
        return min(
            max(ideal, railOriginX + halfWidth),
            railOriginX + railWidth - halfWidth
        )
    }

    public static func duration(afterZoomStep step: Int, from durationMinutes: Int) -> Int {
        let index = zoomDurations.firstIndex(of: durationMinutes)
            ?? zoomDurations.closestIndex(to: durationMinutes)
        return zoomDurations[min(max(index + step, 0), zoomDurations.count - 1)]
    }

    public static func visibleWindow(
        startMinute: Int,
        durationMinutes: Int,
        centerMinute: Int
    ) -> ClosedRange<Int> {
        let duration = min(max(durationMinutes, 60), fullDayMinutes)
        let start = min(max(startMinute, 0), fullDayMinutes - duration)
        return start...(start + duration)
    }

    public static func visibleWindow(
        centerMinute: Int,
        durationMinutes: Int
    ) -> ClosedRange<Int> {
        visibleWindow(
            startMinute: startMinute(centerMinute: centerMinute, durationMinutes: durationMinutes),
            durationMinutes: durationMinutes,
            centerMinute: centerMinute
        )
    }

    public static func startMinute(centerMinute: Int, durationMinutes: Int) -> Int {
        let duration = min(max(durationMinutes, 60), fullDayMinutes)
        let half = duration / 2
        let center = min(max(centerMinute, 0), fullDayMinutes)
        return min(max(center - half, 0), fullDayMinutes - duration)
    }

    public static func maximumVisibleStart(durationMinutes: Int) -> Int {
        fullDayMinutes - min(max(durationMinutes, 60), fullDayMinutes)
    }

    public static func startMinuteRevealingSelection(
        selectedMinute: Int,
        visibleStartMinute: Int,
        durationMinutes: Int
    ) -> Int {
        let duration = min(max(durationMinutes, 60), fullDayMinutes)
        let start = min(max(visibleStartMinute, 0), fullDayMinutes - duration)
        if (start...(start + duration)).contains(selectedMinute) { return start }
        return startMinute(centerMinute: selectedMinute, durationMinutes: duration)
    }

    public static func position(minute: Int, window: ClosedRange<Int>) -> CGFloat {
        let span = max(window.upperBound - window.lowerBound, 1)
        return min(max(CGFloat(minute - window.lowerBound) / CGFloat(span), 0), 1)
    }

    public static func segmentCenterPosition(
        start: Int,
        end: Int,
        window: ClosedRange<Int>
    ) -> CGFloat {
        (position(minute: start, window: window)
            + position(minute: end, window: window)) / 2
    }

    public static func spanFraction(start: Int, end: Int, window: ClosedRange<Int>) -> CGFloat {
        position(minute: end, window: window) - position(minute: start, window: window)
    }

    /// 상세 활동 구간 중 업무로 칠해진 부분만 남긴다. 다른 대분류 위에는 무늬를 놓지 않는다.
    public static func visibleHours(window: ClosedRange<Int>) -> [Int] {
        let first = max(0, Int(ceil(Double(window.lowerBound) / 60)))
        let last = min(24, Int(floor(Double(window.upperBound) / 60)))
        return Array(first...max(first, last))
    }

    public static func visibleHourLabels(
        window: ClosedRange<Int>,
        durationMinutes: Int,
        trackHeight: CGFloat
    ) -> [Int] {
        let hours = visibleHours(window: window)
        guard hours.count > 1 else { return hours }
        let duration = CGFloat(min(max(durationMinutes, 60), fullDayMinutes))
        let pointsPerHour = max(trackHeight, 1) * 60 / duration
        let step = max(
            1,
            Int(ceil(
                minimumRulerLabelSpacing(durationMinutes: durationMinutes)
                    / max(pointsPerHour, 1)
            ))
        )
        return hours.enumerated().compactMap { index, hour in
            index.isMultiple(of: step) || index == hours.count - 1
                ? hour
                : nil
        }
    }

    public static func visibleMinuteMarks(window: ClosedRange<Int>) -> [Int] {
        let first = min(max(window.lowerBound, 0), fullDayMinutes)
        let last = min(max(window.upperBound, first), fullDayMinutes)
        return Array(first...last)
    }

    /// 분 글자 간격. 화면 높이로 정한 간격과 사용자가 고른 최소 간격(`minimumStep`) 중 넓은 쪽을 쓴다.
    public static func minuteRulerStep(
        durationMinutes: Int,
        trackHeight: CGFloat,
        minimumStep: Int = 0
    ) -> Int {
        let duration = CGFloat(min(max(durationMinutes, 1), fullDayMinutes))
        let pointsPerMinute = max(trackHeight, 1) / duration
        let spacing = minimumRulerLabelSpacing(durationMinutes: durationMinutes)
        let fitted = [1, 5, 10, 15, 20, 30, 60, 120].first {
            pointsPerMinute * CGFloat($0) >= spacing
        } ?? 30
        return max(fitted, minimumStep)
    }

    public static func showsTenMinuteRuler(durationMinutes: Int) -> Bool {
        durationMinutes < fullDayMinutes
    }

    public static func showsMinuteTicks(durationMinutes: Int) -> Bool {
        durationMinutes <= 60
    }

    public static func maximumSelectableMinute(for date: Date, now: Date, calendar: Calendar = .current) -> Int {
        guard calendar.isDate(date, inSameDayAs: now) else { return 1439 }
        let components = calendar.dateComponents([.hour, .minute], from: now)
        return min(1439, max(0, (components.hour ?? 0) * 60 + (components.minute ?? 0)))
    }

    /// A past day has no moving "now" cutoff: render its complete archived
    /// route until the user chooses a time on the rail.
    public static func defaultTimelineMinute(
        for date: Date,
        now: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Int {
        guard calendar.isDate(date, inSameDayAs: now) else {
            return fullDayMinutes
        }
        let components = calendar.dateComponents([.hour, .minute], from: now)
        return min(
            fullDayMinutes - 1,
            max(0, (components.hour ?? 0) * 60 + (components.minute ?? 0))
        )
    }

    public static func minuteByLocation(
        y: CGFloat,
        trackHeight: CGFloat,
        verticalInset: CGFloat,
        maxMinute: Int,
        visibleStartMinute: Int = 0,
        visibleDurationMinutes: Int = fullDayMinutes
    ) -> Int {
        guard trackHeight > 0 else { return 0 }
        let position = min(max(y - verticalInset, 0), trackHeight)
        let duration = min(max(visibleDurationMinutes, 1), fullDayMinutes)
        let minute = visibleStartMinute + Int((position / trackHeight * CGFloat(duration)).rounded())
        return min(max(minute, 0), maxMinute)
    }

    public static func minuteByDragging(
        baseMinute: Int,
        translation: CGFloat,
        trackHeight: CGFloat,
        maxMinute: Int,
        visibleStartMinute: Int,
        visibleDurationMinutes: Int,
        sensitivity: CGFloat = 1
    ) -> Int {
        guard trackHeight > 0 else { return min(max(baseMinute, 0), maxMinute) }
        let duration = min(max(visibleDurationMinutes, 1), fullDayMinutes)
        let delta = Int(
            (translation / trackHeight * CGFloat(duration) * max(sensitivity, 0)).rounded()
        )
        let lower = min(max(visibleStartMinute, 0), fullDayMinutes - duration)
        let upper = min(max(lower + duration, 0), maxMinute)
        return min(max(baseMinute + delta, lower), upper)
    }

    public static func minuteByFixedPlayhead(
        trackHeight: CGFloat,
        verticalInset: CGFloat,
        maxMinute: Int,
        visibleStartMinute: Int,
        visibleDurationMinutes: Int
    ) -> Int {
        minuteByLocation(
            y: verticalInset + trackHeight / 2,
            trackHeight: trackHeight,
            verticalInset: verticalInset,
            maxMinute: maxMinute,
            visibleStartMinute: visibleStartMinute,
            visibleDurationMinutes: visibleDurationMinutes
        )
    }
}

private extension Array where Element == Int {
    func closestIndex(to value: Int) -> Int {
        enumerated().min(by: { abs($0.element - value) < abs($1.element - value) })?.offset ?? 0
    }
}
