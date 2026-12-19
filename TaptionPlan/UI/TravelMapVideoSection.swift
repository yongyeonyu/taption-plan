import AVFoundation
import CoreVideo
import SwiftUI
import TaptionPlanStore
import UIKit

/// 재생 영상 시트의 「도시 여행 지도」 칸(TRV1108A01). 기록에서 들른 도시를 뽑거나 직접 넣은 여행으로
/// 세로 MP4를 만들어 사진 앱에 저장한다. 진행·취소·결과는 이 칸이 맡고, 시트에는 바쁜지만 알린다.
struct TravelMapVideoSection: View {
    let model: AppModel
    let language: MapHomeLanguage
    let span: TimeSpan
    @Binding var isBusy: Bool

    private enum Phase: Equatable {
        case idle, rendering, saving, saved
        case failed(String)
    }

    @AppStorage("travelMapVideoSource") private var sourceRaw = "records"
    @AppStorage(MapHomePlaybackMusicTrack.storageKey) private var musicRaw = MapHomePlaybackMusicTrack.defaultID
    @State private var recordTrip: TravelMapTrip?
    @State private var isLoading = false
    @State private var loadPercent = 0
    @State private var manualTrip = TravelMapTripDraftStore.load()
    @State private var isEditing = false
    @State private var phase = Phase.idle
    @State private var progress = 0.0
    @State private var task: Task<Void, Never>?

