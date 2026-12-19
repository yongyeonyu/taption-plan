import CoreLocation
import TaptionPlanCore
import SwiftUI
import TaptionPlanStore

/// 여행 모드의 색. 대표 결정 2026-12-06(TUX1206A01): 「드리미 파스텔」(분홍·살구·연초록)과 짙은 갈색 글자. 이전은 「여권 잉크」(2026-11-11).
enum TravelInk {
    static let space = Color(hex: "#1B2440")
    static let sea = Color(hex: "#E6ECEA")
    static let land = Color(hex: "#FBF8F3")
    static let border = Color(hex: "#E3D9D2")
    static let grid = Color(hex: "#E3DCD5")
    /// 글자와 계획 선.
    static let plan = Color(hex: "#3A2E2E")
    static let planTint = Color(hex: "#F7F3EE")
    /// 실제 기록·넘친 돈. 흰 바탕에서 읽히게 분홍을 짙게 했다.
    static let actual = Color(hex: "#B8505A")
    /// 고른 것·확정 단추의 면. 글자는 `plan`.
    static let primary = Color(hex: "#EBA0A0")
    /// AI가 한 것·AI에게 맡기는 단추의 면과, 그 위 그림 색.
    static let ai = Color(hex: "#B6E3A8")
    static let aiText = Color(hex: "#3F6B33")
    /// 지도 위에 뜨는 판(머리말·돈 줄). 땅 색과 겹쳐 묻히지 않게 더 밝다.
    static let panel = Color.white.opacity(0.94)
    /// 깃발 기본 색. 여행 순서대로 돌려 쓴다(대표 지시: 사용자가 정하되 기본은 테마 색 순서).
    static let flagHexes = ["#C8442E", "#2F3E6B", "#C58B1B", "#2E7D6B", "#8A4F9E", "#D9722B"]
    /// 지도 도장(번호 핀) 잉크: 남색·붉은 인주·먹(대표 결정 2026-11-29 「도장마다 다르게」, TVS1112A01). 길 색은 남색 하나.
    static let stampHexes = ["#2F3E6B", "#B23A2E", "#2B2B2B"]

    /// 도장마다 고정된 잉크. 일정 번호로 정해 앱을 다시 열어도 같은 도장은 같은 색이다(`hashValue`는 실행마다 바뀌어 쓰지 않는다).
    static func stampHex(for id: String) -> String {
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return stampHexes[Int(hash % UInt32(stampHexes.count))]
    }

    static func flagHex(_ trip: TravelTrip, order: Int) -> String {
        trip.flagColorHex ?? flagHexes[max(0, order) % flagHexes.count]
    }

    /// 깃발 색 견본(메뉴용): 그 색으로 칠한 동그라미. 고른 색이면 가운데 흰 체크.
    static func swatch(_ hex: String, isChosen: Bool, side: CGFloat = 22) -> UIImage {
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor(Color(hex: hex)).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: side - 2, height: side - 2))
            guard isChosen else { return }
            UIColor.white.setStroke()
            let check = UIBezierPath()
            check.move(to: CGPoint(x: side * 0.30, y: side * 0.52))
            check.addLine(to: CGPoint(x: side * 0.45, y: side * 0.67))
            check.addLine(to: CGPoint(x: side * 0.72, y: side * 0.36))
            check.lineWidth = 2.2
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
        }
        return image.withRenderingMode(.alwaysOriginal)
    }

    static func flagName(_ hex: String, language: MapHomeLanguage) -> String {
        switch hex {
        case "#C8442E": language.text("주홍 깃발", "Vermilion flag")
        case "#2F3E6B": language.text("남색 깃발", "Navy flag")
        case "#C58B1B": language.text("겨자색 깃발", "Mustard flag")
        case "#2E7D6B": language.text("청록 깃발", "Teal flag")
        case "#8A4F9E": language.text("자주 깃발", "Purple flag")
        default: language.text("주황 깃발", "Orange flag")
        }
    }
}

/// 앱에 넣은 나라·시도 경계(`ne-regions.bin`). 처음 쓸 때 한 번 읽는다.
enum TravelModeRegions {
    static let bundled: [TravelGlobeRegion] = {
        guard let url = Bundle.main.url(forResource: "ne-regions", withExtension: "bin"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? TravelGlobeRegions.decode(data)) ?? []
    }()

    static let countries = bundled.filter { $0.kind == .country }
    static let provinces = bundled.filter { $0.kind == .province }

    /// 경계 점을 지구 위 단위 벡터로 미리 바꿔 둔 것(곳 코드 → 고리들). 그릴 때마다 삼각함수를 다시 계산하지 않는다.
    static let vectors: [String: [[SIMD3<Double>]]] = Dictionary(
        bundled.map { region in (region.code, region.rings.map { ring in ring.map { unitVector(longitude: $0.x, latitude: $0.y) } }) },
        uniquingKeysWith: { first, _ in first }
    )

