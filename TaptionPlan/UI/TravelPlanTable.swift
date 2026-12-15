import CoreTransferable
import SwiftUI
import TaptionPlanStore
import UIKit
import UniformTypeIdentifiers

// MARK: - 계획표(TVD1112A01)

/// 계획표 하루치: 분류 열에 놓인 계획 칸, 그 옆에 나란히 보일 실제 기록, 지금 시각.
struct TravelPlanTableModel: Equatable {
    /// 열 구성(TVU1113A01). 기본은 이동 · 식사 · 관광 · 숙소이고, 여행마다 이름·순서·종류 묶음을 바꿀 수 있다.
    var columns = TravelPlanColumns.defaults

    struct Block: Identifiable, Equatable {
        let id: String
        var column: Int
        var startMinute: Int
        var endMinute: Int
        var title: String
        var tripStatus: TripItemStatus?
        var status: TravelPlanComparison.Status
        var hasNote = false
        /// 그 시간에 쓴 돈(원). 없으면 0.
        var spent = 0.0
        /// 일정 색(없으면 기본 남색)과 예상 지출(원, 없으면 0)(TVU1113A01).
        var colorHex: String?
        var planned = 0.0
        /// 일정 종류(코스 보기의 아이콘, TVV1113A01).
        var kind = ""
        /// 딸린 코스 곳(세부 계획이면). 그 곳이 같은 날에 없으면 코스에서는 굵은 곳으로 본다.
        var parentID: String?
        /// 그날 0시 전에 시작해 이어진 칸(어젯밤 들어간 숙소·잠 등, TVM1117A02).
        var carriesOver = false
        /// 숙박·기차·버스 예약이 취소된 칸(STY1129A05). 칸은 지우지 않고 흐리게 「취소됨」으로 둔다.
        var isCancelled = false
        /// 같은 열에서 시간이 겹칠 때의 자리(0부터)와 그 묶음의 칸 수. 겹치지 않으면 0·1(TVQ1112A01 대표 결정 「반씩 나란히」).
        var lane = 0
        var laneCount = 1
    }

    /// 같은 열에서 시간이 겹치는 칸들을 나란히 놓을 자리를 정한다. 이어서 겹치는 묶음마다 가장 적게 쓰는 칸 수로 나누고,
    /// 먼저 시작한 칸이 왼쪽. 끝과 시작이 맞닿기만 하면 겹침이 아니다.
    static func assignLanes(_ blocks: [Block]) -> [Block] {
        var result = blocks
        let byColumn = Dictionary(grouping: result.indices, by: { result[$0].column })
        for (_, indices) in byColumn {
            let ordered = indices.sorted { (result[$0].startMinute, result[$0].endMinute, result[$0].id) < (result[$1].startMinute, result[$1].endMinute, result[$1].id) }
            var cluster: [Int] = []
            var laneEnds: [Int] = []
            var clusterEnd = Int.min
            func close() {
                for index in cluster { result[index].laneCount = max(1, laneEnds.count) }
                cluster = []
                laneEnds = []
            }
            for index in ordered {
                let block = result[index]
                if block.startMinute >= clusterEnd { close() }
                clusterEnd = max(cluster.isEmpty ? Int.min : clusterEnd, block.endMinute)
                if let free = laneEnds.firstIndex(where: { $0 <= block.startMinute }) {
                    laneEnds[free] = block.endMinute
                    result[index].lane = free
                } else {
                    result[index].lane = laneEnds.count
                    laneEnds.append(block.endMinute)
                }
                cluster.append(index)
            }
            close()
        }
        return result
    }

    struct Actual: Identifiable, Equatable {
        let id: String
        var startMinute: Int
        var endMinute: Int
        var title: String
        var isMove: Bool
        /// 계획에 없던 머묾.
        var isUnplanned: Bool
    }

    var blocks: [Block]
    var actuals: [Actual]
    /// 그날이 오늘일 때만 있다.
    var nowMinute: Int?

    /// 처음 보여 줄 시각: 오늘이면 지금 한 시간 전, 아니면 첫 일정 30분 전.
    var focusMinute: Int {
        if let nowMinute { return max(0, nowMinute - 60) }
        return max(0, (blocks.map(\.startMinute).min() ?? 9 * 60) - 30)
    }

    /// 예약이 취소된 일정: 숙박 칸이나 기차·버스·배 칸의 상태가 `cancelled`.
    static func isCancelled(_ item: TravelTripItem) -> Bool {
        item.stay?.status == "cancelled" || item.ride?.status == "cancelled"
    }

    /// 기본 4열에서의 자리.
    static func column(forKind kind: String) -> Int { TravelPlanColumns.index(forKind: kind, in: TravelPlanColumns.defaults) }

    /// `day`는 기기 달력의 그날. 일정은 그곳 벽시계 시각에 놓는다(시간 막대와 같은 규칙).
    static func make(
        items: [TravelTripItem], tripID: String, day: Date, actual: [MapHomeTimeRailSegment], now: Date, spent: [String: Double] = [:],
        columns: [TravelTripColumn] = TravelPlanColumns.defaults, calendar: Calendar = .autoupdatingCurrent
    ) -> TravelPlanTableModel {
        var blocks: [Block] = []
        var spans: [TravelPlanComparison.Span] = []
        for item in items where item.tripID == tripID {
            guard let segment = TravelTripRail.segments([item], day: day, calendar: calendar).first else { continue }
            // 기차·버스·배는 열을 늘리지 않고 「이동」 열에 놓는다(TRN1120A01 D-1-4).
            let column = TravelPlanColumns.index(forKind: TripImportItem.Kind.isRide(item.kind) ? "transfer" : item.kind, in: columns)
            blocks.append(Block(
                id: item.itemID, column: column, startMinute: segment.startMinute, endMinute: segment.endMinute, title: item.title,
                tripStatus: segment.tripStatus, status: .pending, hasNote: !(item.note ?? "").isEmpty, spent: spent[item.itemID] ?? 0,
                colorHex: item.colorHex, planned: item.plannedSpendKRW ?? 0, kind: item.kind, parentID: item.parentItemID,
                carriesOver: TravelTripRail.startsBefore(item, day: day, calendar: calendar),
                isCancelled: Self.isCancelled(item)
            ))
            spans.append(.init(id: item.itemID, start: segment.startMinute, end: segment.endMinute, isMove: item.kind == "transfer" || item.kind == "flight" || TripImportItem.Kind.isRide(item.kind)))
        }
        var nowMinute: Int?
        let limit: Int
        if calendar.isDate(day, inSameDayAs: now) {
            let parts = calendar.dateComponents([.hour, .minute], from: now)
            nowMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            limit = nowMinute ?? 0
        } else {
            limit = day < now ? 1_440 : 0
        }
        let records = actual.filter { $0.categoryID != "unconfirmed" && $0.endMinute > $0.startMinute }
        let result = TravelPlanComparison.compare(
            plan: spans,
            actual: records.map { .init(id: $0.id, start: $0.startMinute, end: $0.endMinute, isMove: $0.categoryID == "movement") },
            nowMinute: limit
        )
        for index in blocks.indices { blocks[index].status = result.statuses[blocks[index].id] ?? .pending }
        let unplanned = Set(result.unplanned)
        return TravelPlanTableModel(
            columns: columns,
            blocks: assignLanes(blocks).sorted { ($0.startMinute, $0.id) < ($1.startMinute, $1.id) },
            actuals: records.map {
                Actual(id: $0.id, startMinute: $0.startMinute, endMinute: $0.endMinute, title: $0.title, isMove: $0.categoryID == "movement", isUnplanned: unplanned.contains($0.id))
            },
            nowMinute: nowMinute
        )
    }
}