    private var isManual: Bool { sourceRaw == "manual" }
    private var trip: TravelMapTrip? { isManual ? manualTrip : recordTrip }
    private var loadKey: String {
        "\(sourceRaw)|\(Int(span.start.timeIntervalSinceReferenceDate))|\(Int(span.end.timeIntervalSinceReferenceDate))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isBusy {
                Picker(language.text("자료", "Source"), selection: $sourceRaw) {
                    Text(language.text("내 기록", "My records")).tag("records")
                    Text(language.text("직접 입력", "Enter manually")).tag("manual")
                }
                .pickerStyle(.segmented)
            }
            statusCard
            buttons
        }
        .task(id: loadKey) { await loadRecords() }
        .onChange(of: manualTrip) { _, value in TravelMapTripDraftStore.save(value) }
        .onChange(of: phase) { _, value in
            let busy = value == .rendering || value == .saving
            if busy != isBusy { isBusy = busy }
        }
        .onChange(of: model.isAppLocked) { _, locked in
            if locked { task?.cancel() }
        }
        .onDisappear {
            task?.cancel()
            isBusy = false
        }
        .sheet(isPresented: $isEditing) {
            TravelMapTripEditorSheet(language: language, trip: $manualTrip)
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let trip, trip.isRenderable {
                routeText(trip)
                    .font(.tp(14, TaptionWeight.heading))
                    .foregroundStyle(Color.tpInk)
                Text(summary(trip))
                    .font(.tp(12, .medium).monospacedDigit())
                    .foregroundStyle(Color.tpSecondary)
            }
            Text(message)
                .font(.tp(13, .medium))
                .foregroundStyle(Color.tpSecondary)
            if phase == .rendering || phase == .saving {
                progressRow(progress)
            } else if isLoading && !isManual {
                progressRow(Double(loadPercent) / 100)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                .stroke(Color.tpLine, lineWidth: TaptionBorder.width)
        }
    }

    /// 「서울 🚄 부산 ✈︎ 제주」처럼 도시 사이에 수단 아이콘을 끼운다. 길면 옆으로 민다.
    private func routeText(_ trip: TravelMapTrip) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(trip.stops.enumerated()), id: \.element.id) { index, stop in
                    if index > 0 {
                        Image(systemName: stop.arrivalMode.symbolName)
                            .foregroundStyle(Color.tpAccent)
                            .accessibilityLabel(stop.arrivalMode.title(language))
                    }
                    Text(stop.name)
                }
            }
        }
    }

    private func summary(_ trip: TravelMapTrip) -> String {
        let cities = Set(trip.stops.map(\.name)).count
        return language.text("도시 \(cities)곳", "\(cities) cities") + " · " + AppRegion.current.longDistanceText(meters: trip.totalMeters)
    }

    @ViewBuilder
    private func progressRow(_ value: Double) -> some View {
        ProgressView(value: value)
            .tint(Color.tpAccent)
        Text("\(Int((value * 100).rounded(.down)))%")
            .font(.tp(12, .medium).monospacedDigit())
            .foregroundStyle(Color.tpSecondary)
    }

    private var message: String {
        switch phase {
        case .rendering:
            return language.text("영상을 그리는 중입니다. 앱을 켜 둔 채 기다려 주세요.", "Rendering. Keep the app open.")
        case .saving:
            return language.text("사진 앱에 저장하는 중입니다.", "Saving to Photos.")
        case .saved:
            return language.text("사진에 저장됨", "Saved to Photos")
        case .failed(let reason):
            return reason
        case .idle:
            break
        }
        if !isManual && isLoading {
            return language.text("기록에서 도시를 찾는 중입니다.", "Finding cities in your records.")
        }
        guard let trip, trip.isRenderable else {
            return isManual
                ? language.text("도시를 두 곳 이상 넣어 주세요.", "Add at least two cities.")
                : language.text(
                    "이 기간에는 두 도시 이상 다닌 기록이 없습니다. 직접 입력으로 만들 수 있습니다.",
                    "No trip between two or more cities in this period. You can enter one manually."
                )
        }
        return language.text(
            "도시를 이어 그린 세로 영상을 만듭니다. 지도는 앱에 든 Natural Earth 자료로 그립니다.",
            "Makes a vertical video connecting your cities, drawn from Natural Earth map data in the app."
        )
    }

    @ViewBuilder
    private var buttons: some View {
        switch phase {
        case .rendering, .saving:
            EmptyView()
        case .saved:
            Label(language.text("사진에 저장됨", "Saved to Photos"), systemImage: "checkmark.circle.fill")
                .font(.tp(15, TaptionWeight.heading))
                .foregroundStyle(Color.tpAccent)
        case .idle, .failed:
            Button(action: openEditor) {
                Label(
                    isManual ? language.text("경로 편집", "Edit route") : language.text("직접 고치기", "Edit as manual trip"),
                    systemImage: "list.bullet"
                )
                .font(.tp(15, .medium))
                .frame(maxWidth: .infinity, minHeight: TaptionControl.primary)
                .foregroundStyle(Color.tpInk)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            Button(action: start) {
                Label(language.text("영상 만들기", "Make video"), systemImage: "film")
                    .font(.tp(16, TaptionWeight.heading))
                    .frame(maxWidth: .infinity, minHeight: TaptionControl.primary)
                    .foregroundStyle(.white)
                    .background(Color.tpPrimaryFill, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!(trip?.isRenderable ?? false))
            .opacity(trip?.isRenderable ?? false ? 1 : 0.5)
        }
    }

    /// 기록에서 뽑은 여행을 고치려면 직접 입력 초안으로 옮겨 편집한다. 원본 기록은 그대로다.
    private func openEditor() {
        if !isManual, let recordTrip, recordTrip.isRenderable {
            manualTrip = recordTrip
            sourceRaw = "manual"
        }
        isEditing = true
    }

    // MARK: - 기록 읽기

    private func loadRecords() async {
        if case .failed = phase { phase = .idle }
        guard !isManual else { return }
        recordTrip = nil
        isLoading = true
        loadPercent = 0
        defer { isLoading = false }
        let span = span
        guard let loaded = await MapHomeRangeSampleLoader.read(model: model, span: span, progress: { loadPercent = $0 }) else { return }
        let stays: [TravelMapTripExtractor.Stay] = model.snapshot.places.compactMap { stay in
            guard let point = stay.point, stay.span.end > span.start, stay.span.start < span.end else { return nil }
            return TravelMapTripExtractor.Stay(span: stay.span, latitude: point.latitude, longitude: point.longitude, name: stay.displayName)
        }
        let moves: [TravelMapTripExtractor.Move] = model.snapshot.travel.compactMap { move in
            guard move.span.end > span.start, move.span.start < span.end else { return nil }
            return TravelMapTripExtractor.Move(span: move.span, mode: move.mode, meters: move.distanceMeters)
        }
        let trip = await Self.extract(samples: loaded.samples, stays: stays, moves: moves, language: language)
        guard !Task.isCancelled else { return }
        recordTrip = trip
    }

    /// 주 스레드 밖에서 도시를 뽑는다.
    private nonisolated static func extract(
        samples: [MapHomeRangeTripPlan.Sample],
        stays: [TravelMapTripExtractor.Stay],
        moves: [TravelMapTripExtractor.Move],
        language: MapHomeLanguage
    ) async -> TravelMapTrip {
        TravelMapTripExtractor.extract(samples: samples, stays: stays, moves: moves, catalog: .bundled, language: language)
    }

    // MARK: - 렌더

    private func start() {
        guard let trip, trip.isRenderable else { return }
        let renderer = TravelMapVideoRenderer(trip: trip, language: language, palette: .current)
        renderer.music = MapHomePlaybackMusicTrack.stored(musicRaw)?.url
        progress = 0
        phase = .rendering
        task = Task { await run(renderer) }
    }

    private func run(_ renderer: TravelMapVideoRenderer) async {
        do {
            let url = try await renderer.render { value in
                if value != progress { progress = value }
            }
            defer { try? FileManager.default.removeItem(at: url) }
            try Task.checkCancellation()
            phase = .saving
            try await MapHomePlaybackVideoRenderer.saveToPhotos(url, isLocked: { model.isAppLocked })
            phase = .saved
        } catch MapHomePlaybackVideoRenderer.SaveError.denied {
            phase = .failed(language.text("사진 저장 권한이 필요합니다.", "Photo saving permission is needed."))
        } catch MapHomePlaybackVideoRenderer.SaveError.writeFailed {
            phase = .failed(language.text("사진 앱에 저장하지 못했습니다.", "Could not save to Photos."))
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(language.text("영상을 만들지 못했습니다.", "Could not make the video."))
        }
        task = nil
    }
}

// MARK: - 사진 쇼츠(TSV1204A01)

/// 여행 사진 쇼츠. 고른 사진을 찍은 순서대로 세로(9:16) MP4로 잇는다. 사진마다 머문 곳 이름과 날짜를 적는다.
/// 지도·서버를 쓰지 않고 기기의 사진만 읽는다.
@MainActor
final class TravelShortsVideoRenderer {
    struct Slide: Equatable, Sendable {
        var id: String
        var caption: String
        var dateText: String
        var showsStamp = false
        var isVideo = false
    }

    nonisolated static let size = CGSize(width: 360, height: 640)
    /// 사진 한 장이 앞 사진 위로 나타나는 구간(그 사진 시간의 몫).
    nonisolated static let fadeShare = 0.18
    /// 글자 윗줄이 화면 아래에서 떨어진 거리. 쇼츠·릴스 앱의 아래쪽 단추·설명에 가리지 않게 아래 4분의 1은 비운다.
    nonisolated static let captionBottom: CGFloat = 196
    /// 가로 사진을 잘리지 않는 크기보다 이만큼까지 키운다(양옆이 조금 잘린다). 너무 작게 보이지 않게 한다.
    nonisolated static let landscapeBoost: CGFloat = 1.2

    let slides: [Slide]
    let scale: CGFloat = 3
    var fps = 30
    var codec: AVVideoCodecType = .hevc
    var bitRate = 10_000_000
    var music: URL?

    private let loadImage: @MainActor (String) async -> UIImage?
    var videoSource: ShortClipReader.Source = { try await ShortClipReader.libraryAsset($0) }

    init(slides: [Slide], loadImage: @escaping @MainActor (String) async -> UIImage?) {
        self.slides = slides
        self.loadImage = loadImage
    }

    var seconds: Double { TravelShorts.secondsPerPhoto(count: slides.count) * Double(slides.count) }
    var pixelWidth: Int { Int((Self.size.width * scale).rounded()) }
    var pixelHeight: Int { Int((Self.size.height * scale).rounded()) }

    /// 영상을 만들어 임시 `.mp4` 위치를 돌려준다. 취소하면 `CancellationError`.
    func render(progress: @escaping (Double) -> Void) async throws -> URL {
        guard !slides.isEmpty else { throw MapHomePlaybackVideoError.empty }
        try Task.checkCancellation()
        let worker = FrameWorker()
        let fps = self.fps
        var images: [Int: UIImage] = [:]
        let clipReader = ShortClipReader()
        defer { clipReader.reset() }
        let frames = max(1, Int((seconds * Double(fps)).rounded()))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BOKKI-Plan-shorts-\(UUID().uuidString).mp4")
        let writer = try MapHomePlaybackVideoWriter(
            url: url, width: pixelWidth, height: pixelHeight, fps: fps, codec: codec, bitRate: bitRate,
            music: music, durationSeconds: Double(frames) / Double(fps), fileType: .mp4
        )
        var reported = -1.0
        do {
            for index in 0..<frames {
                try Task.checkCancellation()
                let second = Double(index) / Double(fps)
                let frame = TravelShorts.frame(atSecond: second, count: slides.count) ?? (0, 0)
                try await prepare(frame.index, progress: frame.progress, images: &images, clipReader: clipReader)
                try Task.checkCancellation()
                let input = TravelVideoFrame(buffer: try writer.makeBuffer())
                let output = try await worker.paint(input, canvas: canvas(index: frame.index, progress: frame.progress, images: images))
                try await writer.append(output.buffer, frameIndex: index)
                let value = Double(index + 1) / Double(frames)
                if value - reported >= 0.01 || index == frames - 1 {
                    reported = value
                    progress(value)
                }
                try Task.checkCancellation()
            }
            try await writer.finish()
        } catch {
            await writer.cancel()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return url
    }

    /// 현재 사진과 전환에 필요한 직전 사진만 보관한다.
    private func prepare(_ index: Int, progress: Double, images: inout [Int: UIImage], clipReader: ShortClipReader) async throws {
        if images[index] == nil {
            images = images.filter { $0.key == index - 1 && progress < Self.fadeShare }
        } else if progress >= Self.fadeShare {
            images.removeValue(forKey: index - 1)
        }
        let slide = slides[index]
        if slide.isVideo {
            let second = progress * TravelShorts.secondsPerPhoto(count: slides.count)
            images[index] = try await clipReader.image(id: slide.id, second: second, source: videoSource)
        } else if images[index] == nil {
            clipReader.reset()
            guard let image = await loadImage(slide.id) else { throw PhotoServiceError.imageUnavailable }
            images[index] = image
        }
    }

    /// 한 프레임 그림. 미리보기와 시험이 쓴다(사진은 미리 넣어 둔 것만 그린다).
    func image(index: Int, progress: Double, preloaded: [Int: UIImage]) -> UIImage {
        let snapshot = canvas(index: index, progress: progress, images: preloaded)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: Self.size, format: format).image { _ in
            snapshot.drawFrame()
        }
    }

    private func canvas(index: Int, progress: Double, images: [Int: UIImage]) -> Canvas {
        Canvas(slide: slides.indices.contains(index) ? slides[index] : nil, first: index == 0,
               current: images[index], previous: images[index - 1], progress: progress, scale: scale)
    }

    private actor FrameWorker {
        func paint(_ frame: consuming TravelVideoFrame, canvas: Canvas) throws -> TravelVideoFrame {
            try Task.checkCancellation()
            try canvas.draw(into: frame.buffer)
            try Task.checkCancellation()
            return frame
        }
    }

    private struct Canvas: Sendable {
        let slide: Slide?
        let first: Bool
        let current: UIImage?
        let previous: UIImage?
        let progress: Double
        let scale: CGFloat

        func draw(into buffer: CVPixelBuffer) throws {
            guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw MapHomePlaybackVideoError.noScene }
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            guard let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer),
                width: CVPixelBufferGetWidth(buffer),
                height: CVPixelBufferGetHeight(buffer),
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { throw MapHomePlaybackVideoError.noScene }
            // UIKit 좌표(왼쪽 위 원점)로 뒤집는다.
            context.translateBy(x: 0, y: CGFloat(CVPixelBufferGetHeight(buffer)))
            context.scaleBy(x: scale, y: -scale)
            UIGraphicsPushContext(context)
            defer { UIGraphicsPopContext() }
            autoreleasepool { drawFrame() }
        }

        func drawFrame() {
            let bounds = CGRect(origin: .zero, size: TravelShortsVideoRenderer.size)
            UIColor.black.setFill()
            UIRectFill(bounds)
            let appear = first ? 1 : min(1, progress / TravelShortsVideoRenderer.fadeShare)
            if appear < 1, let previous { drawPhoto(previous, zoom: 1.06, alpha: 1) }
            if let current { drawPhoto(current, zoom: 1 + 0.06 * progress, alpha: appear) }
            guard let slide else { return }
            // 아래 글자가 읽히게 어둡게 깐다.
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.62).cgColor] as CFArray,
                locations: [0, 1]
            ), let context = UIGraphicsGetCurrentContext() {
                context.saveGState()
                context.clip(to: CGRect(x: 0, y: bounds.height - 280, width: bounds.width, height: 280))
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bounds.height - 280), end: CGPoint(x: 0, y: bounds.height), options: [])
                context.restoreGState()
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            if !slide.caption.isEmpty {
                (slide.caption as NSString).draw(
                    in: CGRect(x: 20, y: bounds.height - TravelShortsVideoRenderer.captionBottom, width: bounds.width - 40, height: 30),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 22, weight: .bold), .foregroundColor: UIColor.white, .paragraphStyle: paragraph]
                )
            }
            (slide.dateText as NSString).draw(
                in: CGRect(x: 20, y: bounds.height - TravelShortsVideoRenderer.captionBottom + 32, width: bounds.width - 40, height: 20),
                withAttributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.86), .paragraphStyle: paragraph,
                ]
            )
            if slide.showsStamp, !slide.caption.isEmpty {
                TravelArrivalStampDrawing.draw(
                    title: slide.caption,
                    dateText: slide.dateText,
                    progress: progress,
                    center: CGPoint(x: bounds.width - 78, y: 92)
                )
            }
        }

        /// 세로 사진은 화면을 채우고, 가로 사진은 흐리게 채운 위에 조금 키워 한 번 더 그린다.
        private func drawPhoto(_ image: UIImage, zoom: CGFloat, alpha: CGFloat) {
            let size = TravelShortsVideoRenderer.size
            guard image.size.width > 0, image.size.height > 0 else { return }
            func rect(_ ratio: CGFloat) -> CGRect {
                let width = image.size.width * ratio
                let height = image.size.height * ratio
                return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
            }
            let fill = max(size.width / image.size.width, size.height / image.size.height)
            let fit = min(size.width / image.size.width, size.height / image.size.height)
            if image.size.width / image.size.height > 0.8 {
                image.draw(in: rect(fill * zoom), blendMode: .normal, alpha: alpha * 0.32)
                image.draw(in: rect(min(fill, fit * TravelShortsVideoRenderer.landscapeBoost) * zoom), blendMode: .normal, alpha: alpha)
            } else {
                image.draw(in: rect(fill * zoom), blendMode: .normal, alpha: alpha)
            }
        }
    }
}

