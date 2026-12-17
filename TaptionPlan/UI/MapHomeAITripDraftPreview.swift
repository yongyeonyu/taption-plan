import SwiftUI
import TaptionAssistantKit

/// 미니 채팅 안 여행 가안 미리보기(AIG1126A01 [16]). 서버 AI가 만든 여행 JSON을 날짜별 짧은 타임라인으로 보여 주고,
/// [일정에 가안 넣기]는 기존 가져오기 화면(`MapHomeTripImportSheet`)으로 넘긴다. 여기서는 아무것도 저장하지 않는다.
struct MapHomeAITripDraftPreview: View {
    let text: String
    let language: MapHomeLanguage

    /// 미리보기에 보일 일정 수. 나머지는 「+N개」로 줄인다.
    static let visibleItems = 8

    /// 날짜별 줄(현지 날짜·현지 시각). 글이 여행 JSON이 아니면 nil.
    static func outline(_ text: String, limit: Int = visibleItems) -> (title: String, isDraft: Bool, days: [(day: Date, items: [TripImportItem])], hidden: Int)? {
        guard case let .success(plan) = TripImportParser.parse(text), !plan.items.isEmpty else { return nil }
        var left = limit
        var days: [(day: Date, items: [TripImportItem])] = []
        for day in plan.days() where left > 0 {
            let shown = Array(day.items.prefix(left))
            left -= shown.count
            days.append((day.day, shown))
        }
        return (plan.title, plan.isDraft, days, plan.items.count - (limit - left))
    }

    var body: some View {
        if let outline = Self.outline(text) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "airplane").foregroundStyle(Color.tpAccent)
                    Text(outline.title).font(.tp(13, .semibold)).lineLimit(1)
                    if outline.isDraft {
                        Text(language.text("가안", "Draft"))
                            .font(.tp(10, TaptionWeight.heading))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .foregroundStyle(Color.tpAccent)
                            .background(Capsule().stroke(Color.tpAccent, lineWidth: 1))
                    }
                }
                ForEach(Array(outline.days.enumerated()), id: \.offset) { _, day in
                    Text(day.day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(language.locale)))
                        .font(.tp(11, .semibold))
                        .foregroundStyle(Color.tpSecondary)
                    ForEach(day.items) { item in
                        HStack(spacing: 6) {
                            Text(clock(item)).font(.tp(11, .regular)).monospacedDigit().foregroundStyle(Color.tpSecondary).frame(width: 40, alignment: .leading)
                            Image(systemName: item.kind.symbol).font(.tp(11, .regular)).frame(width: 16)
                            Text(item.title).font(.tp(12, .regular)).lineLimit(1)
                            if item.isDraft && !outline.isDraft {
                                Text(language.text("가안", "Draft")).font(.tp(10, .regular)).foregroundStyle(Color.tpAccent)
                            }
                        }
                    }
                }
                if outline.hidden > 0 {
                    Text(language.text("외 \(outline.hidden)개", "+\(outline.hidden) more"))
                        .font(.tp(11, .regular))
                        .foregroundStyle(Color.tpSecondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
        }
    }

    /// 현지 시각 「09:30」.
    private func clock(_ item: TripImportItem) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(language.locale)
        style.timeZone = item.timeZone
        return item.start.formatted(style)
    }
}

/// 처음 세 건을 보이고 날짜별 지도와 상세 동작을 연다.
struct MapHomeAIRecordCards: View {
    let items: [AssistantRecordResult.Item]
    let total: Int
    let language: MapHomeLanguage
    var onOpen: (String) -> Void
    var onDay: (Date, AssistantRecordTarget.Mode) -> Void
    @State private var expanded = false

    static let visible = 3

    /// 카드 아랫줄: 날짜·시각 · 장소 · 금액.
    static func detail(_ item: AssistantRecordResult.Item, language: MapHomeLanguage) -> String {
        let when = [item.date, item.time].compactMap { $0 }.joined(separator: " ")
        let amount = item.amountKRW.map { $0.formatted(.number.precision(.fractionLength(0))) + language.text("원", " KRW") }
        return [when, item.place, amount].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.prefix(expanded ? items.count : Self.visible).enumerated()), id: \.offset) { _, item in
                HStack {
                    Button {
                        if let day = AssistantRecordQueryEngine.VisitContext.date(item.date, .current) { onDay(day, .map) }
                        else { onOpen(item.title) }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.tp(12, .semibold)).lineLimit(1)
                            Text(Self.detail(item, language: language)).font(.tp(11, .regular)).foregroundStyle(Color.tpSecondary).lineLimit(1)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    if let day = AssistantRecordQueryEngine.VisitContext.date(item.date, .current) {
                        Menu {
                            Button(language.text("지도에서 보기", "View route"), systemImage: "map") { onDay(day, .map) }
                            Button(language.text("사진·영상", "Photos and videos"), systemImage: "photo") { onDay(day, .photos) }
                            Button(language.text("지출 내역", "Expenses"), systemImage: "receipt") { onDay(day, .expenses) }
                            Button(language.text("하루 재생", "Play day"), systemImage: "play.circle") { onDay(day, .playback) }
                            Button(language.text("여행 영상 만들기", "Create video"), systemImage: "film") { onDay(day, .video) }
                            Button(language.text("제목으로 검색", "Search title"), systemImage: "magnifyingglass") { onOpen(item.title) }
                        } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }
                        .accessibilityLabel(language.text("이 날짜의 기록 열기", "Open records on this date"))
                    }
                }
            }
            if items.count > Self.visible {
                Button(expanded ? language.text("접기", "Collapse") : language.text("더 보기", "Show more")) { expanded.toggle() }
            }
            if total > min(items.count, expanded ? items.count : Self.visible) {
                Text(language.text("외 \(total - (expanded ? items.count : Self.visible))건", "+\(total - (expanded ? items.count : Self.visible)) more"))
                    .font(.tp(11, .regular)).foregroundStyle(Color.tpSecondary)
            }
        }
    }
}
