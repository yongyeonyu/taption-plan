import Accelerate
import AVFoundation
import CoreLocation
import CoreVideo
@preconcurrency import MapLibre
import SwiftUI
import TaptionPlanStore
import UIKit

/// 하루 재생을 영상 시간 기준으로 미리 계산한다(VID1029A01).
///
/// 실시간 구동기(`MapHomePlaybackDriver`)와 같은 입력·같은 배속 규칙을 쓰되, 벽시계 대신
/// 프레임마다 정확히 `1/fps`초씩 재생 시간을 전진시킨다. 줌 스무딩도 재생 시간으로 돌려
/// 같은 입력이면 언제 돌려도 같은 프레임이 나온다.
struct MapHomePlaybackTimeline {
    typealias Frame = (minute: Double, coordinate: CLLocationCoordinate2D?, cameraDistance: Double)

    /// 1/fps초 누적 오차로 끝에서 프레임이 하나 더 생기지 않게 하는 여유(분).
    static let endTolerance = 0.000_001

    let inputs: MapHomePlaybackDriver.Inputs
    var projection: MapHomeWBSPlaybackProjection?
    /// 구동기처럼 하루 조회 자료를 한 번 만들어 프레임마다 쓴다(PRF1101A01).
    private let lookup: MapHomePlaybackLookup
    var preferredForecastLegIDs: Set<String> = []
    var expectedCoordinate: (Date) -> GeoPoint? = { _ in nil }
    var isAdaptiveZoom = true
    /// 첫 프레임 카메라 거리. 실시간 재생에서는 지금 지도 카메라 거리다.
    var initialCameraDistance: Double = MapHomeStartupCameraPolicy.distance
    /// 실시간 재생과 같은 경로 다듬기(PLY1029A07). 원본 좌표를 그대로 보려면 끈다.
    var smoothsPath = true

    init(inputs: MapHomePlaybackDriver.Inputs, projection: MapHomeWBSPlaybackProjection?) {
        self.inputs = inputs
        self.projection = projection
        lookup = MapHomePlaybackLookup(readings: inputs.readings, travel: inputs.travel, places: inputs.places)
    }

    var endMinute: Double { min(inputs.endMinute, 1_440) }

    func frames(fps: Int) -> some Sequence<Frame> {
        Frames(timeline: self, fps: max(1, fps))
    }

    /// 실시간 구동기와 같은 배속 규칙으로 분을 전진시킨다.
    func nextMinute(after minute: Double, elapsedSeconds: TimeInterval) -> Double {
        min(
            MapHomeDayPlaybackMath.advancedMinute(
                from: minute,
                elapsedSeconds: elapsedSeconds,
                normalizedMovingRanges: inputs.movingRanges
            ),
            endMinute
        )
    }

    /// 이 분의 화랑이(=카메라 중심) 좌표. 구동기와 같은 `resolveOrGap`에 같은 다듬기를 씌운다.
    func coordinate(atMinute minute: Double) -> CLLocationCoordinate2D? {
        let date = inputs.dayStart.addingTimeInterval(minute * 60)
        guard smoothsPath else { return rawCoordinate(at: date) }
        return MapHomePlaybackDriver.smoothed(at: date, position: rawCoordinate(at:))
    }

    private func rawCoordinate(at date: Date) -> CLLocationCoordinate2D? {
        let frame = projection?.frame(at: date, preferredForecastLegIDs: preferredForecastLegIDs)
        let location = MapHomePlaybackLocation.resolveOrGap(
            at: date,
            frame: frame,
            normalizedReadings: inputs.readings,
            travel: inputs.travel,
            lookup: lookup,
            expectedCoordinate: frame == nil ? expectedCoordinate(date) : nil
        )
        guard let point = location?.cameraCoordinate else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    /// 이 분의 목표 카메라 거리(스무딩 전).
    func targetDistance(atMinute minute: Double) -> Double {
        let date = inputs.dayStart.addingTimeInterval(minute * 60)
        let speed = lookup.speed(at: date, travel: inputs.travel)
        return inputs.zoomPlan.targetDistance(atMinute: minute, speedMetersPerSecond: speed)
    }

    struct Frames: Sequence {
        let timeline: MapHomePlaybackTimeline
        let fps: Int

        func makeIterator() -> Iterator { Iterator(timeline: timeline, fps: fps) }
    }

    struct Iterator: IteratorProtocol {
        let timeline: MapHomePlaybackTimeline
        let step: TimeInterval
        private var minute: Double
        private var distance: Double
        private var index = 0
        private var isFinished: Bool
        /// 매 순회마다 새로 만든다. 그래서 두 번 돌려도 결과가 같다.
        private let smoother = MapHomePlaybackZoomSmoother()

        init(timeline: MapHomePlaybackTimeline, fps: Int) {
            self.timeline = timeline
            step = 1 / Double(fps)
            minute = timeline.inputs.startMinute
            distance = timeline.initialCameraDistance
            isFinished = timeline.inputs.startMinute >= timeline.endMinute
        }

        mutating func next() -> Frame? {
            guard !isFinished else { return nil }
            minute = timeline.nextMinute(after: minute, elapsedSeconds: step)
            if minute >= timeline.endMinute - MapHomePlaybackTimeline.endTolerance {
                minute = timeline.endMinute
                isFinished = true
            }
            index += 1
            let coordinate = timeline.coordinate(atMinute: minute)
            advanceDistance(hasCoordinate: coordinate != nil)
            return (minute, coordinate, distance)
        }

        /// 좌표가 없으면 지도가 프레임을 무시하므로 카메라 거리도 그대로 둔다(구동기와 같다).
        private mutating func advanceDistance(hasCoordinate: Bool) {
            guard timeline.isAdaptiveZoom else { return }
            let next = smoother.next(
                current: distance,
                target: timeline.targetDistance(atMinute: minute),
                uptime: Double(index) * step
            )
            if hasCoordinate { distance = next }
        }
    }
}

/// 영상 속 화랑이 상태. 분마다 부모가 정한다.
struct MapHomePlaybackVideoStickman: Hashable {
    var action: MapHomeStickmanAction
    var isForecast = false
    var speedMetersPerSecond: Double?
    var equippedAccessoryID: String?
}

/// 영상마다 독립적으로 재생 시각을 사용한다. 합성 속도나 다른 화면의 방향은 영향을 주지 않는다.
struct PlaybackVideoFacing {
    private var point: CLLocationCoordinate2D?
    private var pending: (facesLeft: Bool, since: TimeInterval)?
    private(set) var left = false

