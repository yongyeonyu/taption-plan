import CoreLocation
import Foundation
import SwiftUI
import TaptionPlanStore

/// 여행 날 재생(TRP1110A01, 대표 결정 2026-11-11). 기록이 없는 날(앞으로 갈 여행)에 재생하면 화랑이가
/// 여행 일정 핀을 시간 순서대로 따라간다. 일정 동안은 그 핀에 머물고, 일정 사이는 받아 둔 길을 따라 옮긴다
/// (길이 없으면 곧은 선, TRP1125A01). 기록이 하나라도 있는 날은 기록을 따르므로 쓰지 않는다.
struct MapHomeTripPlaybackPath: Equatable {
    struct Stop: Equatable {
        var coordinate: CLLocationCoordinate2D
        var start: Date
        var end: Date

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.coordinate.latitude == rhs.coordinate.latitude && lhs.coordinate.longitude == rhs.coordinate.longitude
                && lhs.start == rhs.start && lhs.end == rhs.end
        }
    }

    /// `stops[i]`에서 `stops[i + 1]`로 가는 구간.
    struct Move: Equatable {
        var departure: Date
        var arrival: Date
        var mode: TripLegMode?
        var coordinates: [CLLocationCoordinate2D]

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.departure == rhs.departure && lhs.arrival == rhs.arrival && lhs.mode == rhs.mode
                && lhs.coordinates.count == rhs.coordinates.count
                && zip(lhs.coordinates, rhs.coordinates).allSatisfy { $0.latitude == $1.latitude && $0.longitude == $1.longitude }
        }
    }

    let stops: [Stop]
    let legs: [Move]

    /// 핀과 여행 일정(같은 여행 번호·항목 번호)을 이어 시각을 붙인다. 시각을 모르는 핀은 뺀다.
    init?(stops: [TravelPlanStop], items: [TravelTripItem], routes: [String: [SIMD2<Double>]] = [:]) {
        let byID = MapHomeTripLegs.index(items)
        let timed = stops.filter {
            byID[MapHomeTripLegs.id($0)] != nil && CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
        }
        let legs = MapHomeTripLegs.legs(timed, items: items)
        let waypoints = MapHomeTripLegs.waypoints(MapHomeTripLegs.inTimeOrder(timed, items: items), items: items)
        guard !waypoints.isEmpty else { return nil }
        var built = waypoints.compactMap { stop in
            byID[MapHomeTripLegs.id(stop)].map {
                Stop(coordinate: CLLocationCoordinate2D(latitude: stop.latitude, longitude: stop.longitude), start: $0.start, end: max($0.start, $0.end))
            }
        }
        var moves: [Move] = []
        for (index, leg) in legs.enumerated() where index + 1 < built.count {
            var departure = built[index].end
            // 항공편은 비행 시간 동안 옮겨 가 도착 시각에 그 핀에 닿는다.
            if byID[MapHomeTripLegs.id(leg.to)]?.kind == "flight" {
                departure = max(departure, built[index + 1].start)
                built[index + 1].start = built[index + 1].end
            }
            let road = (routes[leg.routeKey] ?? []).map { CLLocationCoordinate2D(latitude: $0.y, longitude: $0.x) }
            moves.append(Move(
                departure: departure, arrival: built[index + 1].start, mode: leg.mode,
                coordinates: [built[index].coordinate] + road + [built[index + 1].coordinate]
            ))
        }
        self.stops = built
        self.legs = moves
    }

    /// 첫 일정 전에는 첫 핀, 마지막 일정 뒤에는 마지막 핀.
    func coordinate(at date: Date) -> CLLocationCoordinate2D {
        guard let first = stops.first, let last = stops.last else { return CLLocationCoordinate2D() }
        if date <= first.start { return first.coordinate }
        for (index, leg) in legs.enumerated() {
            if date <= leg.departure { return stops[index].coordinate }
            if date < leg.arrival {
                return MapHomeExpectedRoutePlaybackMath.coordinate(
                    at: date, departureDate: leg.departure, arrivalDate: leg.arrival, coordinates: leg.coordinates
                ) ?? stops[index].coordinate
            }
        }
        return last.coordinate
    }

    /// 그 시각에 옮겨 가는 중이면 그 이동 수단.
    func mode(at date: Date) -> TripLegMode? {
        legs.first { $0.departure < date && date < $0.arrival }?.mode
    }

    /// 일정 사이 옮겨 가는 구간. 재생이 이 동안 느려져 이동이 보인다.
    var moves: [(start: Date, end: Date)] {
        legs.filter { $0.arrival > $0.departure }.map { ($0.departure, $0.arrival) }
    }
}