/// 여행 화면 본문 한 번에 계획표 모델을 한 번만 만든다(TVM1117A02). 본문이 지도·핀·고양이·돈 줄·계획표마다 따로 물어
/// 20번 넘게 새로 만들던 것을, 내용 번호(앱 자료·장부)와 날·지금 분·열이 같으면 지난 값으로 돌려준다.
@MainActor
final class TravelPlanTableCache {
    struct Key: Equatable {
        var tripID: String
        var dayKey: String
        /// `AppModel.snapshotContentRevision`: 일정·실제 기록·설정이 바뀔 때만 오른다.
        var contentRevision: UInt64
        /// `LedgerBook.revision`: 지출이 바뀔 때만 오른다.
        var ledgerRevision: Int
        var columns: [TravelTripColumn]?
        /// 지금 시각(분). 지금 선과 「갔음·늦음」 판정이 분 단위로 바뀐다.
        var nowMinute: Int
        var timeZone: String
    }

    private var key: Key?
    private var value: TravelPlanTableModel?
    /// 실제로 새로 만든 횟수(계측용).
    private(set) var builds = 0
    private(set) var lookups = 0

    func table(_ key: Key, make: () -> TravelPlanTableModel) -> TravelPlanTableModel {
        lookups += 1
        if let value, self.key == key { return value }
        let built = make()
        builds += 1
        (self.key, value) = (key, built)
        return built
    }

    static func minute(_ now: Date) -> Int { Int((now.timeIntervalSinceReferenceDate / 60).rounded(.down)) }
}

/// 여행의 날짜들(`YYYY-MM-DD`)과 기기 달력의 그날.
enum TravelPlanDays {
    /// `YYYY-MM-DD` → `11/20`. 일차 칩에 붙인다.
    static func shortDate(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[1])/\(parts[2])" : ""
    }

    static func days(of trip: TravelTrip, calendar: Calendar = .autoupdatingCurrent) -> [(key: String, date: Date)] {
        guard let first = TravelTripDay.components(trip.planStartDay).flatMap(calendar.date(from:)),
              let count = TravelTripDay.days(from: trip.planStartDay, to: trip.planEndDay), count >= 0 else { return [] }
        return (0...min(count, 60)).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return (TravelTripDay.string(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1), date)
        }
    }
}

/// 계획표에서 고른 빈 셀(TVU1113A01): 빈 곳을 누르면 먼저 셀이 선택되고, 그 셀의 「+」를 눌러야 입력 시트가 열린다(Trip 원본의 셀 선택 → 추가).
struct TravelPlanCell: Equatable {
    var column: Int
    /// 15분 단위 시작.
    var minute: Int

    /// 선택한 길이(분). 처음에는 한 시간이고 위·아래 손잡이를 끌어 바꾼다(Trip 원본의 셀 길이 조절).
    var length = TravelPlanCell.defaultLength
    static let defaultLength = 60
    static let minimumLength = 15
    var endMinute: Int { min(minute + length, 1_440) }
    /// 손잡이로 길이를 바꿨을 때만 입력 시트에 넘길 길이. 안 바꿨으면 분류의 기본 길이를 쓴다.
    var chosenDuration: Int? { length == Self.defaultLength ? nil : endMinute - minute }

    /// 아래 손잡이: 끝을 옮긴다(15분 이상, 24시까지).
    func movingEnd(by delta: Int) -> TravelPlanCell {
        var cell = self
        cell.length = min(max(endMinute - minute + delta, Self.minimumLength), 1_440 - minute)
        return cell
    }

    /// 위 손잡이: 시작을 옮긴다(끝은 그대로, 0시부터 끝 15분 전까지).
    func movingStart(by delta: Int) -> TravelPlanCell {
        let start = min(max(minute + delta, 0), endMinute - Self.minimumLength)
        return TravelPlanCell(column: column, minute: start, length: endMinute - start)
    }

    enum Tap: Equatable {
        /// 빈 셀을 누름.
        case empty(TravelPlanCell)
        /// 선택된 셀의 「+」를 누름.
        case plus
        /// 시간축·있는 일정·칸 들어 올리기처럼 셀 밖.
        case elsewhere
    }

    /// 누른 뒤의 선택과, 입력 시트를 열 셀(「+」를 눌렀을 때만).
    static func after(_ tap: Tap, selected: TravelPlanCell?) -> (selected: TravelPlanCell?, opens: TravelPlanCell?) {
        switch tap {
        case .empty(let cell): (cell, nil)
        case .plus: (nil, selected)
        case .elsewhere: (nil, nil)
        }
    }
}

/// 계획표의 일정 선택(TVU1113A01, Trip 원본): 한 번 누르면 선택돼 선택 막대가 뜨고, 선택된 일정을 다시 누르면 편집기가 열린다.
enum TravelPlanSelection {
    static func after(tapped id: String, selected: String?) -> (selected: String?, opensEditor: Bool) {
        (id, selected == id)
    }

    /// 선택 막대의 −5분·+5분이 하루(0~24시)를 벗어나지 않는지.
    static func canNudge(_ minutes: Int, start: Int, end: Int) -> Bool {
        start + minutes >= 0 && end + minutes <= 1_440
    }
}

/// 계획표: 이동·식사·관광·숙소 열에 계획 칸을 놓고, 시간축 옆에 실제 기록을 나란히 둔다.
/// 계획표 칸 안의 작은 글자·아이콘 크기(DSN1201A05). 표가 촘촘해 앱 글자 단계(`TaptionType`, 11pt부터)보다 작은 두 크기를 여기서만 쓴다.
enum TravelPlanGlyph {
    /// 칸 제목 앞 체크·메모 같은 아주 작은 표시.
    static let mark: CGFloat = 8
    /// 칸 안 시각·금액·상태 아이콘.
    static let micro: CGFloat = 10
    /// 선택 막대의 단추 아이콘.
    static let barIcon: CGFloat = 16
}

struct TravelPlanTable: View {
    let table: TravelPlanTableModel
    let language: MapHomeLanguage
    /// 함께 쓰는 여행이면 남이 고치는 칸에 배지를 단다(TSH1114A26).
    var shareTripID: String?
    /// 선택된 일정을 다시 누르거나 선택 막대의 「속성」을 누름: 편집기를 연다.
    let onSelect: (TravelPlanTableModel.Block) -> Void
    /// 선택 막대의 지출·지우기.
    var onExpense: (TravelPlanTableModel.Block) -> Void = { _ in }
    var onDelete: (TravelPlanTableModel.Block) -> Void = { _ in }
    /// 선택한 빈 셀의 「+」를 누름: 그 셀(열·시작·길이).
    var onAdd: (TravelPlanCell) -> Void = { _ in }
    /// 눌러서 고른 빈 셀. 화면이 들고 있어 아래 「+」 메뉴도 이 셀을 쓴다(Trip 원본의 `addQuickItem`). 값이 바뀔 때만 갱신한다.
    var cell: Binding<TravelPlanCell?> = .constant(nil)
    private var selectedCell: TravelPlanCell? {
        get { cell.wrappedValue }
        nonmutating set { cell.wrappedValue = newValue }
    }
    /// 길게 눌러 끌어 옮김: 옮긴 분.
    var onMove: (TravelPlanTableModel.Block, Int) -> Void = { _, _ in }
    /// 들어 올린 칸의 아래 손잡이를 끌어 길이를 바꿈: 끝이 옮겨진 분.
    var onResize: (TravelPlanTableModel.Block, Int) -> Void = { _, _ in }

    /// 재생 헤드의 시각. 손잡이를 끌거나 시간축을 누르면 `onScrub`으로 새 시각을 알린다.
    var playMinute: Int?
    var onScrub: (Int) -> Void = { _ in }
    /// 재생 헤드의 시각 표를 누름(Trip 원본): 그 시각으로 지출을 넣는다.
    var onExpenseAt: (Int) -> Void = { _ in }
    @State private var position = ScrollPosition()
    /// 처음 자리를 잡았는지.
    @State private var didPlace = false

