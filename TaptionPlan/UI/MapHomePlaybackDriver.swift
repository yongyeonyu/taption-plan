import CoreLocation
import Foundation
import TaptionPlanCore

/// 재생 한 프레임의 결과. SwiftUI를 거치지 않고 지도 엔진이 바로 받는다(PLY1029A03).
struct MapHomePlaybackDriverFrame {
    let minute: Double
    let coordinate: CLLocationCoordinate2D?
    let cameraDistance: Double
}

/// 재생 프레임을 받는 지도 쪽. 벡터 지도 코디네이터가 맡는다.
@MainActor
protocol MapHomePlaybackSink: AnyObject {
    /// 지금 카메라 거리(m). 줌 스무딩의 출발점이다.
    var playbackCameraDistance: Double? { get }
    func applyPlaybackFrame(_ frame: MapHomePlaybackDriverFrame)
}

/// 재생 시계와 프레임 계산을 2만 줄짜리 `MapHomeView` 밖으로 뺀다.
///
/// 프레임마다 분을 전진시키고 화랑이 좌표·카메라 거리를 계산해 지도 엔진에 바로 준다.
/// SwiftUI에는 **정수 분이 바뀔 때만** 알린다. 그 전에는 틱마다 `dayPlaybackCurrentMinute`가
/// 바뀌어 화면 전체가 다시 평가됐고, 그것이 끊김의 큰 몫이었다(대표 지시, PLY1029A03).
@MainActor
final class MapHomePlaybackDriver {
    struct Inputs {
        var startMinute: Double
        var endMinute: Double
        var movingRanges: [MapHomePlaybackMovementRange]
        var dayStart: Date
        var readings: [SensorReading]
        var travel: [TravelSegment]
        var places: [PlaceStay]
        var zoomPlan: MapHomePlaybackZoomPlan
    }

    let inputs: Inputs
    /// 장소 사전·지하철 구간·측정값 시각 색인. 재생 동안 바뀌지 않아 한 번만 만든다(PRF1101A01).
    private let lookup: MapHomePlaybackLookup
    private let firstCoordinate: CLLocationCoordinate2D?
    /// 속도는 초 단위로 한 번만 계산한다. 120Hz면 같은 초 안에서 수십 번 같은 값을 구했다.
    private var speedCache: (second: Int, value: Double?)?
    /// 예상 경로가 뒤늦게 풀리면 바뀐다.
    var projection: MapHomeWBSPlaybackProjection?
    var preferredForecastLegIDs: Set<String> = []
    var expectedCoordinate: (Date) -> GeoPoint? = { _ in nil }
    /// 적응 줌이 꺼져 있으면 카메라 거리를 바꾸지 않는다.
    var isAdaptiveZoom = true
    weak var sink: MapHomePlaybackSink?
    var onMinute: (Double) -> Void = { _ in }
    var onFinished: () -> Void = {}

    /// SwiftUI에 분을 알리는 최소 간격(벽시계). 정지 구간은 초당 120분이라 "분이 바뀔 때마다"는
    /// 120Hz에서 곧 매 프레임이었다. 그래서 화면 전체가 매 프레임 다시 그려져 초당 10프레임으로 떨어졌다(PLY1029A06).
    static let minuteCallbackInterval: TimeInterval = 0.25

    private(set) var minute: Double
    #if DEBUG && targetEnvironment(simulator)
    private var demoStart: TimeInterval?
    private var demoCursor = 0
    #endif
    private var lastMinuteCallbackUptime: TimeInterval = 0
    private let clock = MapHomePlaybackClock()
    private let smoother = MapHomePlaybackZoomSmoother()
    private var task: Task<Void, Never>?
    private var lastWholeMinute = -1
    private var frameStats = MapHomePlaybackFrameStats()
    /// 마지막으로 알려진 위치. 위치를 못 구하는 구간(기록 공백)에서는 카메라가 멈추지 않고 이 점에 머문다.
    private var lastCoordinate: CLLocationCoordinate2D?
    /// 첫 카메라 프레임은 부드럽게 다가가지 않고 바로 놓는다.
    private var hasSnappedInitialCamera = false
    /// 재생 줌 진단(DBG1212A01): 마지막 프레임의 속도·목표·실제 거리와, 마지막으로 남긴 분.
    private var zoomTrace: (speed: Double?, target: Double?, current: Double?, applied: Double) = (nil, nil, nil, 0)
    private var lastZoomSampleMinute = -1_000
    /// 이동 중 줌 진단을 남기는 간격(하루 분).
    static let zoomSampleMinutes = 5

    init(inputs: Inputs) {
        self.inputs = inputs
        lookup = MapHomePlaybackLookup(readings: inputs.readings, travel: inputs.travel, places: inputs.places)
        firstCoordinate = Self.firstKnownCoordinate(inputs)
        minute = inputs.startMinute
    }