/// 재생 영상 시트의 「사진 쇼츠」 칸. 기간 안 사진에서 추천을 골라 두고, 눌러서 넣고 뺀 뒤 세로 영상으로 만들어 사진 앱에 저장한다.
/// 쇼츠 바탕이 되는 지도 영상(TSV1204A02). 시트가 기간에 맞는 렌더러와 프레임 시각을 넘긴다.
struct TravelShortsMapBase {
    let renderer: MapHomePlaybackVideoRenderer
    /// 프레임 번호·프레임·fps → 그 프레임이 보여 주는 시각.
    let dateOfFrame: (Int, MapHomePlaybackTimeline.Frame, Int) -> Date?
}

struct ShortsPeriod: Equatable {
    let start: Date
    let lastDay: Date

    init(_ span: TimeSpan, calendar: Calendar = .autoupdatingCurrent) {
        start = span.start
        lastDay = calendar.startOfDay(for: max(start, Date(timeIntervalSinceReferenceDate: span.end.timeIntervalSinceReferenceDate.nextDown)))
    }

    func selection(previous: ShortsPeriod?, selected: Set<String>, visible: Set<String>, recommended: [String]) -> Set<String> {
        (previous == self ? selected : Set(recommended)).intersection(visible)
    }
}

struct TravelShortsVideoSection: View {
    let model: AppModel
    let language: MapHomeLanguage
    let span: TimeSpan
    @Binding var isBusy: Bool
    /// 이동 기록을 읽는 중이면 true. 다 읽을 때까지 만들기 단추를 막는다.
    var isMapLoading = false
    /// 지도 이동 영상. 이동 기록이 없으면 nil을 돌려주고, 그때는 사진만으로 만든다.
    var makeBase: (@MainActor () -> TravelShortsMapBase?)?

