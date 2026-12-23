import Accelerate
import AVFoundation
import CoreLocation
import CoreVideo
import VideoToolbox
@preconcurrency import Photos
@preconcurrency import MapLibre
import SwiftUI
import TaptionPlanStore
import UIKit

/// 재생을 화면 녹화 대신 앱 안에서 60fps 고정으로 한 프레임씩 그려 영상으로 만든다(VID1029A01).
///
/// 숨은 창에 둔 지도에 카메라를 놓고, 타일까지 다 그려진 프레임을 기다렸다가 캡처한다.
/// 기기 부하와 상관없이 프레임이 빠지지 않는다. 화랑이는 화면 정중앙에 고정하고 지도가 움직인다.
@MainActor
final class MapHomePlaybackVideoRenderer: NSObject, @preconcurrency MLNMapViewDelegate {
    static let dayFPS = 60
    /// 여러 날 영상은 빠르게 지나가 30fps로도 부드럽고, 만드는 시간이 절반으로 준다.
    static let rangeFPS = 30
    var summaryDate: Date?
    var dayRecords: [DayVideoRecord] = []
    var recordLanguage: MapHomeLanguage = .current
    var workingDirectory = FileManager.default.temporaryDirectory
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
    // 기기에서 지원하는 하드웨어 HEVC를 우선하고 소프트웨어 HEVC만 가능한 환경에서는 H.264를 쓴다.
    private lazy var automaticCodec = Self.preferredCodec(width: pixelWidth, height: pixelHeight)
    private var explicitCodec: AVVideoCodecType?
    var codec: AVVideoCodecType {
        get { explicitCodec ?? automaticCodec }
        set { explicitCodec = newValue }
    }

