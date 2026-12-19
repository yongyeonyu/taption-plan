import AVFoundation
import CoreLocation
import SwiftUI
import TaptionPlanStore

/// 하루 재생을 영상으로 만들어 사진 앱에 저장하는 시트(VID1029A01).
/// 입력은 부모가 `makeRenderer`로 넘긴다. 시트는 진행·취소·결과만 맡는다.
struct MapHomePlaybackVideoSheet: View {
    let model: AppModel
    let language: MapHomeLanguage
    let selectedDate: Date
    let accessoryID: String?
    let makeRenderer: @MainActor ([MapHomeRangeTripPlan.Point]) -> MapHomePlaybackVideoRenderer?

    var startsOnRecordDay = false
    @State private var recordPreset = MapHomeRangePreset.day.rawValue
    @State private var recordStyle = "route"
    @State private var choosingRecords = false
    @State private var pickingMedia = false
    @State private var selectedMedia: [MapHomeVideoPhotoInserts.Photo] = []
    @State private var includesDaySummary = false
    @State private var recordChoices: [DayVideoRecord] = []
    @State private var selectedRecords: Set<DayVideoRecord> = []
    @State private var recordLoadFailed = false
    private var presetRaw: String { startsOnRecordDay ? recordPreset : savedPreset }
    private var styleRaw: String { startsOnRecordDay ? recordStyle : savedStyle }

    private enum Phase: Equatable {
        case idle
        case rendering
        case saving
        case saved
        case failed(String)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.idle
    @State private var progress = 0.0
    @State private var task: Task<Void, Never>?
    @AppStorage("playbackVideoRangePreset") private var savedPreset = MapHomeRangePreset.day.rawValue
    @AppStorage("playbackVideoRangeSeconds") private var targetSeconds = 0
    @AppStorage("playbackVideoHidesPrivatePlaces") private var hidesPrivatePlaces = true
    @State private var isClosing = false
    @AppStorage(MapHomePlaybackMusicTrack.storageKey) private var musicRaw = MapHomePlaybackMusicTrack.defaultID
    @AppStorage(MapHomePlaybackRangePicker.customStartKey) private var customStartRaw = 0.0
    @AppStorage(MapHomePlaybackRangePicker.customEndKey) private var customEndRaw = 0.0
    @State private var rangePlan: MapHomeRangeTripPlan?
    @State private var isLoadingRange = false
    @State private var rangeLoadPercent = 0
    /// 구간 안에서 위치 기록을 읽지 못한 날 수. 없는 경로를 지어내지 않고 알려 준다.
    @State private var missingRangeDays = 0
    /// 영상 길이·가리기만 바꿀 때 1년치를 다시 읽지 않도록 줄인 표본을 시트가 열린 동안 둔다.
    @State private var loadedRange: (span: TimeSpan, samples: [MapHomeRangeTripPlan.Sample], missing: Int, travel: [MapHomeRangeTripPlan.ModeSpan])?
    /// 경로 재생(`route`) 또는 도시 여행 지도(`cities`, TRV1108A01).
    @AppStorage("playbackVideoStyle") private var savedStyle = "route"
    @State private var isTravelMapBusy = false

    private var isTravelMapStyle: Bool { styleRaw == "cities" }
    /// 사진 쇼츠(TSV1204A01). 경로를 읽지 않고 기간 안 사진만 쓴다.
    private var isShortsStyle: Bool { styleRaw == "shorts" }

    /// 0은 기간에 따라 자동.
    private var selectedSeconds: Int { MapHomeRangePreset.storedSeconds(targetSeconds) }

    private var preset: MapHomeRangePreset { MapHomeRangePreset.stored(presetRaw) }

    private var musicTrack: MapHomePlaybackMusicTrack? { MapHomePlaybackMusicTrack.stored(musicRaw) }

    private var customStart: Date { MapHomePlaybackRangePicker.customStart(customStartRaw) }
    private var customEnd: Date { MapHomePlaybackRangePicker.customEnd(customEndRaw) }

    private var rangeSpan: TimeSpan {
        preset.span(selectedDate: selectedDate, customStart: customStart, customEnd: customEnd, now: .now)
    }

    private var rangeKey: String {
        "\(styleRaw)|\(presetRaw)|\(targetSeconds)|\(hidesPrivatePlaces)|\(Int(customStart.timeIntervalSinceReferenceDate / 86_400))|\(Int(customEnd.timeIntervalSinceReferenceDate / 86_400))"
    }