    mutating func advance(to coordinate: CLLocationCoordinate2D, camera: Double,
                          action: MapHomeStickmanAction, seconds: Double) {
        defer { point = coordinate }
        guard action.isMoving, let point else { pending = nil; return }
        guard point.latitude != coordinate.latitude || point.longitude != coordinate.longitude else { return }
        let heading = MapHomeVectorNavigationMath.bearing(from: point, to: coordinate)
        let wanted = MapHomeStickmanFacing.resolve(headingDegrees: heading, cameraHeading: camera, previous: left)
        left = MapHomeStickmanFacing.settle(wanted: wanted, current: left, pending: &pending,
                                            now: seconds, hold: MapHomeStickmanFacing.turnHold(for: action))
    }
}

enum MapHomePlaybackVideoError: Error {
    case empty
    case noScene
    case mapLoadFailed
    case writerFailed(String)
}

/// 재생을 화면 녹화 대신 앱 안에서 60fps 고정으로 한 프레임씩 그려 영상으로 만든다(VID1029A01).
///
/// 숨은 창에 둔 지도에 카메라를 놓고, 타일까지 다 그려진 프레임을 기다렸다가 캡처한다.
/// 기기 부하와 상관없이 프레임이 빠지지 않는다. 화랑이는 화면 정중앙에 고정하고 지도가 움직인다.
@MainActor
final class MapHomePlaybackVideoRenderer: NSObject, @preconcurrency MLNMapViewDelegate {
    static let dayFPS = 60
    /// 여러 날 영상은 빠르게 지나가 30fps로도 부드럽고, 만드는 시간이 절반으로 준다.
    static let rangeFPS = 30
    var fps = dayFPS
    var capturesAtPlaybackSpeed = false
    /// 화면 절반 넘게 움직인 프레임만 새 타일을 끝까지 기다린다. 나머지는 이미 받은 타일로 그린다.
    nonisolated static let frameTimeout: TimeInterval = 2
    nonisolated static let smallMoveFrameTimeout: TimeInterval = 0.2
    nonisolated static let largeMoveRatio = 0.5
    /// 여러 날 영상은 재생하며 녹화하듯 타일을 오래 기다리지 않는다. 덜 받은 타일은 비어 보일 수 있다(VID1105A04).
    nonisolated static let playbackSpeedFrameTimeout: TimeInterval = 0.05
    nonisolated static let playbackSpeedLargeMoveTimeout: TimeInterval = 0.4
    static let styleTimeout: TimeInterval = 15
    static let stickmanCacheLimit = 256

    private let makeFrames: (Int) -> [MapHomePlaybackTimeline.Frame]
    private let overlay: MapHomePlaybackVideoOverlay?
    /// 지도 크기(pt). 출력 픽셀은 `size × scale`(기본 360×640pt × 3 = 1080×1920).
    let size: CGSize
    let scale: CGFloat
    var codec: AVVideoCodecType = .hevc
    var bitRate = 16_000_000
    /// 배경 음악 파일. nil이면 소리 없는 영상이다(BGM1104A02).
    var music: URL?

    private let style: MapHomeVectorStyle
    private let pitch: CGFloat
    private let heading: CLLocationDirection
    private let stickman: (Double) -> MapHomePlaybackVideoStickman?
    private var window: UIWindow?
    private var mapView: MLNMapView?
    private var waiter: CheckedContinuation<Bool, Never>?
    private var waitToken = 0
    private var isStyleLoaded = false
    private var acceptsPartialFrame = false
    private var stickmanCache: [String: UIImage] = [:]
    private let bitmapSpace = CGColorSpaceCreateDeviceRGB()
    private lazy var backgroundColor = UIColor(Color(hex: style.backgroundHex))
    private var fixedBackground: UIImage?
    private var snapshotStyleURL: URL?
    private var snapshotter: MLNMapSnapshotter?
    private var snapshotWaiter: CheckedContinuation<UIImage?, Never>?
    private var cameraReady = false
    private var lastCamera: (coordinate: CLLocationCoordinate2D, distance: Double)?
    private(set) var timeoutCount = 0
    /// 지도 이동 사이에 끼울 사진(TSV1204A02). nil이면 지도만 그린다.
    var photoInserts: MapHomeVideoPhotoInserts?
    /// 여행 일정 도착 도장(TPS1204A01·TSV1204A01). 있으면 지도 프레임의 시각에 맞춰 여권 도장을 찍는다.
    var arrivalStamps: (arrivals: [TravelArrivalStamps.Arrival], dateOfFrame: (Int, MapHomePlaybackTimeline.Frame, Int) -> Date?)?
    private var photoImages: [Int: UIImage] = [:]
    #if DEBUG && targetEnvironment(simulator)
    var story: SimulatorDayMovie?
    #endif

    init(
        style: MapHomeVectorStyle,
        timeline: MapHomePlaybackTimeline,
        size: CGSize = CGSize(width: 360, height: 640),
        scale: CGFloat = 3,
        pitch: CGFloat = 0,
        heading: CLLocationDirection = 0,
        hiddenPlaces: [MapHomeRangeTripPlan.Point] = [],
        stickman: @escaping (Double) -> MapHomePlaybackVideoStickman?
    ) {
        self.style = style
        makeFrames = { MapHomeRangeTripPlan.masked(Array(timeline.frames(fps: $0)), hiddenPlaces: hiddenPlaces) }
        overlay = nil
        self.size = size
        self.scale = scale
        self.pitch = pitch
        self.heading = heading
        self.stickman = stickman
    }

    /// 여행 영상처럼 프레임과 오버레이를 직접 주는 경우(PLR1104A01). 화랑이는 오버레이가 정한 좌표에 놓는다.
    init(
        style: MapHomeVectorStyle,
        frames: @escaping (Int) -> [MapHomePlaybackTimeline.Frame],
        overlay: MapHomePlaybackVideoOverlay,
        size: CGSize = CGSize(width: 360, height: 640),
        scale: CGFloat = 3
    ) {
        self.style = style
        makeFrames = frames
        self.overlay = overlay
        self.size = size
        self.scale = scale
        pitch = 0
        heading = 0
        stickman = { _ in nil }
    }

    var pixelWidth: Int { Int((size.width * scale).rounded()) }
    var pixelHeight: Int { Int((size.height * scale).rounded()) }

    // MARK: - 렌더

