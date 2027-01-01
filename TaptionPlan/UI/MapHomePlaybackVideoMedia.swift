import Accelerate
import AVFoundation
import CoreLocation
import CoreVideo
import os
import VideoToolbox
@preconcurrency import Photos
@preconcurrency import MapLibre
import SwiftUI
import TaptionDayEngine
import TaptionPlanStore
import UIKit

/// AVAssetWriter 감싸기. 프레임 시각은 `frameIndex / fps`로 고정한다.
/// 음악을 주면 오디오 트랙을 더한다. 음악은 전용 큐에서 들어가 프레임 경로를 막지 않는다.
/// 기본 그릇은 MP4다. 세로 영상을 그대로 올리는 곳들이 MP4를 받는다(TRV1108A01, 예전에는 MOV).
@MainActor
final class MapHomePlaybackVideoWriter {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var conversion: (pool: CVPixelBufferPool, session: VTPixelTransferSession)?
    private let fps: Int
    private var musicFeeder: MapHomePlaybackMusicFeeder?
    private let pipe: WriterPipe
    private var cancellation: Task<Void, Never>?

    /// 유한 FIFO 큐와 `requestMediaDataWhenReady` 전용 직렬 큐로 인코딩을 프레임 합성과 겹친다.
    private struct WriterPipe: @unchecked Sendable {
        struct QueuedFrame {
            let buffer: CVPixelBuffer
            let index: Int
        }

        struct DrainWaiter {
            let id: UInt64
            let continuation: CheckedContinuation<Void, Error>
        }

        struct State {
            var queue: [QueuedFrame] = []
            var isDraining = false
            var isFinishing = false
            var markedFinished = false
            var isClosed = false
            var failure: Error?
            var spaceWaiter: CheckedContinuation<Void, Error>?
            var drainWaiters: [DrainWaiter] = []
            var nextWaiterID: UInt64 = 0
            var frameCount = 0
            var statusObserver: NSKeyValueObservation?
            #if BENCH
            var inputWait = 0.0
            var longestWait = 0.0
            var deferredFrames = 0
            #endif
        }

        private enum EnqueueStep {
            case enqueued(kick: Bool)
            case wait
            case fail(Error)
        }

        private enum DrainStep {
            case append(QueuedFrame)
            case markFinished
            case idle
            case notReady
            case stop
            case fail(Error)
        }

        static let capacity = 5

        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let adaptor: AVAssetWriterInputPixelBufferAdaptor
        let fps: Int
        let queue = DispatchQueue(label: "com.taption.plan.playback-video-writer", qos: .userInitiated)
        let state = OSAllocatedUnfairLock<State>(uncheckedState: State())

        func start() {
            let observer = writer.observe(\.status, options: [.new]) { _, _ in
                queue.async { checkWriterStatus() }
            }
            state.withLockUnchecked {
                $0.queue.reserveCapacity(Self.capacity)
                $0.statusObserver = observer
            }
            input.requestMediaDataWhenReady(on: queue) {
                drain()
            }
        }

        func invalidateObserver() {
            let observer = state.withLockUnchecked { s -> NSKeyValueObservation? in
                let existing = s.statusObserver
                s.statusObserver = nil
                return existing
            }
            observer?.invalidate()
        }

        var frameCount: Int {
            state.withLockUnchecked { $0.frameCount }
        }

        #if BENCH
        func benchStats() -> (wait: Double, longest: Double, deferred: Int) {
            state.withLockUnchecked { ($0.inputWait, $0.longestWait, $0.deferredFrames) }
        }
        #endif

