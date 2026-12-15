#if DEBUG
import SwiftUI

/// `-mockupBoard <pins|overlap|ride|ink>`로 여는 여행 화면 시안판(MCK1129A01, Debug 전용).
/// 대표가 고를 수 있게 한 화면에 A·B·C를 위아래로 그린다. 실제 기록·설정은 읽지도 쓰지도 않고, 사진 자리는 색 바탕 그림이다.
struct TravelMockupBoard: View {
    enum Board: String { case pins, overlap, ride, ink }
    let board: Board

    init(argument: String?) {
        board = argument.flatMap(Board.init(rawValue:)) ?? .pins
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: title).font(.system(size: 20, weight: .bold)).foregroundStyle(TravelInk.plan)
                ForEach(Array(variants.enumerated()), id: \.offset) { index, variant in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(verbatim: ["A", "B", "C"][index])
                                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 22, height: 22).background(Circle().fill(TravelInk.actual))
                            Text(verbatim: variant.caption).font(.system(size: 13, weight: .semibold)).foregroundStyle(TravelInk.plan)
                        }
                        variantView(variant.kind)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(TravelInk.border, lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color.white)
        .preferredColorScheme(.light)
    }

    private var title: String {
        switch board {
        case .pins: "코스 지도 핀 (TVV1113A01)"
        case .overlap: "같은 열에 겹친 일정 (TVQ1112A01)"
        case .ride: "기차·버스 찾기 화면 (TRN1120A01)"
        case .ink: "여권 잉크 지도 색 (TVS1112A01)"
        }
    }

    // 시안마다 타입을 지우지 않고 종류로 들고 다닌다(TDB1213A01).
    private enum Kind {
        case pin(MockPinMap.Style), overlap(MockOverlapColumn.Style), ride(MockRideSearch.Style), ink(MockInkMap.Palette)
    }

    private struct Variant { let caption: String; let kind: Kind }

    @ViewBuilder private func variantView(_ kind: Kind) -> some View {
        switch kind {
        case .pin(let style): MockPinMap(style: style)
        case .overlap(let style): MockOverlapColumn(style: style)
        case .ride(let style): MockRideSearch(style: style)
        case .ink(let palette): MockInkMap(palette: palette)
        }
    }

    private var variants: [Variant] {
        switch board {
        case .pins: [
            Variant(caption: "지금 그대로: 40pt 동그라미 + 번호 + 옆 이름표", kind: .pin(.current)),
            Variant(caption: "모두 큰 사진 동그라미 64pt, 이름은 아래", kind: .pin(.large)),
            Variant(caption: "지금·다음만 크게, 나머지는 번호 점", kind: .pin(.focus)),
        ]
        case .overlap: [
            Variant(caption: "반씩 나란히", kind: .overlap(.split)),
            Variant(caption: "계단식으로 겹쳐 놓기", kind: .overlap(.cascade)),
            Variant(caption: "앞 일정만 보이고 「+1」, 누르면 펼침", kind: .overlap(.badge)),
        ]
        case .ride: [
            Variant(caption: "항공편 찾기 위에 항공·기차·버스 탭", kind: .ride(.tabs)),
            Variant(caption: "「+」 메뉴에서 기차·버스 찾기를 따로", kind: .ride(.separate)),
            Variant(caption: "도시만 고르면 항공·기차·버스를 섞어 시각 순", kind: .ride(.mixed)),
        ]
        case .ink: [
            Variant(caption: "남색 잉크 (지금 여행 색)", kind: .ink(.navy)),
            Variant(caption: "붉은 도장 잉크", kind: .ink(.seal)),
            Variant(caption: "먹색 수묵", kind: .ink(.sumi)),
        ]
        }
    }
}

// MARK: 1. 코스 핀

private struct MockStop {
    let number: Int, name: String, symbol: String, tint: Color, at: CGPoint
}