    /// 고리마다 가로·세로 가운데 큰 쪽의 크기(도). 화면에서 점 하나보다 작은 섬은 그리지 않는 데 쓴다.
    static let spans: [String: [Double]] = Dictionary(
        bundled.map { region in
            (region.code, region.rings.map { ring in
                let xs = ring.map(\.x), ys = ring.map(\.y)
                return max((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
            })
        },
        uniquingKeysWith: { first, _ in first }
    )

    static func unitVector(longitude: Double, latitude: Double) -> SIMD3<Double> {
        let lambda = longitude * .pi / 180, phi = latitude * .pi / 180
        return SIMD3(cos(phi) * cos(lambda), cos(phi) * sin(lambda), sin(phi))
    }

    /// 그 나라의 통화(ISO 4217). 모르면 nil.
    static func currency(forCountry code: String) -> String? {
        Locale(identifier: "und_\(code)").currency?.identifier
    }
}

/// 여행 하나가 지구본에서 가리키는 곳.
struct TravelModeDestination {
    var country: TravelGlobeRegion?
    var province: TravelGlobeRegion?
    /// 깃발 자리(경도, 위도).
    var point: SIMD2<Double>?
    /// 그 여행의 지도 핀(날짜·순서대로).
    var stops: [TravelPlanStop]

    init(trip: TravelTrip, stops allStops: [TravelPlanStop]) {
        stops = allStops.filter { $0.tripID == trip.id }.sorted { ($0.day, $0.order) < ($1.day, $1.order) }
        var point: SIMD2<Double>?
        // 예전에 만든 여행은 나라 네모 가운데(바다일 수 있음)를 좌표로 저장했다. 나라만 정한 여행이 그 값이면 쓰지 않는다(TFP1114A01).
        let storedCountry = trip.regionName == nil ? trip.countryCode.flatMap { code in TravelModeRegions.countries.first { $0.code == code } } : nil
        if let latitude = trip.latitude, let longitude = trip.longitude,
           !(storedCountry.map { abs($0.anchor.x - longitude) < 1e-6 && abs($0.anchor.y - latitude) < 1e-6 } ?? false) {
            point = SIMD2(longitude, latitude)
        } else if !stops.isEmpty {
            let sum = stops.reduce(SIMD2<Double>(0, 0)) { $0 + SIMD2($1.longitude, $1.latitude) }
            point = sum / Double(stops.count)
        }
        country = trip.countryCode.flatMap { code in TravelModeRegions.countries.first { $0.code == code } }
            ?? point.flatMap { TravelGlobeRegions.region(in: TravelModeRegions.countries, kind: .country, longitude: $0.x, latitude: $0.y) }
        if country?.code == "KR" {
            province = trip.regionName.flatMap { name in TravelModeRegions.provinces.first { $0.nameKo == name || $0.nameEn == name } }
                ?? point.flatMap { TravelGlobeRegions.region(in: TravelModeRegions.provinces, kind: .province, longitude: $0.x, latitude: $0.y) }
        }
        self.point = point ?? province.map(TravelModeRegions.landAnchor) ?? country.map(TravelModeRegions.flagPoint)
    }
}

extension TravelModeRegions {
    /// 나라만 정한 여행의 깃발 자리: 그 나라 대표 국제공항(TFP1113A01, 대표 신고 「일본인데 왜 바다에 꽂히냐? 공항에 꽂아야지」).
    static let countryAirports: [String: String] = [
        "KR": "ICN", "JP": "NRT", "CN": "PEK", "HK": "HKG", "MO": "MFM", "TW": "TPE",
        "TH": "BKK", "VN": "HAN", "PH": "MNL", "SG": "SIN", "MY": "KUL", "ID": "CGK",
        "GU": "GUM", "MP": "SPN", "MN": "UBN", "US": "LAX", "CA": "YVR",
        "GB": "LHR", "FR": "CDG", "DE": "FRA", "NL": "AMS", "IT": "FCO", "ES": "MAD",
        "CH": "ZRH", "AT": "VIE", "CZ": "PRG", "TR": "IST", "AE": "DXB", "QA": "DOH",
        "AU": "SYD", "NZ": "AKL",
    ]

    static func flagPoint(_ country: TravelGlobeRegion) -> SIMD2<Double> {
        if let code = countryAirports[country.code], let airport = TravelAirports.coordinate(code) {
            return SIMD2(airport.longitude, airport.latitude)
        }
        return landAnchor(country)
    }

    /// 가장 큰 땅을 감싼 네모의 가운데. 휜 섬처럼 그 자리가 바다면 그 땅 경계에서 가장 가까운 점으로 옮긴다.
    static func landAnchor(_ region: TravelGlobeRegion) -> SIMD2<Double> {
        let center = region.anchor
        guard !region.contains(longitude: center.x, latitude: center.y),
              let ring = region.rings.max(by: { $0.count < $1.count }) else { return center }
        func squared(_ point: SIMD2<Double>) -> Double { let d = point - center; return d.x * d.x + d.y * d.y }
        return ring.min { squared($0) < squared($1) } ?? center
    }
}

// MARK: - 계획표 판 높이(TVU1113A01, Trip 원본의 지도/일정 3단계)

/// 계획표 판의 높이: 내림(지도 넓게) · 반반(처음 높이) · 지도 접기(일정 넓게). 손잡이를 끌어 그 사이 높이로도 둘 수 있고 기기에 기억한다.
enum TravelPlanSheetHeight {
    /// 지도 접기에서도 머리말·돈 줄·일차 칩·하단 막대가 보이게 남기는 높이.
    static let chrome: CGFloat = 330

    /// 손잡이로 고를 수 있는 범위. 넓은 화면·가로는 오른쪽 판이라 높이를 바꾸지 않는다.
    static func range(_ size: CGSize) -> ClosedRange<CGFloat> {
        let base = TravelModeView.planTableHeight(size)
        guard !TravelModeView.isWide(size) else { return base...base }
        return min(220, base)...max(base, size.height - chrome)
    }

    /// 기억한 높이(없으면 0)를 지금 화면에 맞춘 값. 없으면 반반 높이.
    static func height(_ size: CGSize, stored: Double) -> CGFloat {
        let range = range(size)
        return stored > 0 ? min(max(CGFloat(stored), range.lowerBound), range.upperBound) : TravelModeView.planTableHeight(size)
    }

    /// 손잡이를 끈 만큼 바뀐 높이(위로 끌면 커진다). 화면 갱신이 드물게 4pt 단위로 맞춘다.
    static func dragged(from height: CGFloat, translation: CGFloat, size: CGSize) -> CGFloat {
        let range = range(size)
        return min(max(((height - translation) / 4).rounded() * 4, range.lowerBound), range.upperBound)
    }

    /// 손잡이를 끌었다 놓으면 가는 높이(PSN1114A01): 위로 끌면 가장 넓게, 아래로 끌면 반반으로. 조금만 움직였으면 nil(그대로).
    static func snapped(from height: CGFloat, translation: CGFloat, size: CGSize) -> CGFloat? {
        guard abs(translation) >= 16 else { return nil }
        let range = range(size)
        let next = translation < 0 ? range.upperBound : min(TravelModeView.planTableHeight(size), range.upperBound)
        return next == height ? nil : next
    }

    /// 지도가 접힌(일정이 넓은) 높이인지: 반반과 끝의 가운데보다 크면.
    static func isMapFolded(_ height: CGFloat, size: CGSize) -> Bool {
        let range = range(size)
        return range.upperBound > range.lowerBound && height > (TravelModeView.planTableHeight(size) + range.upperBound) / 2
    }

    /// 「지도 접기 / 지도 펼치기」 단추를 눌렀을 때의 높이.
    static func toggled(_ height: CGFloat, size: CGSize) -> CGFloat {
        isMapFolded(height, size: size) ? TravelModeView.planTableHeight(size) : range(size).upperBound
    }
}

/// 지구본·여행 화면 머리의 둥근 단추 그림(STY1116A01 5번): 보이는 40, 누르는 44, 테두리 1, 그림 글꼴 한 가지.
struct TravelRoundButtonLabel: View {
    let symbol: String
    let fill: Color

    var body: some View {
        Image(systemName: symbol).font(TaptionControl.roundSymbol)
            .frame(width: TaptionControl.round, height: TaptionControl.round)
            .background(fill, in: Circle())
            .overlay { Circle().stroke(TravelInk.border, lineWidth: TaptionBorder.width) }
            .taptionTouchTarget(visualWidth: TaptionControl.round, visualHeight: TaptionControl.round)
    }
}

/// 계획표 판 위의 막대: 가운데 손잡이(누르면 내리고 끌면 높이 조절), 오른쪽에 「지도 접기 / 지도 펼치기」.
struct TravelPlanHandleBar: View {
    let language: MapHomeLanguage
    let isMapFolded: Bool
    /// 높이를 바꿀 수 없는 배치(넓은 화면)면 단추를 숨긴다.
    let canResize: Bool
    let onLower: () -> Void
    let onToggleMap: () -> Void
    /// 끄는 동안의 이동량과, 손을 뗐는지.
    let onDrag: (CGFloat, Bool) -> Void

    var body: some View {
        Capsule().fill(TravelInk.border).frame(width: 44, height: 5).padding(.top, 7).padding(.bottom, 3)
            .frame(maxWidth: .infinity)
            // 막대는 15pt라 누르는 영역만 위아래로 넓힌다(TVM1117A02).
            .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: 15)
            .onTapGesture(perform: onLower)
            .highPriorityGesture(DragGesture(minimumDistance: 6)
                .onChanged { onDrag($0.translation.height, false) }
                .onEnded { onDrag($0.translation.height, true) }, isEnabled: canResize)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(language.text("계획표 내리기", "Close plan table"))
            .accessibilityIdentifier("travelPlanHandle")
            .overlay(alignment: .trailing) {
                if canResize {
                    Button(action: onToggleMap) {
                        Image(systemName: isMapFolded ? "rectangle.split.1x2" : "rectangle.expand.vertical")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(TravelInk.plan).frame(width: 44, height: 22)
                            .taptionTouchTarget(visualWidth: 44, visualHeight: 22)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 8)
                    .accessibilityLabel(isMapFolded ? language.text("지도 펼치기", "Expand map") : language.text("지도 접기", "Collapse map"))
                    .accessibilityIdentifier("travelPlanMapToggle")
                }
            }
    }
}

/// 일차 칩 줄(Trip 원본의 날짜 띠): 「1일차 11/20」. 누르면 그날 계획표.
struct TravelDayChips: View {
    /// `short`는 칩이 다 들어가지 않을 때 쓰는 짧은 이름(「12/23」). 날짜 없는 여행은 `label`과 같다.
    let days: [(key: String, label: String, short: String)]
    let selected: String
    /// 오른쪽의 「코스 | 계획표」 전환(TVV1113A01).
    var showsCourse: Binding<Bool> = .constant(false)
    /// 날짜 칸을 머리말이 보이면(TUX1206A01) 여기서는 「코스 | 계획표」만 둔다.
    var showsDays = true
    let onPick: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if showsDays { chips } else { Spacer(minLength: 0) }
            Picker("", selection: showsCourse) {
                Image(systemName: "list.number").tag(true).accessibilityLabel(MapHomeLanguage.current.text("코스", "Course"))
                Image(systemName: "tablecells").tag(false).accessibilityLabel(MapHomeLanguage.current.text("계획표", "Plan table"))
            }
            .pickerStyle(.segmented)
            .frame(width: 88)
            .padding(.trailing, 10)
            .padding(.bottom, 4)
            .accessibilityIdentifier("travelPlanTabs")
        }
    }

    /// 모든 날이 들어가면 「1일차 12/20」, 아니면 「12/20」으로 줄이고, 그래도 넘치면 옆으로 밀되 고른 날을 보이게 둔다(STY1129A04:
    /// 3박 4일 여행에서 체크아웃 날 칩이 화면 밖에 숨어 있었다).
    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            row(short: false)
            row(short: true)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { row(short: true) }
                    .scrollIndicators(.hidden)
                    .onAppear { proxy.scrollTo(selected, anchor: .center) }
                    .onChange(of: selected) { _, key in withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(key, anchor: .center) } }
            }
        }
        .padding(.bottom, 4)
    }

    private func row(short: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(days, id: \.key) { day in
                Button { onPick(day.key) } label: {
                    Text(short ? day.short : day.label)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: TaptionControl.chip)
                        .foregroundStyle(day.key == selected ? TravelInk.land : TravelInk.plan)
                        .background(day.key == selected ? TravelInk.plan : TravelInk.planTint, in: Capsule())
                        .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.label)
                .travelDayChipDrop(day.key)
                .id(day.key)
            }
        }
        .padding(.horizontal, 10)
    }
}