        private func writerError() -> MapHomePlaybackVideoError {
            .writerFailed(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
        }

        @MainActor
        func enqueue(_ buffer: CVPixelBuffer, frameIndex: Int, allowLookahead: Bool) async throws {
            try Task.checkCancellation()
            #if BENCH
            var totalWait = 0.0
            #endif
            while true {
                let step: EnqueueStep = state.withLockUnchecked { s in
                    if let failure = s.failure { return .fail(failure) }
                    if s.isClosed || s.isFinishing { return .fail(CancellationError()) }
                    guard writer.status == .writing else {
                        let error = writerError()
                        s.failure = error
                        return .fail(error)
                    }
                    if s.queue.count < Self.capacity {
                        s.queue.append(QueuedFrame(buffer: buffer, index: frameIndex))
                        #if BENCH
                        if !input.isReadyForMoreMediaData || s.queue.count > 1 {
                            s.deferredFrames += 1
                        }
                        #endif
                        return .enqueued(kick: !s.isDraining)
                    }
                    return .wait
                }
                switch step {
                case .fail(let error):
                    throw error
                case .wait:
                    #if BENCH
                    let waitStart = ProcessInfo.processInfo.systemUptime
                    #endif
                    try await awaitSpace()
                    #if BENCH
                    totalWait += ProcessInfo.processInfo.systemUptime - waitStart
                    #endif
                case .enqueued(let kick):
                    #if BENCH
                    if totalWait > 0 {
                        state.withLockUnchecked { s in
                            s.inputWait += totalWait
                            s.longestWait = max(s.longestWait, totalWait)
                        }
                    }
                    #endif
                    if kick { queue.async { drain() } }
                    if !allowLookahead {
                        try await awaitDrain(untilFinished: false)
                    }
                    return
                }
            }
        }

        private func awaitSpace() async throws {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    enum Resume { case none, ready, fail(Error) }
                    let resume: Resume = state.withLockUnchecked { s in
                        if let failure = s.failure { return .fail(failure) }
                        if s.isClosed || s.isFinishing || Task.isCancelled { return .fail(CancellationError()) }
                        guard writer.status == .writing else {
                            let error = writerError()
                            s.failure = error
                            return .fail(error)
                        }
                        if s.queue.count < Self.capacity { return .ready }
                        s.spaceWaiter = continuation
                        return .none
                    }
                    switch resume {
                    case .none: break
                    case .ready: continuation.resume()
                    case .fail(let error): continuation.resume(throwing: error)
                    }
                }
            } onCancel: {
                let waiter = state.withLockUnchecked { s -> CheckedContinuation<Void, Error>? in
                    let existing = s.spaceWaiter
                    s.spaceWaiter = nil
                    return existing
                }
                waiter?.resume(throwing: CancellationError())
            }
        }

