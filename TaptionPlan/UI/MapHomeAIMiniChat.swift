import SwiftUI
import TaptionPlanCore

// AIG1122A01 Step 3: 하단 바 가운데 AI 버튼의 미니 채팅.
// - 지도를 가리지 않게 낮은 높이(260pt)로 뜨고, 위로 끌면 크게 펼친다. 뒤 지도는 그대로 만질 수 있다.
// - 열자마자 기기 안 음성 인식(무료)으로 듣고, 말이 1.3초 멈추면 스스로 보낸다. 고유명사는 장소 이름·분류를 힌트로 준다.
// - 서버 `/ai/command`가 확신하면 바로 반영하고 한 줄로 알린다. 모호하면 [적용]/[수정]/[취소] 칩, 여행 가안은 [일정에 가안 넣기].
// - 서버를 못 쓰면(쿼터·키 없음·연결 없음·네트워크) 하던 말을 메모로 저장하는 기기 안 길로 내려간다.
// 메모 아이콘이 사라진 대신 ✏️ 직접 쓰기(메모 편집기)·✏️ 메모로 바로 저장·가계부 칩을 여기에 둔다.

/// 미니 채팅에 보낼 문맥. 장소는 이름만, 시각은 현지 HH:mm(대표 결정 2026-11-22). 좌표 칸이 없다.
enum MapHomeAICommandContext {
    static let recentWindow: TimeInterval = 3 * 3_600
    static let hereWindow: TimeInterval = 15 * 60

    /// 하루 활동(장소 이름 공유 수준에서 만든 것)에서 최근 3시간·오늘 일정·최근 메모만 뽑는다.
    @MainActor
    static func make(day: AssistantActivityDay?, base: AssistantConverse.Context, timeZone: TimeZone, now: Date) -> AssistantCommandGateway.Context {
        var context = AssistantCommandGateway.Context(base: base, tz: timeZone.identifier)
        guard let day else { return context }
        let parse = { (text: String) in AssistantActivityBuilder.Stamp.instantParser.date(from: text) }
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = timeZone
        let hhmm = { (date: Date) -> String in
            let parts = clock.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }
        let since = now.addingTimeInterval(-recentWindow)
        var recent: [(Date, AssistantCommandGateway.Recent)] = []
        for visit in day.visits ?? [] {
            guard let start = parse(visit.start), let end = parse(visit.end), end >= since, start <= now else { continue }
            recent.append((start, .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "visit", placeName: visit.place)))
            if now.timeIntervalSince(end) <= hereWindow { context.placeName = visit.place }
        }
        for move in day.moves ?? [] {
            guard let start = parse(move.start), let end = parse(move.end), end >= since, start <= now else { continue }
            recent.append((start, .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "move", mode: move.mode, placeName: move.to)))
        }
        for record in day.records {
            guard let start = parse(record.start), let end = parse(record.end), end >= since, start <= now else { continue }
            recent.append((start, .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "activity", title: record.category.title)))
        }
        context.recent = recent.sorted { $0.0 < $1.0 }.suffix(12).map(\.1)
        context.schedule = day.plans.prefix(10).map { .init(start: $0.start, end: $0.end, title: $0.title) }
        context.memos = day.memos.suffix(5).map { .init(time: $0.time, text: $0.text) }
        return context
    }

    /// 받아쓰기 힌트: 오늘 장소 이름·분류 이름·일정 제목.
    static func hints(day: AssistantActivityDay?, categories: [String]) -> [String] {
        var words = categories
        if let day {
            words += (day.visits ?? []).map(\.place)
            words += day.plans.map(\.title)
            words += (day.moves ?? []).compactMap(\.to)
        }
        return MapHomeDictation.hints(words)
    }
}

struct MapHomeAIMiniChat: View {
    let model: AppModel
    let language: MapHomeLanguage
    /// ✏️ 직접 쓰기: 시트를 닫고 메모 편집기를 연다.
    var onWriteMemo: () -> Void

