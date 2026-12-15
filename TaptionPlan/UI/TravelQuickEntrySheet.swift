import SwiftUI
import TaptionPlanStore

/// 빈칸 `+`에서 AI 추천을 부를 때 쓰는 순수 계산(TUX1215A03). 좌표 없이 시각과 앞·뒤 일정 제목만 담는다.
enum TravelQuickEntryAIPlan {
    struct Neighbors: Equatable {
        var previous: String?
        var next: String?
    }

    enum Focus: String, CaseIterable, Identifiable {
        case food, sight, rest
        var id: String { rawValue }

        @MainActor func label(_ language: MapHomeLanguage) -> String {
            switch self {
            case .food: language.text("식사·카페", "Food & cafe")
            case .sight: language.text("가까운 볼거리", "Nearby sights")
            case .rest: language.text("휴식·동선", "Rest & pace")
            }
        }
    }

    /// 빈칸 앞·뒤의 비취소 일정 제목을 찾는다.
    static func neighbors(startMinute: Int, endMinute: Int, in blocks: [TravelPlanTableModel.Block]) -> Neighbors {
        let active = blocks.filter { !$0.isCancelled }
        let prev = active.filter { $0.endMinute <= startMinute }.max { ($0.endMinute, $0.startMinute) < ($1.endMinute, $1.startMinute) }?.title
        let next = active.filter { $0.startMinute >= endMinute }.min { ($0.startMinute, $0.endMinute) < ($1.startMinute, $1.endMinute) }?.title
        return Neighbors(previous: prev, next: next)
    }

    @MainActor
    static func prompt(
        dayLabel: String, startMinute: Int, duration: Int, neighbors: Neighbors, focus: Focus?, language: MapHomeLanguage
    ) -> String {
        let slot = TravelQuickEntrySheet.clock(startMinute) + "–" + TravelQuickEntrySheet.clock(startMinute + duration)
        let between: String
        switch (neighbors.previous, neighbors.next) {
        case let (p?, n?): between = language.runtimeText(" (\(p) → \(n) 사이)", " (between \(p) and \(n))")
        case let (p?, nil): between = language.runtimeText(" (\(p) 다음)", " (after \(p))")
        case let (nil, n?): between = language.runtimeText(" (\(n) 전)", " (before \(n))")
        case (nil, nil): between = ""
        }
        let ask: String
        switch focus {
        case .food: ask = language.text("식사나 카페 추천해 줘", "recommend a meal or cafe")
        case .sight: ask = language.text("가까운 볼거리 추천해 줘", "recommend a nearby sight")
        case .rest: ask = language.text("휴식이나 여유 동선으로 채워 줘", "suggest a relaxed break")
        case nil: ask = language.text("빈 시간에 어울리는 일정 추천해 줘", "recommend a plan for this free slot")
        }
        return "\(dayLabel) \(slot)\(between) \(ask)"
    }
}

/// 카드 편집 판의 직전 값 되돌리기 묶음(TUX1215A02).
struct TravelQuickEntryUndo: Equatable {
    struct State: Equatable {
        var text: String
        var kind: TripImportItem.Kind
        var startMinute: Int
        var duration: Int
        var place: TravelItemPlace?
        var note: String
        var colorHex: String?
        var plannedSpend: String
    }

    private(set) var initial: State?
    private(set) var committed: State?
    private(set) var stack: [State] = []

    var canUndo: Bool { !stack.isEmpty }
    var hasNetChange: Bool { initial != nil && committed != nil && initial != committed }

    mutating func begin(_ state: State) {
        initial = state
        committed = state
        stack = []
    }

    mutating func recordSave(_ next: State) {
        guard let previous = committed, previous != next else { return }
        stack.append(previous)
        committed = next
    }

    mutating func popUndo() -> State? {
        guard let previous = stack.popLast() else { return nil }
        committed = previous
        return previous
    }
}

/// 여행 일정 편집기(TVQ1112A01 → TVU1113A01에서 Trip 편집기 순서로): 종류·제목 → 미리보기 카드·메모 → 시작/종료 슬라이더 → 장소. 저장하면 닫힌다. 넣기와 고치기가 같은 화면이다.
struct TravelQuickEntrySheet: View {
    struct Target: Identifiable {
        let id = UUID()
        var tripID: String
        /// 일정이 놓일 날(`YYYY-MM-DD`, 그곳 날짜).
        var dayKey: String
        var dayLabel: String
        var startMinute: Int
        var kind: TripImportItem.Kind
        var offsetSeconds: Int
        /// 새 일정의 시차를 정할 여행(출국 비행 전은 출발지, 도착부터는 여행지: `TravelTimeZones`). 고칠 때는 nil.
        var trip: TravelTrip?
        /// 고칠 일정. 없으면 새로 넣는다.
        var editing: TravelTripItem?
        /// 장소를 찾을 때 먼저 볼 여행지 가운데(경도, 위도)와, 고칠 일정에 이미 붙은 장소.
        var anchor: SIMD2<Double>?
        var place: TravelItemPlace?
        /// 계획표에서 셀 길이를 정하고 열었으면 그 길이(분).
        var duration: Int?
        /// 코스 곳에 딸린 세부 계획으로 넣을 때 그 곳의 일정 번호.
        var parentItemID: String?
        /// 빈칸 `+`에서 열었을 때 앞·뒤 일정 제목(AI 추천 맥락용, 좌표 없음, TUX1215A03).
        var neighbors = TravelQuickEntryAIPlan.Neighbors()

