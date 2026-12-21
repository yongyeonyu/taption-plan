import SwiftUI
import TaptionMapHomeKit

// 지도 시간표의 순수 계산은 TaptionMapHomeKit에 둔다. 앱 값에 연결하는 부분만 남긴다(PKG1212A01 B2).

extension MapHomeTimeSidebarMath {
    static func selectionHandleTouchFrame(
        side: MapHomeTimeSidebarHandleSide,
        leadingCenterX: CGFloat,
        trailingCenterX: CGFloat,
        leadingHitWidth: CGFloat,
        trailingHitWidth: CGFloat,
        totalWidth: CGFloat
    ) -> CGRect {
        let splitX = (leadingCenterX + trailingCenterX) / 2
        let minimumX: CGFloat
        let maximumX: CGFloat
        switch side {
        case .leading:
            minimumX = leadingCenterX - leadingHitWidth / 2
            maximumX = min(splitX, leadingCenterX + leadingHitWidth / 2)
        case .trailing:
            minimumX = max(splitX, trailingCenterX - trailingHitWidth / 2)
            maximumX = trailingCenterX + trailingHitWidth / 2
        }
        let clampedMinimumX = min(max(minimumX, 0), max(totalWidth, 1))
        let clampedMaximumX = min(max(maximumX, clampedMinimumX), max(totalWidth, 1))
        return CGRect(
            x: clampedMinimumX,
            y: 0,
            width: max(clampedMaximumX - clampedMinimumX, 1),
            height: 1
        )
    }

    static func resetState(selectedMinute: Int) -> MapHomeTimeSidebarNLEState {
        MapHomeTimeSidebarNLEState(
            selectedMinute: min(max(selectedMinute, 0), fullDayMinutes - 1),
            visibleStartMinute: 0,
            visibleDurationMinutes: fullDayMinutes
        )
    }

    static func unconfirmedReviewMarkerCenters(
        segments: [MapHomeTimeRailSegment],
        window: ClosedRange<Int>,
        trackHeight: CGFloat,
        verticalInset: CGFloat = MapHomeTimeSidebarMath.verticalInset
    ) -> [String: CGFloat] {
        let height = max(0, trackHeight)
        let centers = segments.compactMap { segment -> (String, CGFloat)? in
            let start = max(segment.startMinute, window.lowerBound)
            let end = min(segment.endMinute, window.upperBound)
            guard start < end else { return nil }
            return (
                segment.id,
                verticalInset + height * segmentCenterPosition(
                    start: start,
                    end: end,
                    window: window
                )
            )
        }
        return Dictionary(uniqueKeysWithValues: centers)
    }

    /// 미확인 아이콘끼리 칩 높이보다 가까우면 한 묶음으로 본다. 위에서 아래 순서로 묶는다.
    static func reviewMarkerGroups(
        segments: [MapHomeTimeRailSegment],
        centers: [String: CGFloat],
        iconSize: CGFloat = TaptionChip.height
    ) -> [[MapHomeTimeRailSegment]] {
        let sorted = segments.sorted { (centers[$0.id] ?? 0) < (centers[$1.id] ?? 0) }
        var groups: [[MapHomeTimeRailSegment]] = []
        var lastY: CGFloat?
        for segment in sorted {
            let y = centers[segment.id] ?? 0
            if let lastY, y - lastY < iconSize, !groups.isEmpty {
                groups[groups.count - 1].append(segment)
            } else {
                groups.append([segment])
            }
            lastY = y
        }
        return groups
    }

    static func visibleRulerLabels(window: ClosedRange<Int>) -> MapHomeTimeRulerLabels {
        visibleRulerLabels(
            window: window,
            durationMinutes: fullDayMinutes,
            trackHeight: 1_000_000
        )
    }

    static func visibleRulerLabels(
        window: ClosedRange<Int>,
        durationMinutes: Int,
        trackHeight: CGFloat,
        minimumStep: Int = 0
    ) -> MapHomeTimeRulerLabels {
        let hours = visibleHourLabels(
            window: window,
            durationMinutes: durationMinutes,
            trackHeight: trackHeight
        )

        let minuteStep = minuteRulerStep(
            durationMinutes: durationMinutes,
            trackHeight: trackHeight,
            minimumStep: minimumStep
        )
        let firstMinute = max(
            0,
            ((window.lowerBound + minuteStep - 1) / minuteStep) * minuteStep
        )
        let lastMinute = min(
            fullDayMinutes,
            (window.upperBound / minuteStep) * minuteStep
        )
        let minutes: [Int]
        if firstMinute <= lastMinute {
            minutes = stride(from: firstMinute, through: lastMinute, by: minuteStep)
                .filter { !$0.isMultiple(of: 60) }
        } else {
            minutes = []
        }
        return MapHomeTimeRulerLabels(hours: hours, minutes: minutes)
    }

    static func visibleRulerRows(
        window: ClosedRange<Int>,
        durationMinutes: Int,
        trackHeight: CGFloat,
        minimumStep: Int = 0
    ) -> [MapHomeTimeRulerRow] {
        let labels = visibleRulerLabels(
            window: window,
            durationMinutes: durationMinutes,
            trackHeight: trackHeight,
            minimumStep: minimumStep
        )
        let hourMinutes = labels.hours.map { $0 * 60 }
        let marks = Set(hourMinutes + labels.minutes).sorted()
        return marks.map { minute in
            let isHour = hourMinutes.contains(minute)
            return MapHomeTimeRulerRow(
                minute: minute,
                hour: isHour ? minute / 60 : nil,
                minuteComponent: isHour ? nil : minute % 60
            )
        }
    }
}

/// 오늘 날씨 칩이 지금을 가로지르면 지난 부분과 남은 부분으로 나눈다.
/// 같은 날씨가 길게 이어져 한 칩이 지난 시간까지 덮으면 끝 시각이 미래라 지난 칸 비활성이 사라졌다(WTH1101A01).
enum MapHomeWeatherPastSplit {
    static func ranges(start: Int, end: Int, currentMinute: Int?) -> [Range<Int>] {
        guard let now = currentMinute, start < now, now < end else { return [start..<end] }
        return [start..<now, now..<end]
    }
}