/// 지도에서 길게 눌러 고른 자리(TVU1113A01).
enum TravelMapSpot {
    /// 주소를 못 찾았을 때의 이름: 좌표.
    static func fallbackName(latitude: Double, longitude: Double) -> String {
        String(format: "%.4f, %.4f", latitude, longitude)
    }

    /// 그 자리의 이름(장소 이름 → 동네 → 좌표). Apple 주소 찾기를 쓴다.
    static func place(latitude: Double, longitude: Double) async -> TravelItemPlace {
        let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude)).first
        let name = [mark?.name, mark?.subLocality, mark?.locality].compactMap { $0 }.first { !$0.isEmpty }
        return TravelItemPlace(name: name ?? fallbackName(latitude: latitude, longitude: longitude), latitude: latitude, longitude: longitude)
    }

    /// 핀을 눌렀을 때 옮겨 갈 날과 재생 시각: 그 일정이 놓인 날(그곳 날짜)과 시작 분.
    static func focus(_ item: TravelTripItem) -> (dayKey: String, minute: Int) {
        let local = Int(item.start.timeIntervalSince1970) + item.startOffsetSeconds
        return (TravelTripDay.string(for: item.start, offsetSeconds: item.startOffsetSeconds), ((local % 86_400) + 86_400) % 86_400 / 60)
    }
}