        private func awaitDrain(untilFinished: Bool) async throws {
            let waiterID = state.withLockUnchecked { s -> UInt64 in
                s.nextWaiterID &+= 1
                return s.nextWaiterID
            }
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    enum Resume { case none, ready, fail(Error) }
                    let resume: Resume = state.withLockUnchecked { s in
                        if let failure = s.failure { return .fail(failure) }
                        if s.isClosed || Task.isCancelled { return .fail(CancellationError()) }
                        if untilFinished {
                            if s.markedFinished { return .ready }
                        } else {
                            if (s.queue.isEmpty && !s.isDraining) || s.markedFinished { return .ready }
                        }
                        guard writer.status == .writing else {
                            let error = writerError()
                            s.failure = error
                            return .fail(error)
                        }
                        s.drainWaiters.append(DrainWaiter(id: waiterID, continuation: continuation))
                        return .none
                    }
                    switch resume {
                    case .none: break
                    case .ready: continuation.resume()
                    case .fail(let error): continuation.resume(throwing: error)
                    }
                }
            } onCancel: {
                let waiter = state.withLockUnchecked { s -> CheckedContinuation<Void, Error>? in
                    guard let idx = s.drainWaiters.firstIndex(where: { $0.id == waiterID }) else { return nil }
                    return s.drainWaiters.remove(at: idx).continuation
                }
                waiter?.resume(throwing: CancellationError())
            }
        }

        func finish() async throws {
            try Task.checkCancellation()
            let (failure, isClosed, alreadyFinished, kick) = state.withLockUnchecked { s -> (Error?, Bool, Bool, Bool) in
                if let failure = s.failure { return (failure, false, false, false) }
                if s.isClosed { return (nil, true, false, false) }
                s.isFinishing = true
                return (nil, false, s.markedFinished, !s.isDraining)
            }
            if let failure { throw failure }
            if isClosed { throw CancellationError() }
            if kick { queue.async { drain() } }
            if !alreadyFinished {
                try await awaitDrain(untilFinished: true)
            }
            invalidateObserver()
        }

        private static func takeWaiters(_ s: inout State) -> (CheckedContinuation<Void, Error>?, [DrainWaiter]) {
            let sw = s.spaceWaiter
            s.spaceWaiter = nil
            let dw = s.drainWaiters
            s.drainWaiters.removeAll()
            return (sw, dw)
        }

        private func resumeWaiters(space: CheckedContinuation<Void, Error>?, drain: [DrainWaiter], error: Error?) {
            if let error {
                space?.resume(throwing: error)
                for w in drain { w.continuation.resume(throwing: error) }
            } else {
                space?.resume()
                for w in drain { w.continuation.resume() }
            }
        }

        func cancelImmediately() {
            let (observer, spaceW, drainW) = state.withLockUnchecked { s -> (NSKeyValueObservation?, CheckedContinuation<Void, Error>?, [DrainWaiter]) in
                s.isClosed = true
                s.queue.removeAll()
                let obs = s.statusObserver
                s.statusObserver = nil
                let (sw, dw) = Self.takeWaiters(&s)
                return (obs, sw, dw)
            }
            observer?.invalidate()
            resumeWaiters(space: spaceW, drain: drainW, error: CancellationError())
        }

        func drainForCancel() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                queue.async { continuation.resume() }
            }
        }

        func cancelWriting() {
            if writer.status == .writing { writer.cancelWriting() }
        }

        func checkWriterStatus() {
            guard writer.status != .writing else { return }
            let (spaceW, drainW, error) = state.withLockUnchecked { s -> (CheckedContinuation<Void, Error>?, [DrainWaiter], Error?) in
                if s.isClosed || s.markedFinished { return (nil, [], nil) }
                let err = s.failure ?? (writer.status == .cancelled ? CancellationError() : writerError())
                s.failure = err
                s.queue.removeAll()
                let (sw, dw) = Self.takeWaiters(&s)
                return (sw, dw, err)
            }
            if let error { resumeWaiters(space: spaceW, drain: drainW, error: error) }
        }

        private func drain() {
            let shouldRun = state.withLockUnchecked { s -> Bool in
                if s.isDraining || s.isClosed || s.failure != nil || s.markedFinished { return false }
                s.isDraining = true
                return true
            }
            guard shouldRun else { return }

            while true {
                var spaceToResume: CheckedContinuation<Void, Error>?
                let step: DrainStep = state.withLockUnchecked { s in
                    if s.isClosed { s.isDraining = false; return .stop }
                    if let failure = s.failure { s.isDraining = false; return .fail(failure) }
                    guard writer.status == .writing else {
                        let error = writerError()
                        s.failure = error
                        s.queue.removeAll()
                        s.isDraining = false
                        return .fail(error)
                    }
                    if s.queue.isEmpty {
                        if s.isFinishing, !s.markedFinished { return .markFinished }
                        s.isDraining = false
                        return .idle
                    }
                    guard input.isReadyForMoreMediaData else { s.isDraining = false; return .notReady }
                    let next = s.queue.removeFirst()
                    if s.queue.count < Self.capacity, let waiter = s.spaceWaiter {
                        s.spaceWaiter = nil
                        spaceToResume = waiter
                    }
                    return .append(next)
                }

                spaceToResume?.resume()

                switch step {
                case .append(let frame):
                    let time = CMTime(value: CMTimeValue(frame.index), timescale: CMTimeScale(fps))
                    guard adaptor.append(frame.buffer, withPresentationTime: time) else {
                        let error = writerError()
                        let (spaceW, drainW) = state.withLockUnchecked { s in
                            s.failure = error
                            s.queue.removeAll()
                            s.isDraining = false
                            return Self.takeWaiters(&s)
                        }
                        resumeWaiters(space: spaceW, drain: drainW, error: error)
                        return
                    }
                    state.withLockUnchecked { $0.frameCount = frame.index + 1 }
                case .markFinished:
                    input.markAsFinished()
                    let drainW = state.withLockUnchecked { s in
                        s.markedFinished = true
                        s.isDraining = false
                        return Self.takeWaiters(&s).1
                    }
                    resumeWaiters(space: nil, drain: drainW, error: nil)
                    return
                case .idle:
                    let drainW = state.withLockUnchecked { s -> [DrainWaiter] in
                        guard s.queue.isEmpty, !s.isDraining, !s.isFinishing else { return [] }
                        return Self.takeWaiters(&s).1
                    }
                    resumeWaiters(space: nil, drain: drainW, error: nil)
                    return
                case .notReady, .stop:
                    return
                case .fail(let error):
                    let (spaceW, drainW) = state.withLockUnchecked { s in
                        s.queue.removeAll()
                        return Self.takeWaiters(&s)
                    }
                    resumeWaiters(space: spaceW, drain: drainW, error: error)
                    return
                }
            }
        }
    }

    init(
        url: URL, width: Int, height: Int, fps: Int, codec: AVVideoCodecType, bitRate: Int,
        music: URL? = nil, durationSeconds: Double = 0, fileType: AVFileType = .mp4, fastAVC: Bool = false,
        optimizeDayHEVC: Bool = false
    ) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitRate,
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: fps,
        ]
        if fastAVC { compression[AVVideoAllowFrameReorderingKey] = false }
        var settings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
        ]
        // 인코더만 저지연으로 요청한다. 쓰기 도구는 모든 프레임의 저장을 기다린다.
        if fastAVC {
            compression[kVTCompressionPropertyKey_RealTime as String] = true
            var fast = settings
            fast[AVVideoCompressionPropertiesKey] = compression
            if writer.canApply(outputSettings: fast, forMediaType: .video) { settings = fast }
        }
        var fastDay = optimizeDayHEVC && codec == .hevc
        #if BENCH
        if ProcessInfo.processInfo.arguments.contains("-benchOldEncoder") { fastDay = false }
        #endif
        if fastDay {
            compression[kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality as String] = true
            var speed = settings
            speed[AVVideoCompressionPropertiesKey] = compression
            if writer.canApply(outputSettings: speed, forMediaType: .video) { settings = speed }
        }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        var drawing: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
        ]
        if fastDay { drawing[kCVPixelBufferIOSurfacePropertiesKey as String] = [:] as [String: Any] }
        var pool: CVPixelBufferPool?
        var session: VTPixelTransferSession?
        let attributes: [String: Any]
        // BGRA는 합성에만 쓰고 인코더가 보관하는 프레임은 NV12로 줄인다.
        if fastAVC, width.isMultiple(of: 2), height.isMultiple(of: 2),
           CVPixelBufferPoolCreate(nil, nil, drawing as CFDictionary, &pool) == kCVReturnSuccess, let pool,
           VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session) == noErr, let session {
            conversion = (pool, session)
            attributes = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ]
        } else {
            conversion = nil
            attributes = drawing
        }
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        self.fps = fps
        pipe = WriterPipe(writer: writer, input: input, adaptor: adaptor, fps: fps)
        guard writer.canAdd(input) else { throw MapHomePlaybackVideoError.writerFailed("cannot add input") }
        writer.add(input)
        if let music { try addMusic(music, durationSeconds: durationSeconds) }
        guard writer.startWriting() else { throw failure() }
        writer.startSession(atSourceTime: .zero)
        pipe.start()
        musicFeeder?.start()
    }

    deinit {
        pipe.invalidateObserver()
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
        guard cancellation == nil else { throw CancellationError() }
        var buffer: CVPixelBuffer?
        guard let pool = conversion?.pool ?? adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let buffer else { throw failure() }
        return buffer
    }

    private let poolLimit = [kCVPixelBufferPoolAllocationThresholdKey as String: 8] as CFDictionary

    private func nextVideoBuffer() async throws -> CVPixelBuffer {
        guard let pool = adaptor.pixelBufferPool else { throw failure() }
        var target: CVPixelBuffer?
        // 인코더가 이전 프레임을 돌려줄 시간을 준다. 추가 입력이 필요한 구현에서도 멈추지 않는다.
        let retries = 2
        for attempt in 0...retries {
            try Task.checkCancellation()
            guard cancellation == nil else { throw CancellationError() }
            guard writer.status == .writing else { throw failure() }
            let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, attempt == retries ? nil : poolLimit, &target)
            if status == kCVReturnSuccess, let target { return target }
            guard status == kCVReturnWouldExceedAllocationThreshold else { throw failure() }
            try await Task.sleep(for: .milliseconds(2))
        }
        throw failure()
    }

    // 고정 사진과 하루 카드는 같은 프레임을 다시 쓰므로 한 번만 변환한다.
    func prepareFrame(_ buffer: CVPixelBuffer) async throws -> CVPixelBuffer {
        guard let conversion, CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return buffer }
        let target = try await nextVideoBuffer()
        guard VTPixelTransferSessionTransferImage(conversion.session, from: buffer, to: target) == noErr else {
            throw MapHomePlaybackVideoError.writerFailed("pixel transfer")
        }
        return target
    }

    func append(_ buffer: CVPixelBuffer, frameIndex: Int, allowLookahead: Bool = false) async throws {
        try Task.checkCancellation()
        guard cancellation == nil else { throw CancellationError() }
        let encoded = try await prepareFrame(buffer)
        try Task.checkCancellation()
        guard cancellation == nil else { throw CancellationError() }
        try await pipe.enqueue(encoded, frameIndex: frameIndex, allowLookahead: allowLookahead)
    }

    private func endConversion() {
        guard let conversion else { return }
        self.conversion = nil
        VTPixelTransferSessionInvalidate(conversion.session)
    }

    func finish() async throws {
        try Task.checkCancellation()
        guard cancellation == nil else { throw CancellationError() }
        try await pipe.finish()
        endConversion()
        try await finishMusic()
        guard cancellation == nil else { throw CancellationError() }
        let writer = writer
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else { throw failure() }
        #if BENCH
        let stats = pipe.benchStats()
        MapHomePerfBench.emit("encoder", ["wait_ms": stats.wait * 1000, "max_wait_ms": stats.longest * 1000,
                                          "deferred_frames": Double(stats.deferred)])
        #endif
    }

    /// 음악을 끝까지 넣고, AAC 묶음 단위로 남는 꼬리를 영상 길이에 맞춰 자른다.
    private func finishMusic() async throws {
        guard let musicFeeder else { return }
        while musicFeeder.isRunning {
            // 쓰기가 실패하면 음악 차례가 영영 오지 않는다.
            guard writer.status == .writing else { throw failure() }
            try await Task.sleep(nanoseconds: 2_000_000)
            guard cancellation == nil else { throw CancellationError() }
        }
        if let reason = musicFeeder.failure { throw MapHomePlaybackVideoError.writerFailed(reason) }
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(pipe.frameCount), timescale: CMTimeScale(fps)))
    }

    func cancel() async {
        // 취소된 작업에서도 정리가 끝난 뒤에만 호출자가 임시 파일을 정리한다.
        if let cancellation { return await cancellation.value }
        pipe.cancelImmediately()
        endConversion()
        let pipe = self.pipe
        let feeder = musicFeeder
        let task = Task.detached(priority: .utility) {
            await pipe.drainForCancel()
            await feeder?.stopAndDrain()
            pipe.cancelWriting()
        }
        cancellation = task
        await task.value
    }

    private func failure() -> MapHomePlaybackVideoError {
        .writerFailed(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")
    }
}

