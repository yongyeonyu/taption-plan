import SeasonPackKit
import MapKit
import SwiftUI

/// 일정에 붙일 장소 찾기(TVX1112A01): 이름으로 찾아 하나를 고른다. 여행지 둘레를 먼저 본다.
struct TravelPlacePicker: View {
    let language: MapHomeLanguage
    /// 처음에 넣어 둘 찾을 말(일정 이름).
    let query: String
    /// 여행지 가운데(경도, 위도). 있으면 그 둘레를 먼저 찾는다.
    let anchor: SIMD2<Double>?
    let onPick: (TravelItemPlace) -> Void
    /// 코스에서 곳 더하기(TVV1113A01): 이름·장소(없으면 nil)·짐작한 종류. 주어지면 「이름 그대로 더하기」 줄도 보인다.
    var onAdd: ((String, TravelItemPlace?, String) -> Void)?

    var packSlot: (([String]) -> [TripPackSlot]?)? = nil
    var onPack: (([TripPackPlacement], [TripPackSlot]) async -> Int)? = nil

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    @State private var text = ""
    @State private var results: [TravelItemPlace] = []
    @State private var details: [String: String] = [:]
    @State private var kinds: [String: String] = [:]
    @State private var isSearching = false
    @State private var didSearch = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(language.text("장소 이름", "Place name"), text: $text)
                            .focused($isFocused)
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                            .accessibilityIdentifier("travelPlaceQuery")
                        if isSearching { ProgressView() }
                    }
                }
                if let onPack, let packSlot {
                    NavigationLink {
                        TripPackBrowser(language: language, slot: packSlot, onAdd: onPack, finish: { dismiss() })
                    } label: {
                        Label(language.text("도시 팩에서 고르기", "Browse city packs"), systemImage: "map")
                    }
                    .accessibilityIdentifier("tripPackBrowse")
                }
                Section {
                    ForEach(results) { place in
                        Button {
                            onPick(place)
                            onAdd?(place.name, place, kinds[place.id] ?? "sight")
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name).foregroundStyle(TravelInk.plan)
                                if let detail = details[place.id], !detail.isEmpty {
                                    Text(detail).font(.caption).foregroundStyle(Color.tpSecondary).lineLimit(1)
                                }
                            }
                        }
                    }
                    let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let onAdd, !typed.isEmpty {
                        Button {
                            onAdd(typed, nil, TravelQuickEntry.parse(typed).kind ?? "sight")
                            dismiss()
                        } label: {
                            Label(language.text("「\(typed)」 그대로 더하기", "Add “\(typed)” as typed"), systemImage: "text.badge.plus").foregroundStyle(TravelInk.plan)
                        }
                        .accessibilityIdentifier("travelPlaceAddPlain")
                    }
                    if didSearch, results.isEmpty, !isSearching {
                        Text(language.text("찾은 곳이 없습니다. 다른 이름으로 찾아 보세요.", "Nothing found. Try another name.")).font(.footnote).foregroundStyle(Color.tpSecondary)
                    }
                }
            }
            .navigationTitle(language.text("장소 찾기", "Find a place"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() } } }
            .onAppear {
                text = query
                isFocused = true
                if !query.isEmpty { Task { await search() } }
            }
        }
        .preferredColorScheme(.light)
    }

    private func search() async {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return }
        isSearching = true
        defer {
            isSearching = false
            didSearch = true
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = wanted
        if let anchor {
            request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: anchor.y, longitude: anchor.x), latitudinalMeters: 200_000, longitudinalMeters: 200_000)
        }
        let items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        var found: [TravelItemPlace] = [], notes: [String: String] = [:], guessed: [String: String] = [:]
        for item in items.prefix(15) {
            let coordinate = item.placemark.coordinate
            let place = TravelItemPlace(name: item.name ?? wanted, latitude: coordinate.latitude, longitude: coordinate.longitude)
            guard !found.contains(place) else { continue }
            found.append(place)
            notes[place.id] = item.placemark.title ?? ""
            guessed[place.id] = TravelCoursePlanner.kind(forCategory: item.pointOfInterestCategory?.rawValue)
        }
        results = found
        details = notes
        kinds = guessed
    }
}