// MARK: - 되돌리기·다시 하기(TVU1113A01, Trip 원본의 ↶ ↷)

/// 계획표에서 고친 걸음들(끌어 옮기기·길이 바꾸기·±5분, 일정 넣기·지우기)을 쌓아 여러 번 되돌리고 다시 한다. 앱을 닫으면 사라진다.
struct TravelPlanHistory: Equatable {
    struct Step: Equatable {
        var tripID: String
        var itemID: String
        /// 옮긴 분과 끝이 바뀐 분(둘 중 하나만 0이 아니다).
        var move: Int
        var resize: Int
        var summary: String
        /// 일정을 넣거나 지운 걸음이면 그 일정과 붙어 있던 장소, 그리고 이 걸음 뒤에 일정이 있는지(넣음 = true, 지움 = false).
        var item: TravelTripItem?
        var place: TravelItemPlace?
        var exists: Bool?
        /// 한 번에 함께 바뀐 걸음들(코스 순서 바꾸기). 되돌릴 때는 거꾸로 하나씩 되돌린다.
        var group: [Step] = []
        /// 캘린더 고정 일정도 함께 옮긴 걸음(묻고 옮김, 대표 결정 2026-11-18). 되돌릴 때도 함께 옮긴다.
        var includesFixed = false
        /// 카드 편집 판에서 속성(제목·시각·장소·비용·메모·색)을 고친 걸음(TUX1215A02).
        struct Edit: Equatable {
            var before: TravelTripItem, beforePlace: TravelItemPlace?, after: TravelTripItem, afterPlace: TravelItemPlace?
        }
        var edit: Edit?

