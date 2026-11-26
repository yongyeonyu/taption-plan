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
    static let hereWindow: TimeInterval = 15 * 60
    /// 이보다 짧은 이동은 싣지 않는다(브리지 20261123-1805: 오늘 전체 중 큰 덩어리만).
    static let shortMove: TimeInterval = 5 * 60

    /// 하루 활동(장소 이름 공유 수준에서 만든 것)에서 오늘 0시부터 지금까지의 큰 덩어리(최대 30개)·오늘 일정·최근 메모를 뽑는다.
    /// 예전에는 최근 3시간만 보내 「오늘 어디 갔지?」에 오전 기록이 빠졌다(RQY1123A01).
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
        let since = clock.startOfDay(for: now)
        var recent: [(Date, TimeInterval, AssistantCommandGateway.Recent)] = []
        for visit in day.visits ?? [] {
            guard let start = parse(visit.start), let end = parse(visit.end), end >= since, start <= now else { continue }
            recent.append((start, min(end, now).timeIntervalSince(max(start, since)), .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "visit", placeName: visit.place)))
            if now.timeIntervalSince(end) <= hereWindow { context.placeName = visit.place }
        }
        for move in day.moves ?? [] {
            guard let start = parse(move.start), let end = parse(move.end), end >= since, start <= now,
                  end.timeIntervalSince(start) >= shortMove else { continue }
            recent.append((start, min(end, now).timeIntervalSince(max(start, since)), .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "move", mode: move.mode, placeName: move.to)))
        }
        for record in day.records {
            guard let start = parse(record.start), let end = parse(record.end), end >= since, start <= now else { continue }
            recent.append((start, min(end, now).timeIntervalSince(max(start, since)), .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "activity", title: record.category.title)))
        }
        context.recent = trimmed(recent, limit: AssistantCommandGateway.maxRecent)
        context.schedule = day.plans.prefix(10).map { .init(start: $0.start, end: $0.end, title: $0.title) }
        context.memos = day.memos.suffix(5).map { .init(time: $0.time, text: $0.text) }
        context.todaySummary = summary(day)
        return context
    }

    /// 상한을 넘으면 오래된 것(오전)이 아니라 짧은 덩어리부터 뺀다. 하루 전체가 남고 시간순으로 보낸다.
    static func trimmed(_ items: [(Date, TimeInterval, AssistantCommandGateway.Recent)], limit: Int) -> [AssistantCommandGateway.Recent] {
        let kept = items.count > limit
            ? Array(items.enumerated().sorted { $0.element.1 == $1.element.1 ? $0.offset > $1.offset : $0.element.1 > $1.element.1 }.prefix(limit).map(\.element))
            : items
        return kept.sorted { $0.0 < $1.0 }.map(\.2)
    }

    /// 오늘 요약(브리지 20261123-1810): 대분류 시간·걸음·수면·수입·지출. 숫자와 대분류 이름만.
    static func summary(_ day: AssistantActivityDay) -> AssistantDaySummary? {
        let expenses = day.expenses ?? []
        let sum = { (kind: String) -> Int? in
            let rows = expenses.filter { $0.kind == kind }.compactMap { $0.amountKRW ?? ($0.currency == "KRW" ? $0.amount : nil) }
            return rows.isEmpty ? nil : Int(rows.reduce(0, +).rounded())
        }
        let sleep = (day.sleep ?? []).map(\.minutes).reduce(0, +)
        let summary = AssistantDaySummary(
            steps: day.summary.steps,
            incomeKRW: sum("income"),
            expenseKRW: sum("expense"),
            sleepMinutes: sleep > 0 ? sleep : nil,
            categories: day.summary.categories.filter { $0.minutes > 0 }.sorted { $0.minutes > $1.minutes }
                .map { .init(id: $0.id, title: $0.title, minutes: $0.minutes) }
        )
        return summary.isEmpty ? nil : summary
    }

    /// 앱이 이미 가진 오늘 날씨(시간 막대에 그리는 것)를 AI용 요약으로. 좌표·장소 이름은 넣지 않는다.
    /// 지금 값은 지금 이전의 마지막 값(없으면 가장 가까운 값), 최저·최고는 오늘 값 전체, 강수확률은 지금부터 오늘 끝까지의 최댓값,
    /// 시간별은 지금 이후 시각마다 하나씩 6칸까지.
    static func weather(_ contexts: [WeatherContext], timeZone: TimeZone, now: Date) -> AssistantCommandGateway.Weather? {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = timeZone
        let today = contexts.filter { clock.isDate($0.observedAt, inSameDayAs: now) && $0.temperatureCelsius.isFinite }
            .sorted { $0.observedAt < $1.observedAt }
        guard !today.isEmpty else { return nil }
        let hhmm = { (date: Date) -> String in
            let parts = clock.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }
        let current = today.last { $0.observedAt <= now } ?? today.min { abs($0.observedAt.timeIntervalSince(now)) < abs($1.observedAt.timeIntervalSince(now)) }
        let temps = today.map(\.temperatureCelsius)
        let ahead = today.filter { $0.observedAt >= now.addingTimeInterval(-1_800) }
        let chances = (ahead.isEmpty ? [current].compactMap { $0 } : ahead).compactMap(\.precipitationChance)
        var seenHours = Set<Int>()
        var hours: [AssistantCommandGateway.Weather.Hour] = []
        for item in ahead where item.observedAt > now {
            let hour = clock.component(.hour, from: item.observedAt)
            guard seenHours.insert(hour).inserted else { continue }
            hours.append(.init(time: hhmm(item.observedAt), tempC: item.temperatureCelsius, condition: item.condition, precipChance: item.precipitationChance))
            if hours.count == 6 { break }
        }
        return AssistantCommandGateway.Weather(
            tempC: current?.temperatureCelsius, condition: current?.condition, minC: temps.min(), maxC: temps.max(),
            precipChance: chances.max(), observedAt: current.map { hhmm($0.observedAt) }, hourlySummary: hours
        )
    }

    /// 연결 AI 작업 큐용 문맥(글자 사전). 서버 큐 문맥은 2,000자까지라 칸마다 짧게 줄인다. 좌표는 없다.
    static func taskContext(_ context: AssistantCommandGateway.Context) -> [String: String] {
        var out: [String: String] = ["today": context.base.today, "timeZone": context.tz]
        if let place = context.placeName { out["placeName"] = String(place.prefix(60)) }
        let join = { (rows: [String], max: Int) in String(rows.joined(separator: "; ").prefix(max)) }
        let recent = context.recent.map { [$0.start + ($0.end.map { "-" + $0 } ?? ""), $0.kind, $0.mode, $0.placeName, $0.title].compactMap { $0 }.joined(separator: " ") }
        if !recent.isEmpty { out["recent"] = join(recent, 400) }
        let schedule = context.schedule.map { "\($0.start) \($0.title)" }
        if !schedule.isEmpty { out["schedule"] = join(schedule, 400) }
        let memos = context.memos.map { [$0.time, String($0.text.prefix(80))].compactMap { $0 }.joined(separator: " ") }
        if !memos.isEmpty { out["memos"] = join(memos, 300) }
        if let weather = context.weather {
            let degrees = { (value: Double?) in value.map { String(format: "%.0f°C", $0) } }
            var parts: [String] = []
            if let now = degrees(weather.tempC) { parts.append("now " + now + (weather.condition.map { " " + $0 } ?? "")) }
            if let low = degrees(weather.minC), let high = degrees(weather.maxC) { parts.append("today \(low)~\(high)") }
            if let chance = weather.precipChance { parts.append("rain \(Int((chance * 100).rounded()))%") }
            let hours = weather.hourlySummary.map { [$0.time, degrees($0.tempC), $0.condition, $0.precipChance.map { "\(Int(($0 * 100).rounded()))%" }].compactMap { $0 }.joined(separator: " ") }
            if !hours.isEmpty { parts.append("hourly " + hours.joined(separator: ", ")) }
            if !parts.isEmpty { out["weather"] = join(parts, 400) }
        }
        return out
    }

    /// 받아쓰기 힌트: 오늘 장소 이름·분류 이름·일정 제목.
    /// 받아쓰기가 자주 틀리는 앱 고유어(AIG1126A01 [20]).
    static let appWords = ["가계부", "메모", "일정", "여행 가안", "화랑이", "춘향이", "윤복이", "BOKKI", "복희"]

    /// 받아쓰기 힌트(최대 100개): 앱 고유어 → 분류 → 오늘 기록 → 자주 가는 곳 20 → 자주 쓰는 가게 50 순서.
    static func hints(day: AssistantActivityDay?, categories: [String], places: [String] = [], merchants: [String] = []) -> [String] {
        var words = appWords + categories
        if let day {
            words += (day.visits ?? []).map(\.place)
            words += day.plans.map(\.title)
            words += (day.moves ?? []).compactMap(\.to)
        }
        words += frequent(places, limit: 20) + frequent(merchants, limit: 50)
        return MapHomeDictation.hints(words)
    }

    /// 자주 나온 이름부터(같으면 가나다). 빈 이름·숫자가 네 자리 넘게 든 이름(번호·주소 꼴)은 뺀다.
    static func frequent(_ names: [String], limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.range(of: #"\d{4,}"#, options: .regularExpression) == nil else { continue }
            counts[trimmed, default: 0] += 1
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    /// 지금 앱이 가진 장소·가계부에서 힌트를 만든다(최근 가계부 2,000건).
    @MainActor
    static func hints(day: AssistantActivityDay?, categories: [String], model: AppModel) -> [String] {
        hints(day: day, categories: categories, places: model.snapshot.places.map(\.displayName),
              merchants: LedgerBook.shared.entries.suffix(2_000).map(\.title))
    }
}

struct MapHomeAIMiniChat: View {
    let model: AppModel
    let language: MapHomeLanguage
    /// 상단 통합 검색에서 넘어온 질문. 있으면 듣지 않고 바로 보낸다.
    var initialText: String? = nil
    /// ✏️ 직접 쓰기: 시트를 닫고 메모 편집기를 연다.
    var onWriteMemo: () -> Void
    /// 📝 메모 작성: 지금 위치·시간으로 바로 메모를 남긴다(나중에 지도·메모에서 고친다). 위치를 모르면 false.
    var onQuickMemo: () -> Bool = { false }
    /// 그 글로 지금 위치·진행 중 활동에 메모를 남긴다(위치를 모르면 false, 그때는 시각만 있는 메모로 남긴다).
    var onMemoHere: (String) -> Bool = { _ in false }
    /// AI가 「내 기록」 검색을 골랐다: 시트를 닫고 상단 통합 검색을 그 말로 연다(기기 안에서 찾는다).
    var onSearch: (String) -> Void = { _ in }
    /// 검색 결과 장소를 지도에 핀으로 띄운다(시트는 낮게 내려 지도가 보이게).
    var onShowPlace: (AssistantCommandGateway.Search.Place) -> Void = { _ in }
    /// 연결한 AI가 없을 때 「AI 연결하기」: 시트를 닫고 AI 연결 화면을 연다.
    var onOpenAIConnections: () -> Void = {}

    /// 미니 채팅에서 고를 수 있는 연결 AI(수정 가능 연결만: 일을 맡고 끝낼 수 있다).
    struct Connection: Identifiable, Equatable {
        let id: String
        let name: String
    }

    /// 대화 한 줄. 기기에 남겨 다음에 열어도 이어진다(MCH1123A01).
    struct Line: Identifiable, Equatable, Codable {
        var id = UUID()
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
    /// 쌓인 대화. 열 때 기기에 남긴 것을 읽고, 바뀔 때마다 다시 적는다(MCH1123A01).
    @State private var lines: [Line] = MapHomeAIMiniChatStore.lines()
    @State private var input = ""
    @State private var isSending = false
    @State private var pending: Pending?
    /// [수정]으로 고치기 전 답의 지출들. 고친 답의 분류가 다르면 오답 노트로 알린다(학습 동의한 때만, Step 5).
    @State private var correctingFrom: [AssistantLearningFeed.Expense]?
    /// 서버를 못 써서 메모로 남길 수 있는 말.
    @State private var fallbackText: String?
    @State private var dictation = MapHomeDictation()
    /// 말로 한 것이 처리되지 않고 곧바로 다시 말한 짝(학습 동의한 때만 오답 노트, AIG1126A01 [28]). `fromVoice`는 지금 보내는 말이 받아쓰기에서 왔는지.
    @State private var voiceRetry = AssistantLearningFeed.VoiceRetry()
    @State private var fromVoice = false
    /// 마이크를 꾹 눌러 듣기 시작했는지(떼면 멈추고 보낸다).
    @State private var heldMic = false
    @State private var tripDraft: TripDraft?
    /// 서버가 찾아 준 장소(places·trip_pack).
    @State private var foundPlaces: AssistantCommandGateway.Search?
    /// 기기 안에서 답한 기록 질문의 낱말. [검색 결과 보기]로 상단 검색을 연다(RQY1123A01).
    @State private var recordSearch: String?
    /// 기록 질문에서 기기가 찾은 원본(AIG1126A01 [14]).
    @State private var recordCards: AssistantRecordResult?
    /// 고른 AI. 빈 값이면 기본 AI(서버 Bedrock/Azure), 아니면 연결 id.
    @AppStorage("miniChatAITarget") private var aiTarget = ""
    @State private var connections: [Connection] = []
    /// 연결 AI에게 맡기고 답을 기다리는 일: 작업 id → 연결 이름. 닫아도 남아 다음에 열 때 답을 이어 보인다(MCH1123A02).
    @State private var handedOff: [String: String] = MapHomeAIMiniChatStore.handOffs()
    /// 채팅이 열려 있는 동안 맡긴 일을 확인하는 작업. 닫으면 멈춘다.
    @State private var handOffWatcher: Task<Void, Never>?
    @State private var day: AssistantActivityDay?
    /// 첫 서버 AI 사용 동의를 기다리는 말.
    @State private var consentText: String?
    /// 서버 AI를 거절한 사람에게 [서버 AI 켜기] 칩을 보인다.
    @State private var offersConsent = false
    /// 기기에서 못 한 말. 사용자가 [서버 AI로 물어보기]를 눌렀을 때만 서버로 보낸다(QTA1124A01 5-2, 자동 승격 없음).
    @State private var askServerText: String?
    /// 체험 종료(`pro_required`) 뒤 기기에서 되는 대체 동작 칩(5-4).
    @State private var offersOnDeviceActions = false
    @FocusState private var inputFocused: Bool

    static let silenceSeconds: TimeInterval = 1.3
    /// 미니 채팅을 한 번 열 때 서버로 이어 보낼 맡긴 말의 수.
    static let offlineBatch = 5
    private var offlineQueue: AssistantCommandOfflineQueue { AssistantCommandOfflineQueue() }

    var body: some View {
        VStack(spacing: 8) {
            if !lines.isEmpty { header }
            transcript
            chips
            // QTA1124A01 9-2: 입력 바는 그대로 두고 그 위에 남은 주간 서버 AI 한 줄만.
            ServerAIQuotaLine(language: language)
            inputBar
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .task {
            await resumeHandOffs()
            await prepare()
        }
        // 열어 둔 채 연결이 돌아오면 맡겨 둔 말을 바로 이어서 처리한다(AIG1126A01 [25]).
        .task {
            for await _ in AssistantNetworkReturn.stream() where !offlineQueue.items().isEmpty {
                await processOfflineQueue(base: base(), consent: AssistantAIConsent.current())
            }
        }
        .onDisappear {
            dictation.stop()
            handOffWatcher?.cancel()
            handOffWatcher = nil
        }
        .onChange(of: lines) { _, new in MapHomeAIMiniChatStore.saveLines(new) }
        .onChange(of: handedOff) { _, new in MapHomeAIMiniChatStore.saveHandOffs(new) }
        .sheet(item: $tripDraft) { draft in
            MapHomeTripImportSheet(model: model, language: language, initialText: draft.text)
        }
        .sheet(isPresented: Binding(get: { consentText != nil }, set: { if !$0 { consentText = nil } })) {
            MapHomeAIConsentSheet(language: language) { learning in
                AssistantAIConsent.accept(learning: learning)
                let text = consentText
                consentText = nil
                offersConsent = false
                if let text { input = text; send() }
            } onDecline: {
                AssistantAIConsent.decline()
                let text = consentText
                consentText = nil
                if let text { declinedCloud(text) }
            }
            .presentationDetents([.large])
            .interactiveDismissDisabled()
        }
    }

    // MARK: 화면

    /// 쌓인 대화를 지우는 단추(MCH1123A01). 대화가 있을 때만 보인다. 맡긴 일의 답은 계속 기다린다.
    private var header: some View {
        HStack {
            Spacer(minLength: 0)
            Button(action: clearConversation) {
                Label(language.text("대화 삭제", "Clear"), systemImage: "trash")
                    .font(.taptionStyle(.caption, weight: .semibold))
                    .foregroundStyle(Color.tpSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mini-chat-clear")
        }
    }

    private func clearConversation() {
        lines = []
        foundPlaces = nil
        pending = nil
        fallbackText = nil
        askServerText = nil
        offersOnDeviceActions = false
        MapHomeAIMiniChatStore.saveLines([])
        // 설정 파일(AppSettingsFile)은 백그라운드로 갈 때만 적힌다. 그 전에 앱이 꺼지면 지운 대화가 켤 때 되살아나므로 바로 적는다.
        AppSettingsFile.save()
    }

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
                    ForEach(lines) { bubble($0) }
                    // 여행 가안은 넣기 전에 날짜별로 미리 본다(AIG1126A01 [16]).
                    if let trip = pending?.draftTrip { MapHomeAITripDraftPreview(text: trip, language: language) }
                    if let foundPlaces { placeResults(foundPlaces) }
                    if let recordCards, !recordCards.items.isEmpty {
                        MapHomeAIRecordCards(items: recordCards.items, total: recordCards.total, language: language) { onSearch($0) }
                    }
                    if let recordSearch {
                        chip(language.text("검색 결과 보기", "Show search results"), "magnifyingglass") { onSearch(recordSearch) }
                    }
                    if isSending { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // 열 때는 맨 아래(가장 최근 말)에서 시작하고, 새 말이 오면 따라 내려간다.
            .defaultScrollAnchor(.bottom)
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: lines.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
        }
    }

    /// 서버가 찾은 장소 카드: [지도]로 핀을 띄우고 [일정]으로 다음 정시 1시간 일정을 제안한다(확인 뒤 반영).
    @ViewBuilder private func placeResults(_ search: AssistantCommandGateway.Search) -> some View {
        if search.results.isEmpty {
            chip(language.text("지도 검색에서 「\(search.query)」 찾기", "Search the map for \"\(search.query)\""), "magnifyingglass", prominent: true) {
                foundPlaces = nil
                onSearch(search.query)
            }
        } else {
            ForEach(search.results.prefix(5)) { place in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).font(.taptionStyle(.callout)).foregroundStyle(Color.tpInk).lineLimit(1)
                        if let detail = [place.address, place.category].compactMap({ $0 }).first {
                            Text(detail).font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if place.latitude != nil {
                        chip(language.text("지도", "Map"), "map") { onShowPlace(place) }
                    }
                    chip(language.text("일정", "Plan"), "calendar.badge.plus") { proposePlan(place) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    /// 장소를 다음 정시부터 1시간 일정으로 제안한다. 바로 넣지 않고 [적용]을 받는다.
    private func proposePlan(_ place: AssistantCommandGateway.Search.Place) {
        let start = Self.nextHour(after: .now)
        let command = AssistantCommand(id: "app-\(UUID().uuidString.prefix(12))", action: .addSchedule(title: place.name, start: start, end: start.addingTimeInterval(3_600), note: place.address),
                                       source: "ai_command")
        let question = language.text("「\(place.name)」을 \(start.formatted(date: .omitted, time: .shortened))부터 1시간 일정으로 넣을까요?",
                                     "Add \"\(place.name)\" as a 1-hour plan from \(start.formatted(date: .omitted, time: .shortened))?")
        say(question)
        pending = Pending(original: place.name, question: question, batch: AssistantCommandBatch(commands: [command], invalidIDs: []), draftTrip: nil)
    }

    static func nextHour(after date: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let hour = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        return hour.addingTimeInterval(3_600)
    }

    private func bubble(_ line: Line) -> some View {
        let mine = line.role == .user
        return HStack {
            if mine { Spacer(minLength: 32) }
            Text(line.text)
                .font(.taptionStyle(.callout))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                // 긴 답도 자르지 않고 다 보인다(MCH1123A04, 대표 지시 2026-11-23). 세로로 늘고 대화 칸이 스크롤된다.
                .fixedSize(horizontal: false, vertical: true)
                .background(mine ? Color.tpAccent.opacity(0.18) : Color.tpSurface, in: RoundedRectangle(cornerRadius: 12))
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
                        let expenses = AssistantLearningFeed.expenses(pending.batch)
                        correctingFrom = expenses.isEmpty ? nil : expenses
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
                    // 서버 AI가 못 받았을 때: 연결해 둔 AI에게 맡긴다(여러 개면 고른다).
                    if connections.count == 1, let only = connections.first {
                        chip(language.text("\(only.name)에게 맡기기", "Hand to \(only.name)"), "arrowshape.turn.up.right") { handOff(fallbackText, to: only) }
                    } else if connections.count > 1 {
                        Menu {
                            ForEach(connections) { connection in
                                Button(connection.name) { handOff(fallbackText, to: connection) }
                            }
                        } label: {
                            Label(language.text("외부 AI에게 맡기기", "Hand to your AI"), systemImage: "arrowshape.turn.up.right")
                                .font(.taptionStyle(.caption))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.tpSurface, in: Capsule())
                        }
                    }
                    if offersOnDeviceActions { onDeviceActionChips }
                    if let askServerText, serverReady, AssistantAIConsent.current().cloud {
                        chip(language.text("서버 AI로 물어보기", "Ask server AI"), "sparkles") {
                            self.askServerText = nil
                            self.fallbackText = nil
                            askServer(askServerText, turns: turns(before: askServerText))
                        }
                    }
                    if offersConsent {
                        chip(language.text("서버 AI 켜기", "Turn on server AI"), "sparkles") {
                            self.fallbackText = nil
                            consentText = fallbackText
                        }
                    }
                    chip(language.text("직접 쓰기", "Write"), "pencil.line") { writeMemo() }
                } else {
                    chip(language.text("직접 쓰기", "Write"), "pencil.line") { writeMemo() }
                    chip(language.text("메모 작성", "Quick memo"), "note.text.badge.plus") { quickMemo() }
                    chip(language.text("가계부", "Ledger"), "wonsign.circle") {
                        dismiss()
                        LedgerPresenter.shared.isPresented = true
                    }
                }
            }
        }
    }

    /// 5-4: 「기기에서 해 드릴 수 있는 건 이거예요」. 기기에서 되는 것만 둔다.
    @ViewBuilder private var onDeviceActionChips: some View {
        chip(language.text("지출 기록", "Log expense"), "wonsign.circle") {
            leaveFallback()
            say(language.text("「커피 4500원」처럼 말하거나 적어 주세요.", "Say or type something like \"coffee 4,500 won\"."))
            inputFocused = true
        }
        chip(language.text("일정 추가", "Add plan"), "calendar.badge.plus") {
            leaveFallback()
            say(language.text("「내일 3시 치과 일정」처럼 말하거나 적어 주세요.", "Say or type something like \"dentist plan tomorrow at 3\"."))
            inputFocused = true
        }
        chip(language.text("오늘 요약", "Today's summary"), "text.alignleft") {
            leaveFallback()
            let title = language.text("오늘 요약", "Today's summary")
            lines.append(Line(role: .user, text: title))
            runOnDevice(title, reason: .shortSummary)
        }
    }

    private func leaveFallback() {
        fallbackText = nil
        askServerText = nil
        offersOnDeviceActions = false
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
                // 꾹 눌러 말한 뒤 뗀 것은 이미 끝냈다. 손을 뗄 때 오는 누름을 한 번 무시한다.
                if heldMic { heldMic = false; return }
                if dictation.isListening { dictation.stop() } else { listen() }
            } label: {
                Image(systemName: dictation.isListening ? "waveform.circle.fill" : "mic.circle.fill")
                    .font(.title2)
                    .foregroundStyle(dictation.isListening ? Color.red : Color.tpAccent)
                    .symbolEffect(.pulse, isActive: dictation.isListening)
            }
            // AIG1126A01 [19]: 꾹 누르고 말하다 떼면 바로 보낸다(떼면 받아쓰기가 끝나 마지막 글이 보내진다).
            .onLongPressGesture(minimumDuration: 0.35) {
                guard !dictation.isListening else { return }
                heldMic = true
                listen()
            } onPressingChanged: { pressing in
                guard !pressing, heldMic else { return }
                if dictation.isListening { dictation.stop() }
                // 손을 뗄 때 단추 누름이 오지 않는 경우도 있어 잠시 뒤 표시를 지운다.
                Task { @MainActor in try? await Task.sleep(for: .milliseconds(400)); heldMic = false }
            }
            .accessibilityLabel(dictation.isListening ? language.text("말하기 멈추기", "Stop speaking") : language.text("말하기", "Speak"))
            .accessibilityHint(language.text("누르면 듣기 시작, 꾹 누르고 말하다 떼면 바로 보내요", "Tap to listen, or hold, speak and release to send"))
            // AIC1123A01(대표 2026-11-23): AI 고르기는 마이크 오른쪽 작은 알약, 보내기는 키보드 엔터.
            aiPicker
            TextField(dictation.isListening ? language.text("듣고 있어요…", "Listening…") : language.text("무엇을 할까요?", "What should I do?"),
                      text: $input, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { send() }
                // 여러 줄 입력칸은 엔터가 줄바꿈으로 들어와 onSubmit이 불리지 않는다. 끝에 엔터 하나가 들어오면 보내기로 읽는다.
                .onChange(of: input) { old, new in
                    if let text = Self.returnPressed(old: old, new: new) {
                        input = text
                        send()
                    }
                }
                .onChange(of: inputFocused) { _, focused in if focused, dictation.isListening { dictation.stop() } }
            Button { saveMemo(input) } label: { Image(systemName: "square.and.pencil").font(.title3) }
                .disabled(trimmed(input).isEmpty)
                .accessibilityLabel(language.text("메모로 바로 저장", "Save as memo now"))
            // 키보드가 없을 때(말하기로 채운 뒤)만 보내기 단추를 둔다.
            if !inputFocused, !trimmed(input).isEmpty {
                Button { send() } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                    .disabled(isSending)
                    .accessibilityLabel(language.text("보내기", "Send"))
            }
        }
    }

    /// 엔터 한 번이 입력 끝에 들어왔으면 그 줄바꿈을 뺀 글. 붙여 넣기·중간 줄바꿈은 nil(그대로 둔다).
    static func returnPressed(old: String, new: String) -> String? {
        guard new.hasSuffix("\n"), new.count == old.count + 1, new.hasPrefix(old) else { return nil }
        return old
    }

    private var selectedConnection: Connection? { aiTarget.isEmpty ? nil : connections.first { $0.id == aiTarget } }

    /// 마이크 오른쪽 AI 고르기(작은 알약): 기본 AI(서버) 또는 연결해 둔 AI. 연결이 없으면 「AI 연결하기」.
    private var aiPicker: some View {
        Menu {
            Button { aiTarget = "" } label: {
                Label(language.text("기본 AI", "Built-in AI"), systemImage: aiTarget.isEmpty || selectedConnection == nil ? "checkmark" : "sparkles")
            }
            if connections.isEmpty {
                Button { dismiss(); onOpenAIConnections() } label: {
                    Label(language.text("AI 연결하기", "Connect an AI"), systemImage: "link.badge.plus")
                }
            } else {
                Section(language.text("연결한 AI", "Connected AI")) {
                    ForEach(connections) { connection in
                        Button { aiTarget = connection.id } label: {
                            Label(connection.name, systemImage: aiTarget == connection.id ? "checkmark" : "person.crop.circle.badge.checkmark")
                        }
                    }
                }
            }
        } label: {
            // 글자만이 아니라 캡슐 전체가 눌리도록: 배경·테두리·여백을 주고 모양을 터치 영역으로 쓴다.
            // 작게: 기본 AI는 반짝이 아이콘만, 연결한 AI는 이름 앞 몇 글자.
            Group {
                if let name = selectedConnection?.name {
                    Text(name).lineLimit(1).frame(maxWidth: 40)
                } else {
                    Image(systemName: "sparkles")
                }
            }
            .font(.taptionStyle(.caption2))
            .foregroundStyle(Color.tpSecondary)
            .frame(minWidth: 18, minHeight: 18)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.tpSurface))
            .overlay(Capsule().stroke(Color.tpBorder, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .accessibilityLabel(language.text("보낼 AI 고르기", "Choose the AI"))
        .accessibilityValue(selectedConnection?.name ?? language.text("기본 AI", "Built-in AI"))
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
        dictation.contextualStrings = MapHomeAICommandContext.hints(day: day, categories: categoryNames.map(\.name), model: model)
        dictation.silenceAutoStop = Self.silenceSeconds
        dictation.onPartial = { input = $0 }
        dictation.onTranscribed = { text in
            input = text
            fromVoice = true
            send()
        }
        // 대화에는 녹음 파일이 필요 없다. 글자만 쓰고 바로 지운다.
        dictation.onRecorded = { try? FileManager.default.removeItem(at: $0) }
        if serverReady { _ = await AssistantCommandGateway.fetchQuota(env: .live) }
        connections = await Self.loadConnections()
        if !aiTarget.isEmpty, !connections.contains(where: { $0.id == aiTarget }), !connections.isEmpty { aiTarget = "" }
        await processOfflineQueue(base: base(), consent: AssistantAIConsent.current())
        if let initialText, !trimmed(initialText).isEmpty {
            input = initialText
            send()
            return
        }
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
        // 받아쓰기에서 온 말인지는 서버로 가는 길에서만 본다(기기 처리·메모·연결 AI로 가면 잊는다).
        let voice = fromVoice
        fromVoice = false
        let turns = lines.suffix(AssistantCommandGateway.maxTurns).map { AssistantCommandGateway.Turn(role: $0.role, text: $0.text) }
        lines.append(Line(role: .user, text: text))
        input = ""
        pending = nil
        leaveFallback()
        recordSearch = nil
        recordCards = nil
        // [수정] 바로 다음에 보낸 이 말에만 고치기 전 답을 잇는다. 실패하거나 다른 길로 가도 다음 말에 남지 않는다.
        let correcting = correctingFrom
        correctingFrom = nil
        // 「메모: …」는 모델 없이 바로 메모로 남긴다.
        if case .quickMemo(let body) = AssistantConverseRouter.intent(text, isFirstTurn: true) {
            saveMemo(body)
            return
        }
        if let connection = selectedConnection {
            handOff(text, to: connection)
            return
        }
        // QTA1124A01 5-1(대표 결정 2026-11-24): 정해진 명령은 기기에서 끝내고 서버로 보내지 않는다. 기기에서 못 해도 올리지 않는다(5-2).
        if let reason = MapHomeAIOnDevice.onDeviceReason(for: text) {
            runOnDevice(text, reason: reason)
            return
        }
        fromVoice = voice
        askServer(text, turns: Array(turns), correcting: correcting)
    }

    /// 서버 답이 끝났을 때: 말로 한 것을 놓쳤는지 적고, 놓친 직후 다시 말해 처리됐으면 그 짝을 오답 노트로 보낸다.
    private func noteVoice(_ text: String, batch: AssistantCommandBatch) {
        let voice = fromVoice
        fromVoice = false
        let changed = !batch.commands.isEmpty
        if let heard = voiceRetry.resolve(fromVoice: voice, changed: changed) {
            let body = AssistantLearningFeed.voiceRetryBody(
                heard: heard, retried: text, action: batch.commands.first?.action.kind.rawValue, learning: AssistantAIConsent.current().learning)
            Task { await AssistantLearningFeed.send(body, env: .live) }
        }
        if voice, !changed { voiceRetry.noteMiss(text) }
    }

    /// 서버 AI로 보낸다: 자유 대화·여행 같은 서버 몫, 또는 사용자가 [서버 AI로 물어보기]를 직접 누른 말.
    private func askServer(_ text: String, turns: [AssistantCommandGateway.Turn], correcting: [AssistantLearningFeed.Expense]? = nil) {
        guard serverReady else {
            offerMemo(text, because: .notConnected)
            return
        }
        // 서버 AI를 처음 쓰기 전에 제3자 AI 전송·비식별 학습을 알리고 묻는다. 거절하면 기기 안에서만 처리한다.
        let consent = AssistantAIConsent.current()
        guard consent.cloud else {
            if AssistantAIConsent.needsAsking() { consentText = text } else { declinedCloud(text) }
            return
        }
        isSending = true
        Task { @MainActor in
            defer { isSending = false }
            let context = commandContext(base: base(), consent: consent)
            let reqID = AssistantCommandGateway.newRequestID()
            switch await AssistantCommandGateway.send(reqID: reqID, text: text, turns: turns, context: context, env: .live) {
            case .success(let result): await handle(result, original: text, correcting: correcting)
            case .failure(.network):
                // 연결이 없으면 기기에 모아 두고 다음에 미니 채팅을 열 때 1단부터 이어서 처리한다.
                offlineQueue.add(text, reqID: reqID)
                fallbackText = text
                say(language.text("연결이 없어 이 말을 기기에 맡겨 두었어요. 연결되면 이어서 처리할게요. 지금 메모로 남길 수도 있어요.",
                                  "No connection, so this is kept on the device and will be handled when you're back online. You can also save it as a memo now."))
            case .failure(let failure):
                countServerBlock(failure, text: text)
                if failure.fallsBackOnDevice { offerMemo(text, because: failure) } else { say(message(for: failure)) }
                if MapHomeAIOnDevice.offersAlternatives(failure) {
                    offersOnDeviceActions = true
                    say(language.text("기기에서 해 드릴 수 있는 건 아래와 같아요.", "Here's what I can do on this device."))
                }
            }
        }
    }

    /// 기기에서 처리한다(QTA1124A01 5-1·5-2). 못 하면 메모 저장을 제안하고, 서버로는 사용자가 직접 누를 때만 간다.
    private func runOnDevice(_ text: String, reason: AssistantRequestRoute.Reason) {
        Task { @MainActor in
            if reason == .shortSummary, AssistantRequestRoute.asksDayMovement(text) {
                say(await onDeviceMovement(yesterday: MapHomeAIOnDevice.asksYesterday(text)))
                DeviceUsageReport.recordAIRoute(.onDevice, reason: reason)
                return
            }
            let summary = reason == .shortSummary ? await onDeviceSummary(yesterday: MapHomeAIOnDevice.asksYesterday(text)) : nil
            switch MapHomeAIOnDevice.outcome(text, reason: reason, summary: summary, now: .now, language: language) {
            case .propose(let command, let question):
                say(question)
                pending = Pending(original: text, question: question, batch: AssistantCommandBatch(commands: [command], invalidIDs: []), draftTrip: nil)
            case .answer(let line):
                say(line)
            case .unsupported(let line):
                fallbackText = text
                askServerText = text
                say(line + " " + language.text("메모로 남겨 둘까요?", "Save it as a memo?"))
            }
            DeviceUsageReport.recordAIRoute(.onDevice, reason: reason)
        }
    }

    /// 이동 거리·시간: 하루 카드처럼 그날 기록에서 만든다. 확정한 날의 이동 시간은 저장해 둔 값을 먼저 쓴다.
    private func onDeviceMovement(yesterday: Bool) async -> String {
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        let start = yesterday ? calendar.date(byAdding: .day, value: -1, to: today) ?? today : today
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let snapshot = await model.planDayDataSnapshot(for: start, forceReload: false)
        let day = TimeSpan(start: start, end: min(end, now))
        let seconds: [String: TimeInterval]
        if let sealed = model.sealedDay(for: start), !sealed.categorySeconds.isEmpty {
            seconds = sealed.categoryDurations
        } else {
            seconds = TaptionSealedDayBuilder.categoryDurations(
                actuals: snapshot.actuals, travel: snapshot.travel, stays: snapshot.places,
                placeKinds: FrequentPlaceResolutionEngine().kindsByPlaceKey(model.snapshot.settings.frequentPlaces),
                day: TimeSpan(start: start, end: end), asOf: now
            )
        }
        return MapHomeAIOnDevice.movementSentence(
            MapHomeAIOnDevice.movements(snapshot.travel, day: day), movingSeconds: seconds["movement"] ?? 0,
            yesterday: yesterday, language: language
        )
    }

    /// 짧은 요약 숫자: 어제는 확정한 하루, 오늘은 열 때 만든 하루(공유를 꺼 두었으면 기기 안에서만 다시 만든다).
    private func onDeviceSummary(yesterday: Bool) async -> AssistantDaySummary? {
        let now = Date.now
        if yesterday {
            guard let date = Calendar.current.date(byAdding: .day, value: -1, to: now) else { return nil }
            let titles = Dictionary(model.snapshot.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            return AssistantRecordQueryEngine.summary(model.sealedDay(for: date), titles: titles, ledger: LedgerBook.shared.entries, calendar: .current)
        }
        if let day { return MapHomeAICommandContext.summary(day) }
        guard let input = await model.assistantActivityInput(for: now, now: now, calendar: .current),
              let built = AssistantActivityBuilder.make(input, level: .summary) else { return nil }
        return MapHomeAICommandContext.summary(built)
    }

    /// 서버가 막은 요청(체험 종료·한도·예산)을 사유 코드별로 센다(5-3). 숫자만 남는다.
    private func countServerBlock(_ failure: AssistantCommandGateway.Failure, text: String) {
        guard MapHomeAIOnDevice.blocksServer(failure) else { return }
        DeviceUsageReport.recordAIRoute(.serverBlocked, reason: AssistantRequestRoute.reason(for: text))
    }

    /// 그 말 앞까지의 대화(서버 AI로 물어볼 때 잇는다).
    private func turns(before text: String) -> [AssistantCommandGateway.Turn] {
        let earlier = lines.lastIndex { $0.role == .user && $0.text == text }.map { Array(lines[..<$0]) } ?? lines
        return earlier.suffix(AssistantCommandGateway.maxTurns).map { AssistantCommandGateway.Turn(role: $0.role, text: $0.text) }
    }

    /// 서버에 싣는 문맥: 오늘 전체 기록·오늘/어제 요약·날씨. 좌표는 없다.
    private func commandContext(base: AssistantConverse.Context, consent: AssistantAIConsent) -> AssistantCommandGateway.Context {
        let now = Date.now
        var context = MapHomeAICommandContext.make(day: day, base: base, timeZone: .current, now: now)
        context.learningConsent = consent.learning
        context.weather = MapHomeAICommandContext.weather(model.snapshot.weather, timeZone: .current, now: now)
        if day != nil, let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) {
            let titles = Dictionary(model.snapshot.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            context.yesterdaySummary = AssistantRecordQueryEngine.summary(model.sealedDay(for: yesterday), titles: titles,
                                                                          ledger: LedgerBook.shared.entries, calendar: .current)
        }
        return context
    }

    /// 기록 질문을 기기에서 찾을 자료. 기간 제한 없이 앱이 가진 전체.
    private func recordSources() -> AssistantRecordQueryEngine.Sources {
        let snapshot = model.snapshot
        return .init(sealedDays: Array(model.sealedDays.values), stays: snapshot.places, plans: snapshot.plans,
                     calendarEvents: snapshot.calendarEvents, memos: snapshot.memos, ledger: LedgerBook.shared.entries,
                     trips: snapshot.settings.travelTrips ?? [], ledgerTrips: LedgerBook.shared.trips)
    }

    /// 기록 질문(브리지 20261123-1822): AI가 만든 조건으로 기기에서 찾고, 찾은 숫자·최대 10건만 다시 보내 답을 받는다.
    /// 0건이면 서버에 다시 묻지 않고 기기에서 답한다. 두 번째 답을 못 받으면 기기 문장으로 답한다.
    private func answerRecords(_ search: AssistantCommandGateway.Search, original: String, firstReqID: String) async {
        let calendar = Calendar.current
        let now = Date.now
        let sources = recordSources()
        let query: AssistantRecordQuery
        var found: AssistantRecordResult
        if let record = search.record {
            query = record
            found = AssistantRecordQueryEngine.run(record, sources: sources, now: now, calendar: calendar)
        } else {
            (query, found) = AssistantRecordQueryEngine.keyword(search.query, sources: sources, now: now, calendar: calendar)
        }
        let consent = AssistantAIConsent.current()
        // VYG1124A01: 유료·베타가 서버 AI 검색을 켰을 때만 후보 순서를 다시 매긴다. 실패하면 기기 순서 그대로.
        if serverReady, consent.cloud, let rerank = ServerRecordRerank.live() {
            found = await AssistantRecordQueryEngine.reranked(query, question: original, sources: sources, now: now, calendar: calendar, using: rerank)
        }
        recordSearch = search.query.isEmpty ? nil : search.query
        recordCards = found
        let local = AssistantRecordQueryEngine.sentence(found, query: query, language: language, calendar: calendar)
        guard !found.isEmpty, serverReady, consent.cloud else {
            say(local)
            return
        }
        var context = commandContext(base: base(), consent: consent)
        context.recordResult = found
        let turns = lines.suffix(AssistantCommandGateway.maxTurns).map { AssistantCommandGateway.Turn(role: $0.role, text: $0.text) }
        isSending = true
        defer { isSending = false }
        let second = await AssistantCommandGateway.send(text: original, turns: Array(turns), context: context, followUp: firstReqID, env: .live)
        if case .success(let reply) = second, reply.search == nil, !reply.reply.isEmpty {
            say(reply.reply)
        } else {
            say(local)
        }
    }

    private func base() -> AssistantConverse.Context {
        var base = AssistantConverse.Context.now(language: language == .english ? "en" : "ko")
        base.categories = categoryNames
        return base
    }

    /// 오프라인일 때 맡긴 말을 이어서 처리한다. 1단(「메모: …」)은 기기에서 끝내고, 남은 것만 서버로 차례로 보낸다.
    /// 서버를 못 쓰면(동의 없음·연결 없음) 그대로 남겨 두고, 쿼터·한도에 걸리면 거기서 멈춘다.
    private func processOfflineQueue(base: AssistantConverse.Context, consent: AssistantAIConsent) async {
        let queue = offlineQueue
        let items = queue.items()
        guard !items.isEmpty else { return }
        var handled = 0
        var waiting: [AssistantCommandOfflineQueue.Item] = []
        for item in items {
            if case .onDeviceMemo(let body) = AssistantCommandOfflineQueue.tier(item.text) {
                let command = AssistantCommand(id: "app-\(UUID().uuidString.prefix(12))", action: .addMemo(text: body, at: item.createdAt), source: "app")
                _ = await applied(AssistantCommandBatch(commands: [command], invalidIDs: []))
                queue.remove(item.reqID)
                handled += 1
            } else {
                waiting.append(item)
            }
        }
        // 예전에 맡긴 말 가운데 기기 몫(5-1)은 서버로 보내지 않고 하나씩 기기에서 처리한다.
        let local = waiting.filter { MapHomeAIOnDevice.onDeviceReason(for: $0.text) != nil }
        waiting.removeAll { MapHomeAIOnDevice.onDeviceReason(for: $0.text) != nil }
        if let first = local.first, let reason = MapHomeAIOnDevice.onDeviceReason(for: first.text) {
            queue.remove(first.reqID)
            handled += 1
            lines.append(Line(role: .user, text: first.text))
            runOnDevice(first.text, reason: reason)
        }
        if local.isEmpty, serverReady, consent.cloud {
            let context = commandContext(base: base, consent: consent)
            for item in waiting.prefix(Self.offlineBatch) {
                let result = await AssistantCommandGateway.send(reqID: item.reqID, text: item.text, turns: [], context: context, env: .live)
                switch result {
                case .success(let reply):
                    queue.remove(item.reqID)
                    handled += 1
                    lines.append(Line(role: .user, text: item.text))
                    await handle(reply, original: item.text)
                case .failure(.duplicate):
                    // 서버가 이미 끝낸 말이다(결과는 다시 받을 수 없다). 조용히 버리지 않고 알린다.
                    queue.remove(item.reqID)
                    lines.append(Line(role: .user, text: item.text))
                    say(message(for: .duplicate))
                case .failure(.rejected):
                    queue.remove(item.reqID)
                case .failure:
                    break
                }
                if case .failure(let failure) = result {
                    countServerBlock(failure, text: item.text)
                    if failure != .duplicate, failure != .rejected { break }
                }
                if pending != nil { break } // 확인이 필요한 답이 오면 사용자가 고를 때까지 멈춘다.
            }
        }
        if handled > 0 {
            say(language.text("연결이 없을 때 맡겨 둔 말 \(handled)개를 처리했어요.", "Handled \(handled) items kept while offline."))
        }
    }

    private func handle(_ result: AssistantCommandGateway.Result, original: String, correcting: [AssistantLearningFeed.Expense]? = nil) async {
        var batch = AssistantCommandParser.parse(result.commandsJSON) ?? AssistantCommandBatch(commands: [], invalidIDs: [])
        batch = AssistantCommandBatch(commands: batch.commands.map { var command = $0; command.source = "ai_command"; return command }, invalidIDs: [])
        noteVoice(original, batch: batch)
        if let before = correcting {
            if let pair = AssistantLearningFeed.correction(from: before, to: AssistantLearningFeed.expenses(batch)) {
                let learning = AssistantAIConsent.current().learning
                Task { await AssistantLearningFeed.sendFeedback(ai: pair.ai, corrected: pair.corrected, learning: learning, env: .live) }
            }
        }
        if let search = result.search {
            switch search.scope {
            case .records:
                // 상단 검색으로 넘기지 않고 채팅 안에서 바로 답한다(브리지 20261123-1812). 목록은 [검색 결과 보기]로 연다.
                foundPlaces = nil
                await answerRecords(search, original: original, firstReqID: result.reqID)
                return
            case .places, .tripPack:
                foundPlaces = search
            }
        } else {
            foundPlaces = nil
        }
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

    /// 서버 AI를 거절했다: 메모로 남길 수 있게 하고, 마음이 바뀌면 켤 칩을 둔다.
    private func declinedCloud(_ text: String) {
        fallbackText = text
        offersConsent = true
        say(language.text("서버 AI를 쓰지 않기로 해서 기기 안에서만 처리해요. 메모로 남겨 둘까요?",
                          "You chose not to use server AI, so this stays on the device. Save it as a memo?"))
    }

    private func saveMemo(_ raw: String) {
        let text = trimmed(raw)
        guard !text.isEmpty else { return }
        if dictation.isListening { dictation.stop() }
        input = ""
        fallbackText = nil
        offlineQueue.remove(text: text)
        if text.count <= TaptionPlanMemoRecord.maximumTextLength, onMemoHere(text) {
            say(language.text("지금 있는 곳과 하던 일에 메모로 남겼어요.", "Saved as a memo at your current place and activity."))
            return
        }
        let command = AssistantCommand(id: "app-\(UUID().uuidString.prefix(12))", action: .addMemo(text: text, at: .now), source: "app")
        Task { @MainActor in
            say(await applied(AssistantCommandBatch(commands: [command], invalidIDs: [])) ?? language.text("메모로 남겼어요.", "Saved as a memo."))
        }
    }

    /// 지금 위치·시간으로 메모를 바로 남기고 채팅에 알린다. 글은 나중에 고친다.
    private func quickMemo() {
        if dictation.isListening { dictation.stop() }
        if onQuickMemo() {
            say(language.text("지금 위치·시간으로 메모를 남겼어요. 지도에서 메모를 눌러 글을 고칠 수 있어요.",
                              "Saved a memo at your current place and time. Tap it on the map to edit the text."))
        } else {
            say(language.text("현재 위치를 아직 몰라 메모를 남기지 못했어요. 「직접 쓰기」로 남겨 주세요.",
                              "Your location isn't available yet. Use Write to add the memo."))
        }
    }

    private func writeMemo() {
        dictation.stop()
        dismiss()
        onWriteMemo()
    }

    // MARK: 연결 AI에게 맡기기

    /// 서버에 등록된 연결 중 수정 가능하고 만료되지 않은 것. 이름은 기기 이름표 → AI 이름 → OAuth 앱 이름 순.
    static func loadConnections(now: Date = .now) async -> [Connection] {
        guard let keys = await TripRelay.scopedKeys() else { return [] }
        return connections(from: keys, now: now) { AssistantConnectionName.name(keyID: $0.id, source: $0.source) ?? $0.client }
    }

    static func connections(from keys: [AssistantScopedKey], now: Date, name: (AssistantScopedKey) -> String?) -> [Connection] {
        keys.filter { $0.scope == .write && ($0.expiresAt.map { $0 > now } ?? true) }
            .map { Connection(id: $0.id, name: name($0).flatMap { $0.isEmpty ? nil : String($0.prefix(20)) } ?? "AI \($0.id.prefix(4))") }
    }

    /// 말과 문맥(오늘 날짜·장소 이름·최근 활동·일정·메모·날씨, 좌표 없음)을 고른 연결의 작업 큐에 넣는다.
    private func handOff(_ text: String, to connection: Connection) {
        fallbackText = nil
        var context = MapHomeAICommandContext.make(day: day, base: base(), timeZone: .current, now: .now)
        context.weather = MapHomeAICommandContext.weather(model.snapshot.weather, timeZone: .current, now: .now)
        let id = UUID().uuidString
        guard AITaskQueue.enqueue(.miniChat, text: text, day: .now, context: MapHomeAICommandContext.taskContext(context), target: connection.id, id: id) else {
            offerMemo(text, because: .notConnected)
            return
        }
        handedOff[id] = connection.name
        // 연결 AI는 서버 큐를 주기적으로 가져가서 바로 답하지 않는다(대표 지시 2026-11-23, MCH1123A03).
        say(language.text("\(connection.name)에게 보냈어요. 확인하고 반영하면 여기서 알려 드릴게요. (최대 5분 정도 걸릴 수 있어요)",
                          "Sent to \(connection.name). I'll tell you here when it's done. (May take up to 5 minutes)"))
        startWatchingHandOffs()
    }

    /// 열 때(MCH1123A02): 닫혀 있는 동안 끝난 맡긴 일의 답을 바로 채팅에 보이고, 남은 일이 있으면 계속 확인한다.
    private func resumeHandOffs() async {
        guard !handedOff.isEmpty else { return }
        await checkHandOffs()
        if !handedOff.isEmpty { startWatchingHandOffs() }
    }

    private func startWatchingHandOffs() {
        guard handOffWatcher == nil else { return }
        handOffWatcher = Task {
            await watchHandOffs()
            handOffWatcher = nil
        }
    }

    /// 채팅이 열려 있는 동안 맡긴 일이 모두 끝날 때까지 8초마다 확인한다. 닫으면 멈추고, 다음에 열 때 이어 확인한다.
    private func watchHandOffs() async {
        while !handedOff.isEmpty, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.handOffInterval))
            guard !Task.isCancelled else { return }
            await checkHandOffs()
        }
    }

    static let handOffInterval: TimeInterval = 8

    /// 서버 작업 목록을 한 번 읽어 끝난 일의 답을 채팅에 더하고 기다림에서 뺀다.
    private func checkHandOffs() async {
        guard !handedOff.isEmpty, let tasks = await AITaskQueue.refresh() else { return }
        let resolved = MapHomeAIMiniChatStore.resolve(tasks, handOffs: handedOff, language: language)
        handedOff = resolved.remaining
        resolved.messages.forEach(say)
    }

    private func message(for failure: AssistantCommandGateway.Failure) -> String {
        switch failure {
        case .notConnected: language.text("AI 연결이 아직 없어요.", "No AI connection yet.")
        case .quotaExceeded, .lifetimeExceeded, .proRequired, .budgetPaused:
            ServerAIQuotaText.failure(failure, language: language, weekly: AssistantQuotaStore.shared.load()?.quota.isWeekly == true) ?? ""
        case .unavailable: language.text("서버 AI가 아직 켜져 있지 않아요.", "The server AI isn't on yet.")
        case .limited: language.text("AI가 바빠요.", "The AI is busy.")
        case .duplicate: language.text("이미 보낸 말이에요.", "Already sent.")
        case .rejected: language.text("너무 길어요. 짧게 나눠 말해 주세요.", "Too long. Please say it in shorter parts.")
        case .network: language.text("인터넷 연결을 확인해 주세요.", "Check your internet connection.")
        case .timeout: language.text("AI 답이 늦어지고 있어요.", "The AI is taking too long.")
        case .server: language.text("AI가 답하지 못했어요.", "The AI couldn't answer.")
        }
    }
}