    /// 길게 눌러 들어 올린 칸. 들린 칸은 몸통을 끌면 옮겨지고 아래 손잡이를 끌면 길이가 바뀐다.
    @State private var liftedID: String?
    /// 끄는 동안의 변화(5분 단위로만 바뀌어 화면 갱신이 드물다).
    @State private var moveMinutes = 0
    @State private var resizeMinutes = 0
    /// 눌러서 고른 일정. 아래에 선택 막대가 뜬다. 화면이 들고 있어 지도 핀을 눌러도 같은 일정이 선택된다(Trip 원본).
    var selection: Binding<String?> = .constant(nil)
    private var selectedID: String? {
        get { selection.wrappedValue }
        nonmutating set { selection.wrappedValue = newValue }
    }
    /// 표를 밀어서 알린 마지막 시각. 바깥에서 재생 시각을 바꾸면(핀 누르기) 그 시각으로 표를 옮긴다.
    @State private var scrubbed: Int?
    @State private var isConfirmingDelete = false
    /// 셀 손잡이를 끌기 시작했을 때의 셀. 끄는 동안에는 표 스크롤을 멈춘다.
    @State private var cellDragBase: TravelPlanCell?

    /// 계획표 확대 배율(기기에 기억). 1분의 높이는 `0.9 × 배율`.
    @AppStorage("travelPlanZoom") private var zoom = 1.0
    static let zooms: [Double] = [0.6, 1, 1.5, 2.2]
    /// 두 손가락으로 벌리기 시작했을 때의 배율.
    @State private var pinchBase: Double?

    /// 두 손가락으로 벌리거나 오므린 배율(Trip 원본의 핀치): 단추와 같은 범위 안에서 0.05 단위로만 바뀌어 화면 갱신이 드물다.
    static func pinched(from base: Double, magnification: Double) -> Double {
        guard magnification.isFinite, magnification > 0 else { return base }
        let raw = (base * magnification / 0.05).rounded() * 0.05
        return min(max(raw, zooms[0]), zooms[zooms.count - 1])
    }
    private var minuteHeight: CGFloat { Self.minuteHeight * zoom }
    /// 앞 일정에서 오는 시간이 모자란 일정들.
    var tightIDs: Set<String> = []
    private let axisWidth = TravelPlanTable.leading - 12
    private let actualWidth: CGFloat = 12

    static let minuteHeight: CGFloat = 0.9
    /// 시간축과 실제 띠가 차지하는 왼쪽 너비.
    static let leading: CGFloat = 50
    /// 오른쪽 24시간 개요 막대 너비(TUX1215A02).
    static let overviewWidth: CGFloat = 22
    static let dragStep = 5

    /// 끈 거리를 5분 단위 분으로. 시작이 0시 앞으로, 끝이 24시 뒤로 나가지 않게 막는다.
    static func moveDelta(translation: CGFloat, start: Int, end: Int, scale: CGFloat = 1) -> Int {
        let raw = Int((translation / (minuteHeight * scale) / CGFloat(dragStep)).rounded()) * dragStep
        return min(max(raw, -start), 1_440 - end)
    }

    /// 끝을 끈 거리를 5분 단위 분으로. 길이가 15분보다 짧아지거나 24시를 넘지 않게 막는다.
    static func resizeDelta(translation: CGFloat, start: Int, end: Int, scale: CGFloat = 1) -> Int {
        let raw = Int((translation / (minuteHeight * scale) / CGFloat(dragStep)).rounded()) * dragStep
        return min(max(raw, start + 15 - end), 1_440 - end)
    }

    /// 누른 자리의 열과 시각(15분 단위). 시간축 쪽을 누르면 nil.
    static func slot(x: CGFloat, y: CGFloat, width: CGFloat, scale: CGFloat = 1, columns: Int = 4) -> (column: Int, minute: Int)? {
        let columnWidth = (width - leading) / CGFloat(max(1, columns))
        guard x >= leading, columnWidth > 0, y >= 0 else { return nil }
        let column = min(max(1, columns) - 1, Int((x - leading) / columnWidth))
        return (column, TravelQuickEntry.snapped(Int(y / (minuteHeight * scale))))
    }

    /// 일정 색으로 칠한 칸 바탕과 테두리. 색이 없으면 기본 남색 계열.
    static func tint(_ hex: String?) -> Color { hex.map { Color(hex: $0).opacity(0.18) } ?? TravelInk.planTint }
    static func ink(_ hex: String?) -> Color { hex.map { Color(hex: $0) } ?? TravelInk.plan }
    /// 칸 모서리(DSN1201A03). 부드러운 연속 곡선.
    static let blockCorner: CGFloat = 6
    /// 칸 테두리: 예약·놓침·선택·들어 올린 칸은 진한 잉크 그대로, 보통 칸은 옅은 선으로 둬 표가 덜 빽빽해 보이게 한다(DSN1201A03).
    static func blockStroke(ink: Color, isStrong: Bool) -> Color { isStrong ? ink : ink.opacity(0.45) }

    /// 칸에 보일 돈: 쓴 돈이 있으면 그것(주홍), 없고 예상 지출이 있으면 그것(옅게). 둘 다 없으면 nil.
    static func money(spent: Double, planned: Double) -> (amount: Double, isPlanned: Bool)? {
        spent > 0 ? (spent, false) : planned > 0 ? (planned, true) : nil
    }

    /// 열 제목: 붙인 이름, 없으면 그 열 첫 종류의 이름(기본 4열은 이동·식사·관광·숙소), 종류도 없으면 「열 n」.
    static func title(_ column: TravelTripColumn, index: Int, language: MapHomeLanguage) -> String {
        if !column.name.isEmpty { return column.name }
        // 한 줄 시간표의 열(TUX1206A01).
        if column.kinds.count >= TravelPlanColumns.allKinds.count { return language.text("일정", "Plan") }
        switch column.kinds.first {
        case "transfer": return language.text("이동", "Move")
        case "meal": return language.text("식사", "Meals")
        case "sight": return language.text("관광", "Sights")
        case "lodging": return language.text("숙소", "Stay")
        case let kind?: return TripImportItem.Kind(rawValue: kind)?.planName ?? kind
        case nil: return language.runtimeText("열 \(index + 1)", "Column \(index + 1)")
        }
    }