        var inverse: Step {
            var step = self
            step.move = -move
            step.resize = -resize
            step.exists = exists.map { !$0 }
            step.group = group.reversed().map(\.inverse)
            step.edit = edit.map { Edit(before: $0.after, beforePlace: $0.afterPlace, after: $0.before, afterPlace: $0.beforePlace) }
            return step
        }

        /// 카드 편집 판에서 고친 걸음(TUX1215A02).
        static func edited(before: TravelTripItem, beforePlace: TravelItemPlace?, after: TravelTripItem, afterPlace: TravelItemPlace?) -> Step {
            Step(
                tripID: after.tripID, itemID: after.itemID, move: 0, resize: 0, summary: "✎ " + after.title,
                edit: Edit(before: before, beforePlace: beforePlace, after: after, afterPlace: afterPlace)
            )
        }

        /// 코스 순서를 바꿔 여러 일정의 시각이 함께 옮겨진 걸음. 옮겨진 것이 없으면 nil.
        static func reorder(tripID: String, moves: [String: Int], title: String) -> Step? {
            let steps = moves.filter { $0.value != 0 }.sorted { $0.key < $1.key }
                .map { Step(tripID: tripID, itemID: $0.key, move: $0.value, resize: 0, summary: "") }
            return steps.isEmpty ? nil : Step(tripID: tripID, itemID: "", move: 0, resize: 0, summary: "↕ " + title, group: steps)
        }

        /// 일정을 넣은 걸음(`exists` true)이나 지운 걸음(false).
        static func existence(_ item: TravelTripItem, place: TravelItemPlace?, exists: Bool) -> Step {
            Step(tripID: item.tripID, itemID: item.itemID, move: 0, resize: 0, summary: (exists ? "＋ " : "－ ") + item.title, item: item, place: place, exists: exists)
        }
    }

    /// 그 일정에 붙어 있는 장소(지도 핀).
    static func place(of item: TravelTripItem, stops: [TravelPlanStop]) -> TravelItemPlace? {
        stops.first { $0.tripID == item.tripID && $0.itemID == item.itemID }.map { TravelItemPlace(name: $0.title, latitude: $0.latitude, longitude: $0.longitude) }
    }

    static let limit = 50
    private(set) var done: [Step] = []
    private(set) var undone: [Step] = []

    var tripID: String? { (done.last ?? undone.last)?.tripID }
    var canUndo: Bool { !done.isEmpty }
    var canRedo: Bool { !undone.isEmpty }
    /// 막대에 보일 글: 방금 한 것, 다 되돌렸으면 다시 할 것.
    var summary: String { (done.last ?? undone.last)?.summary ?? "" }

    /// 새로 고친 걸음. 다른 여행이면 앞의 쌓임을 버리고, 다시 하기 쌓임은 늘 비운다.
    mutating func record(_ step: Step) {
        if let tripID, tripID != step.tripID { done.removeAll() }
        undone.removeAll()
        done.append(step)
        if done.count > Self.limit { done.removeFirst(done.count - Self.limit) }
    }

    /// 되돌릴 걸음(저장소에 반영할 반대 방향). 없으면 nil.
    mutating func undo() -> Step? {
        guard let step = done.popLast() else { return nil }
        undone.append(step)
        return step.inverse
    }

    mutating func redo() -> Step? {
        guard let step = undone.popLast() else { return nil }
        done.append(step)
        return step
    }
}

extension AppModel {
    /// 일정을 지운다. 코스 곳이면 딸린 세부 계획도 함께 지우고, 한 번에 되돌릴 수 있는 걸음을 돌려준다(C4). 못 지웠으면 nil.
    func deleteTripItemWithDetails(tripID: String, itemID: String) async -> TravelPlanHistory.Step? {
        let items = settings.travelTripItems ?? []
        guard let item = items.first(where: { $0.tripID == tripID && $0.itemID == itemID }) else { return nil }
        var steps: [TravelPlanHistory.Step] = []
        for target in TravelTripItem.details(of: itemID, tripID: tripID, in: items) + [item] {
            let place = TravelPlanHistory.place(of: target, stops: settings.travelPlanStops)
            if await deleteTripItem(tripID: tripID, itemID: target.itemID) { steps.append(.existence(target, place: place, exists: false)) }
        }
        guard let last = steps.last, last.itemID == itemID else { return nil }
        return steps.count == 1 ? last : TravelPlanHistory.Step(tripID: tripID, itemID: "", move: 0, resize: 0, summary: last.summary, group: steps)
    }