/// 현재 선택한 영상 하나만 열고, 두 렌더러가 같은 크기와 시간 기준으로 읽는다.
@MainActor
final class ShortClipReader {
    typealias Source = @MainActor (String) async throws -> AVAsset
    private var current: String?
    private var generator: AVAssetImageGenerator?
    private var duration: Double = 0
    private var reuseWindow = 0.0
    private var lastFrame: (image: UIImage, time: Double)?
    private(set) var decodedFrames = 0
    private(set) var reusedFrames = 0

    func reset() {
        generator?.cancelAllCGImageGeneration()
        generator = nil
        current = nil
        lastFrame = nil
        reuseWindow = 0
    }

    func resetCounters() {
        decodedFrames = 0
        reusedFrames = 0
    }

    /// Photos 콜백에서 불변 복사본을 한 번 만들고, 메인 액터의 리더에만 전달한다.
    private struct LibraryCopy: @unchecked Sendable {
        let asset: AVAsset
        nonisolated init?(_ original: AVAsset?) {
            guard let copy = original?.copy() as? AVAsset else { return nil }
            asset = copy
        }
    }

    static func libraryAsset(_ id: String) async throws -> AVAsset {
        guard let item = await PhotoLibraryQueue.asset(id), item.mediaType == .video, !item.isHidden else {
            throw PhotoServiceError.imageUnavailable
        }
        let request = LockedRequestID()
        let copy: LibraryCopy? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = false
                options.version = .current
                request.set(PHImageManager.default().requestAVAsset(forVideo: item, options: options) { @Sendable asset, _, _ in
                    continuation.resume(returning: LibraryCopy(asset))
                })
            }
        } onCancel: { request.cancel() }
        try Task.checkCancellation()
        guard let copy else { throw PhotoServiceError.imageUnavailable }
        return copy.asset
    }

    func image(id: String, second: Double, source: Source) async throws -> UIImage {
        try Task.checkCancellation()
        if current != id {
            reset()
            let asset = try await source(id)
            duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0 else { throw PhotoServiceError.imageUnavailable }
            if let tracks = try? await asset.loadTracks(withMediaType: .video),
               tracks.count == 1, let track = tracks.first {
                do {
                    let minimum = try await track.load(.minFrameDuration)
                    let seconds = CMTimeGetSeconds(minimum)
                    // 가변 프레임률도 트랙의 최소 프레임 간격 안에서만 다시 쓴다.
                    reuseWindow = seconds.isFinite && seconds > 0 ? seconds * 0.8 : 0
                } catch {
                    reuseWindow = 0
                }
            }
            let reader = AVAssetImageGenerator(asset: asset)
            reader.appliesPreferredTrackTransform = true
            reader.maximumSize = CGSize(width: 1080, height: 1920)
            reader.requestedTimeToleranceBefore = .zero
            reader.requestedTimeToleranceAfter = .zero
            generator = reader
            current = id
        }
        guard let generator else { throw PhotoServiceError.imageUnavailable }
        let requested = max(0, min(second, duration - 1.0 / 30))
        if let lastFrame, requested >= lastFrame.time, requested < lastFrame.time + reuseWindow {
            reusedFrames += 1
            return lastFrame.image
        }
        let time = CMTime(seconds: requested, preferredTimescale: 600)
        let (frame, actualTime): (CGImage, CMTime) = try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImageAsynchronously(for: time) { image, actualTime, _ in
                guard let image else {
                    continuation.resume(throwing: PhotoServiceError.imageUnavailable)
                    return
                }
                continuation.resume(returning: (image, actualTime))
            }
        }
        try Task.checkCancellation()
        let result = UIImage(cgImage: frame)
        let frameTime = CMTimeGetSeconds(actualTime)
        lastFrame = frameTime.isFinite && frameTime <= requested ? (result, frameTime) : nil
        decodedFrames += 1
        return result
    }
}