    private var titles: [String] { table.columns.enumerated().map { Self.title($0.element, index: $0.offset, language: language) } }
    /// 열 제목 줄을 길게 누름(Trip 원본): 열 편집을 연다.
    var onEditColumns: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // 「실제」 글자 자리에 확대·축소 단추를 둔다(실제 띠는 시간축 옆 주홍 띠로 알아본다).
                Color.clear.frame(width: axisWidth + actualWidth, height: 1)
                ForEach(titles.indices, id: \.self) { index in
                    Text(titles[index]).font(.caption.weight(TaptionWeight.heading)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
                Color.clear.frame(width: Self.overviewWidth, height: 1)
            }
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.4, perform: onEditColumns)
            .foregroundStyle(TravelInk.plan.opacity(0.8))
            .padding(.vertical, 6)
            .overlay(alignment: .leading) { zoomButtons }
            Divider().overlay(TravelInk.border)
            // Trip 원본처럼 재생 헤드는 가운데에 고정하고 표가 그 아래로 흐른다. 오른쪽 끝에는 24시간 개요 막대를 둔다(TUX1215A02).
            GeometryReader { box in
                let scrollWidth = max(0, box.size.width - Self.overviewWidth)
                let half = box.size.height / 2
                HStack(spacing: 0) {
                    ScrollView {
                        // 위아래로 반 화면씩 비워 0시와 24시도 가운데까지 온다.
                        VStack(spacing: 0) {
                            Color.clear.frame(height: half)
                            dayBody
                            Color.clear.frame(height: half)
                        }
                    }
                    .frame(width: scrollWidth)
                    .scrollPosition($position)
                    .simultaneousGesture(MagnifyGesture()
                        .onChanged { value in
                            let base = pinchBase ?? zoom
                            if pinchBase == nil { pinchBase = base }
                            let next = Self.pinched(from: base, magnification: value.magnification)
                            if abs(next - zoom) > 0.001 { zoom = next }
                        }
                        .onEnded { _ in pinchBase = nil })
                    // 칸을 들어 올린 동안에는 스크롤을 멈춰, 손잡이를 끌 때 표가 대신 밀리지 않게 한다.
                    .scrollDisabled(liftedID != nil || cellDragBase != nil)
                    .onScrollGeometryChange(for: Int.self) { geometry in
                        Self.scrubMinute(start: 0, translation: geometry.contentOffset.y, scale: zoom)
                    } action: { _, minute in
                        if didPlace, minute != playMinute {
                            scrubbed = minute
                            onScrub(minute)
                        }
                    }
                    .onChange(of: playMinute) { _, minute in
                        guard didPlace, let minute, minute != scrubbed else { return }
                        scrubbed = minute
                        withAnimation(.snappy(duration: 0.25)) { position.scrollTo(y: CGFloat(minute) * minuteHeight) }
                    }
                    .overlay(alignment: .leading) { if let playMinute { playhead(playMinute, width: scrollWidth) } }
                    .overlay(alignment: .bottom) {
                        if let block = table.blocks.first(where: { $0.id == selectedID }) { selectionBar(block) }
                    }
                    // 배율을 바꿔도 보던 시각이 가운데에 남게 한다.
                    .onChange(of: zoom) { _, _ in position.scrollTo(y: CGFloat(playMinute ?? table.focusMinute) * minuteHeight) }
                    .task {
                        // 처음 그린 뒤에 옮겨야 자리가 잡힌다. 그 전의 스크롤 보고(0시)는 재생 시각으로 치지 않는다.
                        await Task.yield()
                        position.scrollTo(y: CGFloat(playMinute ?? table.focusMinute) * minuteHeight)
                        didPlace = true
                    }
                    TravelPlanOverviewRail(
                        table: table, playMinute: playMinute,
                        visibleMinutes: TravelPlanOverviewRail.visibleMinutes(viewportHeight: box.size.height, minuteHeight: minuteHeight),
                        language: language
                    ) { minute in
                        scrubbed = minute
                        onScrub(minute)
                        withAnimation(.snappy(duration: 0.2)) { position.scrollTo(y: CGFloat(minute) * minuteHeight) }
                    }
                    .frame(width: Self.overviewWidth)
                }
            }
        }
    }

    /// 계획표 확대·축소: 한 단계씩. 끝에서는 흐려진다.
    private var zoomButtons: some View {
        let index = Self.zooms.firstIndex { $0 >= zoom - 0.01 } ?? 1
        return HStack(spacing: 2) {
            zoomButton("minus.magnifyingglass", language.text("계획표 축소", "Zoom out"), isOn: index > 0, outward: .leading) { zoom = Self.zooms[max(0, index - 1)] }
            zoomButton("plus.magnifyingglass", language.text("계획표 확대", "Zoom in"), isOn: index < Self.zooms.count - 1, outward: .trailing) { zoom = Self.zooms[min(Self.zooms.count - 1, index + 1)] }
        }
        .padding(.leading, 2)
    }

    /// 두 단추가 붙어 있어 누르는 영역은 바깥쪽(`outward`)으로만 넓혀 44pt를 만든다(TVM1117A02). 보이는 그림은 그대로.
    private func zoomButton(_ symbol: String, _ label: String, isOn: Bool, outward: HorizontalEdge, action: @escaping () -> Void) -> some View {
        let edge: Edge.Set = outward == .leading ? .leading : .trailing
        let extra = TaptionMenuMetrics.minimumHitSize - 22, rise = (TaptionMenuMetrics.minimumHitSize - 24) / 2
        return Button(action: action) {
            Image(systemName: symbol).font(.system(size: TaptionType.label, weight: TaptionWeight.emphasis)).frame(width: 22, height: 24)
                .padding(edge, extra).padding(.vertical, rise).contentShape(Rectangle()).padding(edge, -extra).padding(.vertical, -rise)
        }
        .buttonStyle(.plain)
        .foregroundStyle(TravelInk.plan.opacity(isOn ? 0.9 : 0.3))
        .disabled(!isOn)
        .accessibilityLabel(label)
    }

    /// 하루 전체(0~24시)를 그린 본문. 스크롤 없이도 그릴 수 있게 따로 둔다.
    var dayBody: some View {
        GeometryReader { proxy in
            let columnWidth = (proxy.size.width - axisWidth - actualWidth) / CGFloat(max(1, table.columns.count))
            ZStack(alignment: .topLeading) {
                grid(width: proxy.size.width)
                ForEach(table.actuals) { record in actualBar(record, columnWidth: columnWidth) }
                if let selectedCell { cellAddButton(selectedCell, columnWidth: columnWidth) }
                ForEach(table.blocks) { block in planBlock(block, columnWidth: columnWidth) }
                if let now = table.nowMinute {
                    Rectangle().fill(TravelInk.actual).frame(width: proxy.size.width, height: 1.5).offset(y: CGFloat(now) * minuteHeight)
                }
            }
        }
        .frame(height: 1_440 * minuteHeight)
    }

    private func grid(width: CGFloat) -> some View {
        Canvas { context, size in
            for hour in 0...24 {
                let y = CGFloat(hour * 60) * minuteHeight
                var line = Path()
                line.move(to: CGPoint(x: axisWidth, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(TravelInk.border.opacity(0.7)), lineWidth: 0.5)
                guard hour < 24 else { continue }
                context.draw(
                    Text(String(format: "%02d", hour)).font(.system(size: TaptionType.caption).monospacedDigit()).foregroundStyle(TravelInk.plan.opacity(0.7)),
                    at: CGPoint(x: axisWidth - 6, y: y + 8), anchor: .trailing
                )
            }
        }
        .frame(width: width, height: 1_440 * minuteHeight)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { value in
            if selectedID != nil { selectedID = nil }
            // 들어 올린 칸이 있으면 먼저 내려놓는다.
            if liftedID != nil {
                liftedID = nil
            } else if value.location.x < Self.leading {
                // 시간축을 누르면 그 시각이 가운데(재생 헤드)로 온다.
                withAnimation(.snappy(duration: 0.25)) { position.scrollTo(y: value.location.y) }
                tap(.elsewhere)
            } else if let slot = Self.slot(x: value.location.x, y: value.location.y, width: width, scale: zoom, columns: table.columns.count) {
                tap(.empty(TravelPlanCell(column: slot.column, minute: slot.minute)))
            }
        })
        .accessibilityIdentifier("travelPlanGrid")
    }

    /// 누른 것에 따라 선택을 옮기거나 풀고, 「+」면 입력 시트를 연다.
    private func tap(_ tap: TravelPlanCell.Tap) {
        let next = TravelPlanCell.after(tap, selected: selectedCell)
        if next.selected != selectedCell {
            selectedCell = next.selected
            if next.selected != nil { UISelectionFeedbackGenerator().selectionChanged() }
        }
        if let cell = next.opens { onAdd(cell) }
    }

    /// 선택된 셀: 주홍 테두리 칸 안의 「+」와 시작 시각. 누르면 입력 시트가 그 시각으로 열린다.
    private func cellAddButton(_ cell: TravelPlanCell, columnWidth: CGFloat) -> some View {
        Button { tap(.plus) } label: {
            VStack(spacing: 1) {
                Image(systemName: "plus").font(.system(size: TaptionType.bodyStrong, weight: .bold))
                Text(cell.chosenDuration == nil ? Self.clock(cell.minute) : Self.clock(cell.minute) + "–" + Self.clock(cell.endMinute))
                    .font(.system(size: TravelPlanGlyph.micro, weight: TaptionWeight.emphasis).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: columnWidth - 4, height: max(30, CGFloat(cell.endMinute - cell.minute) * minuteHeight))
            .background(TravelInk.actual.opacity(0.12), in: RoundedRectangle(cornerRadius: TravelPlanTable.blockCorner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: TravelPlanTable.blockCorner, style: .continuous).stroke(TravelInk.actual, lineWidth: 1.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { cellHandle(isEnd: false) }
        .overlay(alignment: .bottom) { cellHandle(isEnd: true) }
        .foregroundStyle(TravelInk.actual)
        .offset(x: axisWidth + actualWidth + columnWidth * CGFloat(cell.column) + 2, y: CGFloat(cell.minute) * minuteHeight)
        .accessibilityLabel(language.text("일정 넣기", "Add plan"))
        .accessibilityValue(Self.clock(cell.minute))
        .accessibilityIdentifier("travelPlanCellAdd")
    }

    /// 선택 막대(Trip 원본): 고른 일정의 시각과 −5분·+5분·지출·속성·지우기.
    private func selectionBar(_ block: TravelPlanTableModel.Block) -> some View {
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text(block.title).font(.caption.weight(TaptionWeight.heading)).lineLimit(1)
                Text(Self.clock(block.startMinute) + "–" + Self.clock(block.endMinute)).font(.system(size: TravelPlanGlyph.micro).monospacedDigit()).opacity(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            nudgeButton(block, minutes: -5, label: language.text("−5분", "−5 min"))
            nudgeButton(block, minutes: 5, label: language.text("+5분", "+5 min"))
            barIcon("wonsign.circle", language.text("지출 넣기", "Add expense"), id: "Expense") { onExpense(block) }
            barIcon("slider.horizontal.3", language.text("속성", "Details"), id: "Details") { onSelect(block) }
            barIcon("trash", language.text("지우기", "Delete"), id: "Delete") { isConfirmingDelete = true }
        }
        .foregroundStyle(TravelInk.plan)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(height: TaptionControl.primary)
        .background(Color.white, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous).strokeBorder(TravelInk.border.opacity(0.8), lineWidth: 1) }
        // 겹쳐 쌓은 옅은 그림자(DSN1201A03): 진한 그림자 하나 대신 가까운 것과 먼 것을 겹쳐 종이 위에 뜬 정도만 보인다.
        .shadow(color: Color.tpShadow.opacity(0.04), radius: 1, y: 1)
        .shadow(color: Color.tpShadow.opacity(0.07), radius: 10, y: 4)
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
        .confirmationDialog(language.text("이 일정을 지울까요?", "Delete this plan?"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button(language.text("지우기", "Delete"), role: .destructive) {
                selectedID = nil
                onDelete(block)
            }
        }
        .accessibilityIdentifier("travelPlanSelectionBar")
    }

    private func nudgeButton(_ block: TravelPlanTableModel.Block, minutes: Int, label: String) -> some View {
        let isOn = TravelPlanSelection.canNudge(minutes, start: block.startMinute, end: block.endMinute)
        return Button(label) { onMove(block, minutes) }
            .font(.caption.weight(.medium).monospacedDigit())
            .buttonStyle(.plain)
            .padding(.horizontal, 7)
            .frame(height: TaptionControl.chip)
            .background(TravelInk.planTint, in: Capsule())
            .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
            .opacity(isOn ? 1 : 0.35)
            .disabled(!isOn)
    }

    private func barIcon(_ symbol: String, _ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: TravelPlanGlyph.barIcon, weight: TaptionWeight.emphasis)).frame(width: TaptionControl.round, height: TaptionControl.round).taptionTouchTarget(visualWidth: TaptionControl.round, visualHeight: TaptionControl.round) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityIdentifier("travelPlanSelection" + id)
    }

    /// 선택된 셀의 위·아래 손잡이: 끌면 시작이나 끝이 5분 단위로 바뀐다.
    private func cellHandle(isEnd: Bool) -> some View {
        Capsule().fill(TravelInk.actual).frame(width: 22, height: 4)
            .frame(maxWidth: .infinity).frame(height: 12, alignment: isEnd ? .bottom : .top)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 1)
                .onChanged { value in
                    guard let base = cellDragBase ?? selectedCell else { return }
                    if cellDragBase == nil { cellDragBase = base }
                    let delta = Int((value.translation.height / minuteHeight / CGFloat(Self.dragStep)).rounded()) * Self.dragStep
                    let next = isEnd ? base.movingEnd(by: delta) : base.movingStart(by: delta)
                    if next != selectedCell {
                        selectedCell = next
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
                .onEnded { _ in cellDragBase = nil })
            .accessibilityLabel(language.text("길이 바꾸기", "Change length"))
    }

    /// 실제 기록: 시간축 바로 옆의 주홍 띠. 계획에 없던 머묾은 이름을 관광 열에 점선 칸으로 보인다.
    @ViewBuilder
    private func actualBar(_ record: TravelPlanTableModel.Actual, columnWidth: CGFloat) -> some View {
        let height = max(2, CGFloat(record.endMinute - record.startMinute) * minuteHeight)
        RoundedRectangle(cornerRadius: 2)
            .fill(TravelInk.actual.opacity(record.isMove ? 0.45 : 0.9))
            .frame(width: actualWidth - 4, height: height)
            .offset(x: axisWidth + 2, y: CGFloat(record.startMinute) * minuteHeight)
        if record.isUnplanned {
            Text(record.title.isEmpty ? language.text("계획에 없던 방문", "Unplanned stop") : record.title)
                .font(.caption2).lineLimit(2).foregroundStyle(TravelInk.actual)
                .padding(3)
                .frame(width: columnWidth - 4, height: max(18, height), alignment: .topLeading)
                .overlay { RoundedRectangle(cornerRadius: TravelPlanTable.blockCorner, style: .continuous).stroke(TravelInk.actual, style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
                .offset(x: axisWidth + actualWidth + columnWidth * CGFloat(TravelPlanColumns.index(forKind: "sight", in: table.columns)) + 2, y: CGFloat(record.startMinute) * minuteHeight)
                .accessibilityLabel(language.text("계획에 없던 방문", "Unplanned stop"))
        }
    }

    private func planBlock(_ block: TravelPlanTableModel.Block, columnWidth: CGFloat) -> some View {
        let isLifted = liftedID == block.id
        let start = block.startMinute + (isLifted ? moveMinutes : 0)
        let end = block.endMinute + (isLifted ? moveMinutes + resizeMinutes : 0)
        let height = max(18, CGFloat(end - start) * minuteHeight)
        let missed = block.status == .skipped
        let isSingle = table.columns.count == 1
        let corner = height >= 26 ? TaptionCorner.small : Self.blockCorner
        let card = TravelPlanCardDisplay.make(block, start: start, end: end, height: height, isLifted: isLifted, isTight: tightIDs.contains(block.id), language: language)
        // 겹친 칸은 열을 나눠 나란히(들어 올린 칸은 열 전체 폭).
        let lanes = isLifted ? 1 : max(1, block.laneCount)
        let laneWidth = (columnWidth - 4 - CGFloat(lanes - 1) * 2) / CGFloat(lanes)
        let laneX = isLifted ? 0 : CGFloat(block.lane) * (laneWidth + 2)
        return cardBody(card, isSingle: isSingle, height: height)
        .padding(.horizontal, isSingle ? 8 : 4)
        .padding(.vertical, isSingle ? 4 : 3)
        .frame(width: laneWidth, height: height, alignment: .topLeading)
        .background(isLifted ? Color.white : Self.tint(block.colorHex).opacity(block.isCancelled ? 0.3 : block.tripStatus == .tentative ? 0.5 : 1), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(alignment: .leading) {
            if card.isTight { Capsule().fill(TravelInk.actual).frame(width: 2.5).padding(.vertical, 3).padding(.leading, 2) }
        }
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(
                Self.blockStroke(ink: missed ? TravelInk.actual : Self.ink(block.colorHex), isStrong: isLifted || selectedID == block.id || block.tripStatus == .booked || missed),
                style: StrokeStyle(lineWidth: isLifted || selectedID == block.id ? 2.5 : block.tripStatus == .booked || missed ? 1.5 : 1, dash: block.tripStatus == .tentative ? [3, 3] : [])
            )
        }
        .overlay(alignment: .bottom) { if isLifted { resizeHandle(block) } }
        .overlay(alignment: .topTrailing) { if let shareTripID { TripShareLockBadge(tripID: shareTripID, itemID: block.id, language: language, isCompact: true).offset(x: 4, y: -5) } }
        .shadow(color: Color.tpShadow.opacity(isLifted ? 0.25 : 0), radius: 6, y: 3)
        .contentShape(Rectangle())
        // 들린 칸은 눌러도 그대로 둔다(길게 누른 손을 뗄 때 바로 내려놓이지 않게). 내려놓기는 빈 곳을 누른다.
        .onTapGesture {
            guard !isLifted else { return }
            tap(.elsewhere)
            let next = TravelPlanSelection.after(tapped: block.id, selected: selectedID)
            if next.selected != selectedID { selectedID = next.selected }
            if next.opensEditor { onSelect(block) }
        }
        .gesture(moveGesture(block))
        .foregroundStyle(TravelInk.plan)
        .offset(x: axisWidth + actualWidth + columnWidth * CGFloat(block.column) + 2 + laneX, y: CGFloat(start) * minuteHeight)
        .zIndex(isLifted ? 1 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("travelPlanBlock-\(block.id)")
    }

    /// 확정 시안 ②(TUX1215A02): 카드는 장소와 비용만. 끌어 옮기는 중에만 시각 범위를 보인다.
    @ViewBuilder
    private func cardBody(_ card: TravelPlanCardDisplay, isSingle: Bool, height: CGFloat) -> some View {
        let titleFont: Font = isSingle ? .caption.weight(TaptionWeight.heading) : .caption2.weight(TaptionWeight.heading)
        if let range = card.timeRangeText {
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title).font(titleFont).strikethrough(card.isCancelled).lineLimit(1)
                Text(range).font(.system(size: TravelPlanGlyph.micro).monospacedDigit()).opacity(0.75)
            }
        } else if card.showsInlineMoney {
            HStack(spacing: 4) {
                Text(card.title).font(titleFont).strikethrough(card.isCancelled).lineLimit(1)
                Spacer(minLength: 2)
                cardSubtitle(card)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title).font(titleFont).strikethrough(card.isCancelled).lineLimit(height > 30 ? 2 : 1)
                cardSubtitle(card)
            }
        }
    }

    @ViewBuilder
    private func cardSubtitle(_ card: TravelPlanCardDisplay) -> some View {
        if card.isCancelled {
            Text(language.text("취소됨", "Canceled")).font(.system(size: TravelPlanGlyph.micro, weight: .bold)).foregroundStyle(TravelInk.actual)
        } else if let moneyText = card.moneyText {
            Text(moneyText).font(.system(size: TravelPlanGlyph.micro, weight: TaptionWeight.emphasis).monospacedDigit())
                .foregroundStyle(card.isPlannedMoney ? TravelInk.plan.opacity(0.7) : TravelInk.actual).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    /// 손잡이를 끈 거리만큼 옮긴 시각(1분 단위, 하루 안).
    static func scrubMinute(start: Int, translation: CGFloat, scale: CGFloat = 1) -> Int {
        min(max(start + Int((translation / (minuteHeight * scale)).rounded()), 0), 1_439)
    }

    /// 재생 헤드: 가운데에 고정된 남색 선과 왼쪽의 시각 표. 선은 누르는 것을 아래 표에 넘기고, 시각 표를 누르면 그 시각으로 지출을 넣는다.
    private func playhead(_ minute: Int, width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(TravelInk.plan).frame(width: width, height: 2).allowsHitTesting(false)
            Button { onExpenseAt(minute) } label: {
                Text(Self.clock(minute)).font(.system(size: TaptionType.caption, weight: TaptionWeight.emphasis).monospacedDigit()).foregroundStyle(TravelInk.land)
                    .frame(width: Self.leading - 4, height: 24)
                    .background(TravelInk.plan, in: Capsule())
                    .taptionTouchTarget(visualWidth: Self.leading - 4, visualHeight: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("재생 헤드", "Playhead"))
            .accessibilityValue(Self.clock(minute))
            .accessibilityHint(language.text("지출 넣기", "Add expense"))
            .accessibilityIdentifier("travelPlayhead")
        }
        .frame(width: width, height: 24, alignment: .leading)
    }

    private static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60 % 24, minute % 60) }

    /// 길게 누르면 들리고, 그대로 끌면 옮겨진다. 손을 떼면 그 자리에 놓는다(들린 채로 남아 길이 손잡이를 쓸 수 있다).
    private func moveGesture(_ block: TravelPlanTableModel.Block) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .onEnded { _ in
                liftedID = block.id
                if selectedID != block.id { selectedID = block.id }
                tap(.elsewhere)
                moveMinutes = 0
                resizeMinutes = 0
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                let next = Self.moveDelta(translation: drag.translation.height, start: block.startMinute, end: block.endMinute, scale: zoom)
                if next != moveMinutes {
                    moveMinutes = next
                    UISelectionFeedbackGenerator().selectionChanged()
                }
            }
            .onEnded { _ in
                let moved = moveMinutes
                moveMinutes = 0
                if moved != 0 { onMove(block, moved) }
            }
    }

    /// 들린 칸 아래의 손잡이: 끌면 끝 시각이 바뀐다.
    private func resizeHandle(_ block: TravelPlanTableModel.Block) -> some View {
        Capsule().fill(TravelInk.plan).frame(width: 26, height: 5)
            // 칸 밖은 눌리지 않으므로 손잡이 자리를 칸 안쪽 아래 20pt로 둔다.
            .frame(maxWidth: .infinity).frame(height: 20, alignment: .bottom)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let next = Self.resizeDelta(translation: value.translation.height, start: block.startMinute, end: block.endMinute, scale: zoom)
                    if next != resizeMinutes {
                        resizeMinutes = next
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
                .onEnded { _ in
                    let changed = resizeMinutes
                    resizeMinutes = 0
                    if changed != 0 { onResize(block, changed) }
                })
            .accessibilityLabel(language.text("길이 바꾸기", "Change length"))
    }
}