    /// 되돌리기·다시 하기에서 나온 한 걸음을 저장소에 반영한다: 넣기·지우기면 일정을 되살리거나 지우고, 속성 편집이면 전/후 값으로, 아니면 시각을 옮긴다.
    func applyTravelHistory(_ step: TravelPlanHistory.Step) async {
        if !step.group.isEmpty {
            for part in step.group { await applyTravelHistory(part) }
        } else if let edit = step.edit {
            let target = edit.after
            _ = await updateTripItem(
                tripID: target.tripID, itemID: target.itemID, kind: TripImportItem.Kind(rawValue: target.kind) ?? .other,
                title: target.title, start: target.start, end: target.end,
                place: edit.afterPlace, replacesPlace: edit.beforePlace != edit.afterPlace,
                note: target.note ?? "", style: (target.colorHex, target.plannedSpendKRW)
            )
        } else if let exists = step.exists, let item = step.item {
            _ = exists ? await restoreTripItem(item, place: step.place) : await deleteTripItem(tripID: step.tripID, itemID: step.itemID)
        } else if step.move != 0 {
            _ = await moveTripItem(tripID: step.tripID, itemID: step.itemID, by: TimeInterval(step.move * 60), includingFixed: step.includesFixed)
        } else {
            _ = await resizeTripItem(tripID: step.tripID, itemID: step.itemID, endDelta: TimeInterval(step.resize * 60))
        }
    }
}

/// 계획표 아래의 되돌리기 줄: 방금 고친 것과 ↶ ↷.
struct TravelPlanHistoryBar: View {
    let history: TravelPlanHistory
    let language: MapHomeLanguage
    let onUndo: () -> Void
    let onRedo: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.up.and.down")
            Text(history.summary).lineLimit(1)
            Spacer()
            button("arrow.uturn.backward", language.text("되돌리기", "Undo"), isOn: history.canUndo, id: "travelPlanUndo", action: onUndo)
            button("arrow.uturn.forward", language.text("다시 하기", "Redo"), isOn: history.canRedo, id: "travelPlanRedo", action: onRedo)
        }
        .font(.footnote)
        .foregroundStyle(TravelInk.plan)
        .padding(.leading, 10)
        .padding(.trailing, 2)
        .frame(height: 32)
        .background(TravelInk.planTint, in: RoundedRectangle(cornerRadius: TaptionCorner.small))
        .padding(.horizontal, 10)
        .padding(.top, 4)
    }

    private func button(_ symbol: String, _ label: String, isOn: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: TaptionControl.round, height: TaptionControl.chip)
                .taptionTouchTarget(visualWidth: TaptionControl.round, visualHeight: TaptionControl.chip)
        }
            .buttonStyle(.plain)
            .opacity(isOn ? 1 : 0.3)
            .disabled(!isOn)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }
}

/// 여행 화면 하단 막대(메인 홈 하단 메뉴와 같은 높이): 다음 일정과 일정 수·예상 지출, 오른쪽 「+」 메뉴. 막대를 누르면 계획표가 오르내린다.
struct TravelTripFooter: View {
    struct Action: Identifiable {
        let id: String
        let symbol: String
        let run: () -> Void
        init(_ title: String, _ symbol: String, run: @escaping () -> Void) {
            id = title
            self.symbol = symbol
            self.run = run
        }
    }

    let items: [TravelTripItem]
    let tripID: String
    let language: MapHomeLanguage
    let actions: [Action]
    let onTap: () -> Void

    var body: some View {
        let next = items.first { $0.end > .now } ?? items.first
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(next.map { language.text("다음: \($0.title)", "Next: \($0.title)") } ?? language.text("아직 일정이 없습니다", "No plans yet"))
                    .font(.subheadline.weight(.medium)).lineLimit(1)
                let planned = TravelPlanSpend.plannedTotal(items: items, tripID: tripID)
                let plannedText = LedgerMoney.text(planned, language: language)
                Text(language.text("일정 \(items.count)개", "\(items.count) plans") + (planned > 0 ? " · " + language.text("예상 \(plannedText)", "Planned \(plannedText)") : ""))
                    .font(.caption).opacity(0.8)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(actions) { action in Button(action.id, systemImage: action.symbol, action: action.run) }
            } label: {
                Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(TravelInk.land).frame(width: TaptionControl.primary, height: TaptionControl.primary)
                    .background(TravelInk.plan, in: Circle())
            }
            .accessibilityLabel(language.text("추가", "Add"))
        }
        .foregroundStyle(TravelInk.plan)
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .frame(height: MapHomeBottomBarMetrics.pillHeight)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityIdentifier("travelPlanFooter")
    }
}

extension TravelPlacePhotoStore.Place {
    /// 그 여행에서 장소가 붙은 일정들. 이름은 지도 핀의 이름(장소 이름)이다.
    static func places(tripID: String, stops: [TravelPlanStop]) -> [TravelPlacePhotoStore.Place] {
        stops.compactMap { stop in
            guard stop.tripID == tripID, let itemID = stop.itemID, !stop.title.isEmpty else { return nil }
            return .init(itemID: itemID, name: stop.title, latitude: stop.latitude, longitude: stop.longitude)
        }
    }
}

