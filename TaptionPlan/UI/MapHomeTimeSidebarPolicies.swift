import SwiftUI
import UIKit

enum MapHomeWeatherDisplayPolicy {
    static let forecastOpacity = 0.58
    static let pillBackgroundOpacity = 0.10

    enum PillBackgroundStyle: Equatable {
        case currentWhite
        case forecastOpaque

        var color: Color {
            switch self {
            case .currentWhite: .white
            case .forecastOpaque: .tpSurface
            }
        }
    }

    static func pillBackgroundStyle(for context: WeatherContext) -> PillBackgroundStyle {
        context.isForecast == true ? .forecastOpaque : .currentWhite
    }

    /// 현재 -1시간보다 앞서 끝난 날씨(지나간 시간대)는 살짝 흐리게 보인다.
    /// 지나간 칩은 배경까지 함께 흐려서 미래 칩(불투명 배경, 흐린 글자)과 확실히 구분한다.
    static let fixedPastPillOpacity = 0.05
    static let fixedPastAge: TimeInterval = 60 * 60

    static func isFixedPast(_ context: WeatherContext, now: Date) -> Bool {
        context.isForecast != true
            && (context.validUntil ?? context.observedAt) <= now.addingTimeInterval(-fixedPastAge)
    }

    static func opacity(for context: WeatherContext) -> Double {
        context.isForecast == true ? forecastOpacity : 1
    }

    static func pillOpacity(for context: WeatherContext, now: Date = .now) -> Double {
        isFixedPast(context, now: now) ? fixedPastPillOpacity : 1
    }

    /// 지난 날씨는 배경만 흐리고 글자·아이콘은 그대로 둔다.
    /// 이미 끝난 시간대(`isPastSpan`)이거나 관측이 오래됐으면 지난 날씨로 보고 배경을 더 흐리게 한다.
    static func backgroundOpacity(for context: WeatherContext, isPastSpan: Bool = false, now: Date = .now) -> Double {
        isPastSpan || isFixedPast(context, now: now) ? fixedPastPillOpacity : pillBackgroundOpacity
    }

    /// 그날 보여 줄 날씨가 있는지. 하루의 처음과 끝을 한 번만 구한다(PRF1202A01).
    static func hasComplete(_ contexts: [WeatherContext], on date: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return false }
        return contexts.contains { $0.observedAt >= day.start && $0.observedAt < day.end && isComplete($0) }
    }

    static func isComplete(_ context: WeatherContext) -> Bool {
        guard context.fetchedAt != nil,
              context.isStale != true,
              !context.condition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !context.symbolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              context.temperatureCelsius.isFinite else {
            return false
        }

        if let airQuality = context.airQuality {
            guard airQuality.pm10MicrogramsPerCubicMeter.isFinite,
                  airQuality.pm25MicrogramsPerCubicMeter.isFinite,
                  !airQuality.providerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
        }
        return true
    }
}

enum MapHomeTimeSidebarDragProjection {
    static func state(
        from base: MapHomeTimeSidebarNLEState,
        translation: CGFloat,
        trackHeight: CGFloat,
        maxMinute: Int,
        sensitivity: CGFloat
    ) -> MapHomeTimeSidebarNLEState {
        MapHomeTimeSidebarNLEState(
            selectedMinute: MapHomeTimeSidebarMath.minuteByDragging(
                baseMinute: base.selectedMinute,
                translation: translation,
                trackHeight: trackHeight,
                maxMinute: maxMinute,
                visibleStartMinute: base.visibleStartMinute,
                visibleDurationMinutes: base.visibleDurationMinutes,
                sensitivity: sensitivity
            ),
            visibleStartMinute: base.visibleStartMinute,
            visibleDurationMinutes: base.visibleDurationMinutes
        )
    }
}

enum MapHomeTimeSidebarViewportProjection {
    static func state(
        from base: MapHomeTimeSidebarNLEState,
        translation: CGFloat,
        trackHeight: CGFloat,
        verticalInset: CGFloat,
        maxMinute: Int,
        sensitivity: CGFloat
    ) -> MapHomeTimeSidebarNLEState {
        let delta = Int(
            (translation / max(trackHeight, 1)
                * CGFloat(base.visibleDurationMinutes)
                * max(sensitivity, 0)).rounded()
        )
        let start = min(
            max(base.visibleStartMinute + delta, 0),
            MapHomeTimeSidebarMath.fullDayMinutes - base.visibleDurationMinutes
        )
        let fixedMinute = MapHomeTimeSidebarMath.minuteByFixedPlayhead(
            trackHeight: trackHeight,
            verticalInset: verticalInset,
            maxMinute: maxMinute,
            visibleStartMinute: start,
            visibleDurationMinutes: base.visibleDurationMinutes
        )
        return MapHomeTimeSidebarNLEState(
            selectedMinute: fixedMinute,
            visibleStartMinute: start,
            visibleDurationMinutes: base.visibleDurationMinutes
        )
    }
}