    /// 영상을 만들어 임시 `.mp4` 위치를 돌려준다. 취소하면 `CancellationError`.
    func render(progress: @escaping (Double) -> Void) async throws -> URL {
        var frames = makeFrames(fps)
        #if DEBUG && targetEnvironment(simulator)
        if let story, !story.day.points.isEmpty {
            let demo = story.day
            try await story.prepareCard()
            var cursor = 0
            let count = Int((Double(fps) * demo.movieSeconds).rounded())
            frames = (0..<count).map { index in
                let target = demo.minute(at: Double(index) / Double(fps))
                let position = demo.movieCoordinate(at: target, cursor: &cursor)
                return (target, position, demo.cameraDistance(at: target))
            }
        }
        #endif
        guard !frames.isEmpty else { throw MapHomePlaybackVideoError.empty }
        // 쇼츠 바탕으로 쓸 때 이동이 거의 없는 기간이면 긴 지도 영상을 만들지 않는다. 부른 쪽이 사진만으로 만든다.
        if photoInserts != nil, !Self.moves(frames) { throw MapHomePlaybackVideoError.empty }
        let steps = photoSteps(frames)
        defer { photoImages = [:] }
        let started = ProcessInfo.processInfo.systemUptime
        defer { tearDownMap() }
        if usesProjectedMap {
            let views = frames.compactMap { frame -> MapViewpoint? in
                guard let center = frame.coordinate else { return nil }
                return MapViewpoint(center: center, distance: frame.cameraDistance,
                    zoom: min(20, max(2, MLNZoomLevelForAltitude(frame.cameraDistance, pitch, center.latitude, size))))
            }
            pendingViews = Self.mapPlan(views, size: size)[...]
            prefetchNext()
        } else { try await prepareMap() }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BOKKI-Plan-render-\(UUID().uuidString).mp4")
        let writer = try MapHomePlaybackVideoWriter(
            url: url, width: pixelWidth, height: pixelHeight,
            fps: fps, codec: codec, bitRate: bitRate,
            music: music, durationSeconds: Double(steps.count) / Double(fps)
        )
        #if BENCH
        var drawTime = 0.0, writeTime = 0.0, idleTime = 0.0
        defer { print("PRFBENCH drawMs=\(Int(drawTime*1000)) writeMs=\(Int(writeTime*1000)) idleMs=\(Int(idleTime*1000))") }
        #endif
        var reported = -1.0
        do {
            for (index, step) in steps.enumerated() {
                try Task.checkCancellation()
                #if BENCH
                let idleStart = ProcessInfo.processInfo.systemUptime
                #endif
                try await waitUntilActive()
                #if BENCH
                idleTime += ProcessInfo.processInfo.systemUptime - idleStart
                #endif
                let frame = frames[step.frame]
                // 사진이 지나가는 동안에는 지도를 그 프레임에 세워 둔다.
                let videoSeconds = Double(step.frame) / Double(fps)
                #if DEBUG && targetEnvironment(simulator)
                if let story {
                    if videoSeconds < story.day.replaySeconds {
                        try await story.prepareMedia(at: videoSeconds)
                        try await placeCamera(frame, videoSeconds: videoSeconds)
                    }
                } else if step.photo == nil { try await placeCamera(frame, videoSeconds: videoSeconds) }
                #else
                if step.photo == nil { try await placeCamera(frame, videoSeconds: videoSeconds) }
                #endif
                // 다음 출력에서도 카메라가 유지될 때만 전체 화면 복사 비용을 낸다.
                let next = index + 1 < steps.count ? steps[index + 1] : nil
                let keepBackground = next.map {
                    nextStep in
                    if nextStep.photo != nil { return true }
                    var nextFrame = frames[nextStep.frame]
                    if let marker = overlay?.markerCoordinate(atSecond: Double(nextStep.frame) / Double(fps)) {
                        nextFrame.coordinate = marker
                    }
                    return Self.reusesCamera(lastCamera, next: nextFrame)
                } ?? false
                if let photo = step.photo { await preparePhoto(photo) }
                try Task.checkCancellation()
                #if BENCH
                let drawStart = ProcessInfo.processInfo.systemUptime
                #endif
                let buffer = try writer.makeBuffer()
                autoreleasepool {
                    draw(into: buffer, frameIndex: step.frame, frame: frame, videoSeconds: videoSeconds, keepBackground: keepBackground, photo: step.photo.map { ($0, step.progress) })
                }
                #if BENCH
                let writeStart = ProcessInfo.processInfo.systemUptime
                drawTime += writeStart - drawStart
                #endif
                try await writer.append(buffer, frameIndex: index)
                #if BENCH
                writeTime += ProcessInfo.processInfo.systemUptime - writeStart
                #endif
                let value = Double(index + 1) / Double(steps.count)
                if value - reported >= 0.005 || index == steps.count - 1 {
                    reported = value
                    progress(value)
                }
            }
            try await writer.finish()
        } catch {
            writer.cancel()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        logFinished(frames: frames.count, started: started)
        return url
    }

    /// 사진 앱 권한을 묻고 저장한다. 녹화 저장과 같은 도우미를 쓴다.
    static func saveToPhotos(_ url: URL) async -> Bool {
        guard await MapHomeScreenRecordingStore.requestPhotoAddAccess() else { return false }
        return await MapHomeScreenRecordingStore.saveToPhotos(url)
    }

    // MARK: - 숨은 지도

    /// MapLibre는 창에 붙어 있어야 그린다. 앱 창 뒤(한 단계 아래)에 불투명한 창을 두어 사용자에게는 보이지 않게 한다.
    private func prepareMap() async throws {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
        else { throw MapHomePlaybackVideoError.noScene }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue - 1)
        window.isUserInteractionEnabled = false
        let root = UIViewController()
        window.rootViewController = root
        let mapView = makeMapView()
        root.view.addSubview(mapView)
        window.isHidden = false
        self.window = window
        self.mapView = mapView
        if !isStyleLoaded {
            let loaded = await wait(timeout: Self.styleTimeout)
            try Task.checkCancellation()
            if !loaded { throw MapHomePlaybackVideoError.mapLoadFailed }
        }
    }

    private func makeMapView() -> MLNMapView {
        let mapView = MLNMapView(frame: CGRect(origin: .zero, size: size), styleJSON: style.json)
        mapView.delegate = self
        mapView.showsCompassView = false
        mapView.showsLogoView = false
        mapView.showsAttributionButton = false
        mapView.minimumZoomLevel = 2
        mapView.maximumZoomLevel = 20
        mapView.preferredFramesPerSecond = .maximum
        return mapView
    }

    // 북쪽이 위인 평면 지도는 한 장만 조금 넓게 그린 뒤 실제 카메라 위치에 맞춰 잘라 쓴다.
    // 화면이 이 범위를 벗어나거나 글자 배율이 크게 달라지면 즉시 새 지도를 받는다.
    private var usesProjectedMap: Bool { overlay == nil && pitch == 0 && heading == 0 }
    private var projectedMap: (center: CLLocationCoordinate2D, zoom: Double, image: UIImage)?
    private var projectedRect = CGRect.zero
    private var facing = PlaybackVideoFacing()
    private var mapSurface: CGContext?