        /// 새 일정: 그 여행의 시간대(없으면 기기 시간대)로 그날에 놓는다.
        static func new(trip: TravelTrip, dayKey: String, dayLabel: String, startMinute: Int, kind: TripImportItem.Kind) -> Target {
            let zone = trip.timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent
            let noon = TravelQuickEntrySheet.date(dayKey: dayKey, minute: 720, offsetSeconds: zone.secondsFromGMT())
            return Target(tripID: trip.id, dayKey: dayKey, dayLabel: dayLabel, startMinute: startMinute, kind: kind, offsetSeconds: zone.secondsFromGMT(for: noon), trip: trip)
        }

        /// 있던 일정 고치기: 그 일정이 적힌 시차 그대로 본다.
        static func edit(_ item: TravelTripItem, dayLabel: String) -> Target {
            let local = Int(item.start.timeIntervalSince1970) + item.startOffsetSeconds
            return Target(
                tripID: item.tripID, dayKey: TravelTripDay.string(for: item.start, offsetSeconds: item.startOffsetSeconds), dayLabel: dayLabel,
                startMinute: ((local % 86_400) + 86_400) % 86_400 / 60, kind: TripImportItem.Kind(rawValue: item.kind) ?? .other,
                offsetSeconds: item.startOffsetSeconds, editing: item
            )
        }
    }

    /// 칩 순서: 계획표 열 순서(이동·식사·관광·숙소) 다음에 자주 쓰는 것.
    static let kinds: [TripImportItem.Kind] = [.transfer, .meal, .sight, .lodging, .cafe, .shopping, .activity, .photo, .rest, .flight, .train, .bus, .ferry, .sleep, .other]