private let mockStops = [
    MockStop(number: 1, name: "하카타역", symbol: "tram.fill", tint: Color(hex: "#2F3E6B"), at: CGPoint(x: 0.14, y: 0.70)),
    MockStop(number: 2, name: "구시다 신사", symbol: "building.columns.fill", tint: Color(hex: "#C58B1B"), at: CGPoint(x: 0.40, y: 0.36)),
    MockStop(number: 3, name: "라멘 골목", symbol: "fork.knife", tint: Color(hex: "#C8442E"), at: CGPoint(x: 0.64, y: 0.66)),
    MockStop(number: 4, name: "오호리 공원", symbol: "leaf.fill", tint: Color(hex: "#2E7D6B"), at: CGPoint(x: 0.86, y: 0.30)),
]

/// 지도 대신 그리는 바탕: 땅·바다·길.
private struct MockMapGround: View {
    var land = TravelInk.land, sea = TravelInk.sea, border = TravelInk.border, route = TravelInk.plan
    var points: [CGPoint] = mockStops.map(\.at)

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                land
                Path { path in
                    path.move(to: CGPoint(x: size.width * 0.55, y: 0))
                    path.addCurve(to: CGPoint(x: size.width, y: size.height * 0.55),
                                  control1: CGPoint(x: size.width * 0.70, y: size.height * 0.22),
                                  control2: CGPoint(x: size.width * 0.82, y: size.height * 0.12))
                    path.addLine(to: CGPoint(x: size.width, y: 0))
                    path.closeSubpath()
                }
                .fill(sea)
                Path { path in
                    for y in stride(from: 0.2, to: 1.0, by: 0.27) {
                        path.move(to: CGPoint(x: 0, y: size.height * y))
                        path.addLine(to: CGPoint(x: size.width, y: size.height * (y + 0.06)))
                    }
                }
                .stroke(border.opacity(0.6), lineWidth: 1)
                Path { path in
                    let scaled = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                    guard let first = scaled.first else { return }
                    path.move(to: first)
                    for point in scaled.dropFirst() { path.addLine(to: point) }
                }
                .stroke(route, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// 사진 자리: 일정 색 바탕에 종류 그림(실제 앱에서는 그 시간에 찍은 사진).
private struct MockPhoto: View {
    let stop: MockStop
    var body: some View {
        ZStack {
            stop.tint
            LinearGradient(colors: [Color.white.opacity(0.3), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: stop.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
        }
    }
}

private struct MockPinMap: View {
    enum Style { case current, large, focus }
    let style: Style
    /// 지금 일정(2번), 다음(3번).
    private let current = 2, next = 3

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                MockMapGround()
                ForEach(mockStops, id: \.number) { stop in
                    pin(stop).position(x: stop.at.x * proxy.size.width, y: stop.at.y * proxy.size.height)
                }
            }
        }
        .frame(height: 190)
    }

    @ViewBuilder
    private func pin(_ stop: MockStop) -> some View {
        let isCurrent = stop.number == current
        switch style {
        case .current:
            HStack(spacing: 4) {
                circle(stop, side: 40, border: isCurrent ? 4 : 2.5)
                    .overlay(alignment: .bottom) { badge(stop).offset(y: 6) }
                label(stop.name)
            }
            .offset(x: 30)
        case .large:
            VStack(spacing: 4) {
                circle(stop, side: 64, border: isCurrent ? 5 : 3)
                    .overlay(alignment: .topLeading) { badge(stop).offset(x: -2, y: -2) }
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                label(stop.name)
            }
            .offset(y: -8)
        case .focus:
            if stop.number == current || stop.number == next {
                VStack(spacing: 4) {
                    circle(stop, side: 64, border: isCurrent ? 5 : 3)
                        .overlay(alignment: .topLeading) { badge(stop).offset(x: -2, y: -2) }
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                    label(isCurrent ? "지금 · " + stop.name : "다음 · " + stop.name)
                }
                .offset(y: -8)
            } else {
                Text(verbatim: "\(stop.number)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(Circle().fill(stop.tint))
                    .overlay(Circle().stroke(.white, lineWidth: 2))
            }
        }
    }

    private func circle(_ stop: MockStop, side: CGFloat, border: CGFloat) -> some View {
        MockPhoto(stop: stop)
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay(Circle().stroke(stop.tint, lineWidth: border))
            .overlay(Circle().inset(by: border).stroke(.white, lineWidth: 1.5))
    }

    private func badge(_ stop: MockStop) -> some View {
        Text(verbatim: "\(stop.number)").font(.system(size: 10, weight: .semibold)).foregroundStyle(TravelInk.land)
            .frame(width: 18, height: 18).background(Circle().fill(stop.tint))
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 11, weight: .medium)).foregroundStyle(TravelInk.plan)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.92)))
    }
}