    private enum Phase: Equatable {
        case idle, rendering, saving, saved
        case failed(String)
    }

    private struct Candidate: Identifiable, Equatable {
        let id: String
        let takenAt: Date
        let caption: String
        let isVideo: Bool
    }

    /// 고르는 화면에 올리는 사진 수와 영상에 넣을 수 있는 사진 수.
    private static let candidateLimit = 120
    private static let selectionLimit = 40

    @AppStorage(MapHomePlaybackMusicTrack.storageKey) private var musicRaw = MapHomePlaybackMusicTrack.defaultID
    @State private var candidates: [Candidate] = []
    @State private var recommended: [String] = []
    @State private var selected: Set<String> = []
    @State private var isLoading = false
    @State private var phase = Phase.idle
    @State private var progress = 0.0
    @State private var task: Task<Void, Never>?

    @Environment(\.scenePhase) private var scenePhase
    @State private var loadedPeriod: ShortsPeriod?
    @State private var access: PermissionState?
    @State private var refresh = 0
    private struct LoadKey: Equatable { let period: ShortsPeriod; let refresh: Int }
    private var period: ShortsPeriod { ShortsPeriod(span) }
    private var ready: Bool { !isLoading && loadedPeriod == period && access?.isGranted == true }

    private var isWorking: Bool { phase == .rendering || phase == .saving }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard
            if ready, !isWorking, phase != .saved, !candidates.isEmpty { grid }
            buttons
        }
        .task(id: LoadKey(period: period, refresh: refresh)) { await load() }
        .onChange(of: scenePhase) { _, value in
            if value == .active && !isWorking { refresh += 1 }
        }
        .onChange(of: phase) { _, value in
            let busy = value == .rendering || value == .saving
            if busy != isBusy { isBusy = busy }
        }
        .onChange(of: model.isAppLocked) { _, locked in
            if locked { task?.cancel() }
        }
        .onDisappear {
            task?.cancel()
            isBusy = false
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if ready, !candidates.isEmpty {
                Text(summary)
                    .font(.tp(14, TaptionWeight.heading).monospacedDigit())
                    .foregroundStyle(Color.tpInk)
            }
            Text(message)
                .font(.tp(13, .medium))
                .foregroundStyle(Color.tpSecondary)
            if isWorking {
                ProgressView(value: progress).tint(Color.tpAccent)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                .stroke(Color.tpLine, lineWidth: TaptionBorder.width)
        }
    }

    private var summary: String {
        let count = selected.count
        // 이동 기록이 있는지는 만들 때 알 수 있어 길이를 미리 적지 않는다.
        if makeBase != nil { return language.text("선택 \(count)개", "\(count) selected") }
        let seconds = Int((TravelShorts.secondsPerPhoto(count: count) * Double(count)).rounded())
        return language.text("선택 \(count)개 · 약 \(seconds)초", "\(count) selected · about \(seconds)s")
    }

    private var message: String {
        switch phase {
        case .rendering:
            return language.text("영상을 만드는 중입니다. 앱을 켜 둔 채 기다려 주세요.", "Making the video. Keep the app open.")
        case .saving:
            return language.text("사진 앱에 저장하는 중입니다.", "Saving to Photos.")
        case .saved:
            return language.text("사진에 저장됨", "Saved to Photos")
        case .failed(let reason):
            return reason
        case .idle:
            break
        }
        if isLoading || access == nil { return language.text("사진과 동영상을 찾는 중입니다.", "Finding photos and videos.") }
        if access?.isGranted != true { return language.text("쇼츠에 넣을 사진과 동영상에 접근할 수 있도록 허용해 주세요.", "Allow access to photos and videos for your short.") }
        if access == .limited && candidates.isEmpty { return language.text("허용한 항목 중 이 기간에 찍은 사진이나 동영상이 없습니다.", "No accessible photos or videos in this period.") }
        if isMapLoading { return language.text("이 기간의 이동 기록을 읽는 중입니다.", "Reading the route for this period.") }
        if candidates.isEmpty { return language.text("이 기간에 찍은 사진이나 동영상이 없습니다.", "No photos or videos in this period.") }
        return language.text(
            "사진과 동영상을 눌러 선택하세요. 동영상은 앞부분을 소리 없이 넣습니다. 이동 기록이 있으면 지도 위에 표시합니다.",
            "Tap photos and videos to select them. Videos use a muted opening clip. A recorded route adds a map."
        )
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(candidates) { candidate in
                let isOn = selected.contains(candidate.id)
                Button { toggle(candidate.id) } label: {
                    MapHomePhotoThumbnail(localIdentifier: candidate.id, side: 78)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .opacity(isOn ? 1 : 0.38)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isOn ? Color.tpAccent : Color.white)
                                .padding(4)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(candidate.isVideo ? language.text("동영상", "Video") : (candidate.caption.isEmpty ? language.text("사진", "Photo") : candidate.caption))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .accessibilityIdentifier("travelShortsGrid")
    }

    @ViewBuilder
    private var buttons: some View {
        switch phase {
        case .rendering, .saving:
            EmptyView()
        case .saved:
            Label(language.text("사진에 저장됨", "Saved to Photos"), systemImage: "checkmark.circle.fill")
                .font(.tp(15, TaptionWeight.heading))
                .foregroundStyle(Color.tpAccent)
        case .idle, .failed:
            if access == .notDetermined {
                Button(language.text("사진 접근 허용", "Allow Photos access")) {
                    Task { await model.requestPhotos(); refresh += 1 }
                }
            } else if access == .limited || access == .denied {
                Button(language.text("사진 접근 설정", "Photos access settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            if ready, !recommended.isEmpty {
                Button { selected = Set(recommended) } label: {
                    Label(language.text("추천대로 고르기", "Use recommended"), systemImage: "sparkles")
                        .font(.tp(15, .medium))
                        .frame(maxWidth: .infinity, minHeight: TaptionControl.primary)
                        .foregroundStyle(Color.tpInk)
                        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Button(action: start) {
                Label(language.text("쇼츠 만들기", "Make short"), systemImage: "film")
                    .font(.tp(16, TaptionWeight.heading))
                    .frame(maxWidth: .infinity, minHeight: TaptionControl.primary)
                    .foregroundStyle(.white)
                    .background(Color.tpPrimaryFill, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!ready || selected.isEmpty || isMapLoading)
            .opacity(!ready || selected.isEmpty || isMapLoading ? 0.5 : 1)
            .accessibilityIdentifier("travelShortsMake")
        }
    }

    private func toggle(_ id: String) {
        if selected.contains(id) {
            selected.remove(id)
        } else if selected.count < Self.selectionLimit {
            selected.insert(id)
        }
    }

    // MARK: 사진 읽기

    private func load() async {
        isLoading = true
        if period != loadedPeriod { phase = .idle }
        defer { if !Task.isCancelled { isLoading = false } }
        let span = span
        let (moments, videos) = await model.photoService.shortMedia(in: span)
        guard !Task.isCancelled else { return }
        access = model.photoService.permissionState()
        guard access?.isGranted == true else {
            candidates = []
            selected = []
            recommended = []
            loadedPeriod = nil
            return
        }
        var stays: [PlaceStay] = []
        for stay in model.snapshot.places where stay.span.end > span.start && stay.span.start < span.end { stays.append(stay) }
        var photos: [TravelShorts.Photo] = []
        var captions: [String: String] = [:]
        for moment in moments where moment.capturedAt >= span.start && moment.capturedAt < span.end && moment.isScreenshot != true && !moment.isHiddenFromTimeline {
            let stay = stays.first { $0.span.start <= moment.capturedAt && moment.capturedAt <= $0.span.end }
            photos.append(TravelShorts.Photo(id: moment.id, takenAt: moment.capturedAt, isFavorite: moment.isFavorite, placeKey: stay?.id.uuidString))
            captions[moment.id] = stay?.displayName ?? ""
        }
        let stills = photos.filter { !videos.contains($0.id) }
        let clips = photos.filter { videos.contains($0.id) }
        let clipLimit = max(Self.candidateLimit / 3, Self.candidateLimit - stills.count)
        let clipIDs = clips.count <= clipLimit ? clips.map(\.id) : TravelShorts.recommended(clips, limit: clipLimit)
        let shownIDs = Set(clipIDs + TravelShorts.recommended(stills, limit: Self.candidateLimit - clipIDs.count))
        var shownPhotos: [TravelShorts.Photo] = []
        for photo in photos where shownIDs.contains(photo.id) { shownPhotos.append(photo) }
        shownPhotos.sort { $0.takenAt < $1.takenAt }
        candidates = shownPhotos.map { Candidate(id: $0.id, takenAt: $0.takenAt, caption: captions[$0.id] ?? "", isVideo: videos.contains($0.id)) }
        recommended = TravelShorts.recommended(shownPhotos.filter { !videos.contains($0.id) })
        selected = period.selection(previous: loadedPeriod, selected: selected, visible: shownIDs, recommended: recommended)
        loadedPeriod = period
    }

    // MARK: 렌더

    private func start() {
        guard ready, !selected.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy.MM.dd"
        var slides: [TravelShortsVideoRenderer.Slide] = []
        var lastStampedPlace = ""
        for candidate in candidates where selected.contains(candidate.id) {
            let place = candidate.caption.trimmingCharacters(in: .whitespacesAndNewlines)
            let showsStamp = !place.isEmpty && place != lastStampedPlace
            if showsStamp { lastStampedPlace = place }
            slides.append(.init(
                id: candidate.id,
                caption: candidate.caption,
                dateText: formatter.string(from: candidate.takenAt),
                showsStamp: showsStamp, isVideo: candidate.isVideo
            ))
        }
        guard !slides.isEmpty else { return }
        let photosOnly = TravelShortsVideoRenderer(slides: slides) { id in
            await MapHomePhotoImageLoader.shared.image(localIdentifier: id, side: 360)
        }
        let music = MapHomePlaybackMusicTrack.stored(musicRaw)?.url
        photosOnly.music = music
        var mapRenderer: MapHomePlaybackVideoRenderer?
        if let base = makeBase?() {
            var photos: [MapHomeVideoPhotoInserts.Photo] = []
            var stampedOnMap = ""
            for candidate in candidates where selected.contains(candidate.id) {
                let place = candidate.caption.trimmingCharacters(in: .whitespacesAndNewlines)
                let showsStamp = !place.isEmpty && place != stampedOnMap
                if showsStamp { stampedOnMap = place }
                photos.append(.init(
                    id: candidate.id,
                    takenAt: candidate.takenAt,
                    caption: candidate.caption,
                    showsStamp: showsStamp,
                    dateText: formatter.string(from: candidate.takenAt), isVideo: candidate.isVideo
                ))
            }
            base.renderer.photoInserts = MapHomeVideoPhotoInserts(photos: photos, dateOfFrame: base.dateOfFrame, loadImage: { id in
                await MapHomePhotoImageLoader.shared.image(localIdentifier: id, side: 360)
            })
            let arrivals = TravelArrivalStamps.arrivals(items: model.settings.travelTripItems ?? [])
            if !arrivals.isEmpty {
                base.renderer.arrivalStamps = (arrivals, base.dateOfFrame)
            }
            base.renderer.music = music
            mapRenderer = base.renderer
        }
        progress = 0
        phase = .rendering
        task = Task { await run(map: mapRenderer, photosOnly: photosOnly, ids: selected) }
    }

    private func run(map: MapHomePlaybackVideoRenderer?, photosOnly: TravelShortsVideoRenderer, ids: Set<String>) async {
        do {
            guard await model.photoService.canUseShortMedia(ids, in: span) else {
                phase = .failed(language.text("사진 접근 권한과 선택한 항목을 다시 확인해 주세요.", "Check Photos access and your selection."))
                refresh += 1
                return
            }
            try Task.checkCancellation()
            let report = { (value: Double) in
                if value != progress { progress = value }
            }
            let url: URL
            if let map {
                do {
                    url = try await map.render(progress: report)
                } catch MapHomePlaybackVideoError.empty {
                    // 이동 기록이 없는 기간은 사진만으로 만든다.
                    url = try await photosOnly.render(progress: report)
                }
            } else {
                url = try await photosOnly.render(progress: report)
            }
            defer { try? FileManager.default.removeItem(at: url) }
            try Task.checkCancellation()
            phase = .saving
            try await MapHomePlaybackVideoRenderer.saveToPhotos(url, isLocked: { model.isAppLocked }, validate: {
                guard await model.photoService.canUseShortMedia(ids, in: span) else {
                    throw MapHomePlaybackVideoRenderer.SaveError.recordsChanged
                }
            })
            phase = .saved
        } catch MapHomePlaybackVideoRenderer.SaveError.recordsChanged {
            phase = .failed(language.text("사진 접근 권한과 선택한 항목을 다시 확인해 주세요.", "Check Photos access and your selection."))
            refresh += 1
        } catch PhotoServiceError.imageUnavailable {
            phase = .failed(language.text("선택한 항목을 읽을 수 없습니다. 사진 앱에서 기기에 내려받은 뒤 다시 시도하세요.",
                                          "Download the selected media to your device in Photos and try again."))
        } catch MapHomePlaybackVideoRenderer.SaveError.denied {
            phase = .failed(language.text("사진 저장 권한이 필요합니다.", "Photo saving permission is needed."))
        } catch MapHomePlaybackVideoRenderer.SaveError.writeFailed {
            phase = .failed(language.text("사진 앱에 저장하지 못했습니다.", "Could not save to Photos."))
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(language.text("영상을 만들지 못했습니다.", "Could not make the video."))
        }
        task = nil
    }
}