    // BGRA 네 채널을 같은 순서로 보간한다. 카메라가 보는 사각형만 읽고 출력 버퍼에 쓴다.
    private func copyViewport(to buffer: CVPixelBuffer) -> Bool {
        guard projectedMap != nil, let source = mapSurface, let base = source.data,
              let output = CVPixelBufferGetBaseAddress(buffer),
              projectedRect.width > 0, projectedRect.height > 0 else { return false }
        let xScale = CGFloat(source.width) / projectedRect.width
        let yScale = CGFloat(source.height) / projectedRect.height
        let x = max(0, Int((-projectedRect.minX * xScale).rounded()))
        let y = max(0, Int((-projectedRect.minY * yScale).rounded()))
        let width = min(source.width - x, Int((size.width * xScale).rounded()))
        let height = min(source.height - y, Int((size.height * yScale).rounded()))
        guard width > 0, height > 0 else { return false }
        var region = vImage_Buffer(data: base.advanced(by: y * source.bytesPerRow + x * 4),
                                   height: vImagePixelCount(height), width: vImagePixelCount(width),
                                   rowBytes: source.bytesPerRow)
        var dest = vImage_Buffer(data: output, height: vImagePixelCount(CVPixelBufferGetHeight(buffer)),
                                 width: vImagePixelCount(CVPixelBufferGetWidth(buffer)),
                                 rowBytes: CVPixelBufferGetBytesPerRow(buffer))
        return vImageScale_ARGB8888(&region, &dest, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError
    }

    nonisolated static func mapRect(center: CLLocationCoordinate2D, zoom: Double,
                                     target: CLLocationCoordinate2D, targetZoom: Double,
                                     size: CGSize) -> CGRect? {
        let ratio = exp2(targetZoom - zoom)
        guard ratio >= 0.72, ratio <= 1.6 else { return nil }
        let world = 512 * exp2(targetZoom)
        let dx = (target.longitude - center.longitude).remainder(dividingBy: 360) / 360 * world
        func north(_ latitude: Double) -> Double {
            asinh(tan(max(-85.05112878, min(85.05112878, latitude)) * .pi / 180))
        }
        let dy = (north(center.latitude) - north(target.latitude)) / (2 * .pi) * world
        let width = size.width * 1.5 * ratio
        let height = size.height * 1.5 * ratio
        let rect = CGRect(x: (size.width - width) / 2 - dx, y: (size.height - height) / 2 - dy,
                          width: width, height: height)
        return rect.contains(CGRect(origin: .zero, size: size)) ? rect : nil
    }

    struct MapViewpoint {
        let center: CLLocationCoordinate2D
        let distance: Double
        let zoom: Double
    }

    // 앞쪽 카메라를 중심으로 잡아도 첫 화면부터 빠짐없이 덮는 경우에만 범위를 늘린다.
    nonisolated static func mapPlan(_ views: [MapViewpoint], size: CGSize) -> [MapViewpoint] {
        var plan = [MapViewpoint]()
        var start = 0
        while start < views.count {
            func end(_ view: MapViewpoint) -> Int {
                var i = start
                while i < views.count, mapRect(center: view.center, zoom: view.zoom,
                    target: views[i].center, targetZoom: views[i].zoom, size: size) != nil { i += 1 }
                return i
            }
            var best = views[start]
            var next = max(start + 1, end(best))
            if next < views.count && next > start + 1 {
                for i in [next - 1, start + (next - start) / 2] {
                    let limit = end(views[i])
                    if limit > next { best = views[i]; next = limit }
                }
            }
            plan.append(best)
            start = next
        }
        return plan
    }

    private var pendingViews = ArraySlice<MapViewpoint>()
    private var upcoming: (view: MapViewpoint, task: Task<UIImage, Error>)?
    private var mapWait = 0.0
    private var mapCount = 0

    private func prefetchNext() {
        guard let view = pendingViews.popFirst() else { return }
        upcoming = (view, Task { @MainActor [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.stillMap(at: view.center, distance: view.distance, zoom: view.zoom)
        })
    }

    private func projectMap(at coordinate: CLLocationCoordinate2D, distance: Double) async throws {
        let zoom = min(20, max(2, MLNZoomLevelForAltitude(distance, pitch, coordinate.latitude, size)))
        if let map = projectedMap,
           let rect = Self.mapRect(center: map.center, zoom: map.zoom, target: coordinate, targetZoom: zoom, size: size) {
            projectedRect = rect
            return
        }
        projectedMap = nil
        mapSurface = nil
        let start = ProcessInfo.processInfo.systemUptime
        defer { mapWait += ProcessInfo.processInfo.systemUptime - start }
        mapCount += 1
        if let next = upcoming {
            let image = try await withTaskCancellationHandler {
                try await next.task.value
            } onCancel: { next.task.cancel() }
            upcoming = nil
            if let rect = Self.mapRect(center: next.view.center, zoom: next.view.zoom,
                                        target: coordinate, targetZoom: zoom, size: size) {
                mapSurface = makeMapSurface(image)
                projectedMap = (next.view.center, next.view.zoom, image)
                projectedRect = rect
                prefetchNext()
                return
            }
            pendingViews = []
        }
        let image = try await stillMap(at: coordinate, distance: distance, zoom: zoom)
        mapSurface = makeMapSurface(image)
        projectedMap = (coordinate, zoom, image)
        projectedRect = CGRect(origin: .zero, size: size).insetBy(dx: -size.width / 4, dy: -size.height / 4)
    }

    private func stillMap(at coordinate: CLLocationCoordinate2D, distance: Double, zoom: Double) async throws -> UIImage {
        try Task.checkCancellation()
        if snapshotStyleURL == nil {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("plan-map-\(UUID().uuidString).json")
            try Data(style.json.utf8).write(to: url, options: .atomic)
            snapshotStyleURL = url
        }
        let camera = MLNMapCamera(lookingAtCenter: coordinate, altitude: distance, pitch: pitch, heading: heading)
        let options = MLNMapSnapshotOptions(styleURL: snapshotStyleURL, camera: camera, size: CGSize(width: size.width * 1.5, height: size.height * 1.5))
        options.zoomLevel = zoom
        options.scale = scale
        options.showsLogo = false
        options.showsAttribution = false // drawAttribution이 영상 전체에 출처를 그린다.
        let job = MLNMapSnapshotter(options: options)
        snapshotter = job
        let jobID = ObjectIdentifier(job)
        let image: UIImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                snapshotWaiter = continuation
                timeoutTask = Task { @MainActor [weak self, weak job] in
                    do { try await Task.sleep(for: .seconds(Self.styleTimeout)) } catch { return }
                    guard let job else { return }
                    self?.finishSnapshot(job, image: nil)
                }
                job.start { [weak self] snapshot, _ in
                    let image = snapshot?.image
                    Task { @MainActor in
                        guard let self, let active = self.snapshotter, ObjectIdentifier(active) == jobID else { return }
                        self.finishSnapshot(active, image: image)
                    }
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                guard let self, let active = self.snapshotter, ObjectIdentifier(active) == jobID else { return }
                self.finishSnapshot(active, image: nil)
            }
        }
        try Task.checkCancellation()
        guard let image else { throw MapHomePlaybackVideoError.mapLoadFailed }
        return image
    }

    private func makeMapSurface(_ image: UIImage) -> CGContext? {
        // 지도 원본을 한 번만 영상 버퍼와 같은 색 공간·바이트 순서로 풀어 둔다.
        guard let source = image.cgImage, image.imageOrientation == .up,
              let surface = CGContext(data: nil, width: source.width, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: 0, space: bitmapSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        surface.setFillColor(backgroundColor.cgColor)
        surface.fill(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        surface.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        return surface
    }

    private func finishSnapshot(_ job: MLNMapSnapshotter, image: UIImage?) {
        guard job === snapshotter, let snapshotWaiter else { return }
        self.snapshotWaiter = nil
        snapshotter = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        if image == nil { job.cancel() }
        snapshotWaiter.resume(returning: image)
    }

    private func tearDownMap() {
        upcoming?.task.cancel()
        upcoming = nil
        pendingViews = []
        if let snapshotter { finishSnapshot(snapshotter, image: nil) }
        #if BENCH
        print("PRFBENCH mapCount=\(mapCount) mapWaitMs=\(Int(mapWait * 1000))")
        #endif
        mapWait = 0
        mapCount = 0
        projectedMap = nil
        mapSurface = nil
        if let snapshotStyleURL {
            try? FileManager.default.removeItem(at: snapshotStyleURL)
            self.snapshotStyleURL = nil
        }
        finishWait(token: nil, rendered: false)
        fixedBackground = nil
        cameraReady = false
        mapView?.delegate = nil
        mapView?.removeFromSuperview()
        window?.isHidden = true
        mapView = nil
        window = nil
        facing = PlaybackVideoFacing()
        lastCamera = nil
    }

    /// 백그라운드에서는 지도가 그리지 않는다(Metal도 금지). 앱이 돌아올 때까지 멈춘다.
    private func waitUntilActive() async throws {
        while UIApplication.shared.applicationState != .active {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    /// 카메라를 놓고, 바뀌었으면 타일까지 다 그려진 프레임을 기다린다.
    /// 카메라 중심은 화랑이가 그려지는 좌표와 같아야 한다. 구간 영상은 오버레이의 마커 좌표를 쓴다.
    private func placeCamera(_ frame: MapHomePlaybackTimeline.Frame, videoSeconds: Double) async throws {
        guard let coordinate = overlay?.markerCoordinate(atSecond: videoSeconds) ?? frame.coordinate else { return }
        if let lastCamera, Self.isSame(lastCamera, (coordinate, frame.cameraDistance)) { return }
        if usesProjectedMap {
            fixedBackground = nil
            try await projectMap(at: coordinate, distance: frame.cameraDistance)
            lastCamera = (coordinate, frame.cameraDistance)
            return
        }
        guard let mapView else { return }
        let timeout = Self.frameTimeout(from: lastCamera, to: (coordinate, frame.cameraDistance), atPlaybackSpeed: capturesAtPlaybackSpeed)
        acceptsPartialFrame = capturesAtPlaybackSpeed && timeout == Self.playbackSpeedFrameTimeout
        lastCamera = (coordinate, frame.cameraDistance)
        mapView.setCamera(
            MLNMapCamera(lookingAtCenter: coordinate, altitude: frame.cameraDistance, pitch: pitch, heading: heading),
            animated: false
        )
        mapView.triggerRepaint()
        fixedBackground = nil
        let finished = await wait(timeout: timeout)
        cameraReady = finished && !acceptsPartialFrame
        if !finished { timeoutCount += 1 }
    }

    /// 첫 프레임, 크게 옮긴 프레임, 줌이 크게 바뀐 프레임만 오래 기다린다.
    nonisolated static func frameTimeout(
        from previous: (coordinate: CLLocationCoordinate2D, distance: Double)?,
        to next: (coordinate: CLLocationCoordinate2D, distance: Double),
        atPlaybackSpeed: Bool = false
    ) -> TimeInterval {
        guard let previous, previous.distance > 0, next.distance > 0 else { return frameTimeout }
        let moved = CLLocation(latitude: previous.coordinate.latitude, longitude: previous.coordinate.longitude)
            .distance(from: CLLocation(latitude: next.coordinate.latitude, longitude: next.coordinate.longitude))
        let zoomChange = abs(log2(next.distance / previous.distance))
        let isLargeMove = moved / next.distance > largeMoveRatio || zoomChange > largeMoveRatio
        if atPlaybackSpeed { return isLargeMove ? playbackSpeedLargeMoveTimeout : playbackSpeedFrameTimeout }
        return isLargeMove ? frameTimeout : smallMoveFrameTimeout
    }

    nonisolated static func reusesCamera(
        _ previous: (coordinate: CLLocationCoordinate2D, distance: Double)?,
        next: MapHomePlaybackTimeline.Frame
    ) -> Bool {
        guard let previous else { return false }
        guard let coordinate = next.coordinate else { return true }
        return isSame(previous, (coordinate, next.cameraDistance))
    }

    nonisolated private static func isSame(
        _ lhs: (coordinate: CLLocationCoordinate2D, distance: Double),
        _ rhs: (coordinate: CLLocationCoordinate2D, distance: Double)
    ) -> Bool {
        lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
            && abs(lhs.distance - rhs.distance) < 0.01
    }

    // MARK: - 렌더 대기

    /// 취소되면 시간 초과를 기다리지 않고 바로 끝난다.
    // 이전 카메라에서 시작한 프레임의 완료 신호를 새 위치에 사용하지 않는다.
    private var renderingToken: Int?
    private var timeoutTask: Task<Void, Never>?

    private func wait(timeout: TimeInterval) async -> Bool {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                finishWait(token: nil, rendered: false)
                waitToken &+= 1
                let token = waitToken
                waiter = continuation
                timeoutTask = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(timeout)) } catch { return }
                    self?.finishWait(token: token, rendered: false)
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in self?.finishWait(token: nil, rendered: false) }
        }
    }

    /// `token`이 nil이면 지금 기다리는 것을 끝낸다. 시간 초과 타이머는 자기 차례일 때만 끝낸다.
    private func finishWait(token: Int?, rendered: Bool) {
        guard let waiter, token == nil || token == waitToken else { return }
        self.waiter = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        waiter.resume(returning: rendered)
    }

    func mapViewDidFinishLoadingMap(_ mapView: MLNMapView) {
        guard !isStyleLoaded else { return }
        isStyleLoaded = true
        finishWait(token: nil, rendered: true)
    }

    func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
        TaptionDiagnosticsLog.record(
            "playback_video_map_failed", level: .error, fields: ["error": error.localizedDescription]
        )
        finishWait(token: nil, rendered: false)
    }