enum MapHomeTimeSidebarStyle {
    static var panelBackground: Color { Color.tpSurface.opacity(0.10) }
    static var panelBorder: Color { Color.tpLine }
    static var numericColumnBackground: Color { Color.tpSurface.opacity(0.10) }
    static var trackBackground: Color { Color.tpBackground.opacity(0.62) }
    static var handleBackground: Color { Color.tpSurface }
    static let deepPinkHex = "#D94772"
    /// 기본 테마는 분홍 손잡이, 어두운 테마는 면 위에서 읽히도록 글자 색과 같은 밝은 계열을 쓴다.
    static var handleForeground: Color {
        TaptionUITheme.current.palette == nil ? Color(hex: deepPinkHex) : .tpInk
    }
    static var handleBorder: Color {
        TaptionUITheme.current.palette == nil ? Color(hex: deepPinkHex) : .tpLine
    }
    static let handleFontSize: CGFloat = 12
    static let handleFontWeight: Font.Weight = .semibold
    static let handleFontDesign: Font.Design = .rounded
    static let handleCornerRadius: CGFloat = 18
}

enum MapHomeWeatherRailLayout {
    static let minimumItemSpacing: CGFloat = 32
    static let widgetScale: CGFloat = 0.8
    static let itemHeight: CGFloat = 28 * widgetScale

    static func scaled(_ value: CGFloat) -> CGFloat {
        value * widgetScale
    }

    static func itemWidth(railWidth: CGFloat) -> CGFloat {
        max(0, railWidth - 2) * widgetScale
    }

    static func itemCenterX(railWidth: CGFloat, itemWidth: CGFloat) -> CGFloat {
        railWidth - MapHomeWeatherRailAlignmentMath.itemTrailingInset - itemWidth / 2
    }

    static func visibleIndices(
        yPositions: [CGFloat],
        candidateIndices: [Int],
        priorityIndices: [Int],
        minimumSpacing: CGFloat = minimumItemSpacing
    ) -> Set<Int> {
        var kept: [Int] = []
        var visited = Set<Int>()
        let candidates = Set(candidateIndices)
        for index in priorityIndices + candidateIndices where
            candidates.contains(index)
                && yPositions.indices.contains(index)
                && visited.insert(index).inserted
        {
            if kept.allSatisfy({ abs(yPositions[$0] - yPositions[index]) >= minimumSpacing }) {
                kept.append(index)
            }
        }
        return Set(kept)
    }
}

enum MapHomeTimeSidebarHandleSide {
    case leading
    case trailing

    var allowsDrag: Bool {
        true
    }
}

struct MapHomeTimeSidebarActivity {
    let systemImage: String
    let tint: Color
    let accessibilityLabel: String
    let stickmanAction: MapHomeStickmanAction

    static func majorCategory(
        _ categoryID: String,
        accessibilityLabel: String? = nil,
        categoryColors: [String: String] = [:]
    ) -> Self {
        let category = MapHomeSidebarMajorCategory.presentation(
            for: categoryID,
            categoryColors: categoryColors
        )
        let icon = categoryID == "movement"
            ? MapHomeMovementIcon.systemImage(for: accessibilityLabel ?? category.title)
            : category.systemImage
        let title = accessibilityLabel ?? category.title
        return Self(
            systemImage: icon,
            tint: category.tint,
            accessibilityLabel: title,
            stickmanAction: MapHomeStickmanActionResolver.action(
                for: categoryID,
                label: title
            )
        )
    }
}

enum MapHomeMovementIcon {
    static func systemImage(for label: String) -> String {
        let value = label.lowercased()
        if value.contains("지하철") || value.contains("subway") || value.contains("metro") {
            return "tram.fill"
        }
        if value.contains("버스") || value.contains("bus") || value.contains("transit") {
            return "bus.fill"
        }
        if value.contains("택시") || value.contains("taxi") {
            return "car.side.fill"
        }
        if value.contains("기차") || value.contains("열차") || value.contains("train") {
            return "train.side.front.car"
        }
        if value.contains("비행기") || value.contains("항공") || value.contains("airplane") {
            return "airplane"
        }
        if value.contains("배") || value.contains("선박") || value.contains("ship") {
            return "ferry.fill"
        }
        if value.contains("자전거") || value.contains("cycling") || value.contains("bike") {
            return "bicycle"
        }
        if value.contains("자동차") || value.contains("자가용") || value.contains("차량")
            || value.contains("car") || value.contains("driving") {
            return "car.fill"
        }
        return "figure.walk.motion"
    }
}