/// 지도에 그리는 일정 사이 선 하나.
struct MapHomeTripRouteLine {
    let mode: TripLegMode?
    let coordinates: [CLLocationCoordinate2D]
    let geometrySignature: Int
}

extension MapHomeView {
    /// 기록이 없는 날의 여행 재생 길. 재생 중 매 장면에서 읽으므로 날짜·핀·길이 같으면 다시 만들지 않는다.
    var tripPlaybackPath: MapHomeTripPlaybackPath? {
        guard historicalPlaybackReadings.isEmpty, (currentDayDataSnapshot?.actuals ?? []).isEmpty else { return nil }
        return tripRoute.path
    }

    /// 그날 일정 사이의 구간(지도 선·길 받기에 쓴다).
    var tripLegsOnSelectedDay: [MapHomeTripLeg] { tripRoute.legs }

    var tripRouteLines: [MapHomeTripRouteLine] { tripRoute.lines }

    private var tripRoute: MapHomeTripPlaybackCache.Value {
        let stops = travelStopsOnSelectedDay
        guard !stops.isEmpty else { return .init() }
        let items = model.settings.travelTripItems ?? []
        let routes = TravelRouteStore.home.legPaths
        var hasher = Hasher()
        stops.forEach { hasher.combine($0.id); hasher.combine($0.latitude); hasher.combine($0.longitude) }
        items.forEach { hasher.combine($0.itemID); hasher.combine($0.start); hasher.combine($0.end); hasher.combine($0.kind); hasher.combine($0.title); hasher.combine($0.travelMode); hasher.combine($0.destinationCode); hasher.combine($0.parentItemID); hasher.combine($0.startOffsetSeconds); hasher.combine($0.endOffsetSeconds) }
        hasher.combine(routes.count)
        let key = hasher.finalize()
        if MapHomeTripPlaybackCache.key == key { return MapHomeTripPlaybackCache.value }
        let legs = MapHomeTripLegs.legs(stops, items: items)
        let lines = legs.map { leg in
            let coordinates = [leg.from.coordinate]
                + (routes[leg.routeKey] ?? []).map { CLLocationCoordinate2D(latitude: $0.y, longitude: $0.x) }
                + [leg.to.coordinate]
            return MapHomeTripRouteLine(mode: leg.mode, coordinates: coordinates, geometrySignature: MapHomeRouteGeometrySignature.value(for: coordinates))
        }
        // 도착 도장은 그날 핀이 있는 일정만 본다(TPS1204A01).
        let byID = MapHomeTripLegs.index(items)
        var stopItems: [TravelTripItem] = []
        for stop in stops {
            if let item = byID[MapHomeTripLegs.id(stop)] { stopItems.append(item) }
        }
        let value = MapHomeTripPlaybackCache.Value(
            path: MapHomeTripPlaybackPath(stops: stops, items: items, routes: routes), legs: legs, lines: lines,
            arrivals: TravelArrivalStamps.arrivals(items: stopItems)
        )
        MapHomeTripPlaybackCache.key = key
        MapHomeTripPlaybackCache.value = value
        return value
    }

    /// 재생·시각 훑기 중 일정 사이를 지나는 동안 이동 수단을 알린다.
    @ViewBuilder
    var tripLegBadge: some View {
        if selectedTimelineMinute != nil, let mode = tripPlaybackPath?.mode(at: displayedLocationDate) {
            Label(mode.label(language), systemImage: mode.symbol)
                .font(.taptionFixed(size: TaptionType.scaled(TaptionType.label), weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(hex: mode.colorHex), in: Capsule())
                .allowsHitTesting(false)
                .accessibilityIdentifier("tripLegBadge")
        }
    }

    /// 여행 날을 재생·훑는 동안 일정에 닿으면 여권 도장을 찍는다(TPS1204A01). 기록이 있는 날에도 계획한 시각을 따른다.
    @ViewBuilder
    var tripArrivalStampOverlay: some View {
        if selectedTimelineMinute != nil, isTravelDaySelected,
           let stamp = TravelArrivalStamps.stamp(at: displayedLocationDate, arrivals: tripRoute.arrivals) {
            MapHomeArrivalStampView(stamp: stamp)
        }
    }
}

/// 여권 도장 한 개. 찍히는 순간 크게 내려앉고, 끝날 무렵 옅어진다. 진행은 재생 시각에서 오므로 되감으면 같이 되돌아간다.
struct MapHomeArrivalStampView: View {
    let stamp: TravelArrivalStamp