    nonisolated static func preferredCodec(width: Int, height: Int) -> AVVideoCodecType {
        let specification = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true] as CFDictionary
        var encoder: CFString?
        let status = VTCopySupportedPropertyDictionaryForEncoder(
            width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: specification, encoderIDOut: &encoder, supportedPropertiesOut: nil
        )
        guard status == noErr, let encoder else { return .h264 }
        var list: CFArray?
        guard VTCopyVideoEncoderList(nil, &list) == noErr,
              let entries = list as? [[String: Any]] else { return .h264 }
        return preferredCodec(encoder: encoder as String, entries: entries)
    }

    nonisolated static func preferredCodec(encoder: String, entries: [[String: Any]]) -> AVVideoCodecType {
        let accelerated = entries.contains {
            ($0[kVTVideoEncoderList_EncoderID as String] as? String) == encoder &&
            ($0[kVTVideoEncoderList_CodecType as String] as? UInt32) == kCMVideoCodecType_HEVC &&
            ($0[kVTVideoEncoderList_IsHardwareAccelerated as String] as? Bool) == true
        }
        return accelerated ? .hevc : .h264
    }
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
    var allowsStationaryMedia = false
    var photoInserts: MapHomeVideoPhotoInserts?
    /// 여행 일정 도착 도장(TPS1204A01·TSV1204A01). 있으면 지도 프레임의 시각에 맞춰 여권 도장을 찍는다.
    var arrivalStamps: (arrivals: [TravelArrivalStamps.Arrival], dateOfFrame: (Int, MapHomePlaybackTimeline.Frame, Int) -> Date?)?
    private let clipReader = ShortClipReader()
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

    // 시작 구간에 위치가 없으면 가림 처리 후 첫 위치를 배경에만 쓴다.
    nonisolated static func openingBackground(_ frames: [MapHomePlaybackTimeline.Frame]) -> MapHomePlaybackTimeline.Frame? {
        guard frames.first?.coordinate == nil else { return nil }
        return frames.first { $0.coordinate != nil }
    }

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
        if photoInserts != nil, !allowsStationaryMedia, !Self.moves(frames) { throw MapHomePlaybackVideoError.empty }
        let steps = photoSteps(frames)
        clipReader.resetCounters()
        defer { photoImages = [:]; clipReader.reset() }
        let cardsByFrame = DayVideoRecord.schedule(dayRecords, frames: frames,
            totalLabel: recordLanguage.text("선택한 지출 합계", "Selected expenses"),
            suffix: recordLanguage.text("원", " KRW"),
            summaryHeading: summaryDate.map { recordLanguage.text("하루 요약", "Day recap") + "   " + $0.formatted(date: .numeric, time: .omitted) },
            routeLabel: recordLanguage.text("표시 경로", "Visible route"))
        let captions = DayVideoRecord.interleave(cardsByFrame, steps: steps,
                                                 photoDates: photoInserts?.photos.map(\.takenAt) ?? [])
        let holdFrames = fps * 2
        let outputCount = steps.count + captions.values.reduce(0) { $0 + $1.count * holdFrames }
        let started = ProcessInfo.processInfo.systemUptime
        defer { tearDownMap() }
        if usesProjectedMap {
            let views = steps.compactMap { step -> MapViewpoint? in
                guard step.photo == nil else { return nil }
                let frame = frames[step.frame]
                guard let center = frame.coordinate else { return nil }
                return MapViewpoint(center: center, distance: frame.cameraDistance,
                    zoom: min(20, max(2, MLNZoomLevelForAltitude(frame.cameraDistance, pitch, center.latitude, size))))
            }
            pendingViews = Self.mapPlan(views, size: size, snapshotScale: snapshotScale)[...]
            prefetchNext()
        } else { try await prepareMap() }
        if let opening = Self.openingBackground(frames), steps.first?.photo == nil {
            try await placeCamera(opening, videoSeconds: 0)
        }
        let url = workingDirectory
            .appendingPathComponent("BOKKI-Plan-render-\(UUID().uuidString).mp4")
        var reuseDay = overlay == nil && photoInserts == nil && arrivalStamps == nil && captions.isEmpty
        #if DEBUG && targetEnvironment(simulator)
        if story != nil { reuseDay = false }
        #endif
        let writer = try MapHomePlaybackVideoWriter(
            url: url, width: pixelWidth, height: pixelHeight,
            fps: fps, codec: codec, bitRate: bitRate,
            music: music, durationSeconds: Double(outputCount) / Double(fps),
            fastAVC: explicitCodec == nil && codec == .h264,
            optimizeDayHEVC: reuseDay && explicitCodec == nil && fps == Self.dayFPS && dayRecords.isEmpty && summaryDate == nil
        )
        #if BENCH || DEBUG
        var drawTime = 0.0, writeTime = 0.0, idleTime = 0.0
        defer {
            if Self.collectTiming {
                print("PRFBENCH drawMs=\(Int(drawTime*1000)) writeMs=\(Int(writeTime*1000)) idleMs=\(Int(idleTime*1000))")
            }
        }
        #endif
        // 사진이 가운데 정지한 구간은 지도·화랑이 시각도 같아 완성된 한 프레임을 재사용한다.
        var heldPhoto: (index: Int, buffer: CVPixelBuffer)?
        // 같은 배경과 같은 애니메이션 그림일 때만 직전 합성 결과 한 장을 다시 쓴다.
        var lastDayFrame: (map: UIImage, marker: UIImage, pixels: CVPixelBuffer)?
        #if BENCH
        if ProcessInfo.processInfo.arguments.contains("-benchRedrawDay") { reuseDay = false }
        let writerLookahead = !ProcessInfo.processInfo.arguments.contains("-benchNoWriterLookahead")
        var reused = 0
        MapHomePerfBench.emit("video_plan", ["frames": Double(outputCount), "fps": Double(fps)])
        #else
        let writerLookahead = true
        #endif
        var outputIndex = 0
        var reported = -1.0
        do {
            for (index, step) in steps.enumerated() {
                try Task.checkCancellation()
                #if BENCH || DEBUG
                let idleStart = ProcessInfo.processInfo.systemUptime
                #endif
                try await waitUntilActive()
                #if BENCH || DEBUG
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
                    return Self.reusesCamera(lastCamera, next: frames[nextStep.frame])
                } ?? false
                if let photo = step.photo { try await preparePhoto(photo, progress: step.progress) }
                try Task.checkCancellation()
                #if BENCH || DEBUG
                let drawStart = ProcessInfo.processInfo.systemUptime
                #endif
                let still = step.photo.flatMap { index -> Int? in
                    guard let inserts = photoInserts, inserts.photos.indices.contains(index),
                          !inserts.photos[index].isVideo, !inserts.photos[index].showsStamp, photoImages[index] != nil,
                          MapHomeVideoPhotoInserts.hold.contains(step.progress) else { return nil }
                    return index
                }
                let marker = reuseDay && fixedBackground != nil
                    ? dayMarker(minute: frame.minute, videoSeconds: videoSeconds) : nil
                var buffer: CVPixelBuffer
                if let lastDayFrame, lastDayFrame.map === fixedBackground, lastDayFrame.marker === marker {
                    buffer = lastDayFrame.pixels
                    #if BENCH
                    reused += 1
                    #endif
                } else if let heldPhoto, heldPhoto.index == still {
                    buffer = heldPhoto.buffer
                } else {
                    heldPhoto = nil
                    lastDayFrame = nil
                    buffer = try writer.makeBuffer()
                    autoreleasepool {
                        draw(into: buffer, frameIndex: step.frame, frame: frame, videoSeconds: videoSeconds, keepBackground: keepBackground, photo: step.photo.map { ($0, step.progress) }, preparedMarker: marker)
                    }
                    if let still {
                        buffer = try await writer.prepareFrame(buffer)
                        heldPhoto = (still, buffer)
                    } else if let marker, let fixedBackground, keepBackground {
                        buffer = try await writer.prepareFrame(buffer)
                        lastDayFrame = (fixedBackground, marker, buffer)
                    }
                }
                #if BENCH || DEBUG
                let writeStart = ProcessInfo.processInfo.systemUptime
                drawTime += writeStart - drawStart
                #endif
                try await writer.append(buffer, frameIndex: outputIndex, allowLookahead: writerLookahead)
                outputIndex += 1
                if let cards = captions[index] {
                    for card in cards {
                        let stillBuffer = try writer.makeBuffer()
                        autoreleasepool {
                            draw(into: stillBuffer, frameIndex: step.frame, frame: frame,
                                 videoSeconds: videoSeconds, keepBackground: true, caption: card)
                        }
                        let prepared = try await writer.prepareFrame(stillBuffer)
                        for _ in 0..<holdFrames {
                            try Task.checkCancellation()
                            try await writer.append(prepared, frameIndex: outputIndex, allowLookahead: writerLookahead)
                            outputIndex += 1
                        }
                    }
                }
                #if BENCH || DEBUG
                writeTime += ProcessInfo.processInfo.systemUptime - writeStart
                #endif
                let value = Double(outputIndex) / Double(outputCount)
                if value - reported >= 0.005 || index == steps.count - 1 {
                    reported = value
                    progress(value)
                }
            }
            try await writer.finish()
        } catch {
            await writer.cancel()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        #if BENCH
        MapHomePerfBench.emit("video_output", ["frames": Double(outputIndex), "reused": Double(reused)])
        #endif
        logFinished(frames: outputIndex, started: started)
        return url
    }

    enum SaveError: Error { case denied, writeFailed, recordsChanged }

    /// 권한 시트와 미디어 조회 모두 대기 중 잠금·취소가 가능하다.
    static func saveToPhotos(
        _ url: URL,
        requestAccess: @MainActor () async -> Bool = { await MapHomeScreenRecordingStore.requestPhotoAddAccess() },
        isLocked: @MainActor () -> Bool,
        validate: @MainActor () async throws -> Void = {},
        write: @MainActor (URL) async -> Bool = { await MapHomeScreenRecordingStore.saveToPhotos($0) }
    ) async throws {
        func checkActive() throws {
            try Task.checkCancellation()
            if isLocked() { throw CancellationError() }
        }
        try checkActive()
        let granted = await requestAccess()
        try checkActive()
        guard granted else { throw SaveError.denied }
        try await validate()
        try checkActive()
        guard await write(url) else { throw SaveError.writeFailed }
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
    private struct MapSurface: Sendable {
        let data: Data
        let width: Int
        let height: Int
        let bytesPerRow: Int

        func makeImage(colorSpace: CGColorSpace) -> UIImage? {
            guard let provider = CGDataProvider(data: data as CFData),
                  let cgImage = CGImage(
                      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                      bytesPerRow: bytesPerRow, space: colorSpace,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
                  ) else { return nil }
            return UIImage(cgImage: cgImage)
        }
    }

    private struct PreparedMap: Sendable {
        let image: UIImage?
        let surface: MapSurface?
    }

    nonisolated static func snapshotScale(size: CGSize, scale: CGFloat = 3) -> CGFloat {
        let pixelWidth = (size.width * scale).rounded()
        let pixelHeight = (size.height * scale).rounded()
        return pixelWidth * 2 <= 4096 && pixelHeight * 2 <= 4096 ? 2.0 : 1.5
    }

    private var snapshotScale: CGFloat { Self.snapshotScale(size: size, scale: scale) }
    private var usesProjectedMap: Bool { pitch == 0 && heading == 0 }
    private var projectedMap: (center: CLLocationCoordinate2D, zoom: Double, fallback: UIImage?)?
    private var projectedRect = CGRect.zero
    private var facing = PlaybackVideoFacing()
    private var mapSurface: MapSurface?

    // BGRA 네 채널을 같은 순서로 보간한다. 카메라가 보는 사각형만 읽고 출력 버퍼에 쓴다.
    private func copyViewport(to buffer: CVPixelBuffer) -> Bool {
        guard projectedMap != nil, let source = mapSurface,
              let output = CVPixelBufferGetBaseAddress(buffer),
              projectedRect.width > 0, projectedRect.height > 0 else { return false }
        let xScale = CGFloat(source.width) / projectedRect.width
        let yScale = CGFloat(source.height) / projectedRect.height
        let x = max(0, Int((-projectedRect.minX * xScale).rounded()))
        let y = max(0, Int((-projectedRect.minY * yScale).rounded()))
        let width = min(source.width - x, Int((size.width * xScale).rounded()))
        let height = min(source.height - y, Int((size.height * yScale).rounded()))
        guard width > 0, height > 0 else { return false }
        return source.data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            var region = vImage_Buffer(
                data: UnsafeMutableRawPointer(mutating: base.advanced(by: y * source.bytesPerRow + x * 4)),
                height: vImagePixelCount(height), width: vImagePixelCount(width),
                rowBytes: source.bytesPerRow
            )
            var dest = vImage_Buffer(
                data: output, height: vImagePixelCount(CVPixelBufferGetHeight(buffer)),
                width: vImagePixelCount(CVPixelBufferGetWidth(buffer)),
                rowBytes: CVPixelBufferGetBytesPerRow(buffer)
            )
            return vImageScale_ARGB8888(&region, &dest, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
    }

    nonisolated static func mapRect(center: CLLocationCoordinate2D, zoom: Double,
                                     target: CLLocationCoordinate2D, targetZoom: Double,
                                     size: CGSize, snapshotScale: CGFloat? = nil) -> CGRect? {
        let multiplier = snapshotScale ?? self.snapshotScale(size: size)
        let ratio = exp2(targetZoom - zoom)
        guard ratio >= 0.72, ratio <= 1.6 else { return nil }
        let offset = projectedOffset(target, from: center, zoom: targetZoom)
        let dx = offset.x, dy = offset.y
        let width = size.width * multiplier * ratio
        let height = size.height * multiplier * ratio
        let rect = CGRect(x: (size.width - width) / 2 - dx, y: (size.height - height) / 2 - dy,
                          width: width, height: height)
        return rect.contains(CGRect(origin: .zero, size: size)) ? rect : nil
    }

    nonisolated static func overlayProject(
        _ point: CLLocationCoordinate2D, center: CLLocationCoordinate2D, zoom: Double,
        projectedRect rect: CGRect, size: CGSize, snapshotScale: CGFloat? = nil
    ) -> CGPoint {
        let multiplier = snapshotScale ?? self.snapshotScale(size: size)
        let ratio = rect.width / (size.width * multiplier)
        let delta = projectedOffset(point, from: center, zoom: zoom)
        return CGPoint(x: rect.midX + delta.x * ratio, y: rect.midY + delta.y * ratio)
    }

    /// 지도 자르기와 경로·마커 배치에 같은 웹 메르카토르 변환을 사용한다.
    nonisolated static func projectedOffset(_ point: CLLocationCoordinate2D, from center: CLLocationCoordinate2D,
                                            zoom: Double) -> CGPoint {
        let world = 512 * exp2(zoom)
        func north(_ latitude: Double) -> Double {
            asinh(tan(max(-85.05112878, min(85.05112878, latitude)) * .pi / 180))
        }
        return CGPoint(x: (point.longitude - center.longitude).remainder(dividingBy: 360) / 360 * world,
                       y: (north(center.latitude) - north(point.latitude)) / (2 * .pi) * world)
    }

    struct MapViewpoint {
        let center: CLLocationCoordinate2D
        let distance: Double
        let zoom: Double
    }

    // 앞쪽 카메라를 중심으로 잡아도 첫 화면부터 빠짐없이 덮는 경우에만 범위를 늘린다.
    nonisolated static func mapPlan(_ views: [MapViewpoint], size: CGSize, snapshotScale: CGFloat? = nil) -> [MapViewpoint] {
        let multiplier = snapshotScale ?? self.snapshotScale(size: size)
        var plan = [MapViewpoint]()
        var start = 0
        while start < views.count {
            func end(_ view: MapViewpoint) -> Int {
                var i = start
                while i < views.count, mapRect(center: view.center, zoom: view.zoom,
                    target: views[i].center, targetZoom: views[i].zoom, size: size, snapshotScale: multiplier) != nil { i += 1 }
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
    private var upcoming: (view: MapViewpoint, task: Task<PreparedMap, Error>)?
    #if BENCH
    private static let collectTiming = true
    #elseif DEBUG
    private static let collectTiming = ProcessInfo.processInfo.environment["TAPTION_RANGE_RENDER_SECONDS"] != nil
    #endif
    private var mapWait = 0.0
    private var mapCount = 0
    #if BENCH
    private var mapCopyTime = 0.0
    private var mapBackgroundTime = 0.0
    private var overlayTime = 0.0
    private var overlayRouteTime = 0.0
    private var overlayStickmanTime = 0.0
    private var overlayLabelTime = 0.0
    private var mediaTime = 0.0
    private var photoTime = 0.0
    private var attributionTime = 0.0
    #endif

    private func prefetchNext() {
        guard let view = pendingViews.popFirst() else { return }
        let bgColor = backgroundColor.cgColor
        let colorSpace = bitmapSpace
        upcoming = (view, Task { @MainActor [weak self] in
            guard let self else { throw CancellationError() }
            let image = try await self.stillMap(at: view.center, distance: view.distance, zoom: view.zoom)
            let surface = await Self.makeMapSurface(image, backgroundColor: bgColor, colorSpace: colorSpace)
            return PreparedMap(image: surface == nil ? image : nil, surface: surface)
        })
    }

    private func projectMap(at coordinate: CLLocationCoordinate2D, distance: Double) async throws {
        let zoom = min(20, max(2, MLNZoomLevelForAltitude(distance, pitch, coordinate.latitude, size)))
        let snapshotScale = self.snapshotScale
        if let map = projectedMap,
           let rect = Self.mapRect(center: map.center, zoom: map.zoom, target: coordinate, targetZoom: zoom, size: size, snapshotScale: snapshotScale) {
            projectedRect = rect
            return
        }
        projectedMap = nil
        mapSurface = nil
        let start = ProcessInfo.processInfo.systemUptime
        defer { mapWait += ProcessInfo.processInfo.systemUptime - start }
        mapCount += 1
        if let next = upcoming {
            let prepared = try await withTaskCancellationHandler {
                try await next.task.value
            } onCancel: { next.task.cancel() }
            upcoming = nil
            if let rect = Self.mapRect(center: next.view.center, zoom: next.view.zoom,
                                        target: coordinate, targetZoom: zoom, size: size, snapshotScale: snapshotScale) {
                mapSurface = prepared.surface
                projectedMap = (next.view.center, next.view.zoom, prepared.image)
                projectedRect = rect
                prefetchNext()
                return
            }
            pendingViews = []
        }
        let image = try await stillMap(at: coordinate, distance: distance, zoom: zoom)
        let surface = await Self.makeMapSurface(image, backgroundColor: backgroundColor.cgColor, colorSpace: bitmapSpace)
        mapSurface = surface
        projectedMap = (coordinate, zoom, surface == nil ? image : nil)
        projectedRect = CGRect(
            x: size.width * (1 - snapshotScale) / 2,
            y: size.height * (1 - snapshotScale) / 2,
            width: size.width * snapshotScale,
            height: size.height * snapshotScale
        )
    }

    private func stillMap(at coordinate: CLLocationCoordinate2D, distance: Double, zoom: Double) async throws -> UIImage {
        try Task.checkCancellation()
        if snapshotStyleURL == nil {
            let url = workingDirectory.appendingPathComponent("plan-map-\(UUID().uuidString).json")
            try Data(style.json.utf8).write(to: url, options: .atomic)
            snapshotStyleURL = url
        }
        let snapshotScale = self.snapshotScale
        let camera = MLNMapCamera(lookingAtCenter: coordinate, altitude: distance, pitch: pitch, heading: heading)
        let options = MLNMapSnapshotOptions(styleURL: snapshotStyleURL, camera: camera,
                                            size: CGSize(width: size.width * snapshotScale, height: size.height * snapshotScale))
        options.zoomLevel = zoom
        options.scale = scale
        options.showsLogo = false
        options.showsAttribution = false // drawAttribution이 영상 전체에 출처를 그린다.
        let job = MLNMapSnapshotter(options: options)
        snapshotter = job
        let jobID = ObjectIdentifier(job)
        let finish: @MainActor @Sendable (UIImage?) -> Void = { [weak self] image in
            guard let self, let active = self.snapshotter, ObjectIdentifier(active) == jobID else { return }
            self.finishSnapshot(active, image: image)
        }
        let image: UIImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                snapshotWaiter = continuation
                timeoutTask = Task { @MainActor [weak self, weak job] in
                    do { try await Task.sleep(for: .seconds(Self.styleTimeout)) } catch { return }
                    guard let job else { return }
                    self?.finishSnapshot(job, image: nil)
                }
                job.start { snapshot, _ in
                    let image = snapshot?.image
                    Task { @MainActor in
                        finish(image)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in
                finish(nil)
            }
        }
        try Task.checkCancellation()
        guard let image else { throw MapHomePlaybackVideoError.mapLoadFailed }
        return image
    }

    @concurrent nonisolated private static func makeMapSurface(
        _ image: UIImage, backgroundColor: CGColor, colorSpace: CGColorSpace
    ) async -> MapSurface? {
        // 지도 원본을 백그라운드에서 영상 버퍼와 같은 색 공간·바이트 순서로 풀어 둔다.
        guard let source = image.cgImage, image.imageOrientation == .up else { return nil }
        let width = source.width
        let height = source.height
        let bytesPerRow = ((width * 4) + 63) & ~63
        var data = Data(count: bytesPerRow * height)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let surface = CGContext(
                      data: base, width: width, height: height,
                      bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                  )
            else { return false }
            surface.setFillColor(backgroundColor)
            surface.fill(CGRect(x: 0, y: 0, width: width, height: height))
            surface.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? MapSurface(data: data, width: width, height: height, bytesPerRow: bytesPerRow) : nil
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
        #if BENCH || DEBUG
        if Self.collectTiming { print("PRFBENCH mapCount=\(mapCount) mapWaitMs=\(Int(mapWait * 1000))") }
        #endif
        #if BENCH
        print("PRFBENCH mapCopyMs=\(Int(mapCopyTime * 1000)) mapBackgroundMs=\(Int(mapBackgroundTime * 1000)) overlayMs=\(Int(overlayTime * 1000)) mediaMs=\(Int(mediaTime * 1000)) photoMs=\(Int(photoTime * 1000)) attributionMs=\(Int(attributionTime * 1000))")
        print("PRFBENCH overlayRouteMs=\(Int(overlayRouteTime * 1000)) overlayStickmanMs=\(Int(overlayStickmanTime * 1000)) overlayLabelMs=\(Int(overlayLabelTime * 1000))")
        mapCopyTime = 0
        mapBackgroundTime = 0
        overlayTime = 0
        overlayRouteTime = 0
        overlayStickmanTime = 0
        overlayLabelTime = 0
        mediaTime = 0
        photoTime = 0
        attributionTime = 0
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
    /// 전체 경로로 전환할 때는 화랑이가 도착지에 남고 카메라는 경로 중심으로 이동한다.
    private func placeCamera(_ frame: MapHomePlaybackTimeline.Frame, videoSeconds: Double) async throws {
        guard let coordinate = frame.coordinate else { return }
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
        photo: (index: Int, progress: Double)? = nil,
        caption: DayVideoRecord.Caption? = nil,
        preparedMarker: UIImage? = nil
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
        #if BENCH
        let mapBackgroundStart = ProcessInfo.processInfo.systemUptime
        let mapCopyStart = ProcessInfo.processInfo.systemUptime
        #endif
        let wroteMap = fixedBackground == nil && copyViewport(to: buffer)
        #if BENCH
        mapCopyTime += ProcessInfo.processInfo.systemUptime - mapCopyStart
        #endif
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
            if !wroteMap {
                let fallback = projectedMap.fallback ?? mapSurface?.makeImage(colorSpace: bitmapSpace)
                fallback?.draw(in: projectedRect)
            }
            if keepBackground {
                fixedBackground = context.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
            }
        } else if mapView?.drawHierarchy(in: bounds, afterScreenUpdates: true) == true, cameraReady, keepBackground {
            fixedBackground = context.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
        }
        #if BENCH
        mapBackgroundTime += ProcessInfo.processInfo.systemUptime - mapBackgroundStart
        #endif
        #if DEBUG && targetEnvironment(simulator)
        if let story {
            drawStickman(minute: minute, videoSeconds: videoSeconds, prepared: preparedMarker)
            story.drawRecord(at: videoSeconds, minute: minute)
            drawAttribution()
            return
        }
        #endif
        #if BENCH
        let overlayStart = ProcessInfo.processInfo.systemUptime
        #endif
        if let overlay, let projectedMap {
            let rect = projectedRect
            let snapScale = snapshotScale
            func project(_ point: CLLocationCoordinate2D) -> CGPoint {
                Self.overlayProject(point, center: projectedMap.center, zoom: projectedMap.zoom,
                                    projectedRect: rect, size: size, snapshotScale: snapScale)
            }
            overlay.drawBelowMarker(atSecond: videoSeconds, project: project, size: size, context: context)
            #if BENCH
            let routeEnd = ProcessInfo.processInfo.systemUptime
            #endif
            drawOverlayStickman(overlay, project: project, videoSeconds: videoSeconds)
            #if BENCH
            let stickmanEnd = ProcessInfo.processInfo.systemUptime
            #endif
            overlay.drawAboveMarker(atSecond: videoSeconds, size: size)
            #if BENCH
            let labelEnd = ProcessInfo.processInfo.systemUptime
            overlayRouteTime += routeEnd - overlayStart
            overlayStickmanTime += stickmanEnd - routeEnd
            overlayLabelTime += labelEnd - stickmanEnd
            #endif
        } else {
            drawStickman(minute: minute, videoSeconds: videoSeconds, prepared: preparedMarker)
        }
        #if BENCH
        overlayTime += ProcessInfo.processInfo.systemUptime - overlayStart
        let mediaStart = ProcessInfo.processInfo.systemUptime
        let photoStart = mediaStart
        #endif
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
        #if BENCH
        photoTime += ProcessInfo.processInfo.systemUptime - photoStart
        #endif
        caption?.draw(size: size)
        #if BENCH
        let attributionStart = ProcessInfo.processInfo.systemUptime
        #endif
        drawAttribution()
        #if BENCH
        attributionTime += ProcessInfo.processInfo.systemUptime - attributionStart
        mediaTime += ProcessInfo.processInfo.systemUptime - mediaStart
        #endif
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
        let anchors = TravelShorts.photoFrames(photoTimes: inserts.photos.map(\.takenAt), frameTimes: frameTimes)
        return Self.photoSequence(frameCount: frames.count, fps: fps, anchors: anchors, isRange: overlay is MapHomeRangeVideoOverlay)
    }

    /// 사진을 넣어도 여러 날 영상의 마지막 경로까지 담도록 지도 프레임만 균등하게 줄인다.
    nonisolated static func photoSequence(frameCount: Int, fps: Int, anchors: [Int], isRange: Bool) -> [TravelShorts.MapStep] {
        let seconds = TravelShorts.mapSecondsPerPhoto(count: anchors.count)
        guard isRange, frameCount > 1, fps > 0, !anchors.isEmpty else {
            return TravelShorts.mapSteps(frameCount: frameCount, fps: fps, photoFrames: anchors, secondsPerPhoto: seconds)
        }
        let budget = MapHomeRangePreset.maximumSeconds * fps
        let hold = max(1, min(Int((seconds * Double(fps)).rounded()), budget / 2 / anchors.count))
        let count = min(frameCount, max(2, budget - hold * anchors.count))
        // 도착 후 찍은 사진도 마지막 전체 경로 장면이 시작되기 전에 보여 준다.
        let lastPhoto = max(0, frameCount - Int(MapHomeRangeTripPlan.Tuning.overviewSeconds) * fps - 1)
        let scaled = anchors.map { min(lastPhoto, max(0, $0)) * (count - 1) / (frameCount - 1) }
        var steps = TravelShorts.mapSteps(frameCount: count, fps: fps, photoFrames: scaled,
                                         secondsPerPhoto: Double(hold) / Double(fps))
        for i in steps.indices { steps[i].frame = steps[i].frame * (frameCount - 1) / (count - 1) }
        return steps
    }

    /// 지금 지나가는 사진 한 장만 들고 있는다.
    private func preparePhoto(_ index: Int, progress: Double) async throws {
        guard let inserts = photoInserts, inserts.photos.indices.contains(index) else { return }
        let item = inserts.photos[index]
        if item.isVideo {
            let duration = TravelShorts.mapSecondsPerPhoto(count: inserts.photos.count)
            let image = try await clipReader.image(id: item.id, second: progress * duration, source: inserts.videoSource)
            photoImages = [index: image]
        } else if photoImages[index] == nil {
            clipReader.reset()
            guard let image = await inserts.loadImage(item.id) else { throw PhotoServiceError.imageUnavailable }
            photoImages = [index: image]
        }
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

    private func drawOverlayStickman(_ overlay: MapHomePlaybackVideoOverlay, project: (CLLocationCoordinate2D) -> CGPoint, videoSeconds: Double) {
        guard let state = overlay.stickman(atSecond: videoSeconds),
              let coordinate = overlay.markerCoordinate(atSecond: videoSeconds) else { return }
        facing.advance(to: coordinate, camera: heading, action: state.action, seconds: videoSeconds)
        let image = stickmanImage(state, phase: Self.animationPhase(state, videoSeconds: videoSeconds))
        let point = project(coordinate)
        let offset = MapHomeStickmanAnnotationLayout.centerOffset
        image.draw(in: CGRect(
            x: point.x + offset.x - image.size.width / 2,
            y: point.y + offset.y - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        ))
    }

    private func dayMarker(minute: Double, videoSeconds: Double) -> UIImage? {
        guard let state = stickman(minute) else { return nil }
        if let lastCamera {
            facing.advance(to: lastCamera.coordinate, camera: heading, action: state.action, seconds: videoSeconds)
        }
        return stickmanImage(state, phase: Self.animationPhase(state, videoSeconds: videoSeconds))
    }

    private func drawStickman(minute: Double, videoSeconds: Double, prepared: UIImage?) {
        guard let image = prepared ?? dayMarker(minute: minute, videoSeconds: videoSeconds) else { return }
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
                "clip_decoded_frames": Double(clipReader.decodedFrames),
                "clip_reused_frames": Double(clipReader.reusedFrames),
            ]
        )
    }
}