    struct Line: Identifiable, Equatable {
        let id = UUID()
        var role: AssistantConverse.Role
        var text: String
    }

    /// 확인을 기다리는 제안.
    struct Pending {
        var original: String
        var question: String
        var batch: AssistantCommandBatch
        var draftTrip: String?
    }

    private struct TripDraft: Identifiable {
        let id = UUID()
        let text: String
    }

    @Environment(\.dismiss) private var dismiss
    @State private var lines: [Line] = []
    @State private var input = ""
    @State private var isSending = false
    @State private var pending: Pending?
    /// 서버를 못 써서 메모로 남길 수 있는 말.
    @State private var fallbackText: String?
    @State private var dictation = MapHomeDictation()
    @State private var tripDraft: TripDraft?
    @State private var day: AssistantActivityDay?
    @FocusState private var inputFocused: Bool

    static let silenceSeconds: TimeInterval = 1.3

    var body: some View {
        VStack(spacing: 8) {
            transcript
            chips
            inputBar
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .task { await prepare() }
        .onDisappear { dictation.stop() }
        .sheet(item: $tripDraft) { draft in
            MapHomeTripImportSheet(model: model, language: language, initialText: draft.text)
        }
    }

    // MARK: 화면

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if lines.isEmpty && pending == nil {
                        Text(language.text("말하거나 적어 주세요. 예: 「아까 거기 주차비 2천 원」, 「내일 3시 치과」",
                                           "Speak or type. e.g. \"2,000 won parking back there\", \"Dentist tomorrow at 3\""))
                            .font(.taptionStyle(.caption))
                            .foregroundStyle(Color.tpSecondary)
                    }
                    ForEach(lines.suffix(3)) { bubble($0) }
                    if isSending { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: lines.count) { _, _ in withAnimation { proxy.scrollTo("end") } }
        }
    }

    private func bubble(_ line: Line) -> some View {
        let mine = line.role == .user
        return HStack {
            if mine { Spacer(minLength: 32) }
            Text(line.text)
                .font(.taptionStyle(.callout))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(mine ? Color.tpAccent.opacity(0.18) : Color.tpSurface, in: RoundedRectangle(cornerRadius: 12))
                .lineLimit(4)
            if !mine { Spacer(minLength: 32) }
        }
    }

    /// 확인 칩 또는 기본 칩(직접 쓰기·가계부).
    @ViewBuilder private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let pending {
                    if !pending.batch.commands.isEmpty {
                        chip(language.text("적용", "Apply"), "checkmark", prominent: true) { apply(pending) }
                    }
                    if let trip = pending.draftTrip {
                        chip(language.text("일정에 가안 넣기", "Add draft to plan"), "airplane", prominent: pending.batch.commands.isEmpty) {
                            tripDraft = TripDraft(text: trip)
                            self.pending = nil
                        }
                    }
                    chip(language.text("수정", "Edit"), "pencil") {
                        input = pending.original
                        self.pending = nil
                        inputFocused = true
                    }
                    chip(language.text("취소", "Cancel"), "xmark") {
                        self.pending = nil
                        say(language.text("넣지 않았어요.", "Nothing was added."))
                    }
                } else if let fallbackText {
                    chip(language.text("메모로 저장", "Save as memo"), "square.and.pencil", prominent: true) { saveMemo(fallbackText) }
                    chip(language.text("직접 쓰기", "Write"), "pencil.line") { writeMemo() }
                } else {
                    chip(language.text("직접 쓰기", "Write"), "pencil.line") { writeMemo() }
                    chip(language.text("가계부", "Ledger"), "wonsign.circle") {
                        dismiss()
                        LedgerPresenter.shared.isPresented = true
                    }
                }
            }
        }
    }

    private func chip(_ title: String, _ icon: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.taptionStyle(.caption, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(prominent ? Color.white : Color.tpInk)
                .background(prominent ? Color.tpAccent : Color.tpSurface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            Button {
                if dictation.isListening { dictation.stop() } else { listen() }
            } label: {
                Image(systemName: dictation.isListening ? "waveform.circle.fill" : "mic.circle.fill")
                    .font(.title2)
                    .foregroundStyle(dictation.isListening ? Color.red : Color.tpAccent)
                    .symbolEffect(.pulse, isActive: dictation.isListening)
            }
            .accessibilityLabel(dictation.isListening ? language.text("말하기 멈추기", "Stop speaking") : language.text("말하기", "Speak"))
            TextField(dictation.isListening ? language.text("듣고 있어요…", "Listening…") : language.text("무엇을 할까요?", "What should I do?"),
                      text: $input, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                .onChange(of: inputFocused) { _, focused in if focused, dictation.isListening { dictation.stop() } }
            Button { saveMemo(input) } label: { Image(systemName: "square.and.pencil").font(.title3) }
                .disabled(trimmed(input).isEmpty)
                .accessibilityLabel(language.text("메모로 바로 저장", "Save as memo now"))
            Button { send() } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                .disabled(isSending || trimmed(input).isEmpty)
                .accessibilityLabel(language.text("보내기", "Send"))
        }
    }

    // MARK: 흐름

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var serverReady: Bool { TripRelay.host != nil && AssistantRegistration.isReady(.live) }

    private var categoryNames: [(id: String, name: String)] {
        model.snapshot.categories.filter { !$0.isHidden }.prefix(30).map { (id: $0.id, name: $0.name) }
    }

    private func prepare() async {
        let now = Date.now
        let calendar = Calendar.current
        // 장소 이름은 「장소 이름까지 공유」를 고른 사람에게서만 보낸다. 끄면 아무 문맥도 보내지 않는다.
        let level = AssistantShareLevel.current(.standard)
        if level != .off, let input = await model.assistantActivityInput(for: now, now: now, calendar: calendar) {
            day = AssistantActivityBuilder.make(input, level: level)
        }
        dictation.contextualStrings = MapHomeAICommandContext.hints(day: day, categories: categoryNames.map(\.name))
        dictation.silenceAutoStop = Self.silenceSeconds
        dictation.onPartial = { input = $0 }
        dictation.onTranscribed = { text in
            input = text
            send()
        }
        // 대화에는 녹음 파일이 필요 없다. 글자만 쓰고 바로 지운다.
        dictation.onRecorded = { try? FileManager.default.removeItem(at: $0) }
        // 기본은 말하기다. 권한이 없으면 글자 입력으로 둔다.
        if !MapHomeDictation.isPermissionDenied { listen() } else { inputFocused = true }
    }

    private func listen() {
        Task {
            await dictation.start(localeIdentifier: MapHomeDictation.speechLocaleIdentifier())
            if let error = dictation.errorMessage { say(error) }
        }
    }

    private func say(_ text: String) { lines.append(Line(role: .assistant, text: text)) }

    private func send() {
        let text = trimmed(input)
        guard !text.isEmpty, !isSending else { return }
        if dictation.isListening { dictation.stop() }
        let turns = lines.suffix(AssistantCommandGateway.maxTurns).map { AssistantCommandGateway.Turn(role: $0.role, text: $0.text) }
        lines.append(Line(role: .user, text: text))
        input = ""
        pending = nil
        fallbackText = nil
        // 「메모: …」는 모델 없이 바로 메모로 남긴다.
        if case .quickMemo(let body) = AssistantConverseRouter.intent(text, isFirstTurn: true) {
            saveMemo(body)
            return
        }
        guard serverReady else {
            offerMemo(text, because: .notConnected)
            return
        }
        isSending = true
        Task { @MainActor in
            defer { isSending = false }
            var base = AssistantConverse.Context.now(language: language == .english ? "en" : "ko")
            base.categories = categoryNames
            let context = MapHomeAICommandContext.make(day: day, base: base, timeZone: .current, now: .now)
            switch await AssistantCommandGateway.send(text: text, turns: Array(turns), context: context, env: .live) {
            case .success(let result): await handle(result, original: text)
            case .failure(let failure):
                if failure.fallsBackOnDevice { offerMemo(text, because: failure) } else { say(message(for: failure)) }
            }
        }
    }

    private func handle(_ result: AssistantCommandGateway.Result, original: String) async {
        var batch = AssistantCommandParser.parse(result.commandsJSON) ?? AssistantCommandBatch(commands: [], invalidIDs: [])
        batch = AssistantCommandBatch(commands: batch.commands.map { var command = $0; command.source = "ai_command"; return command }, invalidIDs: [])
        switch result.execution {
        case .auto where !batch.commands.isEmpty && result.draftTripJSON == nil:
            let notice = await applied(batch)
            say(notice ?? (result.reply.isEmpty ? language.text("넣었어요.", "Done.") : result.reply))
        case .none:
            say(result.reply.isEmpty ? language.text("알겠어요.", "Got it.") : result.reply)
        default:
            let question = result.confirmText ?? result.reply
            say(question.isEmpty ? language.text("이대로 넣을까요?", "Add this?") : question)
            pending = Pending(original: original, question: question, batch: batch, draftTrip: result.draftTripJSON)
        }
    }

    private func apply(_ pending: Pending) {
        self.pending = nil
        Task { @MainActor in
            say(await applied(pending.batch) ?? language.text("지금은 반영할 수 없어요. 잠시 뒤 다시 해 주세요.", "Can't apply right now. Try again shortly."))
            if let trip = pending.draftTrip { tripDraft = TripDraft(text: trip) }
        }
    }

    /// 「AI가 한 일」에 남겨 하나씩 되돌릴 수 있게 장부를 쓴다. 큐에서 온 명령이 아니므로 서버 결과 보내기에서는 뺀다.
    private func applied(_ batch: AssistantCommandBatch) async -> String? {
        guard !batch.commands.isEmpty else { return nil }
        let journal = AssistantCommandJournal(defaults: .standard)
        let outcome = await model.applyAssistantCommands(batch, journal: journal)
        journal.delivered(batch.commands.map(\.id))
        return outcome?.notice(language)
    }

    /// 서버를 못 쓸 때: 하던 말을 메모로 남길 수 있게 한다(기기 안 처리).
    private func offerMemo(_ text: String, because failure: AssistantCommandGateway.Failure) {
        fallbackText = text
        say(message(for: failure) + " " + language.text("메모로 남겨 둘까요?", "Save it as a memo?"))
    }

    private func saveMemo(_ raw: String) {
        let text = trimmed(raw)
        guard !text.isEmpty else { return }
        if dictation.isListening { dictation.stop() }
        input = ""
        fallbackText = nil
        let command = AssistantCommand(id: "app-\(UUID().uuidString.prefix(12))", action: .addMemo(text: text, at: .now), source: "app")
        Task { @MainActor in
            say(await applied(AssistantCommandBatch(commands: [command], invalidIDs: [])) ?? language.text("메모로 남겼어요.", "Saved as a memo."))
        }
    }

    private func writeMemo() {
        dictation.stop()
        dismiss()
        onWriteMemo()
    }

    private func message(for failure: AssistantCommandGateway.Failure) -> String {
        switch failure {
        case .notConnected: language.text("AI 연결이 아직 없어요.", "No AI connection yet.")
        case .quotaExceeded: language.text("오늘 쓸 수 있는 AI를 다 썼어요.", "You've used today's AI.")
        case .unavailable: language.text("서버 AI가 아직 켜져 있지 않아요.", "The server AI isn't on yet.")
        case .limited: language.text("AI가 바빠요.", "The AI is busy.")
        case .duplicate: language.text("이미 보낸 말이에요.", "Already sent.")
        case .rejected: language.text("너무 길어요. 짧게 나눠 말해 주세요.", "Too long. Please say it in shorter parts.")
        case .network: language.text("인터넷 연결을 확인해 주세요.", "Check your internet connection.")
        case .server: language.text("AI가 답하지 못했어요.", "The AI couldn't answer.")
        }
    }
}