    var body: some View {
        let ink = Color(red: 0.78, green: 0.16, blue: 0.22)
        let slam = min(1, stamp.progress / 0.06)
        let fade = stamp.progress > 0.8 ? max(0, (1 - stamp.progress) / 0.2) : 1
        VStack(spacing: 3) {
            Text(verbatim: "ARRIVED")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .kerning(3)
            Text(verbatim: stamp.title)
                .font(.system(size: 19, weight: .black, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .multilineTextAlignment(.center)
            Text(verbatim: TravelArrivalStamps.dateText(stamp))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(ink)
        .padding(20)
        .frame(width: 150, height: 150)
        .background(Circle().fill(Color.white.opacity(0.84)))
        .overlay(Circle().strokeBorder(ink, lineWidth: 3))
        .overlay(Circle().strokeBorder(ink, style: StrokeStyle(lineWidth: 1, dash: [2, 3])).padding(7))
        .rotationEffect(.degrees(-12))
        .scaleEffect(1.7 - 0.7 * slam)
        .opacity(slam * fade * 0.94)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: stamp.title))
        .accessibilityIdentifier("tripArrivalStamp")
    }
}

/// 내보내는 세로 영상·사진 쇼츠 프레임 위에 도착 도장(TPS1204A01·TSV1204A01)을 CoreGraphics로 직접 그린다.
enum TravelArrivalStampDrawing {
    static func draw(_ stamp: TravelArrivalStamp, in bounds: CGRect) {
        draw(
            title: stamp.title,
            dateText: TravelArrivalStamps.dateText(stamp),
            progress: stamp.progress,
            center: CGPoint(x: bounds.width - 78, y: 92),
            side: 116
        )
    }

    static func draw(
        title: String,
        dateText: String,
        progress: Double,
        center: CGPoint,
        side: CGFloat = 116
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        let clamped = min(max(progress, 0), 1)
        let slam = min(1, clamped / 0.08)
        let fade = clamped > 0.8 ? max(0, (1 - clamped) / 0.2) : 1
        let alpha = CGFloat(slam * fade * 0.94)
        guard alpha > 0.01 else { return }

        let scale = CGFloat(1.45 - 0.45 * slam)
        let ink = UIColor(red: 0.78, green: 0.16, blue: 0.22, alpha: alpha)
        let fill = UIColor(white: 1.0, alpha: 0.86 * alpha)
        let rect = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)

        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: -12 * .pi / 180)
        context.scaleBy(x: scale, y: scale)

        fill.setFill()
        UIBezierPath(ovalIn: rect).fill()

        ink.setStroke()
        let outer = UIBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
        outer.lineWidth = 2.6
        outer.stroke()

        let inner = UIBezierPath(ovalIn: rect.insetBy(dx: 7, dy: 7))
        inner.lineWidth = 1
        let dash: [CGFloat] = [2, 3]
        inner.setLineDash(dash, count: dash.count, phase: 0)
        inner.stroke()

        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.lineBreakMode = .byTruncatingTail

        let arrivedAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 9, weight: .heavy),
            .foregroundColor: ink,
            .kern: 2.2,
            .paragraphStyle: centered,
        ]
        ("ARRIVED" as NSString).draw(
            in: CGRect(x: -side * 0.38, y: -side * 0.30, width: side * 0.76, height: 13),
            withAttributes: arrivedAttrs
        )

        let fontSize: CGFloat = trimmed.count > 8 ? 12 : (trimmed.count > 5 ? 14 : 16)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
            .foregroundColor: ink,
            .paragraphStyle: centered,
        ]
        let titleHeight = min(38, ceil((trimmed as NSString).boundingRect(
            with: CGSize(width: side * 0.76, height: 40),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: titleAttrs,
            context: nil
        ).height))
        (trimmed as NSString).draw(
            in: CGRect(x: -side * 0.38, y: -titleHeight / 2, width: side * 0.76, height: titleHeight),
            withAttributes: titleAttrs
        )

        if !dateText.isEmpty {
            let dateAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 9.5, weight: .bold),
                .foregroundColor: ink,
                .paragraphStyle: centered,
            ]
            (dateText as NSString).draw(
                in: CGRect(x: -side * 0.38, y: side * 0.19, width: side * 0.76, height: 13),
                withAttributes: dateAttrs
            )
        }
    }
}

@MainActor
private enum MapHomeTripPlaybackCache {
    struct Value {
        var path: MapHomeTripPlaybackPath?
        var legs: [MapHomeTripLeg] = []
        var lines: [MapHomeTripRouteLine] = []
        var arrivals: [TravelArrivalStamps.Arrival] = []
    }

    static var key: Int?
    static var value = Value()
}
