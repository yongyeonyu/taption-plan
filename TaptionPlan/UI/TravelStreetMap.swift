@preconcurrency import MapLibre
import SwiftUI

/// 여행 화면의 오픈맵(TVS1112A01): 여행에 들어가면 경계 그림 대신 길·건물이 있는 지도가 뜬다.
/// 핀·계획 길(점선)·고양이를 그 위에 올리고, 계획표가 가리지 않는 자리에 핀이 다 들어오게 맞춘다.
struct TravelStreetMap: UIViewRepresentable {
    struct Pin: Equatable {
        var longitude: Double
        var latitude: Double
        var label: String
        /// 그 핀의 일정과 이름. 이름이 있으면 핀 아래에 적는다.
        var id = ""
        var title = ""
        /// 코스 모양일 때: 종류 아이콘(SF Symbol 이름), 일정 색, 지금 일정인지(TVV1113A01 C5).
        var symbol = ""
        var colorHex: String?
        var isCurrent = false
        /// 코스 핀 안에 넣을 사진(없으면 종류 아이콘).
        var image: UIImage?
    }

    struct Actor: Equatable {
        var longitude: Double
        var latitude: Double
        var facesEast: Bool
    }

    var pins: [Pin]
    /// 계획 길(경도, 위도). 비면 핀을 차례로 곧게 잇는다.
    var route: [SIMD2<Double>]
    var actor: Actor?
    var actorImage: UIImage?
    /// 핀이 없을 때 볼 곳.
    var fallback: SIMD2<Double>?
    /// 지도에서 가리지 않는 자리의 여백(머리말·계획표).
    var insets: UIEdgeInsets
    /// 이 값이 바뀌면 다시 맞춘다(여행·날·계획표 올림·화면 크기).
    var fitKey: String
    /// 핀을 누르면 그 일정 번호를 알린다.
    var onSelect: (String) -> Void = { _ in }
    /// 코스 모양: 큰 동그라미(종류 아이콘) + 번호 배지 + 이름표, 길은 실선.
    var isCourse = false

    /// 코스 핀의 크기와 이름표 폭(시험에서 본다).
    static let coursePinSide: CGFloat = 40
    static func courseLabelWidth(_ text: String, font: UIFont = .systemFont(ofSize: 11, weight: .medium)) -> CGFloat {
        min(120, ceil((text as NSString).size(withAttributes: [.font: font]).width) + 12)
    }
    /// 빈 지도를 길게 누르면 그 자리(경도, 위도)를 알린다(Trip 원본: 그 자리에 일정 만들기).
    var onLongPress: (SIMD2<Double>) -> Void = { _ in }
    /// 공유 여행의 동행 위치·모이는 곳(LOC1116S01). 그림은 `TravelCompanionLayer`가 맡는다.
    var companions: [TravelCompanionMark] = []
    /// 오프라인에서 지도 타일/스타일 로드가 실패하면 알려 경계 그림으로 넘어가게 한다(TVS1112A01).
    var onLoadFailureChanged: (Bool) -> Void = { _ in }

    /// 인터넷이 없고 캐시된 벡터 메타데이터도 없거나 지도 로드가 실패했으면 경계 그림으로 내려간다(TVS1112A01).
    static func shouldUseBoundaryFallback(isOnline: Bool, hasCachedTileJSON: @autoclosure () -> Bool, didFailLoadingMap: Bool) -> Bool {
        guard !isOnline else { return false }
        return didFailLoadingMap || !hasCachedTileJSON()
    }

    /// 핀들을 품는 상자. 한 점이면 둘레를 조금 넓힌다. 핀이 없으면 nil.
    static func bounds(_ pins: [Pin]) -> (west: Double, south: Double, east: Double, north: Double)? {
        guard let range = TravelMapViewport.longitudeRange(pins.map(\.longitude)) else { return nil }
        let limit = TravelMapViewport.maximumLatitude
        let latitudes = pins.map { min(limit, max(-limit, $0.latitude)) }
        guard let south = latitudes.min(), let north = latitudes.max() else { return nil }
        let pad = max(0.004, max(range.east - range.west, north - south) * 0.08)
        return (range.west - pad, max(-limit, south - pad), range.east + pad, min(limit, north + pad))
    }