    /// 그날 0시에서 `minute`분 뒤의 절대 시각.
    static func date(dayKey: String, minute: Int, offsetSeconds: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: offsetSeconds) ?? .gmt
        let midnight = TravelTripDay.components(dayKey).flatMap(calendar.date(from:)) ?? .now
        return midnight.addingTimeInterval(TimeInterval(minute * 60))
    }

    static func clock(_ minute: Int) -> String {
        let wrapped = ((minute % 1_440) + 1_440) % 1_440
        return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
    }

    static func durationText(_ minutes: Int, language: MapHomeLanguage) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return language.runtimeText("\(rest)분", "\(rest)m") }
        if rest == 0 { return language.runtimeText("\(hours)시간", "\(hours)h") }
        return language.runtimeText("\(hours)시간 \(rest)분", "\(hours)h \(rest)m")
    }

    @Bindable var model: AppModel
    let language: MapHomeLanguage
    let target: Target
    /// 일정을 넣거나 지웠을 때 되돌릴 수 있게 그 걸음을 알린다.
    var onHistory: (TravelPlanHistory.Step) -> Void = { _ in }
    /// 빈칸 `+`에서 AI 추천을 맡겼을 때 알린다(TUX1215A03).
    var onAIRequested: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool
    @State private var text = ""
    @State private var kind = TripImportItem.Kind.sight
    @State private var startMinute = 540
    @State private var duration = 60
    /// 길이를 직접 골랐으면 분류를 바꿔도 그대로 둔다.
    @State private var isDurationChosen = false
    @State private var parsed = TravelQuickEntry.Parsed(title: "")
    @State private var isSaving = false
    @State private var didFail = false
    /// 캘린더 고정 세부가 있는 곳을 다른 날로 옮길 때 묻는 창(대표 결정 2026-11-18).
    @State private var fixedQuestion: TravelFixedMoveQuestion?
    @State private var isConfirmingDelete = false
    /// 붙인 장소(지도 핀).
    @State private var place: TravelItemPlace?
    @State private var isPickingPlace = false
    @State private var note = ""
    /// 일정 색(nil이면 기본 남색)과 예상 지출(원, 숫자만).
    @State private var colorHex: String?
    @State private var plannedSpend = ""
    /// 고칠 때 연 순간의 값(TUX1206A01). 바뀌면 저장 단추 없이 바로 저장한다.
    @State private var opened: String?
    /// 마지막으로 저장한 장소. 장소를 바꿨다 원래대로 되돌릴 때도 정확히 반영한다(TUX1215A02).
    @State private var lastSavedPlace: TravelItemPlace?
    /// 바꾼 직후 「되돌리기」 하나를 위한 편집 이력(TUX1215A02).
    @State private var undo = TravelQuickEntryUndo()
    /// 지우기·복제·날짜 이동으로 닫힐 때는 닫힘 자동 저장을 건너뛴다.
    @State private var didExitWithAction = false
    /// 종류·색·메모 칸을 펼쳤는지. 기본은 접어 위치·시간·비용만 보인다.
    @State private var showsDetails = false
    /// 빈칸 `+`의 AI 추천 상태(TUX1215A03).
    private enum AIState: Equatable { case idle, sent, unavailable }
    @State private var aiFocus: TravelQuickEntryAIPlan.Focus?
    @State private var aiState: AIState = .idle

    /// 소요 시간 고르기(TUX1206A01).
    static let durationPresets = [30, 60, 90, 120, 180, 240]

    /// 예상 지출 칸의 글에서 숫자만 남긴다(쉼표·원 표시를 붙여 넣어도 된다).
    static func spendDigits(_ text: String) -> String { String(text.filter(\.isNumber).prefix(10)) }

    private var isEditing: Bool { target.editing != nil }

    /// 새 일정의 시작·끝 시차: 그 날짜·시각이 비행 전이면 출발지, 도착 뒤면 여행지. 비행은 출발지에서 떠나 도착지에 닿는다.
    private var newOffsets: (start: Int, end: Int) {
        guard target.editing == nil, let trip = target.trip else { return (target.offsetSeconds, target.offsetSeconds) }
        let items = model.settings.travelTripItems ?? []
        if kind == .flight { return TravelTimeZones.flightOffsets(trip: trip, items: items, dayKey: target.dayKey, minute: startMinute) }
        let offset = TravelTimeZones.offset(trip: trip, items: items, dayKey: target.dayKey, minute: startMinute)
        return (offset, offset)
    }

    /// 미리보기의 시각 줄. 시차가 다른 비행은 도착 시각을 도착지 현지 시각으로 보이고 양쪽에 시차(GMT+N)를 붙인다.
    private var timeLine: String {
        let offsets = newOffsets
        let shift = (offsets.end - offsets.start) / 60
        let text = Self.clock(startMinute) + " – " + Self.clock(startMinute + duration + shift)
        guard shift != 0 else { return text + " · " + Self.durationText(duration, language: language) }
        return "\(Self.clock(startMinute)) (\(Self.gmt(offsets.start))) – \(Self.clock(startMinute + duration + shift)) (\(Self.gmt(offsets.end))) · "
            + Self.durationText(duration, language: language)
    }

    static func gmt(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "-" : "+", total = abs(seconds) / 60
        return total % 60 == 0 ? "GMT\(sign)\(total / 60)" : String(format: "GMT%@%d:%02d", sign, total / 60, total % 60)
    }
    /// 슬라이더 단위(분). Trip 원본처럼 5분.
    static let sliderStep = 5

    /// 시작 슬라이더: 길이는 그대로 두고 옮기되, 끝이 24시를 넘으면 길이를 줄인다.
    /// 이미 자정을 넘는 일정(밤 비행·잠)은 `previous`(옮기기 전 시작)로 알아보고 길이를 줄이지 않는다.
    static func movingStart(to minute: Int, duration: Int, from previous: Int? = nil, maxEnd: Int = 1_440) -> (start: Int, duration: Int) {
        let start = min(max(minute / sliderStep * sliderStep, 0), 1_440 - sliderStep)
        if let previous, previous + duration > 1_440 { return (start, duration) }
        return (start, min(max(duration, sliderStep), maxEnd - start))
    }

    /// 종료 슬라이더의 끝(분). 자정을 넘기는 종류(비행·이동·숙소·잠)는 다음 날 24시까지, 나머지는 그날 24시까지.
    static func maxEnd(for kind: TripImportItem.Kind) -> Int {
        switch kind {
        case .flight, .transfer, .train, .bus, .ferry, .lodging, .sleep: 2_880
        default: 1_440
        }
    }

    /// 종료 슬라이더: 시작보다 5분 이상 뒤, 24시까지. 돌려주는 값은 길이(분).
    static func duration(endingAt minute: Int, start: Int, maxEnd: Int = 1_440) -> Int {
        max(sliderStep, min(minute / sliderStep * sliderStep, maxEnd) - start)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(TravelInk.border)
            ScrollView { form }.scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(TravelInk.land)
        .safeAreaInset(edge: .bottom) {
            if isEditing, undo.canUndo { undoBanner }
        }
        .animation(.snappy(duration: 0.2), value: undo.canUndo)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.light)
        .onAppear(perform: prepare)
        .onDisappear(perform: finishEditingOnDisappear)
        // 고칠 때는 저장 단추가 없다: 손을 멈추고 0.45초 뒤 바뀐 것만 바로 저장한다(TUX1206A01·TUX1215A02).
        .task(id: signature) {
            guard isEditing, let opened, opened != signature else { return }
            try? await Task.sleep(for: .milliseconds(450))
            // 앞 저장이 아직 돌면 끝나기를 기다린다. 기다리지 않으면 이 마지막 고침이 저장되지 않는다.
            while isSaving, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled, self.opened != signature else { return }
            await commitAutoSave()
        }
        .tripSharePlanEditing(target.editing, language: language)
        .onChange(of: text) { _, value in read(value) }
        .sheet(isPresented: $isPickingPlace) {
            TravelPlacePicker(language: language, query: TravelQuickEntry.parse(text).title, anchor: target.anchor) { picked in
                place = picked
                // 이름을 아직 안 썼으면 고른 곳 이름을 쓴다.
                if TravelQuickEntry.parse(text).title.isEmpty { text = picked.name }
            }
        }
    }

    /// 함께 쓰는 여행에서 일행이 붙인 장소는 이름만 온다(핀 없음, TSH1114A26).
    private var sharedPlaceName: String? { target.editing.flatMap { TripSharePlanEditor.placeName(tripID: $0.tripID, itemID: $0.itemID) } }

    /// 장소 줄: 붙이면 지도에 핀이 생긴다.
    private var placeRow: some View {
        HStack(spacing: 6) {
            Button { isPickingPlace = true } label: {
                Label(place?.name ?? sharedPlaceName ?? language.text("장소 붙이기", "Add a place"), systemImage: place == nil ? "mappin.and.ellipse" : "mappin.circle.fill")
                    .font(.footnote.weight(.medium)).lineLimit(1)
                    .padding(.horizontal, 10).frame(height: TaptionControl.chip)
                    .foregroundStyle(place == nil ? TravelInk.plan : TravelInk.land)
                    .background(place == nil ? TravelInk.planTint : TravelInk.plan, in: Capsule())
                    .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("travelEntryPlace")
            if place != nil {
                Button { place = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(TravelInk.plan.opacity(0.6)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(language.text("장소 떼기", "Remove place"))
            }
            Spacer(minLength: 0)
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 빈칸 `+` 한 판(TUX1215A03): 위에 AI 추천, 아래에 직접 넣기.
            if !isEditing {
                aiRecommendCard
                HStack(spacing: 8) {
                    Rectangle().fill(TravelInk.border).frame(height: 1)
                    Text(language.text("직접 넣기", "Add manually")).font(.caption.weight(.medium)).foregroundStyle(TravelInk.plan.opacity(0.65)).fixedSize()
                    Rectangle().fill(TravelInk.border).frame(height: 1)
                }
            }
            // 위치 · 시간 · 비용이 먼저(대표 결정 2026-12-06). 종류·색·메모는 「자세히」 안에.
            titleField
            if !suggestions.isEmpty { suggestionChips }
            placeRow
            durationRow
            timeSliders
            spendRow
            detailsToggle
            if showsDetails {
                kindChips
                previewCard
                colorRow
            }
            if let item = target.editing, item.isFlight {
                FlightFareRow(model: model, item: item, language: language) { dismiss() }
            }
            if let ride = target.editing?.ride {
                RideInfoRow(ride: ride, language: language)
            }
            if isEditing { editActions }
            if didFail {
                Text(language.text("넣지 못했습니다. 다시 해 주세요.", "Could not save. Try again.")).font(.caption).foregroundStyle(TravelInk.actual)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 16)
        // 넓은 시트에서도 칩과 이름 칸이 한눈에 들어오게 폭을 묶는다.
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    /// 위 막대: 넣을 때는 취소 · 「일정 넣기」 · 저장, 고칠 때는 제목만(고치면 바로 저장되고 판을 내리면 끝, TUX1206A01).
    private var header: some View {
        HStack {
            if !isEditing { Button(language.text("취소", "Cancel")) { dismiss() }.accessibilityIdentifier("travelEntryCancel") }
            Spacer()
            Text(target.dayLabel + " · " + (isEditing ? language.text("속성", "Details") : language.text("일정 넣기", "Add plan")))
                .font(.headline).lineLimit(1)
            Spacer()
            if !isEditing {
                Button(language.text("저장", "Save")) { Task { await save() } }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                    .accessibilityIdentifier("travelEntrySave")
            }
        }
        .foregroundStyle(TravelInk.plan)
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    /// 고칠 때만: 바로 뒤에 복제·하루 옮기기와 지우기(한 번 묻는다).
    private var editActions: some View {
        HStack {
            Menu {
                Button(language.text("바로 뒤에 복제", "Duplicate right after"), systemImage: "plus.square.on.square") { Task { await duplicate() } }
                Button(language.text("전날로", "Move to previous day"), systemImage: "arrow.left") { Task { await shiftDay(-1) } }
                Button(language.text("다음 날로", "Move to next day"), systemImage: "arrow.right") { Task { await shiftDay(1) } }
                if let item = target.editing {
                    TravelDayMoveMenu(model: model, item: item, language: language, fixedQuestion: $fixedQuestion) { step in
                        didFail = step == nil
                        if let step {
                            onHistory(step)
                            dismiss()
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(TravelInk.plan).frame(width: TaptionControl.round, height: TaptionControl.chip)
                    .taptionMenuHitFrame(visualWidth: TaptionControl.round, visualHeight: TaptionControl.chip)
            }
            .taptionMenuHitLayout(visualWidth: TaptionControl.round, visualHeight: TaptionControl.chip)
            .accessibilityLabel(language.text("더 보기", "More"))
            .accessibilityIdentifier("travelEntryMore")
            Spacer()
            Button(language.text("지우기", "Delete"), role: .destructive) { isConfirmingDelete = true }
                .accessibilityIdentifier("travelEntryDelete")
                .confirmationDialog(language.text("이 일정을 지울까요?", "Delete this plan?"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button(language.text("지우기", "Delete"), role: .destructive) { Task { await remove() } }
                }
                .travelFixedMoveQuestion($fixedQuestion, language: language)
        }
    }

    /// Trip 편집기의 색 팔레트: 기본 + 여섯 색.
    private var colorRow: some View {
        HStack(spacing: 6) {
            colorButton(nil)
            ForEach(TravelInk.flagHexes, id: \.self) { colorButton($0) }
        }
    }

    /// 「자세히」: 종류·미리보기와 메모·색을 펼친다.
    private var detailsToggle: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { showsDetails.toggle() } } label: {
            Label(language.text("자세히", "More details"), systemImage: showsDetails ? "chevron.up" : "chevron.down")
                .font(.footnote.weight(.medium)).foregroundStyle(TravelInk.plan.opacity(0.75))
                .frame(height: TaptionControl.chip)
                .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("travelEntryDetails")
    }

    /// 소요 시간: 자주 쓰는 길이를 고르면 시작은 그대로 두고 끝이 따라온다. 손으로는 아래 종료 막대로 맞춘다.
    private var durationRow: some View {
        HStack(spacing: 8) {
            Text(language.text("소요 시간", "Duration")).font(.footnote.weight(.medium))
            Spacer(minLength: 0)
            Menu {
                ForEach(Self.durationPresets, id: \.self) { minutes in
                    Button(Self.durationText(minutes, language: language)) {
                        duration = min(minutes, Self.maxEnd(for: kind) - startMinute)
                        isDurationChosen = true
                    }
                }
            } label: {
                Label(Self.durationText(duration, language: language), systemImage: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 12).frame(height: TaptionControl.chip)
                    .background(TravelInk.planTint, in: Capsule())
            }
            .accessibilityIdentifier("travelEntryDuration")
        }
        .foregroundStyle(TravelInk.plan)
    }

    /// 예상 비용 칸.
    private var spendRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(language.text("예상 지출", "Planned spend"), systemImage: "wonsign.circle").font(.footnote.weight(.medium)).foregroundStyle(TravelInk.plan)
                TextField("0", text: $plannedSpend)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.footnote.monospacedDigit())
                    .padding(.horizontal, 10).frame(height: 34)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: TaptionCorner.small))
                    .overlay { RoundedRectangle(cornerRadius: TaptionCorner.small).stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
                    .onChange(of: plannedSpend) { _, value in
                        let digits = Self.spendDigits(value)
                        if digits != value { plannedSpend = digits }
                    }
                    .accessibilityLabel(language.text("예상 지출", "Planned spend"))
                    .accessibilityIdentifier("travelEntryPlannedSpend")
            }
        }
    }

    private func colorButton(_ hex: String?) -> some View {
        Button { if colorHex != hex { colorHex = hex } } label: {
            Image(uiImage: TravelInk.swatch(hex ?? "#2F3E6B", isChosen: colorHex == hex, side: 30))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hex == nil ? language.text("기본 색으로", "Use default color") : language.runtimeText("색 \(hex ?? "")", "Color \(hex ?? "")"))
        .accessibilityAddTraits(colorHex == hex ? .isSelected : [])
        .accessibilityIdentifier("travelEntryColor-" + (hex ?? "default"))
    }

    /// 미리보기 카드: 계획표에 놓일 모습(이름·시각·장소)과 메모.
    private var previewCard: some View {
        let title = TravelQuickEntry.parse(text).title
        return VStack(alignment: .leading, spacing: 4) {
            Label(title.isEmpty ? kind.planName : title, systemImage: kind.symbol).font(.subheadline.weight(.medium)).lineLimit(2)
            Text(timeLine)
                .font(.footnote.monospacedDigit()).opacity(0.8)
                .accessibilityIdentifier("travelEntryTime")
            if let place { Label(place.name, systemImage: "mappin.circle.fill").font(.footnote).lineLimit(1).opacity(0.8) }
            TextField(language.text("메모 (선택)", "Note (optional)"), text: $note, axis: .vertical)
                .font(.footnote).lineLimit(1...3)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: TaptionCorner.small))
                .padding(.top, 4)
                .accessibilityIdentifier("travelEntryNote")
        }
        .foregroundStyle(TravelInk.plan)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TravelPlanTable.tint(colorHex), in: RoundedRectangle(cornerRadius: TaptionCorner.medium))
        .overlay { RoundedRectangle(cornerRadius: TaptionCorner.medium).stroke(TravelPlanTable.ink(colorHex), lineWidth: 1) }
    }

    /// 시작·종료 슬라이더(5분 단위). 시작을 옮기면 길이는 그대로 따라간다.
    private var timeSliders: some View {
        VStack(spacing: 6) {
            timeSlider(language.text("시작", "Start"), minute: startMinute, range: 0...Double(1_440 - Self.sliderStep), id: "Start") { value in
                let next = Self.movingStart(to: value, duration: duration, from: startMinute, maxEnd: Self.maxEnd(for: kind))
                if next.start != startMinute { startMinute = next.start }
                if next.duration != duration { duration = next.duration }
            }
            timeSlider(language.text("종료", "End"), minute: startMinute + duration, range: Double(Self.sliderStep)...Double(Self.maxEnd(for: kind)), id: "End") { value in
                let next = Self.duration(endingAt: value, start: startMinute, maxEnd: Self.maxEnd(for: kind))
                if next != duration {
                    duration = next
                    isDurationChosen = true
                }
            }
        }
    }

    private func timeSlider(_ label: String, minute: Int, range: ClosedRange<Double>, id: String, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.footnote.weight(.medium)).frame(width: 34, alignment: .leading)
            Slider(value: Binding(get: { Double(minute) }, set: { set(Int($0.rounded())) }), in: range, step: Double(Self.sliderStep))
                .tint(TravelInk.plan)
                .accessibilityLabel(label)
                .accessibilityValue(Self.clock(minute))
                .accessibilityIdentifier("travelEntry" + id)
            Text(minute == 1_440 ? "24:00" : Self.clock(minute)).font(.footnote.weight(.medium).monospacedDigit()).frame(width: 44, alignment: .trailing)
        }
        .foregroundStyle(TravelInk.plan)
    }

    private var kindChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Self.kinds, id: \.self) { option in
                    Button { choose(option) } label: {
                        Label(option.planName, systemImage: option.symbol).font(.footnote.weight(.medium))
                            .padding(.horizontal, 10).frame(height: TaptionControl.chip)
                            .foregroundStyle(option == kind ? TravelInk.land : TravelInk.plan)
                            .background(option == kind ? TravelInk.plan : TravelInk.planTint, in: Capsule())
                            .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(option == kind ? .isSelected : [])
                    .accessibilityIdentifier("travelEntryKind-\(option.rawValue)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    /// 이름 후보: 이 여행에서 같은 분류로 이미 쓴 이름(최근 것부터 6개). 누르면 이름 칸에 들어간다.
    /// 이동이면 탈것(`vehicles`)을 앞에 둔다: 누르면 이름이 되고 고양이 동작도 그 탈것이 된다.
    static func suggestions(items: [TravelTripItem], tripID: String, kind: TripImportItem.Kind, typed: String, vehicles: [String] = []) -> [String] {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        let first = kind == .transfer ? vehicles.filter { $0 != typed } : []
        var seen = Set(first), result: [String] = []
        for item in items.reversed() where item.tripID == tripID && item.kind == kind.rawValue && item.title != kind.planName && item.title != typed {
            if seen.insert(item.title).inserted { result.append(item.title) }
            if result.count == 6 { break }
        }
        return first + result
    }

    private var suggestions: [String] {
        isEditing ? [] : Self.suggestions(
            items: model.settings.travelTripItems ?? [], tripID: target.tripID, kind: kind, typed: text, vehicles: TravelPlanSpend.vehicles(language)
        )
    }

    private var suggestionChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(suggestions, id: \.self) { title in
                    Button { text = title } label: {
                        Text(title).font(.footnote).lineLimit(1)
                            .padding(.horizontal, 10).frame(height: TaptionControl.chip)
                            .foregroundStyle(TravelInk.plan)
                            .overlay { Capsule().stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
                            .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
    }

    /// 빈칸 `+`의 AI 추천 영역(TUX1215A03): 빈 시간과 앞·뒤 일정 제목만 담아 AI 할 일에 올린다(좌표 없음).
    private var aiRecommendCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").font(.footnote.weight(.semibold)).foregroundStyle(TravelInk.aiText)
                Text(language.text("AI 추천", "AI suggestion")).font(.footnote.weight(.semibold)).foregroundStyle(TravelInk.plan)
                Spacer(minLength: 0)
                Text(Self.clock(startMinute) + "–" + Self.clock(startMinute + duration))
                    .font(.caption.weight(.medium).monospacedDigit()).foregroundStyle(TravelInk.plan.opacity(0.75))
            }
            if let contextLine = aiNeighborLine {
                Text(verbatim: contextLine).font(.caption).foregroundStyle(TravelInk.plan.opacity(0.75)).lineLimit(1)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(TravelQuickEntryAIPlan.Focus.allCases) { option in
                        let picked = aiFocus == option
                        Button { aiFocus = picked ? nil : option } label: {
                            Text(option.label(language)).font(.caption.weight(.medium))
                                .padding(.horizontal, 10).frame(height: TaptionControl.chip)
                                .foregroundStyle(TravelInk.plan)
                                .background(picked ? TravelInk.ai : TravelInk.panel, in: Capsule())
                                .overlay { Capsule().stroke(picked ? TravelInk.aiText.opacity(0.35) : TravelInk.border, lineWidth: TaptionBorder.width) }
                                .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            Button(action: requestAIRecommendation) {
                Label(
                    aiState == .sent ? language.text("AI 할 일에 올렸습니다", "Sent to AI tasks") : language.text("AI에게 추천 맡기기", "Ask AI to suggest"),
                    systemImage: aiState == .sent ? "checkmark.circle.fill" : "sparkles"
                )
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity).frame(height: TaptionControl.primary)
                .foregroundStyle(TravelInk.plan)
                .background(TravelInk.ai, in: Capsule())
                .overlay { Capsule().stroke(TravelInk.aiText.opacity(0.28), lineWidth: TaptionBorder.width) }
            }
            .buttonStyle(.plain)
            .disabled(aiState == .sent)
            .accessibilityIdentifier("travelEntryAIRecommend")
            if aiState == .unavailable {
                Text(language.text("연결된 AI가 없어요. 설정 › AI 연결에서 먼저 이어 주세요.", "No AI connected yet. Connect one in Settings › AI Connection."))
                    .font(.caption).foregroundStyle(TravelInk.actual)
            }
        }
        .padding(12)
        .background(TravelInk.ai.opacity(0.18), in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous).stroke(TravelInk.aiText.opacity(0.28), lineWidth: TaptionBorder.width) }
        .accessibilityIdentifier("travelEntryAICard")
    }

    private var aiNeighborLine: String? {
        switch (target.neighbors.previous, target.neighbors.next) {
        case let (p?, n?): "\(p) → \(n)"
        case let (p?, nil): language.runtimeText("\(p) 다음", "After \(p)")
        case let (nil, n?): language.runtimeText("\(n) 전", "Before \(n)")
        case (nil, nil): nil
        }
    }

    private func requestAIRecommendation() {
        let prompt = TravelQuickEntryAIPlan.prompt(
            dayLabel: target.dayLabel, startMinute: startMinute, duration: duration, neighbors: target.neighbors, focus: aiFocus, language: language
        )
        let day = Self.date(dayKey: target.dayKey, minute: 720, offsetSeconds: target.offsetSeconds)
        if AITaskQueue.enqueue(.other, text: prompt, day: day, context: ["tripId": target.tripID]) {
            aiState = .sent
            onAIRequested()
        } else {
            aiState = .unavailable
        }
    }

    /// 바꾼 직후 뜨는 「저장됨 · 되돌리기」 띠(TUX1215A02).
    private var undoBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(TravelInk.aiText)
            Text(language.text("저장됨", "Saved")).font(.footnote.weight(.medium)).foregroundStyle(TravelInk.plan)
            Spacer(minLength: 0)
            Button { Task { await undoLastEdit() } } label: {
                Label(language.text("되돌리기", "Undo"), systemImage: "arrow.uturn.backward")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).frame(height: TaptionControl.chip)
                    .foregroundStyle(TravelInk.plan)
                    .background(TravelInk.primary.opacity(0.45), in: Capsule())
                    .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
            }
            .buttonStyle(.plain)
            .disabled(isSaving)
            .accessibilityIdentifier("travelEntryUndo")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(TravelInk.panel, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous).stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
        .shadow(color: Color.tpShadow.opacity(0.06), radius: 8, y: 3)
        .padding(.horizontal, 14).padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityIdentifier("travelEntryUndoBanner")
    }

    /// 제목 칸. 「점심 12시 1시간」처럼 쓰면 시각·길이·종류를 읽어 아래에 옮긴다. 리턴으로 저장.
    private var titleField: some View {
        TextField(language.text("이름 (예: 점심 12시 1시간)", "Name (e.g. lunch 12:30 1h)"), text: $text)
            .focused($isTitleFocused)
            .submitLabel(.done)
            .onSubmit {
                if isEditing {
                    Task { await commitAutoSave() }
                } else {
                    Task { await save() }
                }
            }
            .padding(.horizontal, 10).frame(height: 44)
            .background(Color.white, in: RoundedRectangle(cornerRadius: TaptionCorner.medium))
            .overlay { RoundedRectangle(cornerRadius: TaptionCorner.medium).stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
            .accessibilityIdentifier("travelEntryTitle")
    }

    // MARK: 움직임

    private var currentState: TravelQuickEntryUndo.State {
        .init(text: text, kind: kind, startMinute: startMinute, duration: duration, place: place, note: note, colorHex: colorHex, plannedSpend: plannedSpend)
    }

    private static func signature(of state: TravelQuickEntryUndo.State) -> String {
        [state.text, state.kind.rawValue, "\(state.startMinute)", "\(state.duration)", state.place?.name ?? "", state.place.map { "\($0.latitude),\($0.longitude)" } ?? "", state.note, state.colorHex ?? "", state.plannedSpend]
            .joined(separator: "\u{1F}")
    }

    /// 저장할 값을 한 줄로 묶은 것. 고칠 때 바뀌었는지 본다.
    private var signature: String { Self.signature(of: currentState) }

    private func prepare() {
        kind = target.kind
        startMinute = target.startMinute
        place = target.place
        lastSavedPlace = target.place
        note = target.editing?.note ?? ""
        colorHex = target.editing?.colorHex
        plannedSpend = target.editing?.plannedSpendKRW.map { String(Int($0)) } ?? ""
        if let item = target.editing {
            text = item.title == target.kind.planName ? "" : item.title
            duration = max(5, Int(item.end.timeIntervalSince(item.start) / 60))
            isDurationChosen = true
            // 바뀐 값이 옮겨진 다음 차례에 연 순간을 적는다.
            Task { @MainActor in
                let initial = currentState
                undo.begin(initial)
                opened = Self.signature(of: initial)
            }
        } else {
            duration = target.duration ?? TravelQuickEntry.defaultDuration(kind: kind.rawValue)
            isDurationChosen = target.duration != nil
        }
    }

    private func choose(_ option: TripImportItem.Kind) {
        kind = option
        if !isDurationChosen { duration = TravelQuickEntry.defaultDuration(kind: option.rawValue) }
    }

    /// 이름 칸에 쓴 시각·길이·분류를 칩에 옮긴다. 새로 읽힌 값만 옮겨, 손으로 고른 값을 다시 덮지 않는다.
    private func read(_ value: String) {
        let next = TravelQuickEntry.parse(value)
        defer { parsed = next }
        if let minute = next.startMinute, minute != parsed.startMinute { startMinute = minute }
        if let minutes = next.durationMinutes, minutes != parsed.durationMinutes {
            duration = minutes
            isDurationChosen = true
        }
        if let found = next.kind.flatMap(TripImportItem.Kind.init(rawValue:)), next.kind != parsed.kind { choose(found) }
    }

    /// 고치는 중 바뀐 값을 바로 저장하고, 「되돌리기」 하나를 띄운다(TUX1215A02).
    private func commitAutoSave() async {
        guard isEditing, let opened, opened != signature else { return }
        let draft = currentState
        let submitted = Self.signature(of: draft)
        if await saveState(draft, closes: false) {
            self.opened = submitted
            lastSavedPlace = draft.place
            undo.recordSave(draft)
        }
    }

    /// 방금 저장한 변경을 바로 직전 값으로 되돌린다(TUX1215A02).
    private func undoLastEdit() async {
        guard !isSaving, let previous = undo.popUndo() else { return }
        let restoredSignature = Self.signature(of: previous)
        opened = restoredSignature
        text = previous.text
        kind = previous.kind
        startMinute = previous.startMinute
        duration = previous.duration
        place = previous.place
        note = previous.note
        colorHex = previous.colorHex
        plannedSpend = previous.plannedSpend
        if await saveState(previous, closes: false) {
            lastSavedPlace = previous.place
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    /// 판을 내릴 때 대기 중인 변경이 있으면 놓치지 않고 저장하고, 순 변경이 있으면 계획표 되돌리기에 1걸음 남긴다(TUX1215A02).
    private func finishEditingOnDisappear() {
        guard isEditing, !didExitWithAction, let initialItem = target.editing else { return }
        let initialPlace = target.place
        let draft = currentState
        let pendingSave = opened != nil && opened != Self.signature(of: draft)
        let model = self.model, onHistory = self.onHistory, dayKey = target.dayKey, offset = target.offsetSeconds, previousPlace = lastSavedPlace
        if pendingSave {
            Task { @MainActor in
                let title = TravelQuickEntry.parse(draft.text).title
                let start = Self.date(dayKey: dayKey, minute: draft.startMinute, offsetSeconds: offset)
                let end = start.addingTimeInterval(TimeInterval(draft.duration * 60))
                let ok = await TripSharePlanEditor.updateItem(
                    model: model, tripID: initialItem.tripID, itemID: initialItem.itemID, kind: draft.kind, title: title, start: start, end: end,
                    place: draft.place, replacesPlace: draft.place != previousPlace, note: draft.note, style: (draft.colorHex, Double(draft.plannedSpend))
                )
                guard ok, let after = (model.settings.travelTripItems ?? []).first(where: { $0.tripID == initialItem.tripID && $0.itemID == initialItem.itemID }) else { return }
                if after != initialItem || draft.place != initialPlace {
                    onHistory(.edited(before: initialItem, beforePlace: initialPlace, after: after, afterPlace: draft.place))
                }
            }
        } else if undo.hasNetChange, let after = (model.settings.travelTripItems ?? []).first(where: { $0.tripID == initialItem.tripID && $0.itemID == initialItem.itemID }) {
            if after != initialItem || previousPlace != initialPlace {
                onHistory(.edited(before: initialItem, beforePlace: initialPlace, after: after, afterPlace: previousPlace))
            }
        }
    }

    @discardableResult
    private func save(closes: Bool = true) async -> Bool {
        await saveState(currentState, closes: closes)
    }

    @discardableResult
    private func saveState(_ draft: TravelQuickEntryUndo.State, closes: Bool) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        let title = TravelQuickEntry.parse(draft.text).title
        let offsets = newOffsets
        let start = Self.date(dayKey: target.dayKey, minute: draft.startMinute, offsetSeconds: offsets.start)
        // 길이는 실제 비행·이동 시간이다. 끝은 시작에서 그만큼 뒤의 같은 순간이고, 비행이면 도착지 시차로 읽힌다.
        let end = start.addingTimeInterval(TimeInterval(draft.duration * 60))
        if let item = target.editing {
            didFail = !(await TripSharePlanEditor.updateItem(
                model: model, tripID: item.tripID, itemID: item.itemID, kind: draft.kind, title: title, start: start, end: end,
                place: draft.place, replacesPlace: draft.place != lastSavedPlace, note: draft.note, style: (draft.colorHex, Double(draft.plannedSpend))
            ))
        } else {
            let itemID = await TripSharePlanEditor.addItem(
                model: model, tripID: target.tripID, kind: draft.kind, title: title, start: start, end: end, offsetSeconds: offsets.start, endOffsetSeconds: offsets.end, place: draft.place, note: draft.note,
                colorHex: draft.colorHex, plannedSpendKRW: Double(draft.plannedSpend), parentItemID: target.parentItemID
            )
            didFail = itemID == nil
            if let added = (model.settings.travelTripItems ?? []).first(where: { $0.tripID == target.tripID && $0.itemID == itemID }) {
                onHistory(.existence(added, place: draft.place, exists: true))
            }
        }
        // Trip 원본처럼 저장하면 닫힌다. 고치는 중 바로 저장할 때는 열어 둔다.
        if !didFail, closes { dismiss() }
        return !didFail
    }

    /// 같은 종류·이름·길이로 바로 뒤에 하나 더 넣는다.
    private func duplicate() async {
        guard let item = target.editing else { return }
        let length = item.end.timeIntervalSince(item.start)
        let added = await TripSharePlanEditor.addItem(
            model: model, tripID: item.tripID, kind: TripImportItem.Kind(rawValue: item.kind) ?? .other, title: item.title,
            start: item.end, end: item.end.addingTimeInterval(length), offsetSeconds: item.endOffsetSeconds
        )
        didFail = added == nil
        if !didFail {
            didExitWithAction = true
            dismiss()
        }
    }

    private func shiftDay(_ days: Int) async {
        guard let item = target.editing else { return }
        let delta = TimeInterval(days * 86_400)
        // 캘린더 고정 세부가 있으면 먼저 묻고, 「옮기기」면 앱 안에서 모두 옮긴다(대표 결정 2026-11-18).
        let fixed = TravelDayBoard.fixedCount(model: model, tripID: item.tripID, itemID: item.itemID)
        if fixed > 0 {
            fixedQuestion = .init(count: fixed) {
                Task { @MainActor in
                    didFail = !(await model.moveTripItem(tripID: item.tripID, itemID: item.itemID, by: delta, includingFixed: true))
                    if !didFail {
                        didExitWithAction = true
                        dismiss()
                    }
                }
            }
            return
        }
        didFail = !(await TripSharePlanEditor.moveItem(model: model, tripID: item.tripID, itemID: item.itemID, by: delta))
        if !didFail {
            didExitWithAction = true
            dismiss()
        }
    }

    private func remove() async {
        guard let item = target.editing else { return }
        let step = await TripSharePlanEditor.deleteItem(model: model, tripID: item.tripID, itemID: item.itemID)
        didFail = step == nil
        if let step {
            didExitWithAction = true
            onHistory(step)
            dismiss()
        }
    }
}