    func mapViewWillStartRenderingFrame(_ mapView: MLNMapView) {
        renderingToken = waiter == nil ? nil : waitToken
    }

    func mapViewDidFinishRenderingFrame(_ mapView: MLNMapView, fullyRendered: Bool) {
        guard fullyRendered || acceptsPartialFrame, isStyleLoaded,
              let renderingToken else { return }
        finishWait(token: renderingToken, rendered: true)
    }

    // MARK: - 합성

    /// 지도 캡처 위에 화랑이를 정중앙(+주석 오프셋)에 얹는다.
    private func draw(
        into buffer: CVPixelBuffer,
        frameIndex: Int,
        frame: MapHomePlaybackTimeline.Frame,
        videoSeconds: Double,
        keepBackground: Bool,
        photo: (index: Int, progress: Double)? = nil
    ) {
        let minute = frame.minute
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: bitmapSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        // UIKit 좌표(왼쪽 위 원점)로 뒤집는다.
        context.translateBy(x: 0, y: CGFloat(CVPixelBufferGetHeight(buffer)))
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        let bounds = CGRect(origin: .zero, size: size)
        let wroteMap = fixedBackground == nil && copyViewport(to: buffer)
        if !wroteMap {
            backgroundColor.setFill()
            UIRectFill(bounds)
        }
        #if DEBUG && targetEnvironment(simulator)
        if let story, videoSeconds >= story.day.replaySeconds {
            story.drawEnding()
            return
        }
        #endif
        // 지도는 출력 버퍼에 직접 그린다. 완성된 배경만 저장하고 화랑이와 기록은 매번 합성한다.
        if let fixedBackground {
            fixedBackground.draw(in: bounds, blendMode: .copy, alpha: 1)
        } else if let projectedMap {
            if !wroteMap { projectedMap.image.draw(in: projectedRect) }
            if keepBackground {
                fixedBackground = context.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
            }
        } else if mapView?.drawHierarchy(in: bounds, afterScreenUpdates: true) == true, cameraReady, keepBackground {
            fixedBackground = context.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
        }
        #if DEBUG && targetEnvironment(simulator)
        if let story {
            drawStickman(minute: minute, videoSeconds: videoSeconds)
            story.drawRecord(at: videoSeconds, minute: minute)
            drawAttribution()
            return
        }
        #endif
        if let overlay, let mapView {
            overlay.drawBelowMarker(atSecond: videoSeconds, mapView: mapView, size: size, context: context)
            drawOverlayStickman(overlay, mapView: mapView, videoSeconds: videoSeconds)
            overlay.drawAboveMarker(atSecond: videoSeconds, size: size)
        } else {
            drawStickman(minute: minute, videoSeconds: videoSeconds)
        }
        if let photo, let inserts = photoInserts, inserts.photos.indices.contains(photo.index), let image = photoImages[photo.index] {
            let item = inserts.photos[photo.index]
            MapHomeVideoPhotoInserts.drawCard(image, caption: item.caption, progress: photo.progress, size: size)
            if item.showsStamp, !item.caption.isEmpty {
                TravelArrivalStampDrawing.draw(
                    title: item.caption,
                    dateText: item.dateText,
                    progress: photo.progress,
                    center: CGPoint(x: bounds.width - 78, y: 92)
                )
            }
        } else if let stamps = arrivalStamps,
                  let date = stamps.dateOfFrame(frameIndex, frame, fps),
                  let stamp = TravelArrivalStamps.stamp(at: date, arrivals: stamps.arrivals) {
            TravelArrivalStampDrawing.draw(stamp, in: bounds)
        }
        drawAttribution()
    }