    static func routeParts(_ points: [SIMD2<Double>]) -> [[SIMD2<Double>]] {
        guard let first = points.first else { return [] }
        var result: [[SIMD2<Double>]] = []
        var part = [first]
        for (a, b) in zip(points, points.dropFirst()) {
            if abs(b.x - a.x) > 180 {
                let edge = a.x > 0 ? 180.0 : -180.0
                let dx = b.x - a.x + 2 * edge
                let y = dx == 0 ? a.y : a.y + (b.y - a.y) * ((edge - a.x) / dx)
                if a.x != edge { part.append(SIMD2(edge, y)) }
                if part.count > 1 { result.append(part) }
                part = [SIMD2(-edge, y)]
            }
            if part.last != b { part.append(b) }
        }
        if part.count > 1 { result.append(part) }
        return result
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MLNMapView {
        // 여권 잉크에 가장 가까운 밝은 지도(백자)를 쓴다. 여행 전용 색은 다음 단계.
        let mapView = MLNMapView(frame: .zero, styleJSON: MapHomeVectorStyle.porcelain.json)
        mapView.delegate = context.coordinator
        mapView.allowsRotating = false
        mapView.allowsTilting = false
        mapView.showsCompassView = false
        mapView.showsLogoView = false
        // 지도 출처 (i) 버튼은 숨기지 않는다(출처 표기 의무). 계획표에 가리지 않게 오른쪽 위에 둔다.
        mapView.showsAttributionButton = true
        mapView.attributionButtonPosition = .topRight
        mapView.attributionButtonMargins = CGPoint(x: 10, y: 150)
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.longPressed(_:)))
        press.minimumPressDuration = 0.55
        mapView.addGestureRecognizer(press)
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        context.coordinator.update(mapView, with: self)
    }

    final class NumberPin: MLNPointAnnotation {
        var label = ""
        var itemID = ""
        var name = ""
        var symbol = ""
        var colorHex: String?
        var isCurrent = false
        var isCourse = false
        var image: UIImage?
    }

    final class ActorPin: MLNPointAnnotation {}

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MLNMapViewDelegate {
        private var shown: [Pin] = []
        private var shownCourse = false
        /// 길 선의 점선 무늬. 실선은 틈이 0인 무늬로 둔다(무늬를 비우면 선이 그려지지 않았다).
        private static let dashed: [Double] = [2, 1.6]
        private static let solid: [Double] = [200, 0.01]
        private var routeLayer: MLNLineStyleLayer?
        private var pinAnnotations: [NumberPin] = []
        private var actorAnnotation: ActorPin?
        private let companionLayer = TravelCompanionLayer()
        private var actorView: UIImageView?
        private var shownRoute: [SIMD2<Double>] = []
        private var fitted = ""
        private var pending: TravelStreetMap?
        private var routeSource: MLNShapeSource?
        private var isReady = false
        /// 지금 맞추려고 기다리는 값(같은 것을 여러 번 걸지 않는다).
        private var asking = ""

        func update(_ mapView: MLNMapView, with map: TravelStreetMap) {
            pending = map
            if shown != map.pins || shownCourse != map.isCourse {
                shown = map.pins
                shownCourse = map.isCourse
                // 코스에서는 실선, 계획표에서는 점선.
                routeLayer?.lineDashPattern = NSExpression(forConstantValue: map.isCourse ? Self.solid : Self.dashed)
                mapView.removeAnnotations(pinAnnotations)
                pinAnnotations = map.pins.map { pin in
                    let annotation = NumberPin()
                    annotation.coordinate = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                    annotation.label = pin.label
                    annotation.itemID = pin.id
                    annotation.name = pin.title
                    annotation.symbol = pin.symbol
                    annotation.colorHex = pin.colorHex
                    annotation.isCurrent = pin.isCurrent
                    annotation.isCourse = map.isCourse
                    annotation.image = pin.image
                    return annotation
                }
                mapView.addAnnotations(pinAnnotations)
            }
            if let style = mapView.style { installRoute(style) }
            drawRoute(map)
            moveActor(mapView, map)
            companionLayer.sync(mapView, marks: map.companions)
            // 지도가 준비되고 크기가 잡힌 뒤에만 맞춘다(그 전에 걸면 세계 지도로 남는다).
            if fitted != map.fitKey, asking != map.fitKey {
                asking = map.fitKey
                fitWhenLaidOut(mapView, animated: isReady)
            }
        }

        private func line(_ map: TravelStreetMap) -> [SIMD2<Double>] {
            map.route.count > 1 ? map.route : map.pins.map { SIMD2($0.longitude, $0.latitude) }
        }

        /// 계획 길: 남색 점선. 스타일이 아직 안 왔으면 온 뒤에 그린다.
        private func drawRoute(_ map: TravelStreetMap) {
            let points = line(map)
            guard let routeSource, shownRoute != points else { return }
            shownRoute = points
            let features = TravelStreetMap.routeParts(points).map { part in
                var coordinates = part.map { CLLocationCoordinate2D(latitude: $0.y, longitude: $0.x) }
                return MLNPolylineFeature(coordinates: &coordinates, count: UInt(coordinates.count))
            }
            routeSource.shape = features.isEmpty ? nil : MLNShapeCollectionFeature(shapes: features)
        }

        private func moveActor(_ mapView: MLNMapView, _ map: TravelStreetMap) {
            guard let actor = map.actor, map.actorImage != nil else {
                if let actorAnnotation { mapView.removeAnnotation(actorAnnotation) }
                actorAnnotation = nil
                return
            }
            let coordinate = CLLocationCoordinate2D(latitude: actor.latitude, longitude: actor.longitude)
            if let actorAnnotation {
                actorAnnotation.coordinate = coordinate
            } else {
                let annotation = ActorPin()
                annotation.coordinate = coordinate
                actorAnnotation = annotation
                mapView.addAnnotation(annotation)
            }
            if let view = actorView, view.image !== map.actorImage { view.image = map.actorImage }
            actorView?.transform = actor.facesEast ? .identity : CGAffineTransform(scaleX: -1, y: 1)
        }

        /// 화면 크기가 잡혀 여백이 들어갈 때까지 잠깐씩 기다렸다가 맞춘다(크기 0에서 걸면 무시된다).
        func mapViewDidFinishLoadingMap(_ mapView: MLNMapView) {
            isReady = true
            pending?.onLoadFailureChanged(false)
            if let pending, fitted != pending.fitKey { fitWhenLaidOut(mapView, animated: false) }
        }

        func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: any Error) {
            if !OfflineVectorNetworkStatus.shared.current.isOnline {
                pending?.onLoadFailureChanged(true)
            }
        }

        private func fitWhenLaidOut(_ mapView: MLNMapView, animated: Bool, tries: Int = 20) {
            guard let map = pending else { return }
            let size = mapView.bounds.size
            if size.width > map.insets.left + map.insets.right + 40, size.height > map.insets.top + map.insets.bottom + 40 {
                fitted = map.fitKey
                fit(mapView, map, animated: animated)
            } else if tries > 0 {
                Task { @MainActor [weak self, weak mapView] in
                    try? await Task.sleep(for: .milliseconds(150))
                    guard let self, let mapView else { return }
                    self.fitWhenLaidOut(mapView, animated: animated, tries: tries - 1)
                }
            }
        }

        private func fit(_ mapView: MLNMapView, _ map: TravelStreetMap, animated: Bool) {
            if let box = TravelStreetMap.bounds(map.pins) {
                let bounds = MLNCoordinateBounds(
                    sw: CLLocationCoordinate2D(latitude: box.south, longitude: box.west),
                    ne: CLLocationCoordinate2D(latitude: box.north, longitude: box.east)
                )
                mapView.setVisibleCoordinateBounds(bounds, edgePadding: map.insets, animated: animated, completionHandler: nil)
            } else if let spot = map.fallback {
                mapView.setCenter(CLLocationCoordinate2D(latitude: spot.y, longitude: spot.x), zoomLevel: 9, animated: animated)
            }
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            installRoute(style)
            fitWhenLaidOut(mapView, animated: false)
        }

        /// 계획 길 층을 한 번만 얹는다. 스타일이 대리자를 붙이기 전에 다 읽혔으면 `update`에서 얹는다.
        private func installRoute(_ style: MLNStyle) {
            guard routeSource == nil, style.source(withIdentifier: "travel-plan-route") == nil else { return }
            let source = MLNShapeSource(identifier: "travel-plan-route", shape: nil, options: nil)
            style.addSource(source)
            let layer = MLNLineStyleLayer(identifier: "travel-plan-route-line", source: source)
            layer.lineColor = NSExpression(forConstantValue: UIColor(TravelInk.plan))
            layer.lineWidth = NSExpression(forConstantValue: 3)
            layer.lineDashPattern = NSExpression(forConstantValue: pending?.isCourse == true ? Self.solid : Self.dashed)
            routeLayer = layer
            layer.lineCap = NSExpression(forConstantValue: "round")
            layer.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(layer)
            routeSource = source
            shownRoute = []
            isReady = true
            if let pending { drawRoute(pending) }
        }

        @objc func longPressed(_ press: UILongPressGestureRecognizer) {
            guard press.state == .began, let mapView = press.view as? MLNMapView else { return }
            let spot = mapView.convert(press.location(in: mapView), toCoordinateFrom: mapView)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            pending?.onLongPress(SIMD2(spot.longitude, spot.latitude))
        }

        func mapView(_ mapView: MLNMapView, didSelect annotation: MLNAnnotation) {
            mapView.deselectAnnotation(annotation, animated: false)
            if let pin = annotation as? NumberPin, !pin.itemID.isEmpty { pending?.onSelect(pin.itemID) }
        }

        /// 코스 핀: 일정 색 동그라미에 종류 아이콘, 아래에 번호 배지, 오른쪽에 흰 이름표. 지금 일정은 테두리가 굵다.
        private func courseView(_ pin: NumberPin) -> MLNAnnotationView {
            let side = TravelStreetMap.coursePinSide
            let ink = UIColor(pin.colorHex.map { Color(hex: $0) } ?? TravelInk.plan)
            let view = MLNAnnotationView(annotation: pin, reuseIdentifier: nil)
            view.frame = CGRect(x: 0, y: 0, width: side, height: side)
            view.backgroundColor = UIColor(TravelInk.land)
            view.layer.cornerRadius = side / 2
            view.layer.borderWidth = pin.isCurrent ? 4 : 2.5
            view.layer.borderColor = ink.cgColor
            view.layer.zPosition = pin.isCurrent ? 5 : 1
            if let photo = pin.image {
                let picture = UIImageView(image: photo)
                picture.contentMode = .scaleAspectFill
                picture.frame = view.bounds.insetBy(dx: 2.5, dy: 2.5)
                picture.layer.cornerRadius = picture.frame.width / 2
                picture.layer.masksToBounds = true
                view.addSubview(picture)
            } else {
                let icon = UIImageView(image: UIImage(systemName: pin.symbol.isEmpty ? "mappin" : pin.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)))
                icon.tintColor = ink
                icon.contentMode = .center
                icon.frame = CGRect(x: 0, y: -4, width: side, height: side)
                view.addSubview(icon)
            }
            // 배지는 동그라미 아래쪽 안에 걸친다(밖으로 많이 나가면 글자가 잘렸다).
            let badge = UILabel(frame: CGRect(x: side / 2 - 9, y: side - 16, width: 18, height: 18))
            badge.text = pin.label
            badge.textAlignment = .center
            badge.font = .systemFont(ofSize: 10, weight: .medium)
            badge.textColor = UIColor(TravelInk.land)
            badge.backgroundColor = ink
            badge.layer.cornerRadius = 9
            badge.layer.masksToBounds = true
            view.addSubview(badge)
            if !pin.name.isEmpty {
                let name = UILabel()
                name.text = pin.name
                name.font = .systemFont(ofSize: 11, weight: .medium)
                name.textColor = UIColor(TravelInk.plan)
                name.backgroundColor = UIColor.white.withAlphaComponent(0.92)
                name.textAlignment = .center
                name.layer.cornerRadius = 8
                name.layer.masksToBounds = true
                name.frame = CGRect(x: side + 4, y: side / 2 - 11, width: TravelStreetMap.courseLabelWidth(pin.name), height: 22)
                view.addSubview(name)
            }
            view.accessibilityLabel = pin.name.isEmpty ? pin.label : pin.label + " " + pin.name
            return view
        }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            if let companion = companionLayer.view(for: annotation) { return companion }
            if annotation is ActorPin {
                let view = MLNAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.frame = CGRect(x: 0, y: 0, width: 52, height: 52)
                // 발이 그 자리에 오게 위로 올린다.
                view.centerOffset = CGVector(dx: 0, dy: -22)
                let image = UIImageView(image: pending?.actorImage)
                image.frame = view.bounds
                image.contentMode = .scaleAspectFit
                view.addSubview(image)
                view.layer.zPosition = 10
                actorView = image
                if pending?.actor?.facesEast == false { image.transform = CGAffineTransform(scaleX: -1, y: 1) }
                return view
            }
            guard let pin = annotation as? NumberPin else { return nil }
            if pin.isCourse { return courseView(pin) }
            let view = MLNAnnotationView(annotation: annotation, reuseIdentifier: nil)
            view.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
            view.backgroundColor = UIColor(Color(hex: TravelInk.stampHex(for: pin.itemID.isEmpty ? pin.label : pin.itemID)))
            view.layer.cornerRadius = 11
            view.layer.borderWidth = 1.5
            view.layer.borderColor = UIColor(TravelInk.land).cgColor
            let label = UILabel(frame: view.bounds)
            label.text = pin.label
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.textColor = UIColor(TravelInk.land)
            view.addSubview(label)
            if !pin.name.isEmpty {
                // 핀 아래에 일정 이름(흰 판 위 남색 글자).
                let name = UILabel()
                name.text = pin.name
                name.font = .systemFont(ofSize: 10, weight: .medium)
                name.textColor = UIColor(TravelInk.plan)
                name.backgroundColor = UIColor.white.withAlphaComponent(0.85)
                name.textAlignment = .center
                name.layer.cornerRadius = 4
                name.layer.masksToBounds = true
                let width = min(96, name.intrinsicContentSize.width + 8)
                name.frame = CGRect(x: 11 - width / 2, y: 24, width: width, height: 15)
                view.addSubview(name)
            }
            view.accessibilityLabel = pin.name.isEmpty ? pin.label : pin.label + " " + pin.name
            return view
        }
    }
}

