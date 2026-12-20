import CoreLocation
import SwiftUI
import TaptionPlanCore

/// 상단 통합 검색의 「내 기록」 칸과 [✨ AI에게 물어보기] 줄(AIG1122A01 Step 4). 찾기는 `MapHomeRecordSearch`가 기기 안에서 한다.
extension MapHomeView {
    /// 검색 결과 목록 맨 위에 놓는 「내 기록」 칸. 문장형 질문이면 [AI에게 물어보기]가 맨 위, 단어면 칸들 아래.
    @ViewBuilder var recordSearchRows: some View {
        let asksFirst = MapHomeRecordSearch.looksLikeQuestion(mapSearchText)
        // 높이 0의 자리: 검색어가 바뀔 때마다 공용 검색을 다시 건다(이전 작업은 취소, 늦은 답은 generation으로 버림).
        Color.clear.frame(height: 0).task(id: tripSearchQuery) { await refreshTripSearch(tripSearchQuery) }
        if showsAskAIRow && asksFirst { askAISearchRow }
        ForEach(recordSearchSections, id: \.kind) { section in
            recordSearchHeader(section)
            ForEach(section.hits) { hit in recordSearchRow(hit) }
        }
        // 내 기록 칸 뒤에 공용 「여행 팩·도시」 칸. 답이 오기 전·실패·저하면 그리지 않는다.
        let tripHits = visibleTripSearchHits
        if !tripHits.isEmpty {
            tripSearchHeader
            ForEach(tripHits) { hit in tripSearchRow(hit) }
        }
        if showsAskAIRow && !asksFirst { askAISearchRow }
    }

    /// 공용 검색에 보낼 검색어. 목록 결과(검색 단추)를 보고 있거나 입력 중이 아니면 비운다.
    var tripSearchQuery: String {
        guard isMapSearchFocused, mapSearchResults.isEmpty else { return "" }
        let text = mapSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !MapHomeRecordSearch.looksLikeQuestion(text), !text.hasPrefix("의미 검색"),
              !text.lowercased().hasPrefix("semantic search"), ServerSearchFilter.sendable(text),
              AssistantRecordQueryEngine.visitKeyword(text) == nil, AssistantRecordQueryEngine.LocalQuestion.parse(text) == nil else { return "" }
        return text
    }

    var visibleTripSearchHits: [TripPublicSearchHit] { tripSearchHits.visible(for: tripSearchQuery) }

    func refreshTripSearch(_ query: String) async {
        guard let hits = await TripPublicSearch.shared.debouncedSearch(query), !Task.isCancelled else { return }
        tripSearchHits = MapHomeTripSearchHits(query: query, hits: hits)
    }

    var tripSearchHeader: some View {
        Text(language.text("여행 팩·도시", "Trips & cities"))
            .font(.tp(11, .semibold))
            .foregroundStyle(Color.tpSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: MapHomeSearchLayoutMath.searchRowHeight, alignment: .bottom)
    }

    func tripSearchTitle(_ hit: TripPublicSearchHit) -> String {
        let korean = hit.nameKo.flatMap { $0.isEmpty ? nil : $0 }
        let local = hit.name.flatMap { $0.isEmpty ? nil : $0 }
        return (language == .korean ? korean ?? local : local ?? korean) ?? hit.city
    }

    private func tripSearchBadge(_ hit: TripPublicSearchHit) -> String {
        let sameName = MapHomeRecordSearch.sameNameVisit([hit.nameKo, hit.name], sections: recordSearchSections)
        return sameName.map { language.text("같은 이름의 방문 기록", "Same name in visits") + " · " + $0.date.formatted(date: .abbreviated, time: .omitted) }
            ?? language.text("여행 팩", "Trip pack")
    }

