import Foundation

/// 여러 날 영상이 쓰는 위치 표본 읽기. 경로 영상과 도시 여행 지도 영상이 같은 길로 읽는다(TRV1108A01).
///
/// 하루씩 읽어 줄인 표본만 남긴다. 여러 날의 `SensorReading`을 한꺼번에 메모리에 두지 않는다.
/// 판독이 없는 날은 저장된 이동·장소로 경로를 지어내지 않고 날 수만 센다. 한 번 읽은 날은 캐시에서 연다.
@MainActor
enum MapHomeRangeSampleLoader {
    struct Loaded {
        let span: TimeSpan
        let samples: [MapHomeRangeTripPlan.Sample]
        let missing: Int
        /// 앱이 저장한 이동 구간의 이동 수단(MVR1121A03). 영상의 이동 동작은 이것을 먼저 쓴다.
        var travel: [MapHomeRangeTripPlan.ModeSpan] = []
    }

    /// 취소되면 nil. `progress`는 0...100 정수다.
    static func read(
        model: AppModel, span: TimeSpan, calendar: Calendar = .autoupdatingCurrent, progress: (Int) -> Void
    ) async -> Loaded? {
        let days = max(1, Int((span.duration / 86_400).rounded(.up)))
        var samples: [MapHomeRangeTripPlan.Sample] = []
        // 사용자가 나중에 고친 이동 수단도 반영되게, 캐시 표본에도 읽을 때마다 앱 구간 값을 다시 입힌다.
        let travel = MapHomeRangeTripPlan.modeSpans(from: model.snapshot.travel, in: span)
        var missing = 0
        var dayIndex = 0
        var dayStart = span.start
        var lastPercent = -1
        while dayStart < span.end {
            let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: dayStart)) ?? span.end
            var daySamples: [MapHomeRangeTripPlan.Sample]
            if let cached = await cachedSamples(dayStart: dayStart, calendar: calendar) {
                daySamples = MapHomeRangeTripPlan.applying(travel, to: cached)
            } else {
                let daySpan = TimeSpan(start: dayStart, end: min(next, span.end))
                let loaded = await model.routeReadingsForRange(in: daySpan)
                // nil이면 헬스킷을 못 읽었다(꺼짐·실패). 걷기를 뺀 이 결과는 이번 영상에만 쓰고 캐시에 두지 않는다.
                let walkingSpans = await model.healthWalkingSpansForRange(in: daySpan)
                // 캐시에는 앱 구간 값을 입히기 전의 표본을 둔다. 구간을 지우거나 줄여도 원래 판정으로 돌아갈 수 있어야 한다.
                let raw = await thinnedSamples(from: loaded.readings, healthWalkingSpans: walkingSpans ?? [])
                daySamples = MapHomeRangeTripPlan.applying(travel, to: raw)
                if Task.isCancelled { return nil }
                if walkingSpans != nil { await storeSamples(raw, dayStart: dayStart, calendar: calendar) }
            }
            if Task.isCancelled { return nil }
            samples += daySamples
            if daySamples.isEmpty { missing += 1 }
            dayIndex += 1
            let percent = min(100, dayIndex * 100 / days)
            if percent != lastPercent {
                lastPercent = percent
                progress(percent)
            }
            dayStart = next
        }
        return Loaded(span: span, samples: samples, missing: missing, travel: travel)
    }

    /// 주 스레드 밖에서 하루치를 표본으로 줄인다.
    private nonisolated static func thinnedSamples(
        from readings: [SensorReading], healthWalkingSpans: [TimeSpan]
    ) async -> [MapHomeRangeTripPlan.Sample] {
        MapHomeRangeTripPlan.thinned(
            MapHomeRangeTripPlan.samples(from: readings, healthWalkingSpans: healthWalkingSpans).sorted { $0.time < $1.time }
        )
    }

    private nonisolated static func cachedSamples(dayStart: Date, calendar: Calendar) async -> [MapHomeRangeTripPlan.Sample]? {
        MapHomeRangeSampleCache.read(dayStart: dayStart, calendar: calendar)
    }

    private nonisolated static func storeSamples(
        _ samples: [MapHomeRangeTripPlan.Sample], dayStart: Date, calendar: Calendar
    ) async {
        guard MapHomeRangeSampleCache.isCacheable(dayStart: dayStart, now: .now, calendar: calendar) else { return }
        MapHomeRangeSampleCache.write(samples, dayStart: dayStart, calendar: calendar)
    }
}