extension TravelModeView {
    /// 넓은 화면(패드, 펼친 듀오)이나 가로 모드: 계획표를 아래 전체가 아니라 오른쪽 판으로 둔다.
    static func isWide(_ size: CGSize) -> Bool { size.width >= 700 || size.width > size.height }

    /// 계획표 높이: 세로 폰은 화면의 절반, 넓은 화면·가로는 머리말과 아래 줄을 뺀 나머지(화면의 70%까지).
    static func planTableHeight(_ size: CGSize) -> CGFloat {
        isWide(size) ? max(120, min(size.height - 280, size.height * 0.7)) : size.height * 0.5
    }

    static func dayKey(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return TravelTripDay.string(year: parts.year ?? 0, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// 일상에서 넘어올 때 바로 열 여행: 일상에서 보던 날을 품은 여행 → 지금 여행 중인 것 → 마지막으로 열어 둔 것. 없으면 지구본.
    static func entryToOpen(_ entries: [TravelTripDirectory.Entry], selectedDay: String, lastTripID: String) -> TravelTripDirectory.Entry? {
        entries.first { $0.trip.startDay <= selectedDay && selectedDay <= $0.trip.endDay }
            ?? entries.first { $0.state == .active }
            ?? entries.first { !lastTripID.isEmpty && $0.id == lastTripID }
    }

    /// 계획표가 올라왔을 때 지도에 남는 자리. 세로 폰은 머리말 아래~시트 위, 넓은 화면은 판 왼쪽.
    static func mapArea(_ size: CGSize, isPlanUp: Bool, tableHeight: CGFloat? = nil) -> CGRect {
        guard isPlanUp else { return CGRect(origin: .zero, size: size) }
        if isWide(size) {
            let panel = min(460, size.width * 0.5) + 20
            return CGRect(x: 0, y: 120, width: size.width - panel, height: max(80, size.height - 120))
        }
        let sheet = (tableHeight ?? planTableHeight(size)) + 150
        return CGRect(x: 0, y: 130, width: size.width, height: max(80, size.height - sheet - 130))
    }
}

struct TravelLedgerTarget: Identifiable {
    let id: String
}

/// 여행 화면 고양이 그림. 열 때마다 새로 그려 여는 순간을 붙잡던 것을, 같은 고양이·같은 날이면 한 번만 그린다(PRF1202A01).
@MainActor
enum TravelModeActorCache {
    private static var cached: (key: String, image: UIImage)?

    static func image(catStyle: String) -> UIImage {
        let key = "\(catStyle)|\(Calendar.autoupdatingCurrent.startOfDay(for: .now).timeIntervalSince1970)"
        if let cached, cached.key == key { return cached.image }
        let image = HwarangDiagnostics.frame(scene: .walkLoop, sec: 0.7, side: 96, small: true, coat: .named(catStyle))
        cached = (key, image)
        return image
    }
}


/// 연결이 복구되면 다음 오프라인 진입 때 저장된 지도를 다시 시도한다.
struct TravelMapConnectivity: Equatable {
    private(set) var online: Bool
    private(set) var loadFailed = false

    init(online: Bool) { self.online = online }

    mutating func update(online: Bool, failure: Bool? = nil) {
        if self.online != online { self.online = online }
        let next = online ? false : failure ?? loadFailed
        if loadFailed != next { loadFailed = next }
    }
}