private struct TripPackBrowser: View {
    let language: MapHomeLanguage
    let slot: ([String]) -> [TripPackSlot]?
    let onAdd: ([TripPackPlacement], [TripPackSlot]) async -> Int
    let finish: () -> Void
    @State private var catalog: [TripPackCatalog.Entry]?
    @State private var offline = false

    var body: some View {
        List {
            if let catalog {
                if offline {
                    Text(language.text("목록을 갱신하지 못했습니다. 저장된 팩은 열 수 있어요.", "Could not refresh. Saved packs remain available."))
                        .font(.footnote)
                }
                if catalog.isEmpty && !offline { Text(language.text("아직 등록된 도시가 없습니다.", "No cities available yet.")) }
                ForEach(catalog) { entry in
                    NavigationLink {
                        TripPackCandidates(entry: entry, language: language, slot: slot, onAdd: onAdd, finish: finish)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(language == .korean ? entry.nameKo : entry.city.capitalized)
                            Text(language.text("장소 \(entry.count)개", "\(entry.count) places") + " · " + ByteCountFormatter.string(fromByteCount: Int64(entry.archive.bytes), countStyle: .file))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button(language.text("목록 새로고침", "Refresh list")) { Task { await refresh() } }
            } else { ProgressView() }
        }
        .navigationTitle(language.text("도시 팩", "City packs"))
        .task { if catalog == nil { await refresh() } }
    }

    private func refresh() async {
        #if DEBUG && targetEnvironment(simulator)
        if TripPackPreview.enabled { catalog = [SampleTripPack.entry]; return }
        #endif
        let result = await TripPackLibrary.shared.catalog()
        guard !Task.isCancelled else { return }
        offline = result.offline
        catalog = result.entries
    }
}

private struct TripPackCandidates: View {
    let entry: TripPackCatalog.Entry
    let language: MapHomeLanguage
    let slot: ([String]) -> [TripPackSlot]?
    let onAdd: ([TripPackPlacement], [TripPackSlot]) async -> Int
    let finish: () -> Void
    @State private var pack: TripPack?
    @State private var failed = false
    @State private var query = ""
    @State private var results: [TripPackItem] = []
    @State private var chosen: [TripPackItem] = []
    @State private var preview: Preview?
    @State private var saving = false
    @State private var saved = 0
    @State private var noRoom = false
    @State private var changed = false
    @State private var search = TripPackSearch()
    @State private var online = false

    var body: some View {
        List {
            if failed {
                Button(language.text("팩을 열지 못했습니다. 다시 받기", "Could not open pack. Retry")) { Task { await load() } }
            } else if pack == nil { ProgressView() }
            else {
                Toggle(language.text("온라인 검색도 사용", "Include online search"), isOn: $online)
                if online { Text(language.text("검색어가 검색 서비스에 전달됩니다.", "Search terms are sent to the search service.")).font(.caption) }
                if results.isEmpty { Text(language.text("검색 결과가 없습니다.", "No results.")) }
                ForEach(results) { item in
                    Button {
                        if let index = chosen.firstIndex(where: { $0.id == item.id }) {
                            chosen.remove(at: index)
                        } else { chosen.append(item) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(language == .korean ? item.nameKo : item.name)
                                Text(item.area).font(.caption).foregroundStyle(.secondary)
                                if TripPackCategory(rawValue: item.category)?.isSafetyInfo == true {
                                    Text(language.text("확인일 ", "Checked ") + item.checkedAt)
                                    if TripPackSearch.needsCheck(item) { Text(language.text("오래된 정보 · 확인 필요", "Out of date · Verify first")).bold() }
                                }
                            }
                            Spacer()
                            if let index = chosen.firstIndex(where: { $0.id == item.id }) {
                                Text(String(index + 1))
                                    .font(.subheadline.bold().monospacedDigit())
                                    .foregroundStyle(Color(uiColor: .systemBackground))
                                    .padding(6).frame(minWidth: 30, minHeight: 30)
                                    .background(Color.primary, in: Capsule())
                                    .accessibilityLabel(language.text("선택 순서 ", "Selection order ") + String(index + 1))
                            } else {
                                Image(systemName: "circle").font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
        }
        .navigationTitle(language == .korean ? entry.nameKo : entry.city.capitalized)
        .searchable(text: $query)
        .task { if pack == nil { await load() } }
        .task(id: SearchID(version: pack?.version, query: query, online: online)) {
            guard let pack else { return }
            let text = online && query.allSatisfy({ $0.isLetter || $0 == " " }) ? query : ""
            let local = await search.localItems(query, in: pack)
            if !Task.isCancelled { results = local }
            guard !text.isEmpty, let matches = await search.debouncedSearch(text, in: pack), !Task.isCancelled else { return }
            results = matches.items
        }
        .safeAreaInset(edge: .bottom) {
            if !chosen.isEmpty {
                HStack {
                    Button(language.text("선택 해제", "Clear")) { chosen.removeAll() }
                    Spacer()
                    Button(language.text("일정 미리보기 (\(chosen.count))", "Preview (\(chosen.count))")) {
                        guard let pack else { return }
                        let places = chosen.compactMap { TripPackPlacement.make($0, in: pack) }
                        guard places.count == chosen.count, let times = slot(places.map(\.kind)) else { noRoom = true; return }
                        preview = Preview(places: places, times: times)
                    }.buttonStyle(.borderedProminent)
                }.padding().background(.regularMaterial)
            }
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
        .interactiveDismissDisabled(saving)
        .overlay { if saving { ProgressView() } }
        .sheet(item: $preview, onDismiss: {
            guard saving else { return }
            saving = false
            if saved == chosen.count { finish() }
            else { chosen.removeFirst(saved); changed = true }
        }) { plan in
            NavigationStack {
                List(chosen.indices, id: \.self) { index in
                    let time = plan.times[index], item = chosen[index]
                    VStack(alignment: .leading, spacing: 5) {
                        Text(time.day + " · " + TravelQuickEntrySheet.clock(time.start) + "–" + TravelQuickEntrySheet.clock(time.start + time.duration))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        Text(language == .korean ? item.nameKo : item.name).font(.headline)
                        Text(item.address ?? item.area).font(.subheadline)
                        if !item.note.isEmpty { Text(item.note).font(.subheadline) }
                        let source = item.source == "tour_api" ? language.text("한국관광공사 TourAPI", "Korea Tourism Organization TourAPI") : language.text("도시 팩", "City pack")
                        Text(source + " · " + language.text("확인일 ", "Checked ") + item.checkedAt)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .navigationTitle(language.text("일정 미리보기", "Preview itinerary"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { preview = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(language.text("일정에 넣기", "Add to itinerary")) {
                            guard !saving else { return }
                            saving = true
                            Task { @MainActor in
                                saved = await onAdd(plan.places, plan.times)
                                preview = nil
                            }
                        }
                    }
                }
                .disabled(saving)
                .interactiveDismissDisabled(saving)
                .overlay { if saving { ProgressView() } }
            }
        }
        .alert(language.text("빈 시간이 부족합니다. 선택을 줄여 주세요.", "Not enough time. Select fewer places."), isPresented: $noRoom) {}
        .alert(language.text("저장 중단 · \(saved)건 반영. 남은 일정을 다시 확인하세요.", "Stopped after saving \(saved). Review remaining items."), isPresented: $changed) {}
    }

    private struct Preview: Identifiable {
        let id = UUID()
        let places: [TripPackPlacement]
        let times: [TripPackSlot]
    }

    private struct SearchID: Equatable { let version: Int?; let query: String; let online: Bool }

    private func load() async {
        failed = false
        #if DEBUG && targetEnvironment(simulator)
        if TripPackPreview.enabled {
            pack = entry.verified(SampleTripPack.data)
            failed = pack == nil
            return
        }
        #endif
        let result = await TripPackLibrary.shared.load(entry, engine: SeasonPackCenter.shared.backgroundEngine)
        guard !Task.isCancelled else { return }
        pack = result
        failed = result == nil
    }
}