/// 세로 시간표 카드에 보일 최소 정보(장소 + 비용, 끌 때는 시각 범위)(TUX1215A02).
struct TravelPlanCardDisplay: Equatable {
    var title: String, moneyText: String?, isPlannedMoney: Bool, showsInlineMoney: Bool, timeRangeText: String?, isCancelled: Bool, isTight: Bool

    @MainActor
    static func make(_ block: TravelPlanTableModel.Block, start: Int, end: Int, height: CGFloat, isLifted: Bool, isTight: Bool, language: MapHomeLanguage) -> Self {
        let money = TravelPlanTable.money(spent: block.spent, planned: block.planned)
        let moneyText = money.map { ($0.isPlanned ? "≈ " : "") + LedgerMoney.text($0.amount, language: language) }
        return Self(
            title: block.title, moneyText: moneyText, isPlannedMoney: money?.isPlanned ?? false,
            showsInlineMoney: !isLifted && height < 42 && (moneyText != nil || block.isCancelled),
            timeRangeText: isLifted ? TravelQuickEntrySheet.clock(start) + "–" + TravelQuickEntrySheet.clock(end) : nil,
            isCancelled: block.isCancelled, isTight: isTight
        )
    }
}

/// 세로 시간표 오른쪽의 24시간 막대(TUX1215A02): 하루 전체의 계획·실제·지금 선·보는 구간을 보이고, 누르거나 끌어 그 시각으로 옮긴다.
struct TravelPlanOverviewRail: View {
    let table: TravelPlanTableModel
    let playMinute: Int?
    let visibleMinutes: Int
    let language: MapHomeLanguage
    let onJump: (Int) -> Void
    private static let verticalInset: CGFloat = 6

