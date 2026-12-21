import CoreLocation
import TaptionPlanCore
import SwiftUI
import TaptionPlanStore

// MARK: - 코스 보기(TVV1113A01)

/// 코스 보기의 계산: 그날 일정을 시간 순서로 놓고, 재생 헤드 기준으로 지금 일정과 진행률을 고른다.
enum TravelCourse {
    /// 숙소 칸(숙박 알림으로 만든 칸)이면 그날 몫 시간 대신 묵는 기간 전체: 「12/20 – 12/23 · 3박」(STY1129A03).
    /// 보는 날(`day`, `YYYY-MM-DD`)이 가운데 날이면 「3박 중 2박째」, 체크아웃 날이면 「체크아웃」(STY1130A01).
    static func stayText(_ stay: TravelStayFields?, day: String? = nil, language: MapHomeLanguage) -> String? {
        guard let stay, stay.nights > 0, let checkIn = monthDay(stay.checkIn), let checkOut = monthDay(stay.checkOut) else { return nil }
        let tail: String
        if let day, day == stay.checkOut {
            tail = language.text("체크아웃", "Check-out")
        } else if let day, let night = TravelTripDay.days(from: stay.checkIn, to: day), night >= 1, night < stay.nights {
            tail = language.text("\(stay.nights)박 중 \(night + 1)박째", "\(stay.nights) nights, night \(night + 1)")
        } else {
            tail = stay.nights == 1 ? language.text("1박", "1 night") : language.text("\(stay.nights)박", "\(stay.nights) nights")
        }
        return "\(checkIn) – \(checkOut) · \(tail)"
    }

    /// `YYYY-MM-DD` → 「12/20」.
    private static func monthDay(_ key: String) -> String? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return "\(parts[1])/\(parts[2])"
    }

    /// 코스의 굵은 곳들을 시간 순서로(시작이 같으면 번호 순). 세부 계획은 빠지되, 딸린 곳이 그날에 없으면 굵은 곳으로 친다.
    static func ordered(_ blocks: [TravelPlanTableModel.Block]) -> [TravelPlanTableModel.Block] {
        let ids = Set(blocks.map(\.id))
        return blocks.filter { block in block.parentID.map { !ids.contains($0) || $0 == block.id } ?? true }
            .sorted { ($0.startMinute, $0.id) < ($1.startMinute, $1.id) }
    }

    /// 그 곳에 딸린 세부 계획들(시간 순서).
    static func details(of parent: TravelPlanTableModel.Block, in blocks: [TravelPlanTableModel.Block]) -> [TravelPlanTableModel.Block] {
        blocks.filter { $0.parentID == parent.id && $0.id != parent.id }.sorted { ($0.startMinute, $0.id) < ($1.startMinute, $1.id) }
    }

    /// 새 세부 계획의 시각: 그 곳 안에서 마지막 세부 끝(없으면 그 곳 시작)부터 30분, 그 곳 끝을 넘지 않게. 자리가 없으면 끝 15분.
    static func detailSlot(parent: TravelPlanTableModel.Block, details: [TravelPlanTableModel.Block]) -> (start: Int, duration: Int) {
        let length = max(5, parent.endMinute - parent.startMinute)
        let wanted = max(parent.startMinute, details.map(\.endMinute).max() ?? parent.startMinute)
        let start = min(wanted, parent.endMinute - min(15, length))
        return (start, max(5, min(30, parent.endMinute - start)))
    }

    /// 지금 일정: 그 시각이 든 일정(겹치면 늦게 시작한 것), 없으면 다음에 올 일정, 그것도 없으면 마지막 일정.
    static func currentIndex(_ blocks: [TravelPlanTableModel.Block], minute: Int) -> Int? {
        guard !blocks.isEmpty else { return nil }
        if let inside = blocks.lastIndex(where: { $0.startMinute <= minute && minute < $0.endMinute }) { return inside }
        return blocks.firstIndex { $0.startMinute > minute } ?? blocks.count - 1
    }

    /// 그 일정 안에서의 진행률(0~1). 시작 전이면 0, 끝난 뒤면 1.
    static func progress(_ block: TravelPlanTableModel.Block, minute: Int) -> Double {
        let length = max(1, block.endMinute - block.startMinute)
        return min(max(Double(minute - block.startMinute) / Double(length), 0), 1)
    }

    /// 이전·다음 단추가 옮겨 갈 시각. 끝이면 nil.
    static func neighborStart(_ blocks: [TravelPlanTableModel.Block], current: Int, step: Int) -> Int? {
        blocks.indices.contains(current + step) ? blocks[current + step].startMinute : nil
    }
}

