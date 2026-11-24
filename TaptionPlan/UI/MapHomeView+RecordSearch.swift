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
        return mapSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var visibleTripSearchHits: [TripPublicSearchHit] { tripSearchHits.visible(for: tripSearchQuery) }

    func refreshTripSearch(_ query: String) async {
        guard let hits = await TripPublicSearch.shared.debouncedSearch(query), !Task.isCancelled else { return }
        tripSearchHits = MapHomeTripSearchHits(query: query, hits: hits)
    }

    var tripSearchHeader: some View {
        Text(language.text("여행 팩·도시", "Trips & cities"))
            .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: MapHomeSearchLayoutMath.searchRowHeight, alignment: .bottom)
    }

    func tripSearchTitle(_ hit: TripPublicSearchHit) -> String {
        let korean = hit.nameKo.flatMap { $0.isEmpty ? nil : $0 }
        let local = hit.name.flatMap { $0.isEmpty ? nil : $0 }
        return (language == .korean ? korean ?? local : local ?? korean) ?? hit.city
    }

    /// 좌표가 있는 팩 항목만 누를 수 있다(지도에 핀). 도시 문서는 보이기만 한다(팩 상세 화면은 아직 없음).
    func tripSearchRow(_ hit: TripPublicSearchHit) -> some View {
        let detail = [hit.isCity ? hit.country : hit.area, hit.category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let badge = language.text("여행 팩", "Trip pack")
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
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                        .lineLimit(1)
                    Text(detail.isEmpty ? badge : badge + " · " + detail)
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .regular))
                        .foregroundStyle(.secondary)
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
        let badge = language.text("여행 팩", "Trip pack")
        let detail = [hit.area, hit.category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        selectSearchResult(MapHomeSearchResult(title: tripSearchTitle(hit), subtitle: detail.isEmpty ? badge : badge + " · " + detail, coordinate: coordinate))
    }

    /// 통합 검색의 「내 기록」 칸(AIG1122A01 Step 4). 기기 안에서만 찾고 AI를 부르지 않는다.
    var recordSearchSections: [MapHomeRecordSearch.Section] {
        guard isMapSearchFocused, mapSearchResults.isEmpty else { return [] }
        return MapHomeRecordSearch.search(
            mapSearchText, plans: model.snapshot.plans, stays: model.snapshot.places, memos: model.snapshot.memos,
            ledger: LedgerBook.shared.entries, language: language
        )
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
        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: MapHomeSearchLayoutMath.searchRowHeight, alignment: .bottom)
    }

    func recordSearchTitle(_ kind: MapHomeRecordSearch.Kind) -> String {
        switch kind {
        case .schedule: language.text("내 일정", "My schedule")
        case .visit: language.text("내 이동 이력", "Places I visited")
        case .memo: language.text("내 메모", "My memos")
        case .ledger: language.text("내 가계부", "My ledger")
        }
    }

    func recordSearchRow(_ hit: MapHomeRecordSearch.Hit) -> some View {
        let icon = switch hit.kind {
        case .schedule: "calendar"
        case .visit: "figure.walk"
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
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                        .lineLimit(1)
                    Text(hit.detail)
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .regular))
                        .foregroundStyle(.secondary)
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
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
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
        model.selectedDate = Calendar.autoupdatingCurrent.startOfDay(for: hit.date)
        if hit.kind == .ledger { LedgerPresenter.shared.isPresented = true }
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