    nonisolated static func minute(atY y: CGFloat, height: CGFloat) -> Int {
        let usable = height - 6 * 2
        guard usable > 0 else { return 0 }
        let ratio = min(max((y - 6) / usable, 0), 1)
        return min(1_439, max(0, Int((ratio * 1_440).rounded(.down))))
    }

    nonisolated static func visibleMinutes(viewportHeight: CGFloat, minuteHeight: CGFloat) -> Int {
        guard minuteHeight > 0, viewportHeight > 0 else { return 240 }
        return min(1_440, max(30, Int((viewportHeight / minuteHeight).rounded())))
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let top = Self.verticalInset, span = max(1, size.height - top * 2), barWidth = max(3, (size.width - 6) / 2)
                func y(_ minute: Int) -> CGFloat { top + span * CGFloat(minute) / 1_440 }
                func hLine(_ minute: Int, inset: CGFloat, color: Color, width: CGFloat) {
                    var path = Path(); path.move(to: CGPoint(x: inset, y: y(minute))); path.addLine(to: CGPoint(x: size.width - inset, y: y(minute)))
                    context.stroke(path, with: .color(color), lineWidth: width)
                }
                for hour in [6, 12, 18] { hLine(hour * 60, inset: 2, color: TravelInk.border.opacity(0.7), width: 0.5) }
                if let playMinute {
                    let start = max(0, playMinute - visibleMinutes / 2), end = min(1_440, playMinute + visibleMinutes / 2)
                    let band = CGRect(x: 1, y: y(start), width: max(1, size.width - 2), height: max(4, y(end) - y(start)))
                    context.fill(Path(roundedRect: band, cornerRadius: 3), with: .color(TravelInk.primary.opacity(0.24)))
                }
                for block in table.blocks {
                    let rect = CGRect(x: 2, y: y(block.startMinute), width: barWidth, height: max(2, y(block.endMinute) - y(block.startMinute)))
                    let alpha = block.isCancelled ? 0.2 : block.tripStatus == .tentative ? 0.35 : 0.85
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(TravelPlanTable.ink(block.colorHex).opacity(alpha)))
                }
                for record in table.actuals {
                    let rect = CGRect(x: 4 + barWidth, y: y(record.startMinute), width: barWidth, height: max(2, y(record.endMinute) - y(record.startMinute)))
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(TravelInk.actual.opacity(record.isMove ? 0.45 : 0.9)))
                }
                if let now = table.nowMinute { hLine(now, inset: 1, color: TravelInk.actual, width: 1.5) }
                if let playMinute { hLine(playMinute, inset: 1, color: TravelInk.plan, width: 2) }
            }
            .background(TravelInk.planTint)
            .overlay(alignment: .leading) { Rectangle().fill(TravelInk.border).frame(width: 0.5) }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { onJump(Self.minute(atY: $0.location.y, height: proxy.size.height)) })
        }
        .accessibilityElement()
        .accessibilityLabel(language.text("24시간 시간 막대", "24-hour overview bar"))
        .accessibilityValue(playMinute.map { TravelQuickEntrySheet.clock($0) } ?? "")
        .accessibilityIdentifier("travelPlanOverviewRail")
    }
}

