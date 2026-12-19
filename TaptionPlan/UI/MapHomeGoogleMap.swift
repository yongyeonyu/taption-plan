import CoreLocation
import Foundation
import GoogleMaps
import MapKit
import SwiftUI

// GGL1123A01(브리지 20261123-1857): 구글 지도 병렬 엔진 1단계. 카카오와 같은 구조 — 엔진은 타일과 경로선만 그리고,
// 핀·사진·화랑이·말풍선은 벡터 지도와 같은 SwiftUI 층(`MapHomeVectorViewportOverlay`)이 그린다.
// 지도 ID 없음, `GMSMapView` 기본 스타일만 쓴다. 오프라인 타일 저장은 하지 않는다(구글 약관).

/// 구글 지도 키(로컬 설정 파일 → Info.plist `GOOGLE_MAPS_API_KEY`). 비어 있으면 구글 지도를 쓰지 않는다.
@MainActor
enum GoogleMapAvailability {
    static var apiKey: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_MAPS_API_KEY") as? String,
              !value.isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }

    static var isAvailable: Bool { initializeIfNeeded() }
    private static var registration = GoogleMapKeyRegistration()

    /// 키가 있을 때만 SDK에 넘긴다. 키가 없으면 어떤 네트워크 요청도 만들지 않는다.
    @discardableResult
    static func initializeIfNeeded() -> Bool {
        registration.register(key: apiKey, using: GMSServices.provideAPIKey)
    }
}

/// SDK 키 등록은 프로세스에서 한 번만 가능하다. 등록 성공은 서버 인증 성공을 뜻하지 않는다.
struct GoogleMapKeyRegistration {
    private var accepted: Bool?

    mutating func register(key: String?, using provide: (String) -> Bool) -> Bool {
        guard let key else { return false }
        if let accepted { return accepted }
        let result = provide(key)
        accepted = result
        return result
    }
}

/// 구글 지도의 줌 ↔ 카메라 거리(벡터·카카오와 같은 눈금).
enum MapHomeGoogleZoom {
    /// 구글 줌 z에서 화면 1pt가 나타내는 미터(적도 기준 ÷ 위도 보정). 타일 한 장은 256pt.
    static func metersPerPoint(zoom: Double, latitude: Double) -> Double {
        MapHomeKakaoProjection.earthCircumference * max(cos(latitude * .pi / 180), 0.01) / (256 * pow(2, zoom))
    }

    static func zoom(cameraDistance: Double, latitude: Double, height: Double) -> Double {
        let perPoint = cameraDistance / MapHomeKakaoProjection.distancePerVisibleMeter / max(height, 1)
        let zoom = log2(MapHomeKakaoProjection.earthCircumference * max(cos(latitude * .pi / 180), 0.01) / (256 * max(perPoint, 0.01)))
        return min(max(zoom.isFinite ? zoom : 15, 2), 21)
    }
}

extension MapHomeView {
    var usesKakaoEngine: Bool { model.settings.mapDisplayStyle == .kakao && KakaoMapAvailability.isAvailable }
    var usesGoogleEngine: Bool { model.settings.mapDisplayStyle == .googleStandard && GoogleMapAvailability.isAvailable }
}

struct MapHomeGoogleMap: UIViewRepresentable {
    /// 벡터 지도와 같은 입력·콜백. 스타일·언어는 쓰지 않는다.
    let inputs: MapHomeVectorMap

    func makeCoordinator() -> Coordinator { Coordinator(parent: inputs) }

