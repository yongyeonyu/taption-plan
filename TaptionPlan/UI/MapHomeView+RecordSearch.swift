import SwiftUI
import TaptionPlanCore

/// 상단 통합 검색의 「내 기록」 칸과 [✨ AI에게 물어보기] 줄(AIG1122A01 Step 4). 찾기는 `MapHomeRecordSearch`가 기기 안에서 한다.
extension MapHomeView {
    /// 검색 결과 목록 맨 위에 놓는 「내 기록」 칸. 문장형 질문이면 [AI에게 물어보기]가 맨 위, 단어면 칸들 아래.
    @ViewBuilder var recordSearchRows: some View {
        let asksFirst = MapHomeRecordSearch.looksLikeQuestion(mapSearchText)
        if showsAskAIRow && asksFirst { askAISearchRow }
        ForEach(recordSearchSections, id: \.kind) { section in
            recordSearchHeader(section)
            ForEach(section.hits) { hit in recordSearchRow(hit) }
        }
        if showsAskAIRow && !asksFirst { askAISearchRow }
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
        recordSearchSections.reduce(0) { $0 + $1.hits.count + 1 } + (showsAskAIRow ? 1 : 0)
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
