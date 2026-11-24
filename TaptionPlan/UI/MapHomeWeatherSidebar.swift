import SwiftUI
import UIKit

private func mapHomeWeatherSymbolColor(
    _ weather: WeatherContext,
    component: WeatherSymbolPaletteComponent
) -> Color {
    let palette = WeatherSymbolKind(symbolName: weather.symbolName).palette
    let color = component == .primary ? palette.primary : palette.secondary
    return Color(red: color.red, green: color.green, blue: color.blue)
}

struct MapHomeWeatherSidebar: View {
    let date: Date
    let contexts: [WeatherContext]
    let selectedMinute: Int
    let language: MapHomeLanguage
    let visibleStartMinute: Int
    let visibleDurationMinutes: Int

    private let railWidth: CGFloat = 62
    private let verticalInset = MapHomeTimeSidebarMath.verticalInset

    private struct Entry: Identifiable {
        let context: WeatherContext
        let startMinute: Int
        let endMinute: Int

        var id: String { "\(context.id)-\(startMinute)" }
    }

    var body: some View {
        GeometryReader { proxy in
            let railHeight = max(220, proxy.size.height)
            let trackHeight = max(1, railHeight - verticalInset * 2)
            let window = MapHomeTimeSidebarMath.visibleWindow(
                startMinute: visibleStartMinute,
                durationMinutes: visibleDurationMinutes,
                centerMinute: selectedMinute
            )
            let clampedSelectedMinute = min(max(selectedMinute, 0), 1_439)
            let nowComponents = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: Date.now)
            let currentMinute = (nowComponents.hour ?? 0) * 60 + (nowComponents.minute ?? 0)
            let isToday = Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: Date.now)
            let isPastDay = Calendar.autoupdatingCurrent.startOfDay(for: date)
                < Calendar.autoupdatingCurrent.startOfDay(for: Date.now)
            let entries = weatherEntries(splittingAt: isToday ? currentMinute : nil)
            let selectedIndex = entries.firstIndex {
                clampedSelectedMinute >= $0.startMinute
                    && clampedSelectedMinute < $0.endMinute
            }
            let currentIndex = isToday ? entries.firstIndex {
                currentMinute >= $0.startMinute && currentMinute < $0.endMinute
            } : nil
            let yPositions = entries.map { entry in
                let startMinute = max(entry.startMinute, window.lowerBound)
                let endMinute = min(entry.endMinute, window.upperBound)
                let start = MapHomeTimeSidebarMath.position(minute: startMinute, window: window)
                let end = MapHomeTimeSidebarMath.position(minute: endMinute, window: window)
                return verticalInset + trackHeight * (start + end) / 2
            }
            let candidateIndices = entries.indices.filter { index in
                max(entries[index].startMinute, window.lowerBound)
                    < min(entries[index].endMinute, window.upperBound)
            }
            let visibleIndices = MapHomeWeatherRailLayout.visibleIndices(
                yPositions: yPositions,
                candidateIndices: candidateIndices,
                // 방금 지난 칩도 앞세운다. 지금 칸과 가까워 간격 규칙에 밀리면 지난 칸 비활성이 보이지 않았다(WTH1101A02).
                priorityIndices: [selectedIndex, currentIndex, isToday ? entries.lastIndex { $0.endMinute <= currentMinute } : nil].compactMap { $0 }
            )
            ZStack(alignment: .topLeading) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    let startMinute = max(entry.startMinute, window.lowerBound)
                    let endMinute = min(entry.endMinute, window.upperBound)
                    let y = yPositions[index]
                    if startMinute < endMinute, visibleIndices.contains(index) {
                        let itemWidth = MapHomeWeatherRailLayout.itemWidth(
                            railWidth: railWidth
                        )
                        let isSelected = index == selectedIndex
                        let isCurrent = index == currentIndex
                        let isPastSpan = isPastDay || (isToday && entry.endMinute <= currentMinute)
                        let entryMinute = min(
                            max((entry.startMinute + entry.endMinute) / 2, 0),
                            MapHomeTimeSidebarMath.fullDayMinutes
                        )

                        HStack(spacing: MapHomeWeatherRailLayout.scaled(4)) {
                            Image(systemName: MapHomeHomeWeatherKind(symbolName: entry.context.symbolName).sidebarSymbol)
                                .font(.system(
                                    size: MapHomeWeatherRailLayout.scaled(13),
                                    weight: .semibold
                                ))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(
                                    !isPastSpan ? Color.white : mapHomeWeatherSymbolColor(entry.context, component: .primary),
                                    !isPastSpan ? Color.white : mapHomeWeatherSymbolColor(entry.context, component: .secondary)
                                )
                            Text("\(AppRegion.current.temperature(celsius: entry.context.temperatureCelsius))°")
                                .font(.system(
                                    size: MapHomeWeatherRailLayout.scaled(10),
                                    weight: isSelected ? .bold : .semibold,
                                    design: .rounded
                                ))
                                .monospacedDigit()
                                .foregroundStyle(!isPastSpan ? Color.white : (isSelected || isCurrent ? Color.tpAccent : Color.tpInk))
                        }
                        // 지난 시간대는 유리 칸을 흐리게, 남은 시간대는 채운 칸에 흰 글자로 또렷하게 둔다(대표 지시로 반전).
                        .opacity(isPastSpan ? MapHomeWeatherDisplayPolicy.forecastOpacity : 1)
                        .padding(.horizontal, MapHomeWeatherRailLayout.scaled(8))
                        .frame(
                            width: itemWidth,
                            height: MapHomeWeatherRailLayout.itemHeight
                        )
                        // 활성(남은) 칸은 테마 색으로 채우고, 글자·아이콘은 흰색.
                        .taptionRaised(
                            .capsule,
                            fill: isPastSpan ? nil : Color(hex: MapHomeHomeWeatherKind(symbolName: entry.context.symbolName).sidebarFillHex),
                            line: isSelected ? .tpPastelRose : nil,
                            lineWidth: isSelected ? 1.4 : 1
                        )
                        .position(
                            x: MapHomeWeatherRailLayout.itemCenterX(
                                railWidth: railWidth,
                                itemWidth: itemWidth
                            ),
                            y: y
                        )
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            language.text(
                                "\(entryMinute / 60)시 날씨 \(entry.context.condition), \(AppRegion.current.temperature(celsius: entry.context.temperatureCelsius))도",
                                "\(entryMinute / 60):00 weather: \(entry.context.condition), \(AppRegion.current.temperature(celsius: entry.context.temperatureCelsius)) degrees"
                            ) + (entry.context.airQuality.map {
                                let grade = $0.overallGrade.displayName
                                return language.text(", 미세먼지 \(grade)", ", air quality \(grade)")
                            } ?? "")
                        )
                        .accessibilityValue(
                            isSelected
                                ? language.text("선택된 시간", "Selected time")
                                : entry.context.isForecast == true
                                    ? language.text(
                                        "미래 예보 · 비활성",
                                        "Future forecast · inactive"
                                    )
                                    : language.text(
                                        "관측된 날씨 · 활성",
                                        "Observed weather · active"
                                    )
                        )
                    }
                }
            }
            .frame(width: railWidth, height: railHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(language.text("시간축 날씨", "Weather timeline"))
        }
        .frame(width: railWidth)
    }

    private func weatherEntries(splittingAt currentMinute: Int?) -> [Entry] {
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: date)
        return MapHomeWeatherTimelineMath.cachedPersistentSpans(
            for: date,
            contexts: contexts.filter(MapHomeWeatherDisplayPolicy.isComplete),
            calendar: calendar,
            minimumTemperatureChangeCelsius:
                MapHomeWeatherTimelineMath.fullDayTemperatureChangeCelsius
        ).flatMap { entry in
            let start = entry.span.start
            let end = entry.span.end
            let startMinute = min(
                max(Int(start.timeIntervalSince(dayStart) / 60), 0),
                1_439
            )
            let endMinute = min(
                max(Int(ceil(end.timeIntervalSince(dayStart) / 60)), startMinute + 1),
                1_440
            )
            return MapHomeWeatherPastSplit.ranges(start: startMinute, end: endMinute, currentMinute: currentMinute).map {
                Entry(context: entry.context, startMinute: $0.lowerBound, endMinute: $0.upperBound)
            }
        }
    }
}