/// 시트를 내렸을 때 오른쪽에 뜨는 작은 시간 막대: 왼쪽 계획(남색), 오른쪽 실제(주홍). 누르면 계획표가 올라온다.
struct TravelMiniRail: View {
    let table: TravelPlanTableModel

    /// 날짜 없는 「언젠가」 여행에 일정이 하나도 없으면 빈 시간 막대를 숨긴다(TVW1112A01). 지금 선도 실제 기록도 없어 그릴 것이 없다.
    static func isShown(isWish: Bool, table: TravelPlanTableModel) -> Bool {
        !(isWish && table.blocks.isEmpty && table.actuals.isEmpty)
    }

    var body: some View {
        Canvas { context, size in
            let top: CGFloat = 8, height = size.height - 16
            func y(_ minute: Int) -> CGFloat { top + height * CGFloat(minute) / 1_440 }
            let half = (size.width - 14) / 2
            for block in table.blocks {
                let rect = CGRect(x: 6, y: y(block.startMinute), width: half, height: max(2, y(block.endMinute) - y(block.startMinute)))
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(TravelInk.plan.opacity(block.tripStatus == .tentative ? 0.4 : 0.85)))
                if block.status == .skipped { context.stroke(Path(roundedRect: rect, cornerRadius: 2), with: .color(TravelInk.actual), lineWidth: 1.5) }
            }
            for record in table.actuals {
                let rect = CGRect(x: 8 + half, y: y(record.startMinute), width: half, height: max(2, y(record.endMinute) - y(record.startMinute)))
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(TravelInk.actual.opacity(record.isMove ? 0.45 : 0.9)))
            }
            if let now = table.nowMinute {
                var line = Path()
                line.move(to: CGPoint(x: 2, y: y(now)))
                line.addLine(to: CGPoint(x: size.width - 2, y: y(now)))
                context.stroke(line, with: .color(TravelInk.actual), lineWidth: 1.5)
            }
        }
        .frame(width: 40)
        .background(TravelInk.panel, in: RoundedRectangle(cornerRadius: TaptionCorner.large))
        .overlay { RoundedRectangle(cornerRadius: TaptionCorner.large).stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
    }
}

/// 날짜 없는 「언젠가」 여행도 1일차·2일차로 일정을 짠다(WPS1114A01, 대표 지시 「날짜는 없지만 1일차, 2일차, 3일차」).
/// 일정 칸은 날짜 열쇠로 묶이므로 1일차를 쓰지 않을 먼 날에 두고, 화면에는 날짜를 보이지 않는다. 날짜를 정하면 일정 전체를 그날로 옮긴다.
extension TravelTrip {
    static let wishAnchorDay = "2100-01-01"

    var planStartDay: String { isWish ? Self.wishAnchorDay : startDay }

    var planEndDay: String {
        guard isWish else { return endDay }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let first = TravelTripDay.components(Self.wishAnchorDay).flatMap(calendar.date(from:)),
              let last = calendar.date(byAdding: .day, value: max(0, (wishDays ?? 1) - 1), to: first) else { return Self.wishAnchorDay }
        let parts = calendar.dateComponents([.year, .month, .day], from: last)
        return TravelTripDay.string(year: parts.year ?? 2100, month: parts.month ?? 1, day: parts.day ?? 1)
    }
}

#if DEBUG
/// 계획표 모양 확인용(DSN1201A03, Debug 전용): `-planTablePreview`. 지어낸 하루를 보이고, 실제 기록은 쓰지 않는다.
struct TravelPlanTablePreviewHost: View {
    @State private var selection: String? = "lunch"
    private static func block(_ id: String, _ column: Int, _ start: Int, _ end: Int, _ title: String,
                              _ status: TravelPlanComparison.Status, trip: TripItemStatus? = .planned, spent: Double = 0, planned: Double = 0) -> TravelPlanTableModel.Block {
        TravelPlanTableModel.Block(id: id, column: column, startMinute: start, endMinute: end, title: title, tripStatus: trip, status: status, spent: spent, planned: planned)
    }
    private let table = TravelPlanTableModel(
        blocks: TravelPlanTableModel.assignLanes([
            block("train", 0, 8 * 60, 10 * 60 + 40, "KTX 서울→부산", .done, trip: .booked, spent: 59_800),
            block("market", 2, 11 * 60, 12 * 60 + 20, "자갈치시장", .done),
            block("lunch", 1, 12 * 60 + 30, 13 * 60 + 30, "돼지국밥", .late, spent: 11_000),
            block("tower", 2, 14 * 60, 15 * 60 + 30, "부산타워", .underway, planned: 12_000),
            block("cafe", 1, 15 * 60, 16 * 60, "카페", .pending, trip: .tentative),
            block("hotel", 3, 17 * 60, 23 * 60 + 59, "해운대 숙소", .pending, trip: .booked, planned: 120_000)
        ]),
        actuals: [
            .init(id: "a1", startMinute: 8 * 60, endMinute: 10 * 60 + 50, title: "이동", isMove: true, isUnplanned: false),
            .init(id: "a2", startMinute: 11 * 60 + 10, endMinute: 12 * 60 + 40, title: "자갈치", isMove: false, isUnplanned: false)
        ],
        nowMinute: 14 * 60 + 30
    )