/// 코스 보기: 위에 지금 일정 카드(그림·이름·진행 막대·이전/다음), 아래에 시간 순서 목록. 그림은 그 일정 시간에 찍은 사진, 없으면 일정 색에 종류 아이콘.
struct TravelCourseView: View {
    let table: TravelPlanTableModel
    /// 그날 일정의 실제 시각(사진을 찾을 때 쓴다).
    let items: [TravelTripItem]
    let language: MapHomeLanguage
    let playMinute: Int
    let photos: ApplePhotoLibraryService
    @Binding var selectedID: String?
    let onScrub: (Int) -> Void
    let onEdit: (TravelPlanTableModel.Block) -> Void
    /// 「곳 더하기」: 장소를 찾아 그날 코스 끝에 붙인다.
    var onAddStop: () -> Void = {}
    /// 그 곳에 세부 계획을 더한다(편집기가 그 곳 안의 시각으로 열린다).
    var onAddDetail: (TravelPlanTableModel.Block) -> Void = { _ in }
    /// 끌어서 순서를 바꿈: 함께 옮겨질 일정들의 걸음. 밀어서 지움.
    var onReorder: (TravelPlanHistory.Step) -> Void = { _ in }
    var onDelete: (TravelPlanTableModel.Block) -> Void = { _ in }
    /// 여행 전에 보일 위키백과 대표 사진(C6). 찍은 사진이 있으면 그것이 먼저다.
    var placePhotos: [String: TravelPlacePhoto] = [:]
    /// 보고 있는 날(`YYYY-MM-DD`). 숙소 칸의 「n박째」에 쓴다.
    var dayKey: String?
    let photoStore: TravelPlacePhotoStore
    let photoTripID: String
    let photoStops: [TravelPlanStop]
    @State private var visibleRows: Set<String> = []

    private struct PhotoRequest: Equatable {
        let trip: String
        let day: String?
        let ids: [String]
        let stops: [TravelPlanStop]

        var places: [TravelPlacePhotoStore.Place] {
            let wanted = Set(ids)
            let selected = stops.filter { $0.tripID == trip && $0.itemID.map(wanted.contains) == true }
            let matches = TravelPlacePhotoStore.Place.places(tripID: trip, stops: selected)
            let byID = Dictionary(matches.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
            return ids.compactMap { byID[$0] }
        }
    }

    /// 순서를 바꿀 수 없을 때 잠깐 보이는 안내.
    @State private var notice = ""
    /// 「순서 편집」: 길게 누르기·밀기를 몰라도 손잡이와 지우기 단추로 고친다(TVX1116A01).
    @State private var isEditing = false

    @State private var images: [String: UIImage] = [:]

    private var blocks: [TravelPlanTableModel.Block] { TravelCourse.ordered(table.blocks) }