// MARK: - 한 줄 머리말의 날짜 칸과 AI 입력줄(TUX1206A01)

/// 머리말 안의 날짜 칸: 「17 18 19 20」. 고른 날은 분홍 면. 날이 많으면 옆으로 민다.
struct TravelHeaderDays: View {
    /// 날짜와 읽기 이름(「2일차 12/18」).
    let days: [(key: String, label: String)]
    let selected: String
    let onPick: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(days, id: \.key) { day in
                        let key = day.key
                        Button { onPick(key) } label: {
                            Text(Self.dayNumber(key))
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .frame(width: 36, height: TaptionControl.round)
                                .background(key == selected ? TravelInk.primary : TravelInk.planTint, in: Capsule())
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(day.label)
                        .accessibilityAddTraits(key == selected ? .isSelected : [])
                        .accessibilityIdentifier("travelHeaderDay-\(key)")
                        .id(key)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(width: Self.width(days.count))
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, key in withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(key, anchor: .center) } }
        }
    }

    /// 한 번에 보이는 칸은 넷까지.
    static func width(_ count: Int) -> CGFloat { CGFloat(min(max(count, 1), 4)) * 40 - 4 }

    /// `2026-12-17` → `17`.
    static func dayNumber(_ key: String) -> String { key.split(separator: "-").last.flatMap { Int($0) }.map(String.init) ?? "" }
}

/// 여행 화면 아래의 입력줄 하나. 누르면 `TravelComposerSheet`가 열린다.
struct TravelComposerBar: View {
    let language: MapHomeLanguage
    /// 이번에 맡긴 것이 있으면 안내로 바꾼다.
    let isSent: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(TravelInk.aiText)
                Text(isSent ? language.text("AI 할 일에 올렸습니다", "Sent to AI tasks") : language.text("AI에게 맡기기", "Ask your AI"))
                    .font(.subheadline).foregroundStyle(TravelInk.plan.opacity(0.75)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: TaptionControl.primary)
            .background(TravelInk.planTint, in: Capsule())
            .padding(.horizontal, 8)
            .frame(height: MapHomeBottomBarMetrics.pillHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("travelComposer")
    }
}