    /// 프레임의 위치가 200m쯤(0.002도) 넘게 벌어지면 이동이 있는 것으로 본다.
    static func moves(_ frames: [MapHomePlaybackTimeline.Frame]) -> Bool {
        var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0
        for frame in frames {
            guard let point = frame.coordinate else { continue }
            minLat = min(minLat, point.latitude); maxLat = max(maxLat, point.latitude)
            minLng = min(minLng, point.longitude); maxLng = max(maxLng, point.longitude)
        }
        return maxLat - minLat > 0.002 || maxLng - minLng > 0.002
    }

    /// 지도 프레임 사이에 사진 장면을 끼운 순서. 사진이 없으면 프레임 그대로다.
    private func photoSteps(_ frames: [MapHomePlaybackTimeline.Frame]) -> [TravelShorts.MapStep] {
        guard let inserts = photoInserts, !inserts.photos.isEmpty else {
            return frames.indices.map { TravelShorts.MapStep(frame: $0, photo: nil, progress: 0) }
        }
        var frameTimes: [Date?] = []
        frameTimes.reserveCapacity(frames.count)
        for (index, frame) in frames.enumerated() { frameTimes.append(inserts.dateOfFrame(index, frame, fps)) }
        return TravelShorts.mapSteps(
            frameCount: frames.count, fps: fps,
            photoFrames: TravelShorts.photoFrames(photoTimes: inserts.photos.map(\.takenAt), frameTimes: frameTimes),
            secondsPerPhoto: TravelShorts.mapSecondsPerPhoto(count: inserts.photos.count)
        )
    }

    /// 지금 지나가는 사진 한 장만 들고 있는다.
    private func preparePhoto(_ index: Int) async {
        guard photoImages[index] == nil, let inserts = photoInserts, inserts.photos.indices.contains(index) else { return }
        photoImages = [:]
        photoImages[index] = await inserts.loadImage(inserts.photos[index].id)
    }

    /// 공유되는 영상이라 지도 출처를 화면에 직접 넣는다(지도 출처 단추는 영상에 나오지 않는다).
    private lazy var attributionImage: UIImage = {
        let text = "© OpenFreeMap © OpenMapTiles © OpenStreetMap" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8, weight: .medium),
            .foregroundColor: UIColor.white,
            .shadow: {
                let shadow = NSShadow()
                shadow.shadowColor = UIColor.black.withAlphaComponent(0.7)
                shadow.shadowBlurRadius = 2
                shadow.shadowOffset = .zero
                return shadow
            }(),
        ]
        let textSize = text.size(withAttributes: attributes)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let canvas = CGSize(width: ceil(textSize.width) + 12, height: ceil(textSize.height) + 12)
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            text.draw(at: CGPoint(x: 6, y: canvas.height - textSize.height - 6), withAttributes: attributes)
        }
    }()

    private func drawAttribution() {
        attributionImage.draw(at: CGPoint(x: 2, y: size.height - attributionImage.size.height))
    }

    private func drawOverlayStickman(_ overlay: MapHomePlaybackVideoOverlay, mapView: MLNMapView, videoSeconds: Double) {
        guard let state = overlay.stickman(atSecond: videoSeconds),
              let coordinate = overlay.markerCoordinate(atSecond: videoSeconds) else { return }
        facing.advance(to: coordinate, camera: heading, action: state.action, seconds: videoSeconds)
        let image = stickmanImage(state, phase: Self.animationPhase(state, videoSeconds: videoSeconds))
        let point = mapView.convert(coordinate, toPointTo: mapView)
        let offset = MapHomeStickmanAnnotationLayout.centerOffset
        image.draw(in: CGRect(
            x: point.x + offset.x - image.size.width / 2,
            y: point.y + offset.y - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        ))
    }

    private func drawStickman(minute: Double, videoSeconds: Double) {
        guard let state = stickman(minute) else { return }
        if let lastCamera {
            facing.advance(to: lastCamera.coordinate, camera: heading, action: state.action, seconds: videoSeconds)
        }
        let image = stickmanImage(state, phase: Self.animationPhase(state, videoSeconds: videoSeconds))
        let offset = MapHomeStickmanAnnotationLayout.centerOffset
        let center = CGPoint(x: size.width / 2 + offset.x, y: size.height / 2 + offset.y)
        image.draw(in: CGRect(
            x: center.x - image.size.width / 2,
            y: center.y - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        ))
    }

    /// 실시간 화면과 같은 걸음 속도. 영상 시간으로 넘겨 프레임마다 같은 결과가 나온다.
    static func animationPhase(_ state: MapHomePlaybackVideoStickman, videoSeconds: Double) -> Int {
        let base = TaptionLiveActivityStickmanAnimation.frameIndex(at: videoSeconds / 4, isAnimating: true)
        guard state.action.isMoving else { return base * 4 }
        let tier = MapHomeSpeedTier.tier(forMetersPerSecond: state.speedMetersPerSecond)
        return Int(Double(base) * tier.frameRateMultiplier) * 4
    }

    /// 동작·단계별로 한 번만 그려 둔다.
    private func stickmanImage(_ state: MapHomePlaybackVideoStickman, phase: Int) -> UIImage {
        let tier = MapHomeSpeedTier.tier(forMetersPerSecond: state.speedMetersPerSecond)
        let left = state.action.isMoving && facing.left
        let key = "\(left)|\(state.action.rawValue)|\(state.isForecast)|\(tier.rawValue)|\(state.equippedAccessoryID ?? "")|\(HwarangTouristLook.isOn)|\(phase)"
        if let cached = stickmanCache[key] { return cached }
        if stickmanCache.count >= Self.stickmanCacheLimit { stickmanCache.removeAll() }
        let side = MapHomeStickmanMarker.size.width * 2
        let renderer = ImageRenderer(content:
            MapHomeStickmanMarker(
                action: state.action,
                animationPhase: phase,
                routePhase: state.isForecast ? .forecast : .actual,
                speedMetersPerSecond: state.speedMetersPerSecond,
                equippedAccessoryID: state.equippedAccessoryID, facesLeft: left
            )
            .frame(width: side, height: side)
        )
        renderer.scale = scale
        renderer.isOpaque = false
        let image = renderer.uiImage ?? UIImage()
        stickmanCache[key] = image
        return image
    }

    private func logFinished(frames: Int, started: TimeInterval) {
        let seconds = ProcessInfo.processInfo.systemUptime - started
        TaptionDiagnosticsLog.record(
            "playback_video_render",
            fields: ["codec": codec.rawValue, "size": "\(pixelWidth)x\(pixelHeight)"],
            metrics: [
                "frames": Double(frames),
                "seconds": seconds,
                "avg_frame_ms": seconds * 1_000 / Double(max(frames, 1)),
                "timeouts": Double(timeoutCount),
            ]
        )
    }
}