    func start() {
        stop()
        smoother.reset()
        lastWholeMinute = -1
        lastCoordinate = nil
        hasSnappedInitialCamera = false
        frameStats.begin()
        MapHomePlaybackProbe.start()
        task = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                guard let elapsed = await clock.nextFrame() else { return }
                step(elapsed: min(elapsed, 0.1))
            }
        }
    }

    func stop() {
        MapHomePlaybackProbe.stopAndRecord()
        task?.cancel()
        task = nil
        clock.stop()
        frameStats.record()
        frameStats = MapHomePlaybackFrameStats()
    }

    private func step(elapsed: TimeInterval) {
        let stepStart = ProcessInfo.processInfo.systemUptime
        defer { frameStats.addStep(ProcessInfo.processInfo.systemUptime - stepStart) }
        frameStats.add(elapsed)
        minute = min(
            MapHomeDayPlaybackMath.advancedMinute(
                from: minute,
                elapsedSeconds: elapsed,
                normalizedMovingRanges: inputs.movingRanges
            ),
            inputs.endMinute
        )
        #if DEBUG && targetEnvironment(simulator)
        if let demo = SimulatorDay.active {
            if demoStart == nil { demoStart = stepStart }
            minute = demo.minute(at: stepStart - (demoStart ?? stepStart))
        }
        #endif
        let date = inputs.dayStart.addingTimeInterval(minute * 60)
        // 00시에 위치 기록이 없어도 하루의 첫 위치로 바로 포커싱한다. 예전에는 이동이 시작돼서야 카메라가 움직였다(ARC1030A05).
        #if DEBUG && targetEnvironment(simulator)
        let coordinate = SimulatorDay.active?.movieCoordinate(at: minute, cursor: &demoCursor)
            ?? smoothedPosition(at: date) ?? lastCoordinate ?? firstCoordinate
        #else
        let coordinate = smoothedPosition(at: date) ?? lastCoordinate ?? firstCoordinate
        #endif
        if let coordinate { lastCoordinate = coordinate }
        if sink == nil { frameStats.cameraSkips += 1 }
        if let sink {
            frameStats.cameraApplies += 1
            let current = sink.playbackCameraDistance
            var distance: Double
            if !hasSnappedInitialCamera {
                hasSnappedInitialCamera = true
                let stay = inputs.zoomPlan.targetDistance(atMinute: minute, speedMetersPerSecond: 0)
                distance = isAdaptiveZoom ? stay : (current ?? stay)
            } else if isAdaptiveZoom, let current {
                let speed = speed(at: date)
                let target = inputs.zoomPlan.targetDistance(atMinute: minute, speedMetersPerSecond: speed)
                distance = smoother.next(current: current, target: target, uptime: ProcessInfo.processInfo.systemUptime)
                zoomTrace = (speed, target, current, distance)
            } else {
                distance = current ?? MapHomeStartupCameraPolicy.distance
                zoomTrace = (nil, nil, current, distance)
            }
            #if DEBUG && targetEnvironment(simulator)
            if let demo = SimulatorDay.active { distance = demo.cameraDistance(at: minute) }
            #endif
            sink.applyPlaybackFrame(MapHomePlaybackDriverFrame(
                minute: minute,
                coordinate: coordinate,
                cameraDistance: distance
            ))
        }
        let whole = Int(minute.rounded(.down))
        let now = ProcessInfo.processInfo.systemUptime
        if whole != lastWholeMinute, now - lastMinuteCallbackUptime >= Self.minuteCallbackInterval {
            lastWholeMinute = whole
            lastMinuteCallbackUptime = now
            recordZoomSampleIfMoving(whole: whole)
            onMinute(minute)
        }
        if minute >= inputs.endMinute {
            stop()
            onFinished()
        }
    }

    /// 재생 중 지도가 속도에 맞춰 축소되지 않는다는 제보(415)를 기기 로그로 가르기 위해, 이동 구간에서만
    /// 몇 분마다 계획 배율·속도·목표·실제 카메라 거리를 남긴다. 값만 남기고 위치는 남기지 않는다(DBG1212A01).
    private func recordZoomSampleIfMoving(whole: Int) {
        guard whole - lastZoomSampleMinute >= Self.zoomSampleMinutes,
              inputs.movingRanges.contains(where: { $0.startMinute <= minute && minute < $0.endMinute }) else { return }
        lastZoomSampleMinute = whole
        var metrics: [String: Double] = [
            "minute": Double(whole),
            "plan_scale": inputs.zoomPlan.scale(atMinute: minute),
            "applied_m": zoomTrace.applied.rounded(),
        ]
        if let speed = zoomTrace.speed { metrics["speed_mps"] = (speed * 10).rounded() / 10 }
        if let target = zoomTrace.target { metrics["target_m"] = target.rounded() }
        if let current = zoomTrace.current { metrics["current_m"] = current.rounded() }
        if let profile = inputs.zoomPlan.profile?.scale(atMinute: minute) { metrics["profile_scale"] = profile }
        TaptionDiagnosticsLog.record(
            "playback_driver_zoom_sample",
            fields: [
                "adaptive": isAdaptiveZoom ? "1" : "0",
                "has_sink_distance": zoomTrace.current == nil ? "0" : "1",
                "has_profile": inputs.zoomPlan.profile == nil ? "0" : "1",
                "plan_entries": String(inputs.zoomPlan.entries.count),
            ],
            metrics: metrics
        )
    }

    /// 하루에서 처음 알 수 있는 위치(첫 위치 기록, 없으면 머문 장소). 00시 위치를 모를 때 쓴다.
    private func speed(at date: Date) -> Double? {
        let second = Int(date.timeIntervalSinceReferenceDate.rounded(.down))
        if let speedCache, speedCache.second == second { return speedCache.value }
        let value = lookup.speed(at: date, travel: inputs.travel)
        speedCache = (second, value)
        return value
    }

    private static func firstKnownCoordinate(_ inputs: Inputs) -> CLLocationCoordinate2D? {
        if let point = inputs.readings.lazy.compactMap(\.point).first {
            return Self.coordinate(MapHomePlaybackLocation(coordinate: point))
        }
        if let point = inputs.places.lazy.compactMap(\.point).first {
            return Self.coordinate(MapHomePlaybackLocation(coordinate: point))
        }
        return nil
    }

    /// 재생 경로 다듬기(대표 선택 "재생만 다듬기", PLY1029A07). 이미 기록된 하루라 앞뒤를 안다.
    /// 지금 시각 앞뒤 ±2스텝(스텝 3초)의 위치를 이항 가중치 1·4·6·4·1로 평균한다. 앞뒤를 똑같이 보므로
    /// 실시간 필터와 달리 화랑이가 경로보다 뒤처지지 않고, GPS가 몇 초 사이 튀는 것만 눌린다. 원본은 그대로다.
    nonisolated static let smoothingStep: TimeInterval = 3
    nonisolated private static let smoothingWeights: [Double] = [1, 4, 6, 4, 1]
    /// 이보다 멀리 떨어진 점(순간이동·다른 구간)은 평균에 넣지 않는다(약 1km).
    nonisolated private static let smoothingMaximumDegrees = 0.01

    private func position(at date: Date) -> CLLocationCoordinate2D? {
        let frame = projection?.frame(at: date, preferredForecastLegIDs: preferredForecastLegIDs)
        return MapHomePlaybackLocation.resolveOrGap(
            at: date,
            frame: frame,
            normalizedReadings: inputs.readings,
            travel: inputs.travel,
            lookup: lookup,
            expectedCoordinate: frame == nil ? expectedCoordinate(date) : nil
        ).flatMap(Self.coordinate)
    }

    #if DEBUG
    func smoothedPositionForTesting(raw: Bool, at date: Date) -> CLLocationCoordinate2D? {
        raw ? position(at: date) : smoothedPosition(at: date)
    }
    #endif

    func smoothedPosition(at date: Date) -> CLLocationCoordinate2D? {
        Self.smoothed(at: date, position: position(at:))
    }

    /// 실시간 재생과 영상 렌더링이 같은 다듬기를 쓴다(VID1029A01).
    nonisolated static func smoothed(
        at date: Date,
        position: (Date) -> CLLocationCoordinate2D?
    ) -> CLLocationCoordinate2D? {
        guard let center = position(date) else { return nil }
        var latitude = 0.0, longitude = 0.0, total = 0.0
        for (index, weight) in Self.smoothingWeights.enumerated() {
            let offset = Double(index - Self.smoothingWeights.count / 2) * Self.smoothingStep
            guard let point = offset == 0 ? center : position(date.addingTimeInterval(offset)),
                  abs(point.latitude - center.latitude) < Self.smoothingMaximumDegrees,
                  abs(point.longitude - center.longitude) < Self.smoothingMaximumDegrees else { continue }
            latitude += point.latitude * weight
            longitude += point.longitude * weight
            total += weight
        }
        return total > 0 ? CLLocationCoordinate2D(latitude: latitude / total, longitude: longitude / total) : center
    }

    private static func coordinate(_ location: MapHomePlaybackLocation) -> CLLocationCoordinate2D? {
        let point = location.cameraCoordinate
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }
}