// MARK: 2. 같은 열 겹침

private struct MockOverlapColumn: View {
    enum Style { case split, cascade, badge }
    let style: Style
    private let hourHeight: CGFloat = 44
    private let start = 10.0

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .trailing, spacing: 0) {
                ForEach(10..<14, id: \.self) { hour in
                    Text(verbatim: "\(hour):00").font(.system(size: 10)).foregroundStyle(Color.tpSecondary)
                        .frame(height: hourHeight, alignment: .top)
                }
            }
            .frame(width: 40)
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(0..<4) { index in
                        Rectangle().fill(TravelInk.grid.opacity(0.5)).frame(height: 1).offset(y: CGFloat(index) * hourHeight)
                    }
                    card("관광 · 구시다 신사", tint: Color(hex: "#C58B1B"), from: 10.0, to: 11.25)
                        .frame(width: width - 8).offset(x: 4)
                    switch style {
                    case .split:
                        card("식사 · 라멘", tint: Color(hex: "#C8442E"), from: 11.5, to: 12.5).frame(width: width / 2 - 6).offset(x: 4)
                        card("관광 · 카페 거리", tint: Color(hex: "#2E7D6B"), from: 12.0, to: 13.0).frame(width: width / 2 - 6).offset(x: width / 2 + 2)
                    case .cascade:
                        card("식사 · 라멘", tint: Color(hex: "#C8442E"), from: 11.5, to: 12.5).frame(width: width - 8).offset(x: 4)
                        card("관광 · 카페 거리", tint: Color(hex: "#2E7D6B"), from: 12.0, to: 13.0)
                            .frame(width: width - 36).offset(x: 32)
                            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                    case .badge:
                        card("식사 · 라멘", tint: Color(hex: "#C8442E"), from: 11.5, to: 13.0).frame(width: width - 8).offset(x: 4)
                            .overlay(alignment: .topTrailing) {
                                Text(verbatim: "+1").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule().fill(TravelInk.plan))
                                    .offset(x: -8, y: (11.5 - start) * hourHeight + 6)
                            }
                    }
                }
            }
        }
        .frame(height: hourHeight * 4)
        .padding(.vertical, 8)
        .padding(.trailing, 8)
        .background(Color.white)
    }

    private func card(_ title: String, tint: Color, from: Double, to: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.system(size: 12, weight: .semibold)).foregroundStyle(TravelInk.plan).lineLimit(1)
            Text(verbatim: clock(from) + "–" + clock(to)).font(.system(size: 10)).foregroundStyle(Color.tpSecondary)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: CGFloat(to - from) * hourHeight - 2, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.16)).background(RoundedRectangle(cornerRadius: 8).fill(Color.white)))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4) }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .offset(y: CGFloat(from - start) * hourHeight + 1)
    }

    private func clock(_ hour: Double) -> String {
        String(format: "%d:%02d", Int(hour), Int((hour - floor(hour)) * 60))
    }
}

// MARK: 3. 기차·버스 찾기

private struct MockRideSearch: View {
    enum Style { case tabs, separate, mixed }
    let style: Style

