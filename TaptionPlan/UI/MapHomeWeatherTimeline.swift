import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

enum MapHomeWeatherTimelineMath {
    static let fullDayTemperatureChangeCelsius = 2

    static func context(
        at date: Date,
        contexts: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent
    ) -> WeatherContext? {
        displayContexts(contexts, calendar: calendar)
            .filter { $0.observedAt <= date }
            .max { $0.observedAt < $1.observedAt }
    }

    private struct SpanKey: Equatable {
        let dayStart: Date
        let timeZone: TimeZone
        let minimumChange: Int
        let contexts: [WeatherContext]
    }

    @MainActor private static var spanCache: (key: SpanKey, spans: [(context: WeatherContext, span: TimeSpan)])?

    /// 같은 날·같은 날씨 값이면 지난 계산을 그대로 쓴다. 홈 화면이 다시 그려질 때마다 구간을 새로 묶으면
    /// 위에 뜬 시트(가계부)의 스크롤이 끊겼다(LGS1115A01).
    @MainActor private static var completeCache: (input: [WeatherContext], output: [WeatherContext])?

    /// 값이 온전한 날씨만. 같은 배열이면 지난 결과(같은 저장 공간)를 돌려줘, 그릴 때마다 전체를 새로 거르고
    /// 구간 캐시 열쇠를 원소마다 비교하던 일을 없앤다(PRF1211A01).
    @MainActor
    static func completeContexts(_ contexts: [WeatherContext]) -> [WeatherContext] {
        if let completeCache, completeCache.input == contexts { return completeCache.output }
        let output = contexts.filter(MapHomeWeatherDisplayPolicy.isComplete)
        completeCache = (contexts, output)
        return output
    }

    @MainActor
    static func cachedPersistentSpans(
        for date: Date,
        contexts: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent,
        minimumTemperatureChangeCelsius: Int = 0
    ) -> [(context: WeatherContext, span: TimeSpan)] {
        let key = SpanKey(
            dayStart: calendar.startOfDay(for: date), timeZone: calendar.timeZone,
            minimumChange: minimumTemperatureChangeCelsius, contexts: contexts
        )
        if let spanCache, spanCache.key == key { return spanCache.spans }
        let spans = persistentSpans(for: date, contexts: contexts, calendar: calendar, minimumTemperatureChangeCelsius: minimumTemperatureChangeCelsius)
        spanCache = (key, spans)
        return spans
    }

    static func persistentSpans(
        for date: Date,
        contexts: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent,
        minimumTemperatureChangeCelsius: Int = 0
    ) -> [(context: WeatherContext, span: TimeSpan)] {
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? date
        let ordered = displayContexts(contexts, calendar: calendar)
        var displayRuns: [(context: WeatherContext, start: Date)] = []
        var lastDisplayedContext: WeatherContext?

        for context in ordered {
            guard let lastIndex = displayRuns.indices.last else {
                displayRuns.append((context: context, start: context.observedAt))
                lastDisplayedContext = context
                continue
            }
            if !startsNewDisplayRun(
                from: lastDisplayedContext ?? displayRuns[lastIndex].context,
                to: context,
                minimumTemperatureChangeCelsius: minimumTemperatureChangeCelsius
            ) {
                if minimumTemperatureChangeCelsius == 0 {
                    displayRuns[lastIndex].context = context
                }
            } else {
                displayRuns.append((context: context, start: context.observedAt))
                lastDisplayedContext = context
            }
        }

        return displayRuns.enumerated().compactMap { index, run in
            let nextObservedAt = index + 1 < displayRuns.count
                ? displayRuns[index + 1].start
                : dayEnd
            let start = max(run.start, dayStart)
            let end = min(
                max(nextObservedAt, run.start.addingTimeInterval(1)),
                dayEnd
            )
            guard start < end, start < dayEnd, end > dayStart else { return nil }
            return (context: run.context, span: TimeSpan(start: start, end: end))
        }
    }