/// AVAssetWriter 감싸기. 프레임 시각은 `frameIndex / fps`로 고정한다.
/// 음악을 주면 오디오 트랙을 더한다. 음악은 전용 큐에서 들어가 프레임 경로를 막지 않는다.
/// 기본 그릇은 MP4다. 세로 영상을 그대로 올리는 곳들이 MP4를 받는다(TRV1108A01, 예전에는 MOV).
@MainActor
final class MapHomePlaybackVideoWriter {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let fps: Int
    private var musicFeeder: MapHomePlaybackMusicFeeder?
    private var frameCount = 0

    init(
        url: URL, width: Int, height: Int, fps: Int, codec: AVVideoCodecType, bitRate: Int,
        music: URL? = nil, durationSeconds: Double = 0, fileType: AVFileType = .mp4
    ) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
        ])
        self.fps = fps
        guard writer.canAdd(input) else { throw MapHomePlaybackVideoError.writerFailed("cannot add input") }
        writer.add(input)
        if let music { try addMusic(music, durationSeconds: durationSeconds) }
        guard writer.startWriting() else { throw failure() }
        writer.startSession(atSourceTime: .zero)
        musicFeeder?.start()
    }

    private func addMusic(_ url: URL, durationSeconds: Double) throws {
        let stream = try MapHomePlaybackMusicStream(url: url, durationSeconds: durationSeconds)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: stream.format.sampleRate,
            AVNumberOfChannelsKey: stream.format.channelCount,
            AVEncoderBitRateKey: 192_000,
        ])
        audio.expectsMediaDataInRealTime = false
        guard writer.canAdd(audio) else { throw MapHomePlaybackVideoError.writerFailed("cannot add music") }
        writer.add(audio)
        musicFeeder = MapHomePlaybackMusicFeeder(input: audio, stream: stream)
    }

    func makeBuffer() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else { throw failure() }
        return buffer
    }

    func append(_ buffer: CVPixelBuffer, frameIndex: Int) async throws {
        while !input.isReadyForMoreMediaData {
            try Task.checkCancellation()
            // 쓰기가 실패하면 준비 상태가 영영 오지 않는다.
            guard writer.status == .writing else { throw failure() }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        let time = CMTime(value: CMTimeValue(frameIndex), timescale: CMTimeScale(fps))
        guard adaptor.append(buffer, withPresentationTime: time) else { throw failure() }
        frameCount = frameIndex + 1
    }

    func finish() async throws {
        input.markAsFinished()
        try await finishMusic()
        let writer = writer
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else { throw failure() }
    }

    /// 음악을 끝까지 넣고, AAC 묶음 단위로 남는 꼬리를 영상 길이에 맞춰 자른다.
    private func finishMusic() async throws {
        guard let musicFeeder else { return }
        while musicFeeder.isRunning {
            // 쓰기가 실패하면 음악 차례가 영영 오지 않는다.
            guard writer.status == .writing else { throw failure() }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        if let reason = musicFeeder.failure { throw MapHomePlaybackVideoError.writerFailed(reason) }
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: CMTimeScale(fps)))
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    private func failure() -> MapHomePlaybackVideoError {
        .writerFailed(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
    }
}

/// 지도 영상에 끼울 사진 묶음(TSV1204A02). 사진을 찍은 때의 지도 프레임에서 지도를 세우고 사진이 옆에서 들어와 지나간다.
struct MapHomeVideoPhotoInserts {
    struct Photo {
        let id: String
        let takenAt: Date
        let caption: String
        var showsStamp = false
        var dateText = ""
    }

    /// 찍은 순서.
    let photos: [Photo]
    /// 프레임 번호·프레임·fps → 그 프레임이 보여 주는 시각. 모르면 nil.
    let dateOfFrame: (Int, MapHomePlaybackTimeline.Frame, Int) -> Date?
    let loadImage: @MainActor (String) async -> UIImage?

    /// 사진 카드 한 장. 오른쪽에서 들어와 가운데 머물다 왼쪽으로 나간다.
    @MainActor
    static func drawCard(_ image: UIImage, caption: String, progress: Double, size: CGSize) {
        guard image.size.width > 0, image.size.height > 0, let context = UIGraphicsGetCurrentContext() else { return }
        func ease(_ value: Double) -> Double { 1 - pow(1 - min(1, max(0, value)), 3) }
        let enter = ease(progress / 0.22)
        let leave = ease((progress - 0.82) / 0.18)
        UIColor.black.withAlphaComponent(0.3 * (enter - leave)).setFill()
        UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), .normal)
        let ratio = min(size.width * 0.84 / image.size.width, size.height * 0.56 / image.size.height)
        let card = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let offset = (1 - enter) * size.width - leave * size.width
        let tilt = ((1 - enter) * 7 - leave * 7 - 2) * Double.pi / 180
        context.saveGState()
        context.translateBy(x: size.width / 2 + offset, y: size.height * 0.44)
        context.rotate(by: tilt)
        let frame = CGRect(x: -card.width / 2, y: -card.height / 2, width: card.width, height: card.height)
        let border = frame.insetBy(dx: -6, dy: -6)
        context.setShadow(offset: CGSize(width: 0, height: 6), blur: 16, color: UIColor.black.withAlphaComponent(0.45).cgColor)
        UIColor.white.setFill()
        UIBezierPath(roundedRect: border, cornerRadius: 12).fill()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        UIBezierPath(roundedRect: frame, cornerRadius: 8).addClip()
        image.draw(in: frame)
        context.restoreGState()
        guard !caption.isEmpty else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.7)
        shadow.shadowBlurRadius = 4
        let font = UIFont.systemFont(ofSize: 18, weight: .bold)
        let textRect = CGRect(x: 20 + offset, y: size.height * 0.44 + card.height / 2 + 20, width: size.width - 40, height: 24)
        // 밝은 지도 위에서도 읽히게 글자 뒤에 어두운 알약 바탕을 깐다.
        let textWidth = min(textRect.width, ceil((caption as NSString).size(withAttributes: [.font: font]).width))
        let pill = CGRect(x: textRect.midX - textWidth / 2 - 12, y: textRect.minY - 4, width: textWidth + 24, height: textRect.height + 8)
        UIColor.black.withAlphaComponent(0.55 * (enter - leave)).setFill()
        UIBezierPath(roundedRect: pill, cornerRadius: pill.height / 2).fill()
        (caption as NSString).draw(
            in: textRect,
            withAttributes: [
                .font: font, .paragraphStyle: paragraph, .shadow: shadow,
                .foregroundColor: UIColor.white.withAlphaComponent(enter - leave),
            ]
        )
    }
}