    /// 좌표가 있는 팩 항목만 누를 수 있다(지도에 핀). 도시 문서는 보이기만 한다(팩 상세 화면은 아직 없음).
    func tripSearchRow(_ hit: TripPublicSearchHit) -> some View {
        let detail = [hit.isCity ? hit.country : hit.area, hit.category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let badge = tripSearchBadge(hit)
        return Button {
            openTripSearchHit(hit)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: hit.isCity ? "building.2" : "suitcase")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tripSearchTitle(hit))
                        .font(.tp(13, .semibold))
                        .lineLimit(1)
                    Text(detail.isEmpty ? badge : badge + " · " + detail)
                        .font(.tp(11, .regular))
                        .foregroundStyle(Color.tpSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: MapHomeSearchLayoutMath.searchRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(hit.lat != nil && hit.lng != nil)
    }

    /// 팩 항목의 공개 좌표에 핀을 꽂고 「여행 팩」 배지를 붙인다.
    func openTripSearchHit(_ hit: TripPublicSearchHit) {
        guard let lat = hit.lat, let lng = hit.lng else { return }
        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        let badge = tripSearchBadge(hit)
        let detail = [hit.area, hit.category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        selectSearchResult(MapHomeSearchResult(title: tripSearchTitle(hit), subtitle: detail.isEmpty ? badge : badge + " · " + detail, coordinate: coordinate))
    }

    /// 통합 검색의 「내 기록」 칸(AIG1122A01 Step 4). 기기 안에서만 찾고 AI를 부르지 않는다.
    var recordSearchSections: [MapHomeRecordSearch.Section] {
        guard isMapSearchFocused, mapSearchResults.isEmpty else { return [] }
        return localSearchQuery.isEmpty ? [] : localSearch.sections
    }

    var localSearchQuery: String {
        guard isMapSearchFocused, mapSearchResults.isEmpty else { return "" }
        return mapSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var localSearchKey: MapHomeLocalSearch.Key {
        let query = localSearchQuery
        guard !query.isEmpty else { return .init() }
        let origin = currentCoordinate
        return .init(
            query: query, snapshotRevision: model.snapshotRevision, ledgerRevision: LedgerBook.shared.revision, language: language,
            latitude: origin.map { MapHomeLocalSearch.Key.grid($0.latitude) }, longitude: origin.map { MapHomeLocalSearch.Key.grid($0.longitude) }
        )
    }

    func refreshLocalSearch(_ key: MapHomeLocalSearch.Key) async {
        guard !key.query.isEmpty else { localSearch = .init(); return }
        await model.waitForFullHistory()
        let snapshot = model.snapshot
        let output = await MapHomeLocalSearch.findInBackground(.init(
            query: key.query, plans: snapshot.plans, stays: snapshot.places, memos: snapshot.memos,
            ledger: LedgerBook.shared.entries, calendarEvents: snapshot.calendarEvents, travel: snapshot.travel,
            frequentPlaces: model.settings.frequentPlaces, origin: currentCoordinate, language: language
        ))
        if let output { localSearch = output }
    }

    /// 검색어가 있으면 [✨ AI에게 물어보기] 줄을 둔다. 문장형 질문이면 맨 위, 단어면 기록 칸 아래.
    var showsAskAIRow: Bool {
        isMapSearchFocused && mapSearchResults.isEmpty && !mapSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var recordSearchRowCount: Int {
        MapHomeRecordSearch.rowCount(sections: recordSearchSections, tripHits: visibleTripSearchHits.count, showsAskAI: showsAskAIRow)
    }

    func recordSearchHeader(_ section: MapHomeRecordSearch.Section) -> some View {
        HStack {
            Text(recordSearchTitle(section.kind) + (section.count > section.hits.count ? " \(section.count)" : ""))
            Spacer(minLength: 0)
            if let total = section.totalKRW {
                Text(language.text("합계 ", "Total ") + total.formatted(.number.precision(.fractionLength(0))) + language.text("원", " KRW"))
                    .monospacedDigit()
            }
        }
        .font(.tp(11, .semibold))
        .foregroundStyle(Color.tpSecondary)
        .padding(.horizontal, 12)
        .frame(height: MapHomeSearchLayoutMath.searchRowHeight, alignment: .bottom)
    }

    func recordSearchTitle(_ kind: MapHomeRecordSearch.Kind) -> String {
        switch kind {
        case .schedule: language.text("내 일정", "My schedule")
        case .visit: language.text("내 이동 이력", "Places I visited")
        case .move: language.text("내 이동", "My trips")
        case .memo: language.text("내 메모", "My memos")
        case .ledger: language.text("내 가계부", "My ledger")
        }
    }

    func recordSearchRow(_ hit: MapHomeRecordSearch.Hit) -> some View {
        let icon = switch hit.kind {
        case .schedule: "calendar"
        case .visit: "mappin.and.ellipse"
        case .move: "arrow.triangle.swap"
        case .memo: "note.text"
        case .ledger: "wonsign.circle"
        }
        return Button {
            openRecordSearchHit(hit)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title)
                        .font(.tp(13, .semibold))
                        .lineLimit(1)
                    Text(hit.detail)
                        .font(.tp(11, .regular))
                        .foregroundStyle(Color.tpSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: MapHomeSearchLayoutMath.searchRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var askAISearchRow: some View {
        Button {
            askAIFromSearch(mapSearchText)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 22)
                Text(language.text("AI에게 물어보기", "Ask AI"))
                    .font(.tp(13, .semibold))
                    .foregroundStyle(Color.tpAccent)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: MapHomeSearchLayoutMath.searchRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(language.text("검색어를 AI 미니 채팅으로 보냅니다", "Sends the search to the AI mini chat"))
    }

    /// 찾은 기록의 날로 옮긴다. 가계부는 가계부도 연다.
    func openRecordSearchHit(_ hit: MapHomeRecordSearch.Hit) {
        closeSearchForRecord()
        openRecordDay(Calendar.autoupdatingCurrent.startOfDay(for: hit.date), hit.kind == .ledger ? .expenses : .map)
    }

    /// 문장형 질문은 미니 채팅으로 넘겨 서버 AI가 답한다(쿼터 규칙은 미니 채팅과 같다).
    func askAIFromSearch(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        closeSearchForRecord()
        aiChatInitialText = query
        isAIChatPresented = true
    }

    /// 미니 채팅 AI가 검색을 골랐을 때: 상단 통합 검색을 그 말로 연다. 「내 기록」 칸과 지도 결과가 함께 뜬다.
    func openSearchFromAI(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.2)) { isSearchExpanded = true }
        mapSearchText = text
        // 창이 마운트된 다음 런루프에 포커스를 줘야 @FocusState가 무시되지 않는다.
        DispatchQueue.main.async { isMapSearchFocused = true }
    }

    func closeSearchForRecord() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isMapSearchFocused = false
            clearMapSearch()
            isSearchExpanded = false
        }
    }
}

@MainActor @Observable
final class RecordDayFocus {
    var day: Date?
    var receipt = false
    var notice: String?
    var approval = false
    var level = AssistantShareLevel.off
    var retention = AssistantRetention.oneDay
    var revision = UUID()

    enum RouteReadiness: Equatable { case waiting, available, failed }

    static func routeReadiness(day: Date, state: MapHomeRouteReadingsLoadState, completeDay: Date?,
                               isPreview: Bool, preparing: Bool) -> RouteReadiness {
        guard state.isResolved(for: day) else { return .waiting }
        guard state.isLoaded(for: day) else { return .failed }
        guard let completeDay, Calendar.autoupdatingCurrent.isDate(completeDay, inSameDayAs: day),
              !isPreview, !preparing else { return .waiting }
        return .available
    }

    func clear() {
        revision = UUID()
        day = nil
        approval = false
        receipt = false
        notice = nil
        AssistantBubbleBoard.current.searchPhrase = nil
    }
}

extension MapHomeView {
    func openRecordDay(_ day: Date, _ mode: AssistantRecordTarget.Mode) {
        guard !model.isAppLocked else { return }
        recordFocus.clear()
        let revision = recordFocus.revision
        isAIChatPresented = false
        cancelDayPlaybackIfRunning()
        selectedScope = .day
        model.selectedDate = day
        recordFocus.day = day
        Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            @MainActor func ready() -> Bool {
                !Task.isCancelled && recordFocus.revision == revision && model.selectedDate == day &&
                    !model.isAppLocked && scenePhase == .active
            }
            @MainActor func waitForRoute() async -> Bool {
                let deadline = ContinuousClock.now + .seconds(15)
                while ready() {
                    let snapshot = currentDayDataSnapshot
                    let status = RecordDayFocus.routeReadiness(day: day, state: routeReadingsLoadState,
                        completeDay: snapshot?.isComplete == true ? snapshot?.day : nil,
                        isPreview: dayDataIsPreview, preparing: routeReadingsPreparationTask != nil)
                    if status == .available { return true }
                    if status == .failed || ContinuousClock.now >= deadline {
                        recordFocus.notice = language.text("이날의 기록을 모두 읽지 못했어요. 다시 시도해 주세요.",
                                                           "Could not load the full day. Please try again.")
                        return false
                    }
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
                }
                return false
            }
            guard ready() else { return }
            switch mode {
            case .refresh:
                recordFocus.level = .current()
                recordFocus.retention = .current()
                if recordFocus.level == .off || day > .now {
                    recordFocus.notice = language.text("이 날짜는 공유할 수 없어요.", "Sharing unavailable for this date.")
                } else { recordFocus.approval = true }
            case .photos:
                await loadPhotoMoments(asksPermission: true)
                guard ready() else { return }
                if let photo = browsablePhotos.first(where: { Calendar.current.isDate($0.capturedAt, inSameDayAs: day) }) {
                    photoBrowserSelection = MapHomePhotoBrowserSelection(startID: photo.id)
                } else { recordFocus.notice = language.text("볼 수 있는 사진·영상이 없어요.", "No accessible media.") }
            case .playback:
                guard await waitForRoute(), ready() else { return }
                startDayPlayback()
            case .video:
                await loadPhotoMoments(asksPermission: false)
                guard await waitForRoute(), ready() else { return }
                isRecordDayVideo = true
                isPlaybackVideoPresented = true
            case .map, .expenses:
                recordFocus.receipt = mode == .expenses
                guard await waitForRoute(), ready() else { return }
                guard mapRouteFitRegion != nil else {
                    recordFocus.notice = language.text("표시할 경로를 확인하지 못했어요.", "Route unavailable.")
                    return
                }
                fitMapToRoutes()
                AssistantBubbleBoard.current.searchPhrase = language.text("이날은 이렇게 이동했어!", "Here’s our route that day!")
                try? await Task.sleep(for: .seconds(7))
                if recordFocus.revision == revision { AssistantBubbleBoard.current.searchPhrase = nil }
            }
        }
    }
}

struct RecordDayPanel: View {
    @Bindable var focus: RecordDayFocus
    let model: AppModel
    let language: MapHomeLanguage
    @State private var entries: [LedgerEntry] = []
    @State private var loadedDay: Date?