/// 입력줄을 누르면 올라오는 판: 예시 칩, 글 칸, 보내기 하나. 보낸 글은 AI 할 일(`AITaskQueue`)로 간다.
struct TravelComposerSheet: View {
    let language: MapHomeLanguage
    var isPast = false
    var replan: TravelReplanRequest?
    /// 맡겼으면 true. 연결된 AI가 없으면 false.
    let onSend: (String, [String: String]?) -> Bool
    @State private var chosenDelay: Int?
    @State private var originalPrompt: String?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var notice: String?
    @FocusState private var isFocused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var examples: [String] {
        if isPast {
            return [language.text("이번 여행 요약해 줘", "Summarize this trip"), language.text("지출 정리해 줘", "Summarize my spending"), language.text("놓친 기록 채워 줘", "Fill missing records")]
        }
        return [language.text("빈 시간 채워 줘", "Fill my free time"), language.text("교통편 찾아 줘", "Find transport"), language.text("비 오면 순서 바꿔 줘", "Reorder if it rains")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    if let replan, !isPast {
                        ForEach([15, 30, 60], id: \.self) { delay in
                            Button {
                                let prompt = replan.prompt(delay: delay, language: language)
                                chosenDelay = delay
                                originalPrompt = prompt
                                text = prompt
                                notice = nil
                            } label: {
                                Text(language.text("\(delay)분 지연", "\(delay) min late"))
                                    .font(.caption.weight(.medium)).padding(.horizontal, 12)
                                    .frame(height: TaptionControl.chip)
                                    .background(TravelInk.planTint, in: Capsule())
                                    .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("travelReplan_\(delay)")
                        }
                    }
                    ForEach(examples, id: \.self) { example in
                        Button { chosenDelay = nil; originalPrompt = nil; notice = nil; text = example } label: {
                            Text(example).font(.caption.weight(.medium)).padding(.horizontal, 12).frame(height: TaptionControl.chip)
                                .background(TravelInk.planTint, in: Capsule())
                                .taptionTouchTarget(visualWidth: TaptionControl.primary, visualHeight: TaptionControl.chip)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            if let delay = chosenDelay, let replan, text == originalPrompt,
               let conflict = replan.conflict(delay: delay) {
                let time = TravelTodayText.clock(conflict.minute)
                Text(language.text("\(time) 예약까지 \(conflict.shortage)분 부족해요",
                                   "Short by \(conflict.shortage) min for the \(time) booking"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TravelInk.actual)
                    .accessibilityIdentifier("travelReplanConflict")
            }
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(TravelInk.aiText)
                TextField(language.text("AI에게 맡기기", "Ask your AI"), text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($isFocused)
                    .accessibilityIdentifier("travelComposerField")
                Button(action: send) {
                    Image(systemName: "arrow.up").font(TaptionControl.roundSymbol)
                        .frame(width: TaptionControl.round, height: TaptionControl.round)
                        .background(TravelInk.primary, in: Circle())
                        .taptionTouchTarget(visualWidth: TaptionControl.round, visualHeight: TaptionControl.round)
                }
                .buttonStyle(.plain)
                .disabled(trimmed.isEmpty)
                .opacity(trimmed.isEmpty ? 0.4 : 1)
                .accessibilityLabel(language.text("보내기", "Send"))
                .accessibilityIdentifier("travelComposerSend")
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .frame(minHeight: 48)
            .background(TravelInk.planTint, in: RoundedRectangle(cornerRadius: TaptionCorner.sheet, style: .continuous))
            if let notice { Text(notice).font(.footnote).foregroundStyle(TravelInk.actual) }
            Spacer(minLength: 0)
        }
        .padding(16)
        .foregroundStyle(TravelInk.plan)
        .presentationDetents([.height(210), .medium])
        .onAppear { isFocused = true }
    }

    private func send() {
        guard !trimmed.isEmpty else { return }
        var context: [String: String]?
        if let delay = chosenDelay, text == originalPrompt {
            guard let replan, replan.prompt(delay: delay, language: language) == text else {
                notice = language.text("일정이 바뀌었어요. 지연 시간을 다시 선택해 주세요.", "The schedule changed. Select the delay again.")
                return
            }
            context = replan.context(delay: delay)
        }
        if onSend(trimmed, context) {
            dismiss()
        } else {
            notice = language.text("연결된 AI가 없습니다. 메뉴의 AI 연결에서 먼저 연결해 주세요.", "No AI is connected. Connect one in AI connections first.")
        }
    }
}

/// 사용자가 검토할 요청에 시각만 넣는다. 장소·좌표·결제 내용은 포함하지 않는다.
struct TravelReplanRequest {
    let minute: Int
    let remaining: Int
    let reservations: [Int]

    private struct Stop {
        let start, end: Int
        let fixed: Bool
        let transit: Int?
    }
    private let stops: [Stop]

    init?(blocks: [TravelPlanTableModel.Block], now: Int?, travelMinutes: [String: Int] = [:]) {
        guard let now, (0..<1440).contains(now) else { return nil }
        let open = blocks.filter {
            !$0.isCancelled && $0.status != .done && $0.status != .late && $0.status != .skipped
                && $0.endMinute > now && $0.startMinute < $0.endMinute
        }.sorted { ($0.startMinute, $0.endMinute, $0.id) < ($1.startMinute, $1.endMinute, $1.id) }
        guard !open.isEmpty else { return nil }
        minute = now
        let parents = Set(open.map(\.id))
        let route = open.filter { !($0.parentID.map(parents.contains) ?? false) }
        remaining = route.count
        reservations = Array(Set(open.filter { $0.tripStatus == .booked }.map(\.startMinute))).sorted()
        stops = route.enumerated().map { index, block in
            let travel = index > 0 ? travelMinutes[TravelPlayhead.legKey(route[index - 1].id, block.id)] : nil
            return Stop(start: block.startMinute, end: block.endMinute, fixed: block.tripStatus == .booked,
                        transit: travel.flatMap { (0...1440).contains($0) ? $0 : nil })
        }
    }

    func context(delay: Int) -> [String: String] {
        ["from": TravelTodayText.clock(minute), "remaining": String(remaining), "delayMinutes": String(delay)]
    }

    func conflict(delay: Int) -> (minute: Int, shortage: Int)? {
        var available = minute + delay
        for stop in stops {
            available += stop.transit ?? 0
            if stop.fixed {
                if stop.start >= minute && available > stop.start { return (stop.start, available - stop.start) }
                available = max(available, stop.end)
            } else {
                available = max(available, stop.start) + stop.end - max(stop.start, minute)
            }
        }
        return nil
    }

    func prompt(delay: Int, language: MapHomeLanguage) -> String {
        let clock = TravelTodayText.clock(minute)
        let fixed = reservations.map { TravelTodayText.clock($0) }.joined(separator: ", ")
        let anchors = fixed.isEmpty ? "" : " (" + fixed + ")"
        let timeline = stops.prefix(24).map { stop in
            let transit = stop.transit.map { language.text("이동 \($0)분 → ", "\($0) min transit → ") } ?? ""
            let booking = stop.fixed ? language.text(" 예약", " booked") : ""
            return transit + TravelTodayText.clock(stop.start) + "–" + TravelTodayText.clock(stop.end) + booking
        }.joined(separator: "\n")
        let more = stops.count > 24 ? language.text("\n이후 일정도 확인해 줘.", "\nCheck later stops too.") : ""
        return language.text(
            "현재 \(clock), \(delay)분 늦어졌어. 남은 일정 \(remaining)건을 이동 시간까지 고려해 다시 짜 줘. 완료된 일정과 예약\(anchors)은 유지하고, 충돌과 변경 전후 시각을 보여 줘. 승인 전에는 수정하지 마.",
            "It’s \(clock) and I’m \(delay) minutes late. Replan the remaining \(remaining) stops including transit. Keep completed stops and bookings\(anchors). Show conflicts and old/new times. Wait for approval before editing."
        ) + "\n" + timeline + more
    }
}
