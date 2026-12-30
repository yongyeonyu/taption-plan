import SwiftUI

/// 팩 기간과 인사말, 기록을 담는 시즌 편지. 음원 출처는 설정에서 확인한다.
public struct SeasonPackMenuView: View {
    private let center: SeasonPackCenter
    private let packID: String
    private let model: SeasonPackMenuModel
    private let language: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    public init(center: SeasonPackCenter = .shared, packID: String, menu: SeasonPackManifest.Menu, language: String) {
        self.center = center; self.packID = packID; self.language = language
        model = SeasonPackMenuModel(menu, language: language)
    }

    @Environment(\.colorScheme) private var scheme
    @State private var legacyWish: String?

    private var isLetter: Bool { packID == "newyear" || packID == "seollal" }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    greeting
                    if isLetter, let period = center.goalPeriod {
                        SeasonGoalLetter(center: center, period: period, language: language, showLastYear: packID == "newyear")
                            .id(period.year)
                        if let legacyWish {
                            DisclosureGroup(SeasonPackText.ui("전에 적어 둔 소망", "My earlier wish", language: language)) {
                                Text(legacyWish).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                            }
                        }
                    }
                    ForEach(model.sections) { section in
                        let items = section.items.filter { item in
                            if case .credits = item { return false }
                            if isLetter && item.id == "wish" { return false }
                            return packID != "christmas" || item.id != "intro"
                        }
                        if !items.isEmpty {
                            if let heading = section.title, !heading.isEmpty, heading != model.title {
                                Text(heading).font(.headline).accessibilityAddTraits(.isHeader)
                            }
                            ForEach(items) { item in row(item) }
                        }
                    }
                    if packID == "christmas" {
                        Label(SeasonPackText.ui("해가 지면 트리에 불이 켜져요. 집을 톡 눌러 캐럴을 들어 보세요.", "The tree lights up at sunset. Tap home to hear a carol.", language: language), systemImage: "music.note")
                            .font(.body).padding().background(.background, in: RoundedRectangle(cornerRadius: 22))
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 12).frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(scheme == .dark ? Color(red: 0.13, green: 0.12, blue: 0.11) : Color(red: 1, green: 0.98, blue: 0.94))
            .onAppear {
                if isLetter, let wish = center.memoStore?.load(packID: packID, itemID: "wish"), !wish.text.isEmpty {
                    legacyWish = wish.text
                }
            }
            .navigationTitle(model.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(SeasonPackText.ui("닫기", "Close", language: language)) { dismiss() } }
            }
        }
        .presentationDetents(isLetter ? [.large] : [.medium, .large])
    }

    private var greeting: some View {
        VStack(spacing: 10) {
            if let pack = center.packs.first(where: { $0.id == packID }),
               let asset = pack.manifest.menuIcons?.first?.icon,
               let image = SeasonPackImageCache.shared.image(pack: pack, asset: asset) {
                Image(decorative: image, scale: 3).resizable().scaledToFit().frame(width: 86, height: 86)
                    .overlay {
                        if packID == "newyear", let year = center.goalPeriod?.year,
                           let slot = pack.manifest.textSlots?.first(where: { $0.content == "year" }), slot.rect.count == 4 {
                            Text(String(year)).font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(seasonHex: slot.color ?? "#FFFFFF"))
                                .position(x: (slot.rect[0] + slot.rect[2] / 2) * 86, y: (slot.rect[1] + slot.rect[3] / 2) * 86)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "sparkles").font(.title3).foregroundStyle(.orange).offset(x: 10)
                    }
                    .accessibilityHidden(true)
            }
            Text(message).font(.system(.title3, design: .rounded, weight: .bold))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let intervalText {
                Text(intervalText).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var message: String {
        switch packID {
        case "newyear":
            SeasonPackText.ui("올해의 나에게, 작은 약속을 보내요", "A little promise to my future self", language: language)
        case "seollal":
            SeasonPackText.ui("떡국 한 그릇, 복도 한가득!", "A warm bowl of soup and a year of good luck!", language: language)
        case "christmas":
            SeasonPackText.ui("오늘 밤, 트리 아래 선물이 왔어요!", "A gift under the tree tonight!", language: language)
        default:
            SeasonPackText.ui("오늘은 조금 특별한 날이에요", "A little surprise for today", language: language)
        }
    }

    private var intervalText: String? {
        guard let now = center.eventDate, let pack = center.packs.first(where: { $0.id == packID }),
              let span = center.windows.activeInterval(for: pack.manifest, at: now) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.calendar = center.calendar
        formatter.timeZone = center.calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        let start = formatter.string(from: span.start)
        let end = formatter.string(from: span.end.addingTimeInterval(-1))
        return SeasonPackText.ui("시즌 기간  {0}", "Season  {0}", language: language, arguments: [start == end ? start : "\(start) – \(end)"])
    }

    @ViewBuilder
    private func row(_ item: SeasonPackMenuModel.Item) -> some View {
        switch item {
        case .text(_, let label, let text):
            VStack(alignment: .leading, spacing: 4) {
                if let label { Text(label).font(.footnote).foregroundStyle(.secondary) }
                Text(text)
            }
        case .memo(let id, let label, let maxLength, let readOnlyAfter):
            SeasonPackMemoView(center: center, packID: packID, itemID: id, label: label, maxLength: maxLength, readOnlyAfter: readOnlyAfter, language: language)
        case .credits:
            EmptyView()
        case .link(_, let label, let url):
            Button(label.isEmpty ? url.absoluteString : label) { openURL(url) }
        case .toggle(let id, let label):
            SeasonPackToggleRow(key: "seasonPack.toggle.\(packID).\(id)", label: label)
        }
    }
}

private struct SeasonPackToggleRow: View {
    let key: String
    let label: String
    @AppStorage private var isOn: Bool

    init(key: String, label: String) {
        self.key = key; self.label = label
        _isOn = AppStorage(wrappedValue: false, key)
    }

    var body: some View { Toggle(label, isOn: $isOn) }
}

/// 설치된 팩의 음원 출처(제목·만든이·라이선스·출처). 설정 화면의 「시즌 팩 음원 출처」도 이 뷰를 쓴다.
public struct SeasonPackCreditsList: View {
    private let entries: [(pack: String, license: SeasonPackManifest.AudioTrack.License, credits: [String])]
    private let language: String

    public init(packs: [SeasonPack], language: String) {
        self.language = language
        entries = packs.flatMap { pack in
            (pack.manifest.audio ?? []).map { (pack.id, $0.license, (pack.manifest.credits ?? []).map { $0.resolve(language: language) }) }
        }
    }

    public var body: some View {
        if entries.isEmpty {
            Text(SeasonPackText.ui("등록된 음원이 없습니다", "No music credits yet", language: language)).foregroundStyle(.secondary)
        } else {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.license.title).font(.subheadline.weight(.semibold))
                    Text("\(entry.license.creator) · \(entry.license.license)").font(.footnote).foregroundStyle(.secondary)
                    if let url = URL(string: entry.license.source), url.scheme?.lowercased() == "https" {
                        Link(entry.license.source, destination: url).font(.caption)
                    }
                }
            }
        }
    }
}

/// 설정 › 「시즌 팩 음원 출처」 화면.
public struct SeasonPackCreditsScreen: View {
    private let center: SeasonPackCenter
    private let language: String

    public init(center: SeasonPackCenter = .shared, language: String) { self.center = center; self.language = language }

    public var body: some View {
        List { SeasonPackCreditsList(packs: center.packs, language: language) }
            .navigationTitle(SeasonPackText.ui("시즌 팩 음원 출처", "Season pack music credits", language: language))
    }
}
