import AVFoundation
import VideoToolbox
import CoreLocation
import XCTest
import TaptionPlanStore
@testable import TaptionPlan

/// TRV1108A01: 도시 여행 지도 영상과 기존 재생 영상의 그릇이 세로(9:16) MP4인지 실제 파일로 확인한다.
@MainActor
final class TravelMapVideoRenderTests: XCTestCase {
    func testShortsPeriodPreservesExplicitSelectionUntilDayChanges() {
        let start = Calendar.current.startOfDay(for: .now)
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let previous = ShortsPeriod(TimeSpan(start: start, end: start.addingTimeInterval(60)))
        let current = ShortsPeriod(TimeSpan(start: start, end: midnight))
        let next = ShortsPeriod(TimeSpan(start: start, end: midnight.addingTimeInterval(1)))
        XCTAssertEqual(previous, current)
        XCTAssertNotEqual(current, next)
        XCTAssertEqual(current.selection(previous: previous, selected: ["clip", "removed"], visible: ["clip", "still"], recommended: ["still"]), ["clip"])
        XCTAssertEqual(next.selection(previous: current, selected: ["clip"], visible: ["clip", "still"], recommended: ["still"]), ["still"])
        XCTAssertTrue(current.selection(previous: previous, selected: [], visible: ["still"], recommended: ["still"]).isEmpty)
    }

    func testShortsMissingAssetDoesNotPromptOrExport() async {
        let library = ApplePhotoLibraryService()
        let access = library.permissionState()
        let span = TimeSpan(start: .distantPast, end: Date.distantPast.addingTimeInterval(60))
        let allowed = await library.canUseShortMedia([UUID().uuidString], in: span)
        XCTAssertFalse(allowed)
        if !access.isGranted {
            let result = await library.shortMedia(in: span)
            XCTAssertTrue(result.moments.isEmpty && result.videos.isEmpty)
        }
        XCTAssertEqual(library.permissionState(), access)
    }

