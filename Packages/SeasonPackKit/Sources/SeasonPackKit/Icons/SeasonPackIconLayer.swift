import SwiftUI

/// 지도 위 이벤트 아이콘 레이어. 매니페스트의 `menuIcons[]`만 읽고, 구간 밖이면 뷰를 만들지 않는다.
/// 아이콘은 44pt 이상 히트 영역을 열고 누르면 그 팩이 정의한 메뉴 시트가 열린다.
public struct SeasonPackIconLayer: View {
    private let center: SeasonPackCenter
    private let origin: CGPoint?
    @State private var opened: SeasonPackPlacedIcon?

    /// `origin`은 집 아이콘의 화면 위치(없으면 화면 오른쪽 가운데쯤).
    public init(center: SeasonPackCenter = .shared, origin: CGPoint? = nil) { self.center = center; self.origin = origin }

    public var body: some View {
        GeometryReader { proxy in
            let base = origin ?? CGPoint(x: proxy.size.width - 52, y: proxy.size.height * 0.42)
            let icons = center.placedIcons(origin: base, bounds: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                ForEach(icons) { placed in
                    if let pack = center.active, let image = SeasonPackImageCache.shared.image(pack: pack, asset: placed.icon.icon) {
                        Button { opened = placed } label: {
                            Image(decorative: image, scale: 3).resizable().scaledToFit().frame(width: 32, height: 32)
                                .frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(placed.icon.label?.resolve(language: center.host?.languageCode ?? "en") ?? "")
                        .position(x: base.x + placed.offset.x, y: base.y + placed.offset.y)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .sheet(item: $opened) { placed in
            SeasonPackMenuView(center: center, packID: placed.packID, menu: placed.icon.menu, language: center.host?.languageCode ?? "en")
        }
    }
}

/// 실제 지도에서는 팩의 집 기준 좌표를 쓰지 않고 검색·날짜와 같은 줄에 한 자리만 쓴다.
public struct SeasonPackToolbarButton: View {
    private let center: SeasonPackCenter
    @State private var opened: SeasonPackPlacedIcon?

    @State private var hasLetter = false
    private var letterYear: Int? {
        guard center.toolbarIcons.contains(where: { $0.packID == "newyear" }) else { return nil }
        return center.goalPeriod.map { $0.year - 1 }
    }

    public init(center: SeasonPackCenter = .shared) { self.center = center }

    private var language: String { center.host?.languageCode ?? "en" }

    public var body: some View {
        Group {
            if let first = center.toolbarIcons.first {
                if center.toolbarIcons.count == 1 {
                    Button { opened = first } label: { badge(first) }
                        .accessibilityLabel(label(first))
                } else {
                    Menu {
                        ForEach(center.toolbarIcons) { item in
                            Button(label(item)) { opened = item }
                        }
                    } label: { badge(first) }
                    .accessibilityLabel(SeasonPackText.ui("시즌 편지", "Season letters", language: language))
                }
            }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hasLetter {
                Image(systemName: "envelope.fill").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white).frame(width: 19, height: 19)
                    .background(Color(red: 0.67, green: 0.26, blue: 0.19), in: Circle())
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityHint(hasLetter ? SeasonPackText.ui("지난해 목표가 도착했어요", "Last year’s goals are here", language: language) : "")
        .task(id: letterYear) {
            guard let year = letterYear, let store = center.memoStore else { hasLetter = false; return }
            let exists = await store.hasGoals(year: year)
            if !Task.isCancelled, hasLetter != exists { hasLetter = exists }
        }
        .sheet(item: $opened) { item in
            SeasonPackMenuView(center: center, packID: item.packID, menu: item.icon.menu, language: language)
        }
    }

    private func label(_ item: SeasonPackPlacedIcon) -> String {
        item.icon.label?.resolve(language: language) ?? item.icon.menu.title?.resolve(language: language)
            ?? SeasonPackText.ui("시즌 편지", "Season letter", language: language)
    }

    private func badge(_ item: SeasonPackPlacedIcon) -> some View {
        Group {
            if let pack = center.packs.first(where: { $0.id == item.packID }),
               let image = SeasonPackImageCache.shared.image(pack: pack, asset: item.icon.icon) {
                Image(decorative: image, scale: 3).resizable().scaledToFit()
            } else {
                Image(systemName: "envelope.fill").foregroundStyle(.orange)
            }
        }
        .frame(width: 32, height: 32)
        .frame(width: 40, height: 40)
        .background(.regularMaterial, in: Circle())
        .overlay(Circle().stroke(.primary.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 3, y: 2)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
}

/// 홈과 시험 화면이 같은 배치를 사용한다. 날짜 아래에 펼치기 화살표가 있어도 첫 줄을 기준으로 정렬한다.
public struct SeasonPackToolbar<Search: View, Badge: View>: View {
    let center: SeasonPackCenter
    let width: CGFloat
    let search: Search
    let date: Badge

    public init(center: SeasonPackCenter = .shared, width: CGFloat, @ViewBuilder search: () -> Search, @ViewBuilder date: () -> Badge) {
        self.center = center
        self.width = max(44, width)
        self.search = search()
        self.date = date()
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 4) {
            search.frame(width: width, height: 40)
            SeasonPackToolbarButton(center: center).frame(width: width, height: 40)
            date.frame(width: width)
        }
    }
}