    private func sharingMessage(for day: Date) -> String {
        let date = AssistantRecordQueryEngine.dayText(day, .current)
        let retention = String(focus.retention.rawValue)
        let access = language.text("일 보관. 읽기 권한이 있는 모든 AI가 활동·걸음·수면·메모·일정·목표·여행·예산·지출", " days. All readers can access activity, steps, sleep, memos, plans, goals, trips, budget, expenses")
        let visits = focus.level == .visits ? language.text("·방문 장소", " and places") : ""
        return date + " · " + retention + access + visits + language.text("을 볼 수 있어요.", ".")
    }

    var body: some View {
        Group {
            if let day = focus.day, !model.isAppLocked {
                VStack(spacing: 6) {
                    HStack {
                        Button { focus.receipt.toggle() } label: {
                            Label(AssistantRecordQueryEngine.dayText(day, .current), systemImage: "map")
                            Image(systemName: "receipt")
                        }
                        Button { focus.clear() } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel(language.text("닫기", "Close"))
                    }
                    .font(.tp(13, .semibold)).padding(10).background(.regularMaterial, in: Capsule())
                    if let notice = focus.notice {
                        Text(notice).font(.caption).padding(8).background(.regularMaterial, in: Capsule())
                    }
                    if focus.receipt {
                        VStack {
                            if loadedDay != day { ProgressView() }
                            else if entries.isEmpty { Text(language.text("확인된 지출 없음", "No confirmed expenses")) }
                            else {
                                Text(language.text("지출 ", "Expenses ") + LedgerBook.total(entries, .expense).formatted() + language.text("원", " KRW")).bold()
                                ScrollView {
                                    LazyVStack {
                                        ForEach(entries.indices, id: \.self) { LedgerMemoCard(entry: entries[$0], language: language) }
                                    }
                                }.frame(maxHeight: 210)
                            }
                        }
                        .padding(12).frame(maxWidth: 310).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .task(id: day) {
                            loadedDay = nil
                            await LedgerBook.shared.load()
                            guard !Task.isCancelled, focus.day == day else { return }
                            guard LedgerBook.shared.isLoaded, LedgerBook.shared.unreadable[LedgerBook.entryKind] == nil else {
                                focus.receipt = false
                                focus.notice = language.text("지출을 읽지 못했어요.", "Could not load expenses.")
                                return
                            }
                            entries = LedgerBook.shared.entries.filter {
                                $0.kind == .expense && $0.canceledAt == nil && $0.transfer == nil && Calendar.current.isDate($0.occurredAt, inSameDayAs: day)
                            }.sorted { $0.occurredAt < $1.occurredAt }
                            loadedDay = day
                        }
                    }
                }
                .padding(.top, 90)
                .alert(language.text("이날 기록을 연결된 AI와 공유할까요?", "Share this day with connected assistants?"), isPresented: $focus.approval) {
                    Button(language.text("취소", "Cancel"), role: .cancel) { focus.clear() }
                    Button(language.text("공유", "Share")) {
                        let level = focus.level, retention = focus.retention, revision = focus.revision
                        Task {
                            guard focus.revision == revision, focus.day == day else { return }
                            let sent = await AssistantActivitySync.shareRequestedDay(day, model: model, level: level, retention: retention) {
                                focus.revision == revision && focus.day == day
                            }
                            guard focus.revision == revision, focus.day == day, model.isSceneActive, !model.isAppLocked else { return }
                            focus.notice = sent ? language.text("공유했어요.", "Shared.") : language.text("공유하지 못했어요.", "Could not share.")
                        }
                    }
                } message: {
                    Text(sharingMessage(for: day))
                }
            }
        }
        .onChange(of: model.selectedDate) { _, date in if focus.day != date { focus.clear() } }
        .onChange(of: model.isAppLocked) { _, locked in if locked { focus.clear() } }
    }
}