    private func trip() -> TravelMapTrip {
        var trip = TravelMapTrip()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for (name, latitude, longitude) in [
            ("서울", 37.5683, 126.9978), ("전주", 35.8314, 127.1404), ("경주", 35.8428, 129.2117),
            ("부산", 35.097, 129.0081), ("제주", 33.5101, 126.5219),
        ] {
            trip.append(name: name, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), now: start)
        }
        trip.stops[4].arrivalMode = .flight
        return trip
    }

    private func palette() -> TravelMapPalette {
        TravelMapPalette.make(bar: TaptionBarPalette(["#3E3320", "#EE8A5E", "#F3C766", "#D9694F", "#62B7A6", "#E7708F", "#9CC6E8", "#FBF6EA", "#8A5A3C", "#B9A98F"]), isDark: false)
    }

    /// ISO 기반 MP4는 `ftyp` 상자가 맨 앞에 있고, QuickTime(.mov)의 주 브랜드는 `qt  `이다.
    private func assertMP4(_ url: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let head = try FileHandle(forReadingFrom: url).read(upToCount: 12) ?? Data()
        XCTAssertEqual(String(decoding: head[4..<8], as: UTF8.self), "ftyp", file: file, line: line)
        XCTAssertNotEqual(String(decoding: head[8..<12], as: UTF8.self), "qt  ", file: file, line: line)
    }

    private func assertVertical916Video(_ url: URL, width: Int, height: Int, file: StaticString = #filePath, line: UInt = #line) async throws {
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(Int(size.width), width, file: file, line: line)
        XCTAssertEqual(Int(size.height), height, file: file, line: line)
        XCTAssertEqual(Int(size.width) * 16, Int(size.height) * 9, file: file, line: line)
        let formats = try await track.load(.formatDescriptions)
        let format = try XCTUnwrap(formats.first)
        let codec = CMFormatDescriptionGetMediaSubType(format)
        XCTAssertTrue(
            [kCMVideoCodecType_H264, kCMVideoCodecType_HEVC].contains(codec),
            "codec \(codec)", file: file, line: line
        )
    }

    func testPlaybackCodecRequiresMatchingAcceleratedHEVC() {
        typealias Renderer = MapHomePlaybackVideoRenderer
        var entry: [String: Any] = [kVTVideoEncoderList_EncoderID as String: "sample",
                                    kVTVideoEncoderList_CodecType as String: NSNumber(value: kCMVideoCodecType_HEVC)]
        XCTAssertEqual(Renderer.preferredCodec(encoder: "sample", entries: [entry]), .h264)
        entry[kVTVideoEncoderList_IsHardwareAccelerated as String] = false
        XCTAssertEqual(Renderer.preferredCodec(encoder: "sample", entries: [entry]), .h264)
        entry[kVTVideoEncoderList_IsHardwareAccelerated as String] = true
        XCTAssertEqual(Renderer.preferredCodec(encoder: "other", entries: [entry]), .h264)
        XCTAssertEqual(Renderer.preferredCodec(encoder: "sample", entries: [entry]), .hevc)
        entry[kVTVideoEncoderList_CodecType as String] = kCMVideoCodecType_H264
        XCTAssertEqual(Renderer.preferredCodec(encoder: "sample", entries: [entry]), .h264)
    }

    func testDefaultOutputIsFullHDVertical() {
        let renderer = TravelMapVideoRenderer(trip: trip(), language: .korean, palette: palette())
        XCTAssertEqual(renderer.pixelWidth, 1_080)
        XCTAssertEqual(renderer.pixelHeight, 1_920)
    }

    func testLongTripMP4EndsOnOverviewWithinThirtySeconds() async throws {
        var route = TravelMapTrip()
        for i in 0...20 {
            route.append(name: "지점 \(i)", coordinate: .init(latitude: Double(i % 3), longitude: Double(i)))
        }
        let renderer = TravelMapVideoRenderer(trip: route, language: .korean, palette: palette(),
                                              size: CGSize(width: 180, height: 320), scale: 1)
        let frames = renderer.labelFrames
        XCTAssertGreaterThanOrEqual(frames.count, 2)
        for (i, rect) in frames.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: renderer.size).contains(rect))
            XCTAssertFalse(frames.dropFirst(i + 1).contains { $0.intersects(rect) })
        }
        renderer.fps = 10
        renderer.codec = .h264
        renderer.bitRate = 400_000
        let url = try await renderer.render { _ in }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        try assertMP4(url)
        try await assertVertical916Video(url, width: 180, height: 320)
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertLessThanOrEqual(seconds, 30)
        XCTAssertGreaterThanOrEqual(seconds, 29.9)
        XCTAssertTrue(renderer.plan.state(atSecond: seconds - 0.1).isOverview)
        let movie = XCTAttachment(contentsOfFile: url)
        movie.lifetime = .keepAlways
        add(movie)
    }

    func testTripVideoCancellationAfterFirstFrame() async throws {
        let renderer = TravelMapVideoRenderer(trip: trip(), language: .korean, palette: palette(),
                                              size: CGSize(width: 90, height: 160), scale: 2)
        renderer.codec = .h264
        renderer.fps = 4
        var updates = 0
        let job = Task {
            try await renderer.render { _ in
                MainActor.preconditionIsolated()
                updates += 1
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            _ = try await job.value
            XCTFail("취소된 내보내기가 완료됨")
        } catch is CancellationError {
            XCTAssertEqual(updates, 1)
        }
    }

    func testShortRenderWritesVertical916MP4() async throws {
        let renderer = TravelMapVideoRenderer(
            trip: trip(), language: .korean, palette: palette(),
            size: CGSize(width: 90, height: 160), scale: 2
        )
        renderer.fps = 4
        renderer.codec = .h264
        renderer.bitRate = 400_000
        var last = 0.0
        let url = try await renderer.render { last = $0 }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(url.pathExtension, "mp4")
        XCTAssertEqual(last, 1, accuracy: 1e-9)
        try assertMP4(url)
        try await assertVertical916Video(url, width: 180, height: 320)
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertEqual(duration, Double(renderer.plan.frameCount(fps: 4)) / 4, accuracy: 0.3)
    }

    /// 기존 재생 영상과 여러 날 영상이 쓰는 쓰기 도구도 MP4로 쓴다. 사진 앱 저장은 이 파일을 그대로 넘긴다.
    func testPlaybackWriterDefaultsToMP4() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TRV-\(UUID().uuidString).mp4")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let writer = try MapHomePlaybackVideoWriter(url: url, width: 108, height: 192, fps: 10, codec: .hevc, bitRate: 300_000)
        for index in 0..<5 {
            try await writer.append(try writer.makeBuffer(), frameIndex: index)
        }
        try await writer.finish()
        try assertMP4(url)
        try await assertVertical916Video(url, width: 108, height: 192)
    }

    func testDayHEVCSurfacePreservesEveryRepeatedFrameTime() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("day-\(UUID()).mp4")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let writer = try MapHomePlaybackVideoWriter(url: url, width: 108, height: 192, fps: 60,
                                                    codec: .hevc, bitRate: 300_000, optimizeDayHEVC: true)
        let frame = try writer.makeBuffer()
        XCTAssertNotNil(CVPixelBufferGetIOSurface(frame))
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(frame), kCVPixelFormatType_32BGRA)
        for index in 0..<60 { try await writer.append(frame, frameIndex: index) }
        try await writer.finish()
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kCMVideoCodecType_HEVC)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var index: Int64 = 0
        while let sample = output.copyNextSampleBuffer() {
            XCTAssertEqual(CMSampleBufferGetPresentationTimeStamp(sample), CMTime(value: index, timescale: 60))
            index += 1
        }
        XCTAssertEqual(index, 60)
        XCTAssertEqual(reader.status, .completed)
    }

    func testPlaybackWriterLookaheadPreservesPixelsAndEveryPresentationTime() async throws {
        let fps: Int32 = 60
        let levels: [UInt8] = [32, 96, 160, 224, 128]
        let count = 121
        let codecs: [AVVideoCodecType] = [.hevc, .h264]
        for codec in codecs {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("lookahead-\(UUID()).mp4")
            addTeardownBlock { try? FileManager.default.removeItem(at: url) }
            let writer = try MapHomePlaybackVideoWriter(
                url: url, width: 108, height: 192, fps: Int(fps), codec: codec, bitRate: 3_000_000,
                fastAVC: codec == .h264, optimizeDayHEVC: codec == .hevc
            )
            var prepared: CVPixelBuffer?
            for index in 0..<count {
                let level: UInt8 = index == count - 1 ? 200 : levels[(index / 3) % levels.count]
                if index.isMultiple(of: 3) {
                    let buffer = try writer.makeBuffer()
                    try fillVideoFrame(buffer, gray: level)
                    prepared = try await writer.prepareFrame(buffer)
                }
                try await writer.append(try XCTUnwrap(prepared), frameIndex: index, allowLookahead: true)
            }
            try await writer.finish()
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let duration = try await asset.load(.duration).seconds
            XCTAssertEqual(duration, Double(count) / Double(fps), accuracy: 0.005)
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
            reader.add(output)
            XCTAssertTrue(reader.startReading())
            var index = 0
            while let sample = output.copyNextSampleBuffer() {
                XCTAssertEqual(CMSampleBufferGetPresentationTimeStamp(sample), CMTime(value: Int64(index), timescale: fps))
                let pixels = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
                let level = index == count - 1 ? 200 : Int(levels[(index / 3) % levels.count])
                XCTAssertLessThanOrEqual(abs(try centerGray(pixels) - level), 16, "\(codec.rawValue) frame \(index)")
                index += 1
            }
            XCTAssertEqual(index, count)
            XCTAssertEqual(reader.status, .completed)
        }
    }

    func testPlaybackWriterQueueCancelAndPostFinishErrorPropagation() async throws {
        let cancelURL = FileManager.default.temporaryDirectory.appendingPathComponent("cancel-queue-\(UUID().uuidString).mp4")
        addTeardownBlock { try? FileManager.default.removeItem(at: cancelURL) }
        let writer = try MapHomePlaybackVideoWriter(
            url: cancelURL, width: 108, height: 192, fps: 60, codec: .hevc, bitRate: 1_500_000, optimizeDayHEVC: true
        )
        for index in 0..<12 {
            let buffer = try writer.makeBuffer()
            try fillVideoFrame(buffer, gray: UInt8((index * 17) % 256))
            try await writer.append(buffer, frameIndex: index, allowLookahead: true)
        }
        await writer.cancel()
        do {
            try await writer.append(try writer.makeBuffer(), frameIndex: 12, allowLookahead: true)
            XCTFail("취소 뒤 프레임 추가가 성공하면 안 된다")
        } catch is CancellationError {}
        do {
            try await writer.finish()
            XCTFail("취소 뒤 완료가 성공하면 안 된다")
        } catch is CancellationError {}

        let finishURL = FileManager.default.temporaryDirectory.appendingPathComponent("finish-queue-\(UUID().uuidString).mp4")
        addTeardownBlock { try? FileManager.default.removeItem(at: finishURL) }
        let finishedWriter = try MapHomePlaybackVideoWriter(
            url: finishURL, width: 108, height: 192, fps: 60, codec: .h264, bitRate: 1_500_000, fastAVC: true
        )
        let buffer = try finishedWriter.makeBuffer()
        try fillVideoFrame(buffer, gray: 180)
        try await finishedWriter.append(buffer, frameIndex: 0, allowLookahead: true)
        try await finishedWriter.finish()
        do {
            try await finishedWriter.append(buffer, frameIndex: 1, allowLookahead: true)
            XCTFail("완료 뒤 프레임 추가가 성공하면 안 된다")
        } catch {}
    }

    private func fillVideoFrame(_ pixels: CVPixelBuffer, gray: UInt8) throws {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(pixels, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels))
        let color = 0xff000000 | UInt32(gray) * 0x010101
        let byteCount = CVPixelBufferGetBytesPerRow(pixels)
        for y in 0..<CVPixelBufferGetHeight(pixels) {
            let row = base.advanced(by: y * byteCount).assumingMemoryBound(to: UInt32.self)
            row.update(repeating: color, count: CVPixelBufferGetWidth(pixels))
        }
    }

    private func centerGray(_ pixels: CVPixelBuffer) throws -> Int {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(pixels, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels))
        let offset = (CVPixelBufferGetHeight(pixels) / 2) * CVPixelBufferGetBytesPerRow(pixels)
            + (CVPixelBufferGetWidth(pixels) / 2) * 4
        return Int(base.load(fromByteOffset: offset + 1, as: UInt8.self))
    }

    /// 바탕 지도가 실제로 그려진다: 육지(대구 둘레)와 바다(서해) 색이 다르고, 그 둘 모두 중간 톤이다.
    func testFrameDrawsLandAndSeaInDifferentColors() throws {
        let palette = palette()
        let renderer = TravelMapVideoRenderer(trip: trip(), language: .korean, palette: palette, scale: 1)
        // 처음 장면에는 서울 점과 정보 칸만 있어 두 점 모두 바탕 지도만 보인다.
        let image = renderer.image(atSecond: 0.5)
        let land = try pixel(image, at: renderer.scene.viewport.point(CLLocationCoordinate2D(latitude: 36.3, longitude: 128.2)))
        let sea = try pixel(image, at: renderer.scene.viewport.point(CLLocationCoordinate2D(latitude: 35.6, longitude: 125.2)))
        assertClose(land, try rgb(palette.land), "land pixel")
        assertClose(sea, try rgb(palette.water), "sea pixel")
        try saveSnapshots(renderer)
    }

    /// TVS1112A01: 온라인이면 항상 오픈맵, 오프라인이고 타일 캐시가 없거나 지도 로드가 실패하면 경계 그림 폴백을 쓴다.
    func testOfflineBoundaryFallbackPolicy() {
        var connection = TravelMapConnectivity(online: true)
        var reads = 0
        func cached() -> Bool { reads += 1; return true }
        func boundary() -> Bool {
            TravelStreetMap.shouldUseBoundaryFallback(isOnline: connection.online, hasCachedTileJSON: cached(),
                                                      didFailLoadingMap: connection.loadFailed)
        }
        XCTAssertFalse(boundary())
        XCTAssertEqual(reads, 0)
        connection.update(online: false)
        XCTAssertFalse(boundary())
        XCTAssertEqual(reads, 1)
        connection.update(online: false, failure: true)
        connection.update(online: false)
        XCTAssertTrue(boundary())
        XCTAssertEqual(reads, 1)
        connection.update(online: true)
        connection.update(online: true, failure: true)
        XCTAssertFalse(boundary())
        XCTAssertFalse(connection.loadFailed)
        XCTAssertEqual(reads, 1)
        connection.update(online: false)
        XCTAssertFalse(boundary())
        XCTAssertEqual(reads, 2)
        XCTAssertFalse(TravelStreetMap.shouldUseBoundaryFallback(isOnline: true, hasCachedTileJSON: false, didFailLoadingMap: true))
        XCTAssertTrue(TravelStreetMap.shouldUseBoundaryFallback(isOnline: false, hasCachedTileJSON: false, didFailLoadingMap: false))
        XCTAssertTrue(TravelStreetMap.shouldUseBoundaryFallback(isOnline: false, hasCachedTileJSON: true, didFailLoadingMap: true))
        XCTAssertFalse(TravelStreetMap.shouldUseBoundaryFallback(isOnline: false, hasCachedTileJSON: true, didFailLoadingMap: false))
    }

    /// TSV1204A01: 사진 쇼츠 슬라이드에 도착 도장(`showsStamp`)을 켜면 오른쪽 위에 인주색 여권 도장이 실제로 그려진다.
    @MainActor
    func testShortsPhotoExportSwitchAndCancellation() async throws {
        var loads: [String] = []
        let renderer = TravelShortsVideoRenderer(slides: [
            .init(id: "a", caption: "시작", dateText: "1"),
            .init(id: "b", caption: "도착", dateText: "2", showsStamp: true)
        ]) { id in
            loads.append(id)
            let size = CGSize(width: 90, height: 160)
            return UIGraphicsImageRenderer(size: size).image { context in
                (id == "a" ? UIColor.black : UIColor.white).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
        }
        renderer.fps = 4
        renderer.codec = .h264
        let job = Task {
            try await renderer.render { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        do {
            _ = try await job.value
            XCTFail("취소한 쇼츠가 완료됨")
        } catch is CancellationError {
            XCTAssertEqual(loads, ["a"])
        }
        loads.removeAll()
        var progress = 0.0
        let url = try await renderer.render { value in
            MainActor.preconditionIsolated()
            XCTAssertGreaterThan(value, progress)
            progress = value
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(loads, ["a", "b"])
        XCTAssertEqual(progress, 1)
        try assertMP4(url)
        try await assertVertical916Video(url, width: 1080, height: 1920)
        let reader = ShortClipReader()
        let first = try await reader.image(id: "out", second: 0) { _ in AVURLAsset(url: url) }
        let last = try await reader.image(id: "out", second: renderer.seconds * 0.8) { _ in AVURLAsset(url: url) }
        let center = CGPoint(x: 540, y: 760)
        XCTAssertGreaterThan(try pixel(last, at: center)[0] - pixel(first, at: center)[0], 150)
    }

    func testShortsVideoChangesFramesWithoutLoadingStillThumbnail() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        addTeardownBlock { try? FileManager.default.removeItem(at: input) }
        let writer = try MapHomePlaybackVideoWriter(url: input, width: 108, height: 192, fps: 10,
                                                     codec: .h264, bitRate: 300_000)
        for i in 0..<10 {
            let buffer = try writer.makeBuffer()
            CVPixelBufferLockBaseAddress(buffer, [])
            let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
            memset(bytes, i < 5 ? 30 : 220, CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            try await writer.append(buffer, frameIndex: i)
        }
        try await writer.finish()
        let renderer = TravelShortsVideoRenderer(slides: [.init(id: "clip", caption: "", dateText: "", isVideo: true)]) { _ in
            XCTFail("동영상에 정지 썸네일을 쓰지 않는다")
            return nil
        }
        renderer.fps = 5
        renderer.codec = .h264
        var opened = 0
        renderer.videoSource = { _ in
            opened += 1
            return AVURLAsset(url: input)
        }
        let output = try await renderer.render { _ in }
        addTeardownBlock { try? FileManager.default.removeItem(at: output) }
        XCTAssertEqual(opened, 1)
        let reader = ShortClipReader()
        var levels: [Int] = []
        for second in [0.2, 0.8, 2.0] {
            let frame = try await reader.image(id: "result", second: second) { _ in AVURLAsset(url: output) }
            levels.append(try pixel(frame, at: CGPoint(x: 90, y: 90))[0])
            if second == 0.2 {
                let sameSourceFrame = try await reader.image(id: "result", second: 0.25) { _ in AVURLAsset(url: output) }
                XCTAssertEqual(try pixel(sameSourceFrame, at: CGPoint(x: 90, y: 90))[0], levels[0], accuracy: 10)
            }
        }
        XCTAssertGreaterThanOrEqual(reader.reusedFrames, 1)
        XCTAssertEqual(reader.decodedFrames, 3)
        XCTAssertGreaterThan(levels[1] - levels[0], 100)
        XCTAssertEqual(levels[2], levels[1], accuracy: 10)
    }

    func testThirtyFPSClipReusesFramesAtSixtyFPSWithoutFreezingVideo() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let writer = try MapHomePlaybackVideoWriter(url: url, width: 90, height: 160, fps: 30,
                                                     codec: .h264, bitRate: 300_000)
        for index in 0..<30 {
            let buffer = try writer.makeBuffer()
            CVPixelBufferLockBaseAddress(buffer, [])
            let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
            memset(bytes, Int32(index * 7), CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            try await writer.append(buffer, frameIndex: index)
        }
        try await writer.finish()

        let reader = ShortClipReader()
        var first = 0, last = 0
        for index in 0..<60 {
            let frame = try await reader.image(id: "clip", second: Double(index) / 60) { _ in AVURLAsset(url: url) }
            let level = try pixel(frame, at: CGPoint(x: 45, y: 80))[0]
            if index == 0 { first = level }
            if index == 59 { last = level }
        }
        XCTAssertGreaterThan(last - first, 100)
        XCTAssertGreaterThanOrEqual(reader.reusedFrames, 20)
        XCTAssertLessThanOrEqual(reader.decodedFrames, 40)
        print("CLIP_REUSE decoded=\(reader.decodedFrames) reused=\(reader.reusedFrames)")
        let decodedBeforeSwitch = reader.decodedFrames
        _ = try await reader.image(id: "next-clip", second: 0.01) { _ in AVURLAsset(url: url) }
        XCTAssertEqual(reader.decodedFrames, decodedBeforeSwitch + 1)
    }

    func testShortsRendererDrawsArrivalStampInTopRight() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let darkPhoto = UIGraphicsImageRenderer(size: CGSize(width: 180, height: 320), format: format).image { ctx in
            UIColor(white: 0.12, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 180, height: 320))
        }
        let plain = TravelShortsVideoRenderer(
            slides: [.init(id: "p1", caption: "가짜 공항", dateText: "2026.12.16", showsStamp: false)],
            loadImage: { _ in darkPhoto }
        )
        let stamped = TravelShortsVideoRenderer(
            slides: [.init(id: "p1", caption: "가짜 공항", dateText: "2026.12.16", showsStamp: true)],
            loadImage: { _ in darkPhoto }
        )
        let plainImage = plain.image(index: 0, progress: 0.35, preloaded: [0: darkPhoto])
        let stampedImage = stamped.image(index: 0, progress: 0.35, preloaded: [0: darkPhoto])

        // 도장 중심(x: 360 - 78 = 282, y: 92) 근처 원 바탕이 어두운 사진보다 훨씬 밝게 찍혀야 한다.
        let before = try pixel(plainImage, at: CGPoint(x: 282, y: 74))
        let after = try pixel(stampedImage, at: CGPoint(x: 282, y: 74))
        XCTAssertGreaterThan(after[0] - before[0], 80, "arrival stamp should brighten/tint top-right stamp area")
    }

    private func assertClose(_ actual: [Int], _ expected: [Int], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(zip(actual, expected).allSatisfy { abs($0 - $1) <= 3 }, "\(message) \(actual) vs \(expected)", file: file, line: line)
    }

    private func rgb(_ color: UIColor) throws -> [Int] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a))
        return [r, g, b].map { Int(($0 * 255).rounded()) }
    }

    /// 한 점의 sRGB 값.
    private func pixel(_ image: UIImage, at point: CGPoint) throws -> [Int] {
        let cgImage = try XCTUnwrap(image.cgImage)
        let scale = image.scale
        var data = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(
            x: -point.x * scale, y: -(CGFloat(cgImage.height) - point.y * scale),
            width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)
        ))
        return [Int(data[0]), Int(data[1]), Int(data[2])]
    }

    /// `TEST_RUNNER_TRAVEL_MAP_SNAPSHOT_DIR`를 주면 장면 몇 장을 PNG로 남긴다(시뮬레이터 확인용).
    private func saveSnapshots(_ renderer: TravelMapVideoRenderer) throws {
        for (index, second) in [0.5, 3.0, 6.5, renderer.plan.totalSeconds - 0.5].enumerated() {
            let image = renderer.image(atSecond: second)
            let attachment = XCTAttachment(image: image)
            attachment.name = "travel-map-\(index)"
            attachment.lifetime = .keepAlways
            add(attachment)
            if let folder = ProcessInfo.processInfo.environment["TRAVEL_MAP_SNAPSHOT_DIR"], let png = image.pngData() {
                try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("travel-map-\(index).png"))
            }
        }
    }
}