    var body: some View {
        TravelPlanTable(table: table, language: .korean, onSelect: { _ in }, playMinute: 14 * 60 + 30, selection: $selection)
            .padding(8)
            .background(TravelInk.panel, in: RoundedRectangle(cornerRadius: TaptionCorner.large, style: .continuous))
            .padding(12)
            .background(TravelInk.land)
    }
}
#endif

// MARK: - 계획표 보내기(TPT1204A01)

/// 여행 계획을 남에게 보낼 표(그림·파일·글)로 만든다. 서버를 거치지 않고 기기의 공유 시트로만 나간다.
/// 표에 들어가는 칸은 `TravelPlanSheet`가 정한다(메모·예약 번호·좌표·실제 기록은 없음).
enum TravelPlanSheetExport {
    static func labels(_ language: MapHomeLanguage) -> TravelPlanSheet.Labels {
        TravelPlanSheet.Labels(
            day: { number, day in
                guard let number else { return day }
                return language.text("\(number)일차 · \(day)", "Day \(number) · \(day)")
            },
            move: { mode, minutes in
                let name = TripLegMode(raw: mode)?.label(language)
                let time = minutes.map { language.text("\($0)분", "\($0) min") }
                let parts = [name, time].compactMap { $0 }
                return parts.isEmpty ? nil : parts.joined(separator: " ")
            },
            money: { won($0) },
            header: [
                language.text("날", "Day"), language.text("시작", "Start"), language.text("끝", "End"),
                language.text("일정", "Plan"), language.text("이동", "Travel"), language.text("예상 금액(원)", "Planned cost (KRW)"),
            ],
            total: language.text("예상 합계", "Planned total")
        )
    }

    /// `₩12,000`. 표는 받는 사람 기기에서도 같게 보여야 해 기기 지역 설정을 따르지 않는다.
    static func won(_ value: Double) -> String {
        let digits = String(Int(abs(value).rounded()))
        var grouped = ""
        for (index, digit) in digits.reversed().enumerated() {
            if index > 0, index % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
        }
        return (value < 0 ? "-₩" : "₩") + String(grouped.reversed())
    }

    static func fileName(_ trip: TravelTrip, ext: String) -> String {
        let safe = trip.title.map { "/\\:*?\"<>|\n\r".contains($0) ? "-" : $0 }
        let name = String(safe).trimmingCharacters(in: .whitespaces)
        return (name.isEmpty ? "trip" : String(name.prefix(40))) + "." + ext
    }

    /// 표 그림(PNG). 길면 배율을 낮춰 한 장에 담는다.
    @MainActor
    static func png(trip: TravelTrip, days: [TravelPlanSheet.Day], language: MapHomeLanguage) -> Data? {
        let rowCount = days.reduce(0) { $0 + $1.rows.count }
        let renderer = ImageRenderer(content: TravelPlanSheetCard(trip: trip, days: days, labels: labels(language)))
        renderer.scale = rowCount > 160 ? 1 : (rowCount > 70 ? 2 : 3)
        renderer.isOpaque = true
        return renderer.uiImage?.pngData()
    }
}

/// 공유 시트에 넘기는 표 그림. 누를 때 만든다.
struct TravelPlanSheetImageFile: Transferable {
    let name: String
    let make: @MainActor @Sendable () -> Data?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { file in
            SentTransferredFile(try await file.write())
        }
    }

    @MainActor
    func write() throws -> URL {
        guard let data = make() else { throw CocoaError(.fileWriteUnknown) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// 표 그림 한 장. 밝은 바탕에 고정 색으로 그려 어느 화면 모드에서 보내도 같다.
struct TravelPlanSheetCard: View {
    let trip: TravelTrip
    let days: [TravelPlanSheet.Day]
    let labels: TravelPlanSheet.Labels

    private static let ink = Color(red: 0.11, green: 0.14, blue: 0.22)
    private static let soft = Color(red: 0.42, green: 0.46, blue: 0.55)
    private static let band = Color(red: 0.93, green: 0.95, blue: 0.99)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: trip.title).font(.system(size: 20, weight: .bold))
                if !trip.startDay.isEmpty, !trip.endDay.isEmpty {
                    Text(verbatim: trip.startDay == trip.endDay ? trip.startDay : "\(trip.startDay) ~ \(trip.endDay)")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Self.soft)
                }
            }
            ForEach(days, id: \.day) { day in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: labels.day(day.number, day.day))
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Self.band)
                    ForEach(Array(day.rows.enumerated()), id: \.offset) { _, row in
                        self.row(row)
                        Rectangle().fill(Self.band).frame(height: 1)
                    }
                }
                .overlay { Rectangle().stroke(Self.band, lineWidth: 1) }
            }
            if TravelPlanSheet.plannedTotal(days) > 0 {
                HStack {
                    Text(verbatim: labels.total).font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text(verbatim: labels.money(TravelPlanSheet.plannedTotal(days))).font(.system(size: 13, weight: .bold, design: .monospaced))
                }
                .padding(.horizontal, 10)
            }
            Text(verbatim: "BOKKI Plan").font(.system(size: 10, weight: .semibold)).foregroundStyle(Self.soft)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(16)
        .frame(width: 390, alignment: .leading)
        .foregroundStyle(Self.ink)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private func row(_ row: TravelPlanSheet.Row) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: TravelPlanSheet.timeText(row))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Self.soft)
                .frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let move = labels.move(row.moveMode, row.moveMinutes) {
                    Text(verbatim: "↓ " + move).font(.system(size: 10, weight: .medium)).foregroundStyle(Self.soft)
                }
                Text(verbatim: (row.isDetail ? "· " : "") + row.title)
                    .font(.system(size: row.isDetail ? 12 : 13, weight: row.isDetail ? .regular : .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, row.isDetail ? 12 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let spend = row.plannedSpendKRW {
                Text(verbatim: labels.money(spend)).font(.system(size: 11, weight: .medium, design: .monospaced))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }
}

/// 여행 이름 줄의 「계획표 보내기」 단추. 그림·파일·글 가운데 골라 공유 시트로 보낸다.
struct TravelPlanSheetShareMenu: View {
    let trip: TravelTrip
    let items: [TravelTripItem]
    let language: MapHomeLanguage
    /// 더보기 메뉴 안의 한 줄로 쓸 때(TUX1206A01). 아니면 둥근 단추.
    var isRow = false

    var body: some View {
        let trip = self.trip
        let items = self.items
        let language = self.language
        Menu {
            ShareLink(
                item: TravelPlanSheetImageFile(name: TravelPlanSheetExport.fileName(trip, ext: "png")) {
                    TravelPlanSheetExport.png(trip: trip, days: TravelPlanSheet.days(trip: trip, items: items), language: language)
                },
                preview: SharePreview(trip.title)
            ) { Label(language.text("표 그림으로 보내기", "Send as picture"), systemImage: "photo") }
            ShareLink(
                item: LedgerTableFile(name: TravelPlanSheetExport.fileName(trip, ext: "csv")) {
                    TravelPlanSheet.csv(days: TravelPlanSheet.days(trip: trip, items: items), labels: TravelPlanSheetExport.labels(language))
                },
                preview: SharePreview(trip.title)
            ) { Label(language.text("표 파일로 보내기(CSV)", "Send as file (CSV)"), systemImage: "tablecells") }
            ShareLink(
                item: TravelPlanSheet.text(
                    trip: trip, days: TravelPlanSheet.days(trip: trip, items: items), labels: TravelPlanSheetExport.labels(language)
                )
            ) { Label(language.text("글로 보내기", "Send as text"), systemImage: "text.alignleft") }
        } label: {
            if isRow {
                Label(language.text("계획표 보내기", "Send plan table"), systemImage: "square.and.arrow.up")
            } else {
                TravelRoundButtonLabel(symbol: "square.and.arrow.up", fill: TravelInk.land)
            }
        }
        .accessibilityLabel(language.text("계획표 보내기", "Send plan table"))
        .accessibilityIdentifier("travelTripPlanSheetShare")
    }
}