struct MapHomeVideoPhotoInserts {
    struct Photo {
        let id: String
        let takenAt: Date
        let caption: String
        var showsStamp = false
        var dateText = ""
        var isVideo = false
    }

    /// 찍은 순서.
    let photos: [Photo]
    /// 프레임 번호·프레임·fps → 그 프레임이 보여 주는 시각. 모르면 nil.
    let dateOfFrame: (Int, MapHomePlaybackTimeline.Frame, Int) -> Date?
    var videoSource: ShortClipReader.Source = { try await ShortClipReader.libraryAsset($0) }
    let loadImage: @MainActor (String) async -> UIImage?

    static let hold = 0.22...0.82

    /// 영상 버퍼는 BGRA·불투명하다. 검은 반투명 막과 같은 RGB 감쇠를 제자리에서 처리한다.
    static func darkenBitmap(_ context: CGContext, opacity: CGFloat) -> Bool {
        let opacity = min(1, max(0, opacity))
        if opacity == 0 { return true }
        guard let data = context.data, context.bitsPerPixel == 32,
              context.alphaInfo == .premultipliedFirst,
              context.bitmapInfo.contains(.byteOrder32Little) else { return false }
        var source = vImage_Buffer(data: data, height: vImagePixelCount(context.height),
                                   width: vImagePixelCount(context.width), rowBytes: context.bytesPerRow)
        var destination = source
        let factor = Int16(((1 - opacity) * 256).rounded())
        let matrix: [Int16] = [factor, 0, 0, 0,
                               0, factor, 0, 0,
                               0, 0, factor, 0,
                               0, 0, 0, 256]
        return matrix.withUnsafeBufferPointer { coefficients in
            vImageMatrixMultiply_ARGB8888(&source, &destination, coefficients.baseAddress!, 256,
                                          nil, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
    }

    /// 사진 카드 한 장. 오른쪽에서 들어와 가운데 머물다 왼쪽으로 나간다.
    @MainActor
    static func drawCard(_ image: UIImage, caption: String, progress: Double, size: CGSize) {
        guard image.size.width > 0, image.size.height > 0, let context = UIGraphicsGetCurrentContext() else { return }
        #if BENCH
        let cardStart = ProcessInfo.processInfo.systemUptime
        #endif
        func ease(_ value: Double) -> Double { 1 - pow(1 - min(1, max(0, value)), 3) }
        let enter = ease(progress / hold.lowerBound)
        let leave = ease((progress - hold.upperBound) / (1 - hold.upperBound))
        let dimAlpha = CGFloat(0.3 * (enter - leave))
        let dimRect = CGRect(origin: .zero, size: size)
        #if BENCH
        let useOldDim = PerfBenchBefore.has("cardDimUIKit")
        #else
        let useOldDim = false
        #endif
        if useOldDim || !darkenBitmap(context, opacity: dimAlpha) {
            UIColor.black.withAlphaComponent(dimAlpha).setFill()
            UIRectFillUsingBlendMode(dimRect, .normal)
        }
        #if BENCH
        let dimEnd = ProcessInfo.processInfo.systemUptime
        #endif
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
        #if BENCH
        let photoStart = ProcessInfo.processInfo.systemUptime
        #endif
        image.draw(in: frame)
        #if BENCH
        let photoEnd = ProcessInfo.processInfo.systemUptime
        #endif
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
        #if BENCH
        let cardEnd = ProcessInfo.processInfo.systemUptime
        print("PRFBENCH card dimMs=\(Int((dimEnd - cardStart) * 1000)) borderMs=\(Int((photoStart - dimEnd) * 1000)) imageMs=\(Int((photoEnd - photoStart) * 1000)) captionMs=\(Int((cardEnd - photoEnd) * 1000))")
        #endif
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
        let map = await MapHomeDailyCardSheet.routeMap(points: card.routePoints, breaks: card.routeBreaks)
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