    func makeUIView(context: Context) -> GMSMapView {
        GoogleMapAvailability.initializeIfNeeded()
        let options = GMSMapViewOptions()
        let start = inputs.displayedCoordinate ?? inputs.homeCoordinate ?? MapHomeStartupCameraPolicy.fallbackCenter
        options.camera = GMSCameraPosition(target: start, zoom: 15)
        let mapView = GMSMapView(options: options)
        // 구글 지도 SDK는 지도 객체를 만들 때마다 지도 로드 1회로 과금한다. 카메라 이동은 세지 않는다(API1124A01).
        DeviceUsageReport.recordGoogleMapLoad()
        mapView.delegate = context.coordinator
        // 화면 층은 기울기 없는 지도만 맞출 수 있다.
        mapView.settings.tiltGestures = false
        mapView.settings.rotateGestures = true
        mapView.settings.compassButton = false
        mapView.settings.myLocationButton = false
        mapView.isMyLocationEnabled = false
        mapView.isBuildingsEnabled = false
        mapView.isIndoorEnabled = false
        context.coordinator.mapView = mapView
        context.coordinator.attach(to: mapView)
        context.coordinator.refresh()
        return mapView
    }

    func updateUIView(_ uiView: GMSMapView, context: Context) {
        context.coordinator.parent = inputs
        context.coordinator.refresh()
        inputs.playbackDriver?.sink = context.coordinator
    }