    private struct Row { let symbol: String; let service: String; let times: String; let fare: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch style {
            case .tabs:
                header("이동편 찾기")
                segments(["항공", "기차", "버스"], selected: 1)
                route("서울", "부산")
                rows([
                    Row(symbol: "train.side.front.car", service: "KTX 101", times: "08:00 → 10:39 · 2시간 39분", fare: "₩59,800"),
                ])
            case .separate:
                header("기차 찾기")
                Text(verbatim: "「+」 메뉴: 일정 · 항공편 찾기 · 기차 찾기 · 버스 찾기")
                    .font(.system(size: 11)).foregroundStyle(Color.tpSecondary)
                route("서울", "부산")
                rows([
                    Row(symbol: "train.side.front.car", service: "KTX 101", times: "08:00 → 10:39 · 2시간 39분", fare: "₩59,800"),
                ])
            case .mixed:
                header("서울 → 부산 가는 법")
                route("서울", "부산")
                rows([
                    Row(symbol: "airplane", service: "KE 1101", times: "07:30 → 08:35 · 1시간 5분", fare: "₩78,000"),
                    Row(symbol: "train.side.front.car", service: "KTX 101", times: "08:00 → 10:39 · 2시간 39분", fare: "₩59,800"),
                    Row(symbol: "bus.fill", service: "고속 우등", times: "08:10 → 12:20 · 4시간 10분", fare: "₩38,500"),
                ])
            }
        }
        .padding(12)
        .background(Color(.systemGroupedBackground))
    }

    private func header(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity)
    }

    private func segments(_ names: [String], selected: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                Text(verbatim: name).font(.system(size: 12, weight: index == selected ? .semibold : .regular))
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(index == selected ? Color.white : .clear))
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(.tertiarySystemFill)))
    }

    private func route(_ from: String, _ to: String) -> some View {
        HStack {
            place(from, "출발")
            Image(systemName: "arrow.left.arrow.right").foregroundStyle(TravelInk.plan)
            place(to, "도착")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
    }

    private func place(_ name: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: name).font(.system(size: 17, weight: .bold))
            Text(verbatim: caption + " · 11월 21일").font(.system(size: 10)).foregroundStyle(Color.tpSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 10) {
                    Image(systemName: row.symbol).foregroundStyle(TravelInk.plan).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: row.service).font(.system(size: 13, weight: .semibold))
                        Text(verbatim: row.times).font(.system(size: 11)).foregroundStyle(Color.tpSecondary)
                    }
                    Spacer()
                    Text(verbatim: row.fare).font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                if index < rows.count - 1 { Divider().padding(.leading, 42) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
    }
}

// MARK: 4. 여권 잉크 지도 색

private struct MockInkMap: View {
    enum Palette { case navy, seal, sumi }
    let palette: Palette

    private var colors: (land: Color, sea: Color, border: Color, ink: Color) {
        switch palette {
        case .navy: (TravelInk.land, TravelInk.sea, TravelInk.border, TravelInk.plan)
        case .seal: (Color(hex: "#F3EBDD"), Color(hex: "#E6DCCB"), Color(hex: "#D2B8A4"), Color(hex: "#B23A2E"))
        case .sumi: (Color(hex: "#EFEBE3"), Color(hex: "#DADFE0"), Color(hex: "#B9B5AC"), Color(hex: "#2B2B2B"))
        }
    }

    var body: some View {
        let c = colors
        GeometryReader { proxy in
            ZStack {
                MockMapGround(land: c.land, sea: c.sea, border: c.border, route: c.ink)
                ForEach(mockStops, id: \.number) { stop in
                    stamp(stop, ink: c.ink, paper: c.land)
                        .position(x: stop.at.x * proxy.size.width, y: stop.at.y * proxy.size.height)
                }
                Text(verbatim: "FUKUOKA · 2026.11.21")
                    .font(.system(size: 11, weight: .bold, design: .serif)).foregroundStyle(c.ink.opacity(0.8))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(c.ink.opacity(0.7), lineWidth: 1.5))
                    .rotationEffect(.degrees(-6))
                    .position(x: proxy.size.width * 0.24, y: proxy.size.height * 0.2)
            }
        }
        .frame(height: 170)
    }

    private func stamp(_ stop: MockStop, ink: Color, paper: Color) -> some View {
        ZStack {
            Circle().fill(paper)
            Circle().stroke(ink, lineWidth: 2.5)
            Circle().inset(by: 4).stroke(ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            Image(systemName: stop.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
        }
        .frame(width: 34, height: 34)
    }
}
#endif