    private static func displayContexts(
        _ contexts: [WeatherContext],
        calendar: Calendar
    ) -> [WeatherContext] {
        let ordered = coalescedDisplayContexts(contexts).sorted {
            if $0.observedAt != $1.observedAt {
                return $0.observedAt < $1.observedAt
            }
            if ($0.isForecast == true) != ($1.isForecast == true) {
                return $0.isForecast != true
            }
            if $0.fetchedAt != $1.fetchedAt {
                return ($0.fetchedAt ?? .distantPast)
                    < ($1.fetchedAt ?? .distantPast)
            }
            return $0.id.uuidString < $1.id.uuidString
        }
        var result: [(bucket: Date, context: WeatherContext)] = []
        result.reserveCapacity(ordered.count)
        for context in ordered {
            let bucket = calendar.dateInterval(
                of: .minute,
                for: context.observedAt
            )?.start ?? context.observedAt
            guard let lastIndex = result.indices.last,
                  result[lastIndex].bucket == bucket else {
                result.append((bucket: bucket, context: context))
                continue
            }
            let current = result[lastIndex].context
            if prefersForDisplay(context, over: current) {
                result[lastIndex].context = context
            }
        }
        return result.map(\.context)
    }

    static func coalescedDisplayContexts(
        _ contexts: [WeatherContext]
    ) -> [WeatherContext] {
        (
            WeatherTimelineEngine.coalesced(
                contexts.filter { $0.isForecast != true }
            )
            + WeatherTimelineEngine.coalesced(
                contexts.filter { $0.isForecast == true }
            )
        ).sorted {
            if $0.observedAt != $1.observedAt {
                return $0.observedAt < $1.observedAt
            }
            if ($0.isForecast == true) != ($1.isForecast == true) {
                return $0.isForecast != true
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private static func prefersForDisplay(
        _ candidate: WeatherContext,
        over current: WeatherContext
    ) -> Bool {
        if ((candidate.isForecast == true) != (current.isForecast == true)) {
            return candidate.isForecast != true
        }
        if candidate.observedAt != current.observedAt {
            return candidate.observedAt > current.observedAt
        }
        if candidate.fetchedAt != current.fetchedAt {
            return (candidate.fetchedAt ?? .distantPast)
                > (current.fetchedAt ?? .distantPast)
        }
        return candidate.id.uuidString > current.id.uuidString
    }

    private static func startsNewDisplayRun(
        from previous: WeatherContext,
        to current: WeatherContext,
        minimumTemperatureChangeCelsius: Int
    ) -> Bool {
        guard previous.symbolName == current.symbolName else { return true }

        let previousTemperature = Int(previous.temperatureCelsius.rounded())
        let currentTemperature = Int(current.temperatureCelsius.rounded())
        let temperatureChange = abs(currentTemperature - previousTemperature)
        if minimumTemperatureChangeCelsius > 0 {
            return temperatureChange >= minimumTemperatureChangeCelsius
        }
        return temperatureChange != 0
    }
}

enum MapHomeWeatherDisplayCache {
    static func merged(
        cached: [WeatherContext],
        incoming: [WeatherContext]
    ) -> [WeatherContext] {
        let fresh = incoming.filter(MapHomeWeatherDisplayPolicy.isComplete)
        guard !fresh.isEmpty else { return cached }
        return Array(MapHomeWeatherTimelineMath.coalescedDisplayContexts(
            cached + fresh
        ).suffix(maximumContexts))
    }

    /// 512였을 때는 날씨가 한 번 갱신되면 최근 약 일주일치만 남아 그보다 옛 날의 날씨가 홈에서 사라졌다(PRF1210A09).
    /// 합치기는 날씨가 바뀔 때만 돌므로 저장된 날씨를 다 담을 만큼 넉넉히 둔다(시간당 한 줄이면 2년쯤).
    static let maximumContexts = 20_000

    @MainActor private static var initialCache: (stored: [WeatherContext], display: [WeatherContext])?

    /// 홈을 처음 만들 때의 날씨. 부모가 홈을 다시 만들 때마다 불리므로 저장된 날씨가 그대로면 지난 값을 쓴다(PRF1202A01).
    @MainActor
    static func initial(_ stored: [WeatherContext]) -> [WeatherContext] {
        if let initialCache, initialCache.stored == stored { return initialCache.display }
        let display = MapHomeWeatherTimelineMath.coalescedDisplayContexts(stored.filter(MapHomeWeatherDisplayPolicy.isComplete))
        initialCache = (stored, display)
        return display
    }

    static func contexts(
        incoming: [WeatherContext],
        cached: [WeatherContext]
    ) -> [WeatherContext] {
        let merged = merged(cached: cached, incoming: incoming)
        return merged.isEmpty ? incoming : merged
    }
}