    static func dismantleUIView(_ uiView: GMSMapView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, GMSMapViewDelegate, UIGestureRecognizerDelegate, MapHomePlaybackSink {
        var parent: MapHomeVectorMap
        weak var mapView: GMSMapView?

        private var projection: MapHomeKakaoProjection?
        private var lastCameraRevision = Int.min
        private var lastHeading: CLLocationDirection?
        private var lastHeadingCoordinate: CLLocationCoordinate2D?
        private var isApplyingCommand = false

        private var markerProjector = MapHomeMarkerProjector()
        private var lastProjectedMarkers: [MapHomeVectorMarker] = []
        private var lastViewportPublishUptime: TimeInterval = 0
        private var lastPlaybackViewportUptime: TimeInterval = 0
        private static let playbackViewportInterval: TimeInterval = 1.0 / 60.0 - 0.002

        private var motionGestures: [UIGestureRecognizer] = []
        private var longPressGesture: UILongPressGestureRecognizer?
        private var singleTapGesture: UITapGestureRecognizer?

        private var drawnRouteKeys: [String: [MapHomeVectorRouteContentKey]] = [:]
        private var polylines: [String: [GMSPolyline]] = [:]
        /// 재생 중 발자국(벡터·카카오와 같은 레이어, M1).
        private let markerLayer = MapHomeCoordinatorMarkerLayer()

        init(parent: MapHomeVectorMap) { self.parent = parent }

        private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

        private var viewSize: CGSize? {
            guard let size = mapView?.bounds.size, size.width > 0, size.height > 0 else { return nil }
            return size
        }

        // MARK: 손가락

        func attach(to mapView: GMSMapView) {
            // 구글 지도가 터치를 직접 받는다. 아래 인식기는 지켜보기만 하고 터치를 가로채지 않는다.
            let motion: [UIGestureRecognizer] = [UIPanGestureRecognizer(), UIPinchGestureRecognizer(), UIRotationGestureRecognizer()]
            for gesture in motion { gesture.addTarget(self, action: #selector(handleMotionGesture(_:))) }
            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPress.minimumPressDuration = 0.55
            longPress.allowableMovement = 12
            let doubleTap = UITapGestureRecognizer()
            doubleTap.numberOfTapsRequired = 2
            let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
            singleTap.require(toFail: longPress)
            singleTap.require(toFail: doubleTap)
            for gesture in motion + [longPress, doubleTap, singleTap] {
                gesture.cancelsTouchesInView = false
                gesture.delaysTouchesEnded = false
                gesture.delegate = self
                mapView.addGestureRecognizer(gesture)
            }
            motionGestures = motion + [doubleTap]
            longPressGesture = longPress
            singleTapGesture = singleTap
        }

        func detach() {
            for gesture in motionGestures + [longPressGesture, singleTapGesture].compactMap({ $0 }) {
                gesture.view?.removeGestureRecognizer(gesture)
            }
            motionGestures = []
            longPressGesture = nil
            singleTapGesture = nil
            for lines in polylines.values { lines.forEach { $0.map = nil } }
            polylines = [:]
            markerLayer.host.removeFromSuperlayer()
            mapView?.delegate = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === longPressGesture || gestureRecognizer === singleTapGesture,
                  let view = gestureRecognizer.view else { return true }
            return MapHomeLongPressRoutingMath.shouldPresentLocation(
                at: touch.location(in: view), excluding: parent.longPressExclusionFrame)
        }

        @objc private func handleMotionGesture(_ gesture: UIGestureRecognizer) {
            let ended = gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed
            if gesture is UIPanGestureRecognizer {
                if gesture.state == .began, gesture.numberOfTouches == 1 {
                    parent.onSingleFingerPanBegan()
                } else if ended {
                    parent.onSingleFingerPanEnded()
                }
            } else if gesture.state == .began {
                parent.onUserCameraGesture()
            }
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard let mapView, let point = MapHomeMapGestures.longPressPoint(gesture, in: mapView) else { return }
            let coordinate = mapView.projection.coordinate(for: point)
            guard CLLocationCoordinate2DIsValid(coordinate) else { return }
            parent.onLongPress(coordinate)
        }

        @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let mapView else { return }
            var points: [String: CGPoint] = [:]
            for marker in parent.markers { points[marker.id] = mapView.projection.point(for: marker.coordinate) }
            parent.onSingleTap(gesture.location(in: mapView), points)
        }

        // MARK: 화면 읽기

        /// 엔진이 지금 그리는 화면의 변환(화면 세 점의 좌표로 푼다).
        private func sampleProjection() -> MapHomeKakaoProjection? {
            guard let mapView, let size = viewSize else { return nil }
            let screen = MapHomeKakaoProjection.samplePoints(in: size)
            let coordinates = screen.map { mapView.projection.coordinate(for: $0) }
            return MapHomeKakaoProjection(screen: screen, coordinates: coordinates, size: size)
        }

        private func markerPoints(in projection: MapHomeKakaoProjection) -> [String: CGPoint] {
            let center = projection.center, span = projection.span
            return markerProjector.points(
                markers: parent.markers,
                camera: .init(latitude: center.latitude, longitude: center.longitude, altitude: projection.cameraDistance,
                              heading: projection.heading, pitch: 0, size: projection.size),
                visible: .init(south: center.latitude - span.latitudeDelta / 2, west: center.longitude - span.longitudeDelta / 2,
                               north: center.latitude + span.latitudeDelta / 2, east: center.longitude + span.longitudeDelta / 2),
                project: { projection.point(for: $0) }
            )
        }

        private func viewport(of projection: MapHomeKakaoProjection, markerPoints: [String: CGPoint]) -> MapHomeVectorViewport {
            MapHomeVectorViewport(center: projection.center, span: projection.span, cameraDistance: projection.cameraDistance,
                                  heading: projection.heading, pitch: 0, markerPoints: markerPoints)
        }

        private func publishViewport(_ projection: MapHomeKakaoProjection, force: Bool) {
            let now = uptime
            guard force || now - lastViewportPublishUptime >= 1.0 / 60.0 else { return }
            lastViewportPublishUptime = now
            lastProjectedMarkers = parent.markers
            let next = viewport(of: projection, markerPoints: markerPoints(in: projection))
            let revision = lastCameraRevision
            Task { @MainActor [parent] in
                guard revision == parent.cameraRevision else { return }
                parent.onViewportChange(next, force)
            }
        }

        // MARK: 카메라 명령

        func refresh() {
            updateRoutes()
            if let mapView { markerLayer.sync(parent.layerPawprints, in: mapView) }
            if let projection, projection.size == viewSize, lastProjectedMarkers != parent.markers {
                publishViewport(projection, force: true)
            }
            applyCameraCommandIfNeeded()
            applyHeadingIfNeeded()
        }

        private func move(center: CLLocationCoordinate2D, distance: Double, heading: Double) {
            guard let mapView, let size = viewSize else { return }
            let zoom = MapHomeGoogleZoom.zoom(cameraDistance: distance, latitude: center.latitude, height: Double(size.height))
            isApplyingCommand = true
            mapView.moveCamera(GMSCameraUpdate.setCamera(GMSCameraPosition(target: center, zoom: Float(zoom), bearing: heading, viewingAngle: 0)))
            isApplyingCommand = false
        }

        private func apply(center: CLLocationCoordinate2D, distance: Double, heading: Double) {
            guard let size = viewSize else { return }
            move(center: center, distance: distance, heading: heading)
            let predicted = MapHomeKakaoProjection(center: center, cameraDistance: distance, heading: heading, size: size)
            projection = predicted
            publishViewport(predicted, force: true)
        }

        private func applyCameraCommandIfNeeded() {
            guard mapView != nil, let size = viewSize, lastCameraRevision != parent.cameraRevision else { return }
            lastCameraRevision = parent.cameraRevision
            if parent.playbackDriver != nil {
                MapHomePlaybackFrameStats.blockedCameraCommands &+= 1
                return
            }
            if let region = parent.cameraPosition.region {
                apply(center: region.center, distance: MapHomeKakaoProjection.cameraDistance(fitting: region, size: size),
                      heading: projection?.heading ?? 0)
            } else if let camera = parent.cameraPosition.camera {
                apply(center: camera.centerCoordinate, distance: camera.distance, heading: camera.heading)
            } else {
                apply(center: parent.displayedCoordinate ?? firstRouteCoordinate ?? parent.homeCoordinate
                        ?? MapHomeStartupCameraPolicy.fallbackCenter,
                      distance: MapHomeStartupCameraPolicy.distance, heading: 0)
            }
        }

        private func applyHeadingIfNeeded() {
            guard mapView != nil, viewSize != nil, parent.playbackDriver == nil else { return }
            guard parent.followsHeading, let coordinate = parent.displayedCoordinate else {
                lastHeading = nil
                lastHeadingCoordinate = nil
                return
            }
            let heading = normalizedHeading(parent.headingDegrees)
            let coordinateChanged = lastHeadingCoordinate.map {
                abs($0.latitude - coordinate.latitude) > 0.000_001 || abs($0.longitude - coordinate.longitude) > 0.000_001
            } ?? true
            let headingChanged = lastHeading.map { angularDistance($0, heading) >= 0.5 } ?? true
            guard coordinateChanged || headingChanged else { return }
            lastHeading = heading
            lastHeadingCoordinate = coordinate
            apply(center: coordinate, distance: projection?.cameraDistance ?? MapHomeStartupCameraPolicy.distance, heading: heading)
        }

        private var firstRouteCoordinate: CLLocationCoordinate2D? {
            parent.activeRoute?.coordinates.first
                ?? parent.activeRouteSegments.first?.coordinates.first
                ?? parent.historicalRoutes.first?.coordinates.first
                ?? parent.expectedRoutes.first?.coordinates.first
                ?? parent.subwayRoutes.first?.coordinates.first
        }

        private func normalizedHeading(_ value: CLLocationDirection) -> CLLocationDirection {
            let normalized = value.truncatingRemainder(dividingBy: 360)
            return normalized < 0 ? normalized + 360 : normalized
        }

        private func angularDistance(_ lhs: CLLocationDirection, _ rhs: CLLocationDirection) -> CLLocationDirection {
            let delta = abs(normalizedHeading(lhs) - normalizedHeading(rhs))
            return min(delta, 360 - delta)
        }

        // MARK: 재생

        var playbackCameraDistance: Double? { (sampleProjection() ?? projection)?.cameraDistance }

        func applyPlaybackFrame(_ frame: MapHomePlaybackDriverFrame) {
            guard let mapView, let size = viewSize, let coordinate = frame.coordinate else { return }
            let heading = mapView.camera.bearing
            move(center: coordinate, distance: frame.cameraDistance, heading: heading)
            let predicted = MapHomeKakaoProjection(center: coordinate, cameraDistance: frame.cameraDistance, heading: heading, size: size)
            projection = predicted
            parent.onPlaybackStickmanPoint(predicted.point(for: coordinate))
            let now = uptime
            let publishes = now - lastPlaybackViewportUptime >= Self.playbackViewportInterval
            // 발자국 레이어는 지도와 같은 틱에 옮기고, SwiftUI로 가는 뷰포트만 60Hz로 묶는다(벡터·카카오와 같다).
            guard publishes || !markerLayer.isEmpty else { return }
            let points = markerPoints(in: predicted)
            markerLayer.apply(points: points, at: MapHomeCoordinatorMarkerLayer.revealDate(
                minute: frame.minute, dayStart: parent.playbackDriver?.inputs.dayStart))
            guard publishes else { return }
            lastPlaybackViewportUptime = now
            parent.onPlaybackViewport(viewport(of: predicted, markerPoints: points))
        }

        // MARK: 구글 지도 알림

        nonisolated func mapView(_ mapView: GMSMapView, willMove gesture: Bool) {
            MainActor.assumeIsolated {
                // 두 번 누르기·두 손가락 누르기·한 손가락 확대는 우리 인식기가 보지 못한다.
                if gesture, parent.playbackDriver == nil { parent.onUserCameraGesture() }
            }
        }

        nonisolated func mapView(_ mapView: GMSMapView, didChange position: GMSCameraPosition) {
            MainActor.assumeIsolated {
                guard !isApplyingCommand, parent.playbackDriver == nil, let sampled = sampleProjection() else { return }
                projection = sampled
                publishViewport(sampled, force: false)
            }
        }

        nonisolated func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            MainActor.assumeIsolated {
                guard parent.playbackDriver == nil, let sampled = sampleProjection() else { return }
                projection = sampled
                publishViewport(sampled, force: true)
            }
        }

        // MARK: 경로선

        /// 벡터 지도와 같은 네 묶음(지난 경로·지하철·실제·예상)을 같은 순서로 쌓는다. 바뀐 묶음만 다시 그린다.
        private func updateRoutes() {
            guard let mapView else { return }
            let actual = MapHomeWBSTripStyle.actualRouteLineWidth
            let transit = (hex: MapHomeWBSTripStyle.transitRouteHex, opacity: MapHomeWBSTripStyle.actualRouteOpacity)
            let groups: [(id: String, routes: [MapHomeVectorRoute], width: CGFloat, dotted: Bool, fixed: (hex: String, opacity: Double)?)] = [
                (id: "historical", routes: parent.historicalRoutes, width: actual, dotted: false, fixed: nil),
                (id: "subway", routes: parent.subwayRoutes, width: actual, dotted: false, fixed: transit),
                (id: "active", routes: (parent.activeRoute.map { [$0] } ?? []) + parent.activeRouteSegments, width: actual, dotted: false, fixed: nil),
                (id: "expected", routes: parent.expectedRoutes, width: MapHomeWBSTripStyle.forecastRouteLineWidth, dotted: true, fixed: nil),
            ]
            for (order, group) in groups.enumerated() {
                let key = group.routes.map(\.contentKey)
                guard drawnRouteKeys[group.id] != key else { continue }
                drawnRouteKeys[group.id] = key
                polylines[group.id]?.forEach { $0.map = nil }
                polylines[group.id] = group.routes.compactMap { route -> GMSPolyline? in
                    guard route.coordinates.count >= 2 else { return nil }
                    let path = GMSMutablePath()
                    for coordinate in route.coordinates { path.add(coordinate) }
                    let line = GMSPolyline(path: path)
                    let alpha = min(max(group.fixed?.opacity ?? route.opacity, 0), 1)
                    line.strokeColor = UIColor(Color(hex: group.fixed?.hex ?? route.colorHex)).withAlphaComponent(group.dotted ? alpha * 0.5 : alpha)
                    line.strokeWidth = group.width
                    line.zIndex = Int32(order)
                    line.map = mapView
                    return line
                }
            }
        }
    }
}