    var body: some View {
        ScrollView {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.tpBackground)
        .presentationBackground(Color.tpBackground)
        // 만드는 중에는 쓸어 내리지 않는다. 캡처가 화면 갱신을 강제해 시트가 떨린다. 취소 단추로 닫는다.
        .interactiveDismissDisabled(phase == .rendering || isTravelMapBusy)
        // 닫기·아래로 쓸기 모두 여기로 온다. 만드는 중이면 렌더링을 멈춘다.
        .onDisappear {
            task?.cancel()
        }
        .onChange(of: model.isAppLocked) { _, locked in
            if locked && (phase == .rendering || phase == .saving || choosingRecords || !selectedRecords.isEmpty || pickingMedia || !selectedMedia.isEmpty || includesDaySummary) {
                pickingMedia = false
                selectedMedia = []
                task?.cancel()
                dismiss()
            }
        }
        .onChange(of: styleRaw + "|" + presetRaw) { _, _ in
            selectedMedia = []
            includesDaySummary = false
            selectedRecords.removeAll()
            choosingRecords = false
        }
        .task(id: rangeKey) { await loadRange() }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            guard SimulatorDay.active != nil else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            if phase == .idle { start() }
        }
        #endif
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(language.text("재생 영상 만들기", "Make playback video"))
                    .font(.tp(20, TaptionWeight.heading))
                    .foregroundStyle(Color.tpInk)
                Spacer(minLength: 8)
                Button(phase == .rendering || isTravelMapBusy ? language.text("취소", "Cancel") : language.text("닫기", "Close")) {
                    isClosing = true
                    task?.cancel()
                    dismiss()
                }
                .font(.tp(15, .semibold))
                .foregroundStyle(Color.tpAccent)
            }
            if (phase == .idle || isFailed) && !isTravelMapBusy {
                choiceRow(
                    [
                        ("route", language.text("경로 재생", "Route playback")), ("cities", language.text("도시 여행 지도", "City travel map")),
                        ("shorts", language.text("사진·영상 쇼츠", "Media short")),
                    ],
                    selected: isShortsStyle ? "shorts" : (isTravelMapStyle ? "cities" : "route")
                ) { if startsOnRecordDay { recordStyle = $0 } else { savedStyle = $0 } }
                if isTravelMapStyle || isShortsStyle {
                    MapHomePlaybackRangePicker(language: language, trip: selectedTrip, overridePreset: startsOnRecordDay ? $recordPreset : nil)
                } else {
                    rangeControls
                }
                MapHomePlaybackMusicPicker(language: language, canUseAudio: !model.isRecordingVoiceMemo)
            }
            if isShortsStyle {
                TravelShortsVideoSection(
                    model: model, language: language, span: rangeSpan, isBusy: $isTravelMapBusy,
                    isMapLoading: isLoadingRange, makeBase: makeShortsBase
                )
            } else if isTravelMapStyle {
                TravelMapVideoSection(model: model, language: language, span: rangeSpan, isBusy: $isTravelMapBusy)
            } else {
                routeStatus
            }
        }
        .padding(22)
    }

    private var routeStatus: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text(periodText)
                    .accessibilityIdentifier("playbackVideoPeriod")
                    .font(.tp(14, TaptionWeight.heading))
                    .foregroundStyle(Color.tpInk)
                Text(message)
                    .font(.tp(13, .medium))
                    .foregroundStyle(Color.tpSecondary)
                if phase == .rendering || phase == .saving {
                    progressRow(progress)
                } else if isLoadingRange {
                    progressRow(Double(rangeLoadPercent) / 100)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous)
                    .stroke(Color.tpLine, lineWidth: TaptionBorder.width)
            }
            actionButton
        }
    }

    @ViewBuilder
    private func progressRow(_ value: Double) -> some View {
        ProgressView(value: value)
            .tint(Color.tpAccent)
        Text("\(Int((value * 100).rounded(.down)))%")
            .font(.tp(12, .semibold).monospacedDigit())
            .foregroundStyle(Color.tpSecondary)
    }

    /// 영상에 담기는 기간. 끝은 다음 날 0시일 수 있어 1초 빼서 보여 준다.
    private var periodText: String {
        let format = Date.FormatStyle().year().month().day()
        let span = rangeSpan
        let lastMoment = max(span.start, span.end.addingTimeInterval(-1))
        guard !Calendar.autoupdatingCurrent.isDate(span.start, inSameDayAs: lastMoment) else {
            return span.start.formatted(format)
        }
        return "\(span.start.formatted(format)) – \(lastMoment.formatted(format))"
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    /// 고른 날을 품은 여행. 있으면 구간 고르기에 「이 여행 전체」가 뜬다(TRR1204A01).
    private var selectedTrip: TravelTrip? {
        let parts = Calendar.autoupdatingCurrent.dateComponents([.year, .month, .day], from: selectedDate)
        let day = TravelTripDay.string(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1)
        return TravelTripRange.trip(covering: day, trips: model.settings.travelTrips ?? [])
    }

    private var rangeControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            MapHomePlaybackRangePicker(language: language, trip: selectedTrip, overridePreset: startsOnRecordDay ? $recordPreset : nil)
            if preset != .day {
                choiceRow(MapHomeRangePreset.lengthChoices.map { (String($0), lengthTitle($0)) }, selected: String(selectedSeconds)) {
                    targetSeconds = Int($0) ?? 0
                }
            }
            if preset == .day {
                DisclosureGroup(isExpanded: $choosingRecords) {
                    if recordLoadFailed {
                        Text(language.text("기록을 읽지 못했어요.", "Records unavailable."))
                    } else if recordChoices.isEmpty {
                        Text(language.text("추가할 기록이 없어요.", "No records available."))
                    } else {
                        Text(language.text("선택한 문구와 금액이 영상에 그대로 보입니다. 한 장당 2초가 추가됩니다.",
                                           "Selected text and amounts appear in the video. Each card adds two seconds."))
                            .font(.taptionStyle(.caption))
                        ForEach(recordChoices) { choice in
                            Toggle(isOn: Binding(get: { selectedRecords.contains(choice) }, set: { enabled in
                                if enabled { selectedRecords.insert(choice) } else { selectedRecords.remove(choice) }
                            })) {
                                VStack(alignment: .leading) {
                                    Text(choice.heading).font(.taptionStyle(.caption))
                                    Text(verbatim: choice.text)
                                }
                            }
                            .accessibilityIdentifier(choice.isBubble ? "dayVideoBubble" : choice.won == nil ? "dayVideoMemo" : "dayVideoPayment")
                        }
                    }
                } label: {
                    Text(language.text("메모·결제·말풍선 추가", "Add notes, payments and bubbles") + " (\(selectedRecords.count))")
                }
                .task(id: choosingRecords) {
                    guard choosingRecords, !model.isAppLocked else { return }
                    #if DEBUG && targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
                        recordChoices = currentChoices()
                        return
                    }
                    #endif
                    let loaded = await model.waitForFullHistory()
                    await LedgerBook.shared.load()
                    guard !Task.isCancelled, !model.isAppLocked else { return }
                    recordLoadFailed = !loaded || !LedgerBook.shared.isLoaded || LedgerBook.shared.unreadable[LedgerBook.entryKind] != nil
                    recordChoices = recordLoadFailed ? [] : currentChoices()
                    selectedRecords.formIntersection(recordChoices)
                }
                if !choosingRecords {
                    Button {
                        pickingMedia = true
                    } label: {
                        Label(language.text("사진·동영상 선택", "Choose photos and videos") + " (\(selectedMedia.count))",
                              systemImage: "photo.on.rectangle")
                    }
                    .accessibilityIdentifier("dayVideoMedia")
                    .disabled(model.isAppLocked)
                    .sheet(isPresented: $pickingMedia) {
                        DayMediaPicker(model: model, language: language, span: mediaSpan,
                                       initial: Set(selectedMedia.map(\.id))) { selectedMedia = $0 }
                    }
                    Toggle(language.text("마지막에 날짜·경로 거리 표시", "End with date and route distance"), isOn: $includesDaySummary)
                        .accessibilityIdentifier("dayVideoSummary")
                }
            }
            Toggle(language.text("집·직장 주변 가리기", "Hide home and work areas"), isOn: $hidesPrivatePlaces)
        }
        .font(.tp(14, .medium))
    }

    private func choiceRow(_ choices: [(String, String)], selected: String, select: @escaping (String) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(choices, id: \.0) { id, label in
                Button { select(id) } label: {
                    Text(label)
                        .font(.tp(13, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(id == selected ? Color.white : Color.tpInk)
                        .background(id == selected ? Color.tpPrimaryFill : Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func lengthTitle(_ seconds: Int) -> String {
        if seconds == 0 { return language.text("자동", "Auto") }
        return seconds < 60
            ? language.text("\(seconds)초", "\(seconds)s")
            : language.text(seconds % 60 == 0 ? "\(seconds / 60)분" : "\(seconds / 60)분 \(seconds % 60)초", seconds % 60 == 0 ? "\(seconds / 60)m" : "\(seconds / 60)m \(seconds % 60)s")
    }

    private var hiddenPlaces: [MapHomeRangeTripPlan.Point] {
        hidesPrivatePlaces ? MapHomeRangeTripPlan.hiddenPlaces(from: model.settings.frequentPlaces) : []
    }

    /// 영상에 그릴 등록 지점. 「집·직장 주변 가리기」가 켜져 있으면 집·직장·학교·학원은 그리지 않는다.
    private var videoPlaces: [MapHomeRangeVideoPlace] {
        let privateKinds: Set<FrequentPlaceKind> = [.home, .company, .school, .academy]
        return model.settings.frequentPlaces.compactMap { place in
            guard let point = place.point else { return nil }
            if hidesPrivatePlaces, privateKinds.contains(place.kind) { return nil }
            return MapHomeRangeVideoPlace(
                coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                kind: place.kind
            )
        }
    }

    /// 여러 날 구간을 영상으로 그린다.
    private func makeRangeRenderer(_ plan: MapHomeRangeTripPlan) -> MapHomePlaybackVideoRenderer? {
        // Apple 지도는 영상으로 그릴 수 없어 하루 영상과 같은 기본 벡터 스타일을 쓴다.
        guard let style = model.settings.mapDisplayStyle.runtimeStyle.mapHomeVectorStyle
            ?? MapDisplayStyle.mapLibreRPG.runtimeStyle.mapHomeVectorStyle else { return nil }
        return MapHomePlaybackVideoRenderer(
            style: style,
            frames: { plan.frames(fps: $0) },
            overlay: MapHomeRangeVideoOverlay(
                plan: plan, language: language, accessoryID: accessoryID,
                places: videoPlaces, samples: loadedRange?.samples ?? [], travel: loadedRange?.travel ?? []
            )
        )
    }

    /// 주 스레드 밖에서 계획을 만든다.
    private nonisolated static func makePlan(
        samples: [MapHomeRangeTripPlan.Sample],
        span: TimeSpan,
        seconds: Double,
        hiddenPlaces: [MapHomeRangeTripPlan.Point]
    ) async -> MapHomeRangeTripPlan? {
        MapHomeRangeTripPlan.make(samples: samples, span: span, durationSeconds: seconds, hiddenPlaces: hiddenPlaces)
    }

    /// 읽기는 `MapHomeRangeSampleLoader`가 맡는다. 같은 날짜 구간이면 시트가 열린 동안 다시 읽지 않는다.
    private func loadRange() async {
        rangePlan = nil
        missingRangeDays = 0
        if isFailed { phase = .idle }
        guard preset != .day, !isTravelMapStyle else { return }
        isLoadingRange = true
        rangeLoadPercent = 0
        defer { isLoadingRange = false }
        let span = rangeSpan
        let days = max(1, Int((span.duration / 86_400).rounded(.up)))
        let seconds = Double(selectedSeconds == 0 ? MapHomeRangePreset.automaticSeconds(forDays: days) : selectedSeconds)
        let hiddenPlaces = hiddenPlaces
        let calendar = Calendar.autoupdatingCurrent
        let loaded: (span: TimeSpan, samples: [MapHomeRangeTripPlan.Sample], missing: Int, travel: [MapHomeRangeTripPlan.ModeSpan])
        if let cached = loadedRange, calendar.isDate(cached.span.start, inSameDayAs: span.start),
           calendar.isDate(cached.span.end, inSameDayAs: span.end) {
            loaded = cached
        } else {
            guard let read = await MapHomeRangeSampleLoader.read(model: model, span: span, calendar: calendar, progress: {
                rangeLoadPercent = $0
            }) else { return }
            loaded = (read.span, read.samples, read.missing, read.travel)
            loadedRange = loaded
        }
        let plan = await Self.makePlan(samples: loaded.samples, span: span, seconds: seconds, hiddenPlaces: hiddenPlaces)
        guard !Task.isCancelled else { return }
        rangePlan = plan
        missingRangeDays = loaded.missing
    }

    #if DEBUG && targetEnvironment(simulator)
    private var visitExport: URL? {
        guard ProcessInfo.processInfo.arguments.contains("-visitMapPreview"),
              let path = ProcessInfo.processInfo.environment["TAPTION_VISIT_EXPORT"] else { return nil }
        let folder = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
        guard folder.path.hasPrefix("/Volumes/TaptionPlanBuild/validation/") else { return nil }
        return folder
    }
    #endif

    private var savedMessage: String {
        #if DEBUG && targetEnvironment(simulator)
        if visitExport != nil { return "시험 영상 저장 완료" }
        if SimulatorDay.active != nil { return "데모 영상 저장 완료" }
        #endif
        return language.text("사진에 저장됨", "Saved to Photos")
    }

    private var message: String {
        switch phase {
        case .idle:
            idleMessage
        case .rendering:
            language.text("영상을 그리는 중입니다. 앱을 켜 둔 채 기다려 주세요.", "Rendering. Keep the app open.")
        case .saving:
            language.text("사진 앱에 저장하는 중입니다.", "Saving to Photos.")
        case .saved:
            savedMessage
        case .failed(let reason):
            reason
        }
    }

    private var idleMessage: String {
        #if DEBUG && targetEnvironment(simulator)
        if let demo = SimulatorDay.active { return "여행 기록과 하루 카드 · \(Int(demo.movieSeconds))초 · 24fps" }
        #endif
        guard preset != .day else {
            return language.text("하루 재생을 60fps 영상으로 그립니다. 끊김 없이 저장됩니다.", "Renders the day at 60 fps with no dropped frames.")
        }
        if isLoadingRange {
            return language.text(
                "기록을 읽는 중입니다. 처음에는 기간이 길수록 오래 걸리고, 한 번 읽은 날은 다음부터 바로 열립니다.",
                "Reading your records. The first read takes longer for long periods; days already read open instantly next time."
            )
        }
        guard let rangePlan else {
            return language.text("이 기간에는 보여 줄 위치 기록이 없습니다.", "No location records to show in this period.")
        }
        let distance = AppRegion.current.longDistanceText(meters: rangePlan.totalMeters)
        let summary = language.text(
            "\(rangePlan.dayCount)일, 이동 \(distance)를 \(lengthTitle(Int(rangePlan.durationSeconds))) 영상으로 그립니다.",
            "\(rangePlan.dayCount) days, \(distance) in a \(lengthTitle(Int(rangePlan.durationSeconds))) video."
        )
        guard missingRangeDays > 0 else { return summary }
        let missing = language.text(
            "위치 기록이 없는 \(missingRangeDays)일은 경로가 없어 앞뒤 지점을 바로 잇습니다.",
            "\(missingRangeDays) days have no location records; the points around them are joined directly."
        )
        return summary + "\n" + missing
    }

    private var canStart: Bool { preset == .day || rangePlan != nil }

    @ViewBuilder
    private var actionButton: some View {
        switch phase {
        case .rendering, .saving:
            EmptyView()
        case .saved:
            Label(savedMessage, systemImage: "checkmark.circle.fill")
                .font(.tp(15, TaptionWeight.heading))
                .foregroundStyle(Color.tpAccent)
        case .idle, .failed:
            Button(action: start) {
                Label(language.text("영상 만들기", "Make video"), systemImage: "film")
                    .font(.tp(16, TaptionWeight.heading))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(.white)
                    .background(Color.tpPrimaryFill, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canStart)
            .opacity(canStart ? 1 : 0.5)
        }
    }

    /// 사진 쇼츠의 바탕 지도 영상(TSV1204A02). 경로 재생과 같은 렌더러를 쓰고 프레임이 가리키는 시각만 더 넘긴다.
    private func makeShortsBase() -> TravelShortsMapBase? {
        if preset == .day {
            guard let renderer = makeRenderer(hiddenPlaces) else { return nil }
            renderer.fps = MapHomePlaybackVideoRenderer.dayFPS
            renderer.capturesAtPlaybackSpeed = false
            let dayStart = Calendar.autoupdatingCurrent.startOfDay(for: selectedDate)
            return TravelShortsMapBase(renderer: renderer) { _, frame, _ in dayStart.addingTimeInterval(frame.minute * 60) }
        }
        guard let plan = rangePlan, let renderer = makeRangeRenderer(plan) else { return nil }
        renderer.fps = MapHomePlaybackVideoRenderer.rangeFPS
        renderer.capturesAtPlaybackSpeed = true
        return TravelShortsMapBase(renderer: renderer) { index, _, fps in
            plan.position(atSecond: Double(index) / Double(max(1, fps))).map { Date(timeIntervalSinceReferenceDate: $0.time) }
        }
    }

    private func currentChoices() -> [DayVideoRecord] {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
            if !recordChoices.isEmpty { return recordChoices }
            let time = Calendar.current.startOfDay(for: selectedDate).addingTimeInterval(36_300)
            let memo = ActionMemo(occurredAt: time, kind: .idea, text: "오늘을 기억하기", createdAt: time, updatedAt: time)
            let entry = LedgerEntry(occurredAt: time, amount: 4200, amountKRW: 4200, title: "시험 결제")
            let bubble = AssistantBubble(start: time.addingTimeInterval(-120), end: time, text: "바람이 시원해! 조금 더 걸어볼까?")
            return DayVideoRecord.choices(day: selectedDate, memos: [memo], payments: [entry], bubbles: [bubble], language: language)
        }
        #endif
        return DayVideoRecord.choices(day: selectedDate, memos: model.snapshot.memos,
                                      payments: LedgerBook.shared.entries, bubbles: AssistantBubbleBoard.current.videoBubbles(on: selectedDate), language: language)
    }

    private var mediaSpan: TimeSpan {
        let start = Calendar.current.startOfDay(for: selectedDate)
        return TimeSpan(start: start, end: Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start)
    }

    private func checkMedia(_ renderer: MapHomePlaybackVideoRenderer) async throws {
        guard let items = renderer.photoInserts?.photos else { return }
        let span = mediaSpan
        #if DEBUG && targetEnvironment(simulator)
        if visitExport != nil { return }
        #endif
        guard await model.photoService.canUseShortMedia(Set(items.map(\.id)), in: span),
              !model.isAppLocked, Calendar.current.isDate(model.selectedDate, inSameDayAs: selectedDate)
        else { throw PhotoServiceError.imageUnavailable }
        try Task.checkCancellation()
    }

    private func start() {
        let made = preset == .day ? makeRenderer(hiddenPlaces) : rangePlan.flatMap(makeRangeRenderer)
        guard let renderer = made else {
            phase = .failed(language.text("재생할 기록이 없습니다.", "Nothing to play back."))
            return
        }
        if preset == .day && (includesDaySummary || !selectedRecords.isEmpty) {
            renderer.summaryDate = includesDaySummary ? selectedDate : nil
            guard !model.isAppLocked, Calendar.current.isDate(model.selectedDate, inSameDayAs: selectedDate) else { return }
            let choices = selectedRecords.isEmpty ? [] : currentChoices()
            let records = choices.filter { selectedRecords.contains($0) }
            guard records.count == selectedRecords.count else {
                selectedRecords.removeAll()
                recordChoices = choices
                phase = .failed(language.text("기록이 바뀌었어요. 다시 선택해 주세요.", "Records changed. Please select again."))
                return
            }
            renderer.dayRecords = records
            renderer.recordLanguage = language
        }
        if preset == .day && !selectedMedia.isEmpty {
            guard !model.isAppLocked, Calendar.current.isDate(model.selectedDate, inSameDayAs: selectedDate) else { return }
            let start = mediaSpan.start
            let date: (Int, MapHomePlaybackTimeline.Frame, Int) -> Date? = { _, frame, _ in
                start.addingTimeInterval(frame.minute * 60)
            }
            renderer.allowsStationaryMedia = true
            renderer.photoInserts = MapHomeVideoPhotoInserts(photos: selectedMedia, dateOfFrame: date, loadImage: { id in
                await MapHomePhotoImageLoader.shared.image(localIdentifier: id, side: 720)
            })
            #if DEBUG && targetEnvironment(simulator)
            if let folder = visitExport {
                renderer.photoInserts = MapHomeVideoPhotoInserts(photos: selectedMedia, dateOfFrame: date,
                    videoSource: { _ in AVURLAsset(url: folder.appendingPathComponent("clip.mp4")) },
                    loadImage: { _ in UIImage(contentsOfFile: folder.appendingPathComponent("still.png").path) })
            }
            #endif
        }
        renderer.music = musicTrack?.url
        renderer.fps = preset == .day ? MapHomePlaybackVideoRenderer.dayFPS : MapHomePlaybackVideoRenderer.rangeFPS
        renderer.capturesAtPlaybackSpeed = preset != .day
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
            guard let visitExport else { phase = .failed("시험 저장 폴더가 없습니다."); return }
            renderer.workingDirectory = visitExport
        }
        if SimulatorDay.active != nil { renderer.fps = 24 }
        #endif
        let arrivals = TravelArrivalStamps.arrivals(items: model.settings.travelTripItems ?? [])
        if !arrivals.isEmpty {
            if preset == .day {
                let dayStart = Calendar.autoupdatingCurrent.startOfDay(for: selectedDate)
                renderer.arrivalStamps = (arrivals, { _, frame, _ in dayStart.addingTimeInterval(frame.minute * 60) })
            } else if let plan = rangePlan {
                renderer.arrivalStamps = (arrivals, { index, _, fps in
                    plan.position(atSecond: Double(index) / Double(max(1, fps))).map { Date(timeIntervalSinceReferenceDate: $0.time) }
                })
            }
        }
        progress = 0
        phase = .rendering
        task = Task { await run(renderer) }
    }

    private func validateExport(_ renderer: MapHomePlaybackVideoRenderer) async throws {
        try await checkMedia(renderer)
        try Task.checkCancellation()
        guard !model.isAppLocked else { throw CancellationError() }
        if !renderer.dayRecords.isEmpty || renderer.summaryDate != nil {
            guard Calendar.current.isDate(model.selectedDate, inSameDayAs: selectedDate),
                  renderer.dayRecords.isEmpty || Set(renderer.dayRecords).isSubset(of: Set(currentChoices())) else {
                throw MapHomePlaybackVideoRenderer.SaveError.recordsChanged
            }
        }
    }

    private func run(_ renderer: MapHomePlaybackVideoRenderer) async {
        do {
            try await checkMedia(renderer)
            let url = try await renderer.render { value in
                if value != progress { progress = value }
            }
            defer { try? FileManager.default.removeItem(at: url) }
            // 다 그린 직후에 닫았으면 사진에 넣지 않는다.
            try Task.checkCancellation()
            #if DEBUG && targetEnvironment(simulator)
            if let visitExport {
                try await validateExport(renderer)
                try FileManager.default.moveItem(at: url, to: visitExport.appendingPathComponent("visit.mp4"))
                phase = .saved
                task = nil
                return
            }
            if SimulatorDay.active != nil {
                try await validateExport(renderer)
                let destination = URL.documentsDirectory.appendingPathComponent("day-\(UUID().uuidString).mp4")
                try FileManager.default.copyItem(at: url, to: destination)
                phase = .saved
                task = nil
                return
            }
            #endif
            phase = .saving
            try await MapHomePlaybackVideoRenderer.saveToPhotos(url, isLocked: { model.isAppLocked },
                validate: { try await validateExport(renderer) })
            phase = .saved
        } catch MapHomePlaybackVideoRenderer.SaveError.recordsChanged {
            selectedRecords.removeAll()
            choosingRecords = false
            phase = .failed(language.text("기록이 바뀌어 영상을 저장하지 않았어요.", "Records changed. The video was not saved."))
        } catch MapHomePlaybackVideoRenderer.SaveError.denied {
            phase = .failed(language.text("사진 저장 권한이 필요합니다.", "Photo saving permission is needed."))
        } catch MapHomePlaybackVideoRenderer.SaveError.writeFailed {
            phase = .failed(language.text("사진 앱에 저장하지 못했습니다.", "Could not save to Photos."))
        } catch is CancellationError {
            // 닫히는 중에 화면을 되돌리면 시트 안 내용이 튄다.
            if !isClosing { phase = .idle }
        } catch is PhotoServiceError {
            selectedMedia = []
            phase = .failed(language.text("사진 접근 권한과 선택한 항목을 다시 확인해 주세요.", "Check Photos access and select the items again."))
        } catch MapHomePlaybackVideoError.empty {
            phase = .failed(language.text("보여 줄 위치 기록이 없습니다.", "No location records to show."))
        } catch {
            phase = .failed(language.text("영상을 만들지 못했습니다.", "Could not make the video."))
        }
        task = nil
    }
}

/// 영상 기간 드롭다운과 특정 날짜. 영상 화면과 녹화 화면이 같은 값을 쓴다(REC1105A01).
struct MapHomePlaybackRangePicker: View {
    static let presetKey = "playbackVideoRangePreset"
    static let customStartKey = "playbackVideoCustomStart"
    static let customEndKey = "playbackVideoCustomEnd"

    let language: MapHomeLanguage
    /// 고른 날을 품은 여행. 있으면 그 여행의 첫날부터 끝날까지를 한 번에 고르는 단추를 보인다(TRR1204A01).
    var trip: TravelTrip?

    var overridePreset: Binding<String>? = nil
    @AppStorage(presetKey) private var savedPreset = MapHomeRangePreset.day.rawValue
    private var presetBinding: Binding<String> { overridePreset ?? $savedPreset }
    private var presetRaw: String { presetBinding.wrappedValue }
    @AppStorage(customStartKey) private var customStartRaw = 0.0
    @AppStorage(customEndKey) private var customEndRaw = 0.0

    static func customStart(_ raw: Double) -> Date {
        raw > 0
            ? Date(timeIntervalSinceReferenceDate: raw)
            : Calendar.autoupdatingCurrent.date(byAdding: .day, value: -3, to: .now) ?? .now
    }

    static func customEnd(_ raw: Double) -> Date {
        raw > 0 ? Date(timeIntervalSinceReferenceDate: raw) : .now
    }

    private var preset: MapHomeRangePreset { MapHomeRangePreset.stored(presetRaw) }

    /// 여행의 첫날·끝날을 기기 달력의 날짜로. 아직 시작하지 않은 여행은 nil.
    private func tripSpan(_ trip: TravelTrip) -> (start: Date, end: Date)? {
        let calendar = Calendar.autoupdatingCurrent
        let now = calendar.dateComponents([.year, .month, .day], from: .now)
        let today = TravelTripDay.string(year: now.year ?? 0, month: now.month ?? 1, day: now.day ?? 1)
        guard let span = TravelTripRange.span(of: trip, today: today, maximumDays: MapHomeRangePreset.maximumDays),
              let start = TravelTripDay.components(span.start).flatMap(calendar.date(from:)),
              let end = TravelTripDay.components(span.end).flatMap(calendar.date(from:)) else { return nil }
        return (start, end)
    }

    private func title(_ preset: MapHomeRangePreset) -> String {
        switch preset {
        case .day: language.text("1일", "1 day")
        case .week: language.text("1주일", "1 week")
        case .month: language.text("1달", "1 month")
        case .year: language.text("1년", "1 year")
        case .custom: language.text("특정 날짜", "Custom")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                Picker(language.text("기간", "Period"), selection: presetBinding) {
                    ForEach(MapHomeRangePreset.allCases, id: \.rawValue) { preset in
                        Text(title(preset)).tag(preset.rawValue)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                    Text(language.text("기간", "Period"))
                    Spacer(minLength: 4)
                    Text(title(preset))
                        .foregroundStyle(Color.tpSecondary)
                    Image(systemName: "chevron.up.chevron.down")
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(Color.tpInk)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                .taptionMenuHitFrame(visualHeight: 40)
            }
            .taptionMenuHitLayout(visualHeight: 40)
            .accessibilityIdentifier("playbackRangeMenu")
            if let trip, let span = tripSpan(trip) {
                Button {
                    customStartRaw = span.start.timeIntervalSinceReferenceDate
                    customEndRaw = span.end.timeIntervalSinceReferenceDate
                    presetBinding.wrappedValue = MapHomeRangePreset.custom.rawValue
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "airplane")
                        Text(language.text("이 여행 전체", "This whole trip"))
                        Spacer(minLength: 4)
                        Text(verbatim: trip.title).foregroundStyle(Color.tpSecondary).lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(Color.tpInk)
                    .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("playbackRangeWholeTrip")
            }
            if preset == .custom {
                DatePicker(
                    language.text("시작", "From"),
                    selection: Binding(
                        get: { Self.customStart(customStartRaw) },
                        set: { customStartRaw = $0.timeIntervalSinceReferenceDate }
                    ),
                    in: ...Date.now,
                    displayedComponents: .date
                )
                DatePicker(
                    language.text("끝", "To"),
                    selection: Binding(
                        get: { Self.customEnd(customEndRaw) },
                        set: { customEndRaw = $0.timeIntervalSinceReferenceDate }
                    ),
                    in: ...Date.now,
                    displayedComponents: .date
                )
            }
        }
        .font(.tp(14, .semibold))
    }
}

private struct DayMediaPicker: View {
    typealias Item = MapHomeVideoPhotoInserts.Photo
    let model: AppModel
    let language: MapHomeLanguage
    let span: TimeSpan
    let initial: Set<String>
    let apply: ([Item]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Item] = []
    @State private var selected: Set<String> = []
    @State private var loading = true
    @State private var denied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if loading {
                    ProgressView()
                } else if denied {
                    Text(language.text("설정에서 사진 접근을 허용해 주세요.", "Allow Photos access in Settings."))
                } else if items.isEmpty {
                    Text(language.text("이날 볼 수 있는 사진이나 동영상이 없습니다.", "No accessible photos or videos on this day."))
                } else {
                    Text(language.text("선택한 장면은 촬영 순서대로 표시됩니다. 동영상은 앞부분만 무음으로 재생됩니다.",
                                       "Shown in capture order. Videos use a muted opening clip."))
                        .font(.footnote)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))]) {
                        ForEach(items, id: \.id) { item in
                            let on = selected.contains(item.id)
                            Button {
                                if on { selected.remove(item.id) }
                                else if selected.count < 40 { selected.insert(item.id) }
                            } label: {
                                thumbnail(item)
                                    .frame(maxWidth: .infinity)
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(.white, .blue).shadow(radius: 2).padding(4)
                                    }
                                    .overlay(alignment: .bottomLeading) {
                                        Label(item.takenAt.formatted(date: .omitted, time: .shortened),
                                              systemImage: item.isVideo ? "video" : "photo")
                                            .font(.caption2).padding(3).foregroundStyle(.white).background(.black.opacity(0.7))
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(item.isVideo ? "dayClip" : "dayPhoto")
                            .accessibilityLabel((item.isVideo ? language.text("동영상", "Video") : language.text("사진", "Photo")) + " " + item.takenAt.formatted(date: .omitted, time: .shortened))
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .disabled(!on && selected.count >= 40)
                        }
                    }
                }
            }
            .padding()
            .navigationTitle(language.text("장면 선택", "Scenes") + " \(selected.count)/40")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("취소", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("적용", "Apply")) {
                        apply(items.filter { selected.contains($0.id) })
                        dismiss()
                    }
                    .accessibilityIdentifier("applyDayMedia")
                    .disabled(loading || model.isAppLocked)
                }
            }
            .task { await load() }
        }
    }

    @ViewBuilder private func thumbnail(_ item: Item) -> some View {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
            Image(systemName: item.isVideo ? "video" : "photo")
        } else {
            MapHomePhotoThumbnail(localIdentifier: item.id, side: 100)
        }
        #else
        MapHomePhotoThumbnail(localIdentifier: item.id, side: 100)
        #endif
    }

    private func load() async {
        defer { loading = false }
        guard !model.isAppLocked else { return }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
            items = [Item(id: "still", takenAt: span.start.addingTimeInterval(36060), caption: ""),
                     Item(id: "clip", takenAt: span.start.addingTimeInterval(36720), caption: "", isVideo: true)]
            selected = initial
            return
        }
        #endif
        if model.photoService.permissionState() == .notDetermined { _ = await model.photoService.requestAccess() }
        guard model.photoService.permissionState().isGranted else { denied = true; return }
        let (moments, videos) = await model.photoService.shortMedia(in: span)
        guard !Task.isCancelled, !model.isAppLocked else { return }
        items = moments.compactMap { moment in
            guard moment.capturedAt >= span.start, moment.capturedAt < span.end,
                  !moment.isHiddenFromTimeline, moment.isScreenshot != true else { return nil }
            return Item(id: moment.id, takenAt: moment.capturedAt, caption: "", isVideo: videos.contains(moment.id))
        }
        selected = initial.intersection(items.map(\.id))
    }
}