#if DEBUG && targetEnvironment(simulator)
/// 시뮬레이터 여행의 매체와 기록을 인코더의 시간축에 맞춘다. 지도는 현재 카메라 한 장만 유지한다.
@MainActor
final class SimulatorDayMovie {
    let day: SimulatorDay
    private let card: MapHomeDailyCardData
    private let language: MapHomeLanguage
    private var cardImage: UIImage?
    private var file: String?
    private var media: UIImage?
    private var generator: AVAssetImageGenerator?
    private var mediaAge = 0.0

    init(day: SimulatorDay, card: MapHomeDailyCardData, language: MapHomeLanguage) {
        self.day = day
        self.card = card
        self.language = language
    }

    func prepareCard() async throws {
        let map = await MapHomeDailyCardSheet.routeMap(points: card.routePoints)
        cardImage = MapHomeDailyCardSheet.render(data: card, language: language, mapImage: map)
        guard cardImage != nil else { throw MapHomePlaybackVideoError.empty }
    }

    func prepareMedia(at seconds: Double) async throws {
        guard let item = day.media.last(where: { day.seconds(at: $0.minute) <= seconds }) else { return }
        mediaAge = seconds - day.seconds(at: item.minute)
        let movie = item.file.hasSuffix(".mp4")
        guard mediaAge < (movie ? 5 : 3.4) else {
            media = nil
            generator = nil
            return
        }
        if file != item.file {
            guard let url = Bundle.main.url(forResource: item.file, withExtension: nil) else {
                throw MapHomePlaybackVideoError.empty
            }
            file = item.file
            generator = nil
            if movie {
                let source = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                source.appliesPreferredTrackTransform = true
                source.maximumSize = CGSize(width: 1080, height: 1080)
                source.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
                source.requestedTimeToleranceAfter = .zero
                generator = source
            } else {
                media = UIImage(contentsOfFile: url.path)
            }
        }
        if let generator {
            let time = CMTime(seconds: mediaAge, preferredTimescale: 600)
            let frame: CGImage = try await withCheckedThrowingContinuation { continuation in
                generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, image, _, _, error in
                    if let image { continuation.resume(returning: image) }
                    else { continuation.resume(throwing: error ?? MapHomePlaybackVideoError.empty) }
                }
            }
            media = UIImage(cgImage: frame)
        }
        guard media != nil else { throw MapHomePlaybackVideoError.empty }
    }

    private let ink = UIColor(red: 0.08, green: 0.18, blue: 0.19, alpha: 1)
    private let mint = UIColor(red: 0.51, green: 0.95, blue: 0.81, alpha: 1)
    private let paper = UIColor(red: 1, green: 0.99, blue: 0.96, alpha: 1)

    private func panel(_ rect: CGRect, color: UIColor, radius: CGFloat = 16) {
        let context = UIGraphicsGetCurrentContext()
        context?.saveGState()
        context?.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: UIColor.black.withAlphaComponent(0.18).cgColor)
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
        context?.restoreGState()
    }

    private func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                       color: UIColor? = nil, align: NSTextAlignment = .left) {
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color ?? ink]
        let width = (text as NSString).size(withAttributes: attributes).width
        let start = x - (align == .center ? width / 2 : (align == .right ? width : 0))
        (text as NSString).draw(at: CGPoint(x: start, y: y), withAttributes: attributes)
    }

    func drawRecord(at seconds: Double, minute: Double) {
        let stop = day.stops.last { $0.begin <= minute && minute < $0.end }
        let next = day.stops.first { $0.begin > minute }
        let place = stop?.name ?? next.map { $0.name + " 가는 길" } ?? ""
        panel(CGRect(x: 18, y: 24, width: 324, height: 42), color: ink)
        label(String(format: "%02d:%02d", Int(minute) / 60, Int(minute) % 60), 34, 35, 16, color: mint)
        label(place, 326, 35, 16, color: .white, align: .right)

        let paid = day.payments.filter { $0.minute <= minute }
        let memoAge = seconds - day.seconds(at: day.memoMinute)
        if (0..<3.3).contains(memoAge) {
            panel(CGRect(x: 36, y: 78, width: 288, height: 76), color: UIColor(red: 1, green: 0.91, blue: 0.56, alpha: 1))
            label("메모", 54, 90, 12)
            label(day.memo, 54, 111, 20)
        } else if let payment = paid.last, seconds - day.seconds(at: payment.minute) < 3 {
            panel(CGRect(x: 18, y: 76, width: 324, height: 88), color: paper)
            label("결제 알림", 34, 89, 12)
            label(payment.amount.formatted() + "원", 326, 86, 18, align: .right)
            label(payment.name, 34, 111, 15)
            let total = paid.reduce(0) { $0 + $1.amount }
            label("누적 지출  " + total.formatted() + "원", 34, 136, 12, color: ink.withAlphaComponent(0.72))
        }

        if let cue = day.cues.last(where: { $0.minute <= minute }) {
            let w = (cue.text as NSString).size(withAttributes: [.font: UIFont.boldSystemFont(ofSize: 16)]).width + 34
            panel(CGRect(x: 180 - w / 2, y: 204, width: w, height: 42), color: .white, radius: 21)
            let tail = UIBezierPath()
            tail.move(to: CGPoint(x: 172, y: 245))
            tail.addLine(to: CGPoint(x: 180, y: 256))
            tail.addLine(to: CGPoint(x: 188, y: 245))
            UIColor.white.setFill()
            tail.fill()
            label(cue.text, 180, 215, 16, align: .center)
        }

        if let media {
            let ratio = min(302 / media.size.width, 218 / media.size.height)
            let width = media.size.width * ratio, height = media.size.height * ratio
            let rect = CGRect(x: 180 - width / 2, y: 481 - height / 2, width: width, height: height)
            let context = UIGraphicsGetCurrentContext()
            context?.saveGState()
            context?.translateBy(x: 0, y: 16 * max(0, 1 - mediaAge / 0.24))
            panel(rect.insetBy(dx: -5, dy: -5), color: .white)
            UIBezierPath(roundedRect: rect, cornerRadius: 12).addClip()
            media.draw(in: rect)
            context?.restoreGState()
        }
    }

    func drawEnding() {
        ink.setFill()
        UIRectFill(CGRect(x: 0, y: 0, width: 360, height: 640))
        label("BOKKI PLAN     /     하루 카드", 180, 40, 13, color: mint, align: .center)
        label(day.memo, 180, 67, 24, color: .white, align: .center)
        let rect = CGRect(x: 20, y: 120, width: 320, height: 320)
        let context = UIGraphicsGetCurrentContext()
        context?.saveGState()
        UIBezierPath(roundedRect: rect, cornerRadius: 18).addClip()
        cardImage?.draw(in: rect)
        context?.restoreGState()
        label("총 지출  ·  결제 " + String(day.payments.count) + "건", 180, 483, 16, color: mint, align: .center)
        label(day.totalSpent.formatted() + "원", 180, 514, 40, color: .white, align: .center)
    }
}
#endif
