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

    /// 그날 구간(`day`)과 날짜와 무관한 구간 묶음(`runs`, PRF1213A07).
    private struct SpanCache {
        var day: (key: SpanKey, spans: [(context: WeatherContext, span: TimeSpan)])?
        var runs: (key: RunKey, runs: [DisplayRun])?
    }

    @MainActor private static var spanCache = SpanCache()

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
        if let day = spanCache.day, day.key == key { return day.spans }
        // 구간 묶음은 날짜와 무관하게 전체 날씨에서 한 번 만든다. 날짜를 바꿀 때마다 저장된 날씨 전체(수천 줄)를
        // 다시 묶어 홈 첫 프레임에서 8ms쯤 걸렸다. 그날 몫만 잘라 결과는 같다(PRF1213A07).
        let runKey = RunKey(
            timeZone: calendar.timeZone, region: AppRegion.current,
            minimumChange: minimumTemperatureChangeCelsius, contexts: contexts
        )
        let runs: [DisplayRun]
        if let cached = spanCache.runs, cached.key == runKey {
            runs = cached.runs
        } else {
            runs = displayRuns(contexts: contexts, calendar: calendar, minimumTemperatureChangeCelsius: minimumTemperatureChangeCelsius)
            spanCache.runs = (runKey, runs)
        }
        let daySpans = Self.spans(of: runs, for: date, calendar: calendar)
        spanCache.day = (key, daySpans)
        return daySpans
    }

    typealias DisplayRun = (context: WeatherContext, start: Date)

    private struct RunKey: Equatable {
        let timeZone: TimeZone
        /// 같은 날씨로 묶는 온도 글자(섭씨·화씨)가 앱 언어 지역을 따른다.
        let region: AppRegion
        let minimumChange: Int
        let contexts: [WeatherContext]
    }

    static func persistentSpans(
        for date: Date,
        contexts: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent,
        minimumTemperatureChangeCelsius: Int = 0
    ) -> [(context: WeatherContext, span: TimeSpan)] {
        spans(
            of: displayRuns(contexts: contexts, calendar: calendar, minimumTemperatureChangeCelsius: minimumTemperatureChangeCelsius),
            for: date,
            calendar: calendar
        )
    }

    /// 보이는 날씨가 바뀌는 자리마다 하나씩. 날짜와 무관하고 시작 시각 순이다.
    static func displayRuns(
        contexts: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent,
        minimumTemperatureChangeCelsius: Int = 0
    ) -> [DisplayRun] {
        let ordered = displayContexts(contexts, calendar: calendar)
        var displayRuns: [DisplayRun] = []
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

        return displayRuns
    }

    /// 그날에 걸친 구간만. 시작이 앞선 순이라 그날 시작을 넘는 첫 구간을 반으로 나눠 찾고, 그날 끝에서 멈춘다.
    static func spans(
        of displayRuns: [DisplayRun],
        for date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [(context: WeatherContext, span: TimeSpan)] {
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? date
        func nextObservedAt(_ index: Int) -> Date {
            index + 1 < displayRuns.count ? displayRuns[index + 1].start : dayEnd
        }
        // 구간 끝(다음 시작, 적어도 1초)은 앞에서 뒤로 줄지 않는다. 그날 시작을 넘지 못하는 앞쪽은 아래 조건에서도 빠진다.
        var low = 0
        var high = displayRuns.count
        while low < high {
            let middle = (low + high) / 2
            if max(nextObservedAt(middle), displayRuns[middle].start.addingTimeInterval(1)) > dayStart {
                high = middle
            } else {
                low = middle + 1
            }
        }
        var result: [(context: WeatherContext, span: TimeSpan)] = []
        for index in low..<displayRuns.count {
            let run = displayRuns[index]
            guard run.start < dayEnd else { break }
            let start = max(run.start, dayStart)
            let end = min(
                max(nextObservedAt(index), run.start.addingTimeInterval(1)),
                dayEnd
            )
            guard start < end, start < dayEnd, end > dayStart else { continue }
            result.append((context: run.context, span: TimeSpan(start: start, end: end)))
        }
        return result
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