    var body: some View {
        let blocks = self.blocks
        let current = TravelCourse.currentIndex(blocks, minute: playMinute)
        let ids = TravelPhotoWindow.ids(blocks.map(\.id), current: current, visible: visibleRows)
        let request = PhotoRequest(trip: photoTripID, day: dayKey, ids: ids, stops: photoStops)

        VStack(spacing: 0) {
            if let current {
                nowCard(blocks, current)
                Divider().overlay(TravelInk.border)
                if !notice.isEmpty {
                    Text(notice).font(.caption).foregroundStyle(TravelInk.actual).padding(.horizontal, 12).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(4))
                            if !Task.isCancelled { notice = "" }
                        }
                }
                ScrollViewReader { proxy in
                    List {
                        ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                            VStack(spacing: 0) {
                                if index > 0 { legRow(from: blocks[index - 1], to: block) }
                                row(block, order: index + 1, isCurrent: index == current)
                                // 지금 일정이거나 고른 곳은 펼쳐서 세부 계획과 「세부 더하기」를 보인다.
                                if index == current || selectedID == block.id { detailRows(block) }
                            }
                                .onAppear { if !visibleRows.contains(block.id) { visibleRows.insert(block.id) } }
                                .onDisappear { if visibleRows.contains(block.id) { visibleRows.remove(block.id) } }
                                .travelDayBoardDrag(block.id)
                                .listRowInsets(EdgeInsets())
                                .listRowSeparator(.hidden)
                                .listRowBackground(index == current ? TravelInk.planTint : Color.clear)
                        }
                        // 길게 눌러 끌면 순서가 바뀌고, 시각은 그 구간 안에서 순서대로 다시 잡힌다. 「순서 편집」을 누르면 손잡이와 지우기 단추가 보인다.
                        .onMove { from, to in reorder(blocks, from: from, to: to) }
                        .onDelete { offsets in offsets.map { blocks[$0] }.forEach(onDelete) }
                        HStack(spacing: 8) { addStopButton; TravelCourseSortButton(language: language) }.frame(maxWidth: .infinity).padding(.vertical, 8)
                            .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, 44)
                    .environment(\.editMode, .constant(isEditing ? .active : .inactive))
                    .onChange(of: current) { _, index in withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(blocks[index].id, anchor: .center) } }
                }
            } else {
                VStack(spacing: 10) {
                    Text(language.text("갈 곳을 굵직하게 먼저 더해 보세요. 세부 계획은 나중에 적어도 됩니다.", "Add the main stops first. You can fill in details later."))
                        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(TravelInk.plan.opacity(0.7))
                    addStopButton
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(TravelInk.plan)
        .task(id: request) {
            await photoStore.load(request.places, tripID: request.trip)
        }
        .task(id: request) {
            let wanted = Set(request.ids)
            await loadPhotos(blocks.filter { wanted.contains($0.id) })
        }
        .accessibilityIdentifier("travelCourse")
    }

    /// 앞 일정에서 오는 이동 수단(TRP1125A01). 모르면 줄을 넣지 않는다.
    @ViewBuilder
    private func legRow(from previous: TravelPlanTableModel.Block, to next: TravelPlanTableModel.Block) -> some View {
        if next.kind != "transfer", previous.kind != "transfer",
           let item = items.first(where: { $0.itemID == next.id }),
           case let travel = MapHomeTripLegs.travel(from: items.first { $0.itemID == previous.id }, to: item, items: items),
           let mode = travel.mode {
            HStack(spacing: 6) {
                Image(systemName: mode.symbol)
                Text(mode.label(language))
                if let minutes = travel.minutes { Text(TravelQuickEntrySheet.durationText(minutes, language: language)) }
                Spacer(minLength: 0)
            }
            .font(.caption2)
            .opacity(0.75)
            .padding(.leading, 84)
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("travelCourseLeg")
        }
    }

    /// 펼친 곳 아래의 세부 계획 줄들과 「세부 더하기」.
    private func detailRows(_ parent: TravelPlanTableModel.Block) -> some View {
        VStack(spacing: 0) {
            ForEach(TravelCourse.details(of: parent, in: table.blocks)) { detail in
                Button { onEdit(detail) } label: {
                    HStack(spacing: 8) {
                        Text(clock(detail.startMinute)).font(.caption.monospacedDigit()).opacity(0.7).frame(width: 44, alignment: .leading)
                        Text(detail.title).font(.caption.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(TravelQuickEntrySheet.durationText(detail.endMinute - detail.startMinute, language: language)).font(.caption2).opacity(0.6)
                    }
                    .frame(height: TaptionControl.chip)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button { onAddDetail(parent) } label: {
                Label(language.text("세부 더하기", "Add detail"), systemImage: "plus").font(.caption.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: TaptionControl.chip).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("travelCourseAddDetail")
        }
        .padding(.leading, 84)
        .padding(.trailing, 12)
        .padding(.bottom, 4)
    }

    private func reorder(_ blocks: [TravelPlanTableModel.Block], from: IndexSet, to: Int) {
        guard let source = from.first, let tripID = items.first?.tripID else { return }
        guard let moves = TravelCoursePlanner.reorder(blocks, from: source, to: to) else {
            notice = language.text("예약된 일정이나 잠을 사이에 두고는 순서를 바꿀 수 없습니다.", "You can’t reorder across a booked plan or sleep.")
            return
        }
        if let step = TravelPlanHistory.Step.reorder(tripID: tripID, moves: moves, title: blocks[source].title) { onReorder(step) }
    }

    private var addStopButton: some View {
        Button(action: onAddStop) {
            Label(language.text("곳 더하기", "Add a stop"), systemImage: "plus").font(.footnote.weight(.medium))
                .padding(.horizontal, 14).frame(height: TaptionControl.chip)
                .foregroundStyle(TravelInk.land).background(TravelInk.plan, in: Capsule())
                .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("travelCourseAddStop")
    }

    private func nowCard(_ blocks: [TravelPlanTableModel.Block], _ index: Int) -> some View {
        let block = blocks[index]
        return HStack(spacing: 10) {
            thumbnail(block, side: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("\(index + 1). " + block.title).font(.subheadline.weight(.medium)).strikethrough(block.isCancelled).lineLimit(1)
                    if block.isCancelled {
                        Text(language.text("취소됨", "Canceled")).font(.caption.weight(.bold)).foregroundStyle(TravelInk.actual)
                    } else if block.tripStatus == .booked {
                        TripItemStatusBadge(status: .booked, language: language)
                    }
                }
                Text(stayText(block) ?? (clock(block.startMinute) + " – " + clock(block.endMinute) + " · " + TravelQuickEntrySheet.durationText(block.endMinute - block.startMinute, language: language)))
                    .font(.caption.monospacedDigit()).opacity(0.8)
                ProgressView(value: TravelCourse.progress(block, minute: playMinute)).tint(TravelInk.plan)
                // 받아 온 사진에는 작가·라이선스나 출처 사이트를 함께 적는다(지도 그림·내 사진은 표시가 없다).
                // 웹 사진은 출처 표시를 누르면 원래 쪽(블로그 글 등)을 연다(ASR1124A01). 목록·지도 핀의 작은 사진을 누르면 이 카드로 온다(WPA1124A02).
                if images[block.id] == nil, let photo = placePhotos[block.id] { photoCredit(photo) }
                HStack {
                    Text(clock(playMinute)).font(.caption2.monospacedDigit()).opacity(0.7)
                    Spacer()
                    if blocks.count > 1 {
                        Button { withAnimation(.snappy(duration: 0.2)) { isEditing.toggle() } } label: {
                            Text(isEditing ? language.text("완료", "Done") : language.text("순서 편집", "Reorder")).font(.caption.weight(.medium))
                                .padding(.horizontal, 10).frame(height: TaptionControl.chip)
                                .foregroundStyle(isEditing ? TravelInk.land : TravelInk.plan)
                                .background(isEditing ? TravelInk.plan : TravelInk.planTint, in: Capsule())
                                .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("travelCourseEdit")
                    }
                    step("backward.end.fill", language.text("이전 일정", "Previous plan"), to: TravelCourse.neighborStart(blocks, current: index, step: -1))
                    step("forward.end.fill", language.text("다음 일정", "Next plan"), to: TravelCourse.neighborStart(blocks, current: index, step: 1))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityIdentifier("travelCourseNow")
    }

    @ViewBuilder
    private func photoCredit(_ photo: TravelPlacePhoto) -> some View {
        if let credit = TravelPhotoAttribution.text(credit: photo.credit, source: photo.source, language: language) {
            if let page = photo.page {
                Link(destination: page) { Text(credit).underline() }
                    .font(.taptionFixed(size: TaptionType.caption)).opacity(0.6).lineLimit(1)
                    .accessibilityLabel(credit)
                    .accessibilityHint(language.text("출처 쪽을 엽니다", "Opens the source page"))
                    .accessibilityIdentifier("travelCoursePhotoCredit")
            } else {
                Text(credit).font(.taptionFixed(size: TaptionType.caption)).opacity(0.6).lineLimit(1)
                    .accessibilityLabel(credit)
                    .accessibilityIdentifier("travelCoursePhotoCredit")
            }
        }
    }

    private func step(_ symbol: String, _ label: String, to minute: Int?) -> some View {
        Button { if let minute { onScrub(minute) } } label: {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: TaptionControl.round, height: TaptionControl.chip)
                .background(TravelInk.planTint, in: Capsule())
                .taptionTouchTarget(visualWidth: TaptionControl.round, visualHeight: TaptionControl.chip)
        }
        .buttonStyle(.plain)
        .opacity(minute == nil ? 0.3 : 1)
        .disabled(minute == nil)
        .accessibilityLabel(label)
    }

    private func row(_ block: TravelPlanTableModel.Block, order: Int, isCurrent: Bool) -> some View {
        let detailCount = TravelCourse.details(of: block, in: table.blocks).count
        return HStack(spacing: 10) {
            // 일정을 선택하는 단추와 속성 단추는 손가락과 VoiceOver에서 각각 눌린다.
            Button {
                if selectedID != block.id { selectedID = block.id }
                onScrub(block.startMinute)
            } label: {
                HStack(spacing: 10) {
                    Text("\(order)").font(.footnote.weight(.medium).monospacedDigit()).frame(width: 22)
                    thumbnail(block, side: 40).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(block.title).font(.footnote.weight(.medium)).strikethrough(block.isCancelled).lineLimit(1)
                            if block.isCancelled {
                                Text(language.text("취소됨", "Canceled")).font(.caption2.weight(.bold)).foregroundStyle(TravelInk.actual)
                            } else if block.tripStatus == .booked {
                                TripItemStatusBadge(status: .booked, language: language)
                            }
                            if detailCount > 0, !(isCurrent || selectedID == block.id) {
                                Text("+\(detailCount)")
                                    .font(.tp(TaptionType.caption, .medium).monospacedDigit())
                                    .foregroundStyle(TravelInk.plan.opacity(0.7))
                                    .fixedSize()
                            }
                        }
                        Text(stayText(block) ?? (clock(block.startMinute) + " · " + TravelQuickEntrySheet.durationText(block.endMinute - block.startMinute, language: language)))
                            .font(.caption2.monospacedDigit()).opacity(0.7)
                    }
                    Spacer(minLength: 0)
                    if let tripID = items.first?.tripID { TripShareLockBadge(tripID: tripID, itemID: block.id, language: language) }
                    if isCurrent { Image(systemName: "chart.bar.fill").font(.system(size: 13)).accessibilityHidden(true) }
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isCurrent || selectedID == block.id ? .isSelected : [])
            .accessibilityIdentifier("travelCourseStop-\(block.id)")
            Button { onEdit(block) } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: TaptionMenuMetrics.minimumHitSize, height: TaptionMenuMetrics.minimumHitSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("속성", "Details"))
            .accessibilityIdentifier("travelCourseDetails-\(block.id)")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .id(block.id)
    }

    /// 그 일정 시간에 찍은 사진, 없으면 일정 색 바탕에 종류 아이콘.
    private func thumbnail(_ block: TravelPlanTableModel.Block, side: CGFloat) -> some View {
        ZStack {
            if let image = images[block.id] ?? placePhotos[block.id]?.image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                TravelPlanTable.tint(block.colorHex)
                Image(systemName: TripImportItem.Kind(rawValue: block.kind)?.symbol ?? "mappin").font(.system(size: side * 0.4, weight: .semibold))
                    .foregroundStyle(TravelPlanTable.ink(block.colorHex))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: TaptionCorner.small))
        .overlay { RoundedRectangle(cornerRadius: TaptionCorner.small).stroke(TravelInk.border, lineWidth: 1) }
    }

    private func clock(_ minute: Int) -> String { TravelQuickEntrySheet.clock(minute) }
    private func stayText(_ block: TravelPlanTableModel.Block) -> String? {
        TravelCourse.stayText(items.first { $0.itemID == block.id }?.stay, day: dayKey, language: language)
    }

    /// 사진 접근이 이미 허용돼 있을 때만, 일정마다 그 시간에 찍은 첫 사진(화면 캡처 제외)을 작게 읽는다. 여기서 권한을 묻지 않는다.
    private func loadPhotos(_ blocks: [TravelPlanTableModel.Block]) async {
        guard !Task.isCancelled else { return }
        guard photos.permissionState().isGranted else {
            if !images.isEmpty { images.removeAll() }
            return
        }
        let ids = Set(blocks.map(\.id))
        if !images.keys.allSatisfy(ids.contains) { images = images.filter { ids.contains($0.key) } }
        let spans = Dictionary(items.map { ($0.itemID, TimeSpan(start: $0.start, end: $0.end)) }) { first, _ in first }
        let service = photos
        for block in blocks where images[block.id] == nil {
            guard let span = spans[block.id], !Task.isCancelled else { continue }
            guard let found = await service.firstPhotoID(in: span), let data = try? await service.thumbnailJPEG(localIdentifier: found, size: CGSize(width: 192, height: 192)),
                  let image = await TravelPhotoDecoder.shared.thumbnail(data), !Task.isCancelled else { continue }
            images[block.id] = image
        }
    }
}

enum TravelPhotoWindow {
    static let capacity = 16

    static func ids(_ ordered: [String], current: Int?, visible: Set<String>) -> [String] {
        guard ordered.count > capacity else { return ordered }
        let focus = current.flatMap { ordered.indices.contains($0) ? $0 : nil } ?? 0
        var indices: Set<Int> = [focus]
        for i in ordered.indices where visible.contains(ordered[i]) {
            indices.insert(i)
            if indices.count == capacity { break }
        }
        let center = ordered.firstIndex(where: visible.contains) ?? focus
        let start = min(max(0, center - capacity / 4), ordered.count - capacity)
        for index in start..<(start + capacity) where indices.count < capacity { indices.insert(index) }
        return indices.sorted().map { ordered[$0] }
    }
}

/// 코스를 먼저 짜는 흐름의 계산(TVV1113A01): 어느 탭이 먼저인지, 새 곳의 시각, 찾은 장소의 종류.
enum TravelCoursePlanner {
    /// 계획표를 먼저 보기로 고른 여행이 아니면 코스가 먼저 열린다.
    static func showsCourse(_ tableTrips: String, tripID: String) -> Bool {
        !tableTrips.split(separator: ",").contains(Substring(tripID))
    }

    /// 탭을 고른 뒤의 기억 값. 오래된 여행 번호가 끝없이 쌓이지 않게 40개까지만 둔다.
    static func tableTrips(_ stored: String, tripID: String, showsCourse: Bool) -> String {
        var ids = stored.split(separator: ",").map(String.init).filter { $0 != tripID }
        if !showsCourse { ids.append(tripID) }
        return ids.suffix(40).joined(separator: ",")
    }

    /// 코스 끝에 붙일 새 곳의 시각: 그날 마지막 일정 끝(없으면 오늘은 지금, 아니면 09:00)에서 종류 기본 길이만큼. 하루를 넘으면 자정까지로 줄인다.
    /// 밤의 잠(수면)은 하루의 끝이라 건너뛰고 그 앞 일정 뒤에 잇는다.
    static func nextSlot(blocks: [TravelPlanTableModel.Block], kind: String, nowMinute: Int?) -> (start: Int, duration: Int) {
        let start = nextStart(blocks: blocks, nowMinute: nowMinute)
        return (start, max(TravelQuickEntry.step, min(TravelQuickEntry.defaultDuration(kind: kind), 1_440 - start)))
    }

    /// 새 일정의 시작: 잠·숙소는 밤새 하루 끝까지 걸치므로 끝을 세지 않는다(그러면 23:45에 붙는다).
    static func nextStart(blocks: [TravelPlanTableModel.Block], nowMinute: Int?) -> Int {
        TravelQuickEntry.nextStart(lastEndMinute: blocks.filter { $0.kind != "sleep" && $0.kind != "lodging" }.map(\.endMinute).max(), nowMinute: nowMinute)
    }

    /// 코스 순서 바꾸기(C3): `from`번째를 `to` 자리(옮기기 전 번호)로. 바뀐 구간 안에서만 시각을 다시 잡는다 —
    /// 구간의 첫 시작과 일정 사이 틈은 자리에 그대로 두고, 길이는 일정을 따라간다. 구간 밖은 건드리지 않는다.
    /// 구간에 예약된 일정이나 잠이 끼어 있으면 nil(시각이 정해진 것이라 옮기지 않는다). 돌려주는 값은 일정별로 옮길 분.
    static func reorder(_ blocks: [TravelPlanTableModel.Block], from: Int, to: Int) -> [String: Int]? {
        guard blocks.indices.contains(from), (0...blocks.count).contains(to) else { return [:] }
        var order = blocks
        order.move(fromOffsets: IndexSet(integer: from), toOffset: to)
        guard let low = order.indices.first(where: { order[$0].id != blocks[$0].id }),
              let high = order.indices.last(where: { order[$0].id != blocks[$0].id }) else { return [:] }
        guard !blocks[low...high].contains(where: { $0.tripStatus == .booked || $0.kind == "sleep" }) else { return nil }
        var moves: [String: Int] = [:], cursor = blocks[low].startMinute
        for index in low...high {
            let block = order[index]
            moves[block.id] = cursor - block.startMinute
            cursor += block.endMinute - block.startMinute
            if index < high { cursor += max(0, blocks[index + 1].startMinute - blocks[index].endMinute) }
        }
        return moves
    }

    /// 지도에 올릴 핀. 코스일 때(`blocks`가 있을 때)는 번호를 코스 목록의 순서로 맞추고 종류 아이콘·일정 색·지금 일정 표시를 붙인다(C5).
    static func mapPins(_ pins: [TravelGlobeRenderer.Pin], blocks: [TravelPlanTableModel.Block], minute: Int, photos: [String: TravelPlacePhoto] = [:]) -> [TravelStreetMap.Pin] {
        let ordered = TravelCourse.ordered(blocks)
        let current = TravelCourse.currentIndex(ordered, minute: minute).map { ordered[$0].id }
        return pins.map { pin in
            var mapPin = TravelStreetMap.Pin(longitude: pin.longitude, latitude: pin.latitude, label: pin.label, id: pin.id, title: pin.title)
            guard let index = ordered.firstIndex(where: { $0.id == pin.id }) else {
                // 코스에서 세부 계획의 핀은 번호 없이 둔다(번호는 굵은 곳만 센다).
                if !ordered.isEmpty { mapPin.label = "" }
                return mapPin
            }
            mapPin.label = "\(index + 1)"
            mapPin.symbol = TripImportItem.Kind(rawValue: ordered[index].kind)?.symbol ?? "mappin"
            mapPin.colorHex = ordered[index].colorHex
            mapPin.isCurrent = ordered[index].id == current
            mapPin.image = photos[pin.id]?.image
            // 이름표는 전처럼 골라 둔 핀에만 두되(겹침 정리), 지금 일정에는 늘 붙인다.
            if mapPin.isCurrent { mapPin.title = ordered[index].title }
            return mapPin
        }
    }

    /// Apple 지도가 알려 준 장소 분류(`MKPointOfInterestCategory`의 원래 값)로 일정 종류를 짐작한다. 모르면 관광.
    static func kind(forCategory raw: String?) -> String {
        guard let raw = raw?.lowercased() else { return "sight" }
        let table: [(String, [String])] = [
            ("cafe", ["cafe"]), ("meal", ["restaurant", "bakery", "brewery", "winery", "foodmarket"]),
            ("lodging", ["hotel", "campground"]), ("flight", ["airport"]),
            ("transfer", ["publictransport", "carrental", "parking", "gasstation", "evcharger"]), ("shopping", ["store"]),
        ]
        return table.first { $0.1.contains { raw.contains($0) } }?.0 ?? "sight"
    }
}
