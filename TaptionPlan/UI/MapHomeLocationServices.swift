import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

enum MapHomeLocationActivation: Equatable {
    case currentLocation
    case savedLocation
    case edit

    static func resolve(
        isCurrentLocation: Bool,
        hasSavedPoint: Bool
    ) -> Self {
        if isCurrentLocation { return .currentLocation }
        return hasSavedPoint ? .savedLocation : .edit
    }
}

enum MapHomeLocationMapMath {
    static func region(
        center: CLLocationCoordinate2D,
        span: MKCoordinateSpan
    ) -> MKCoordinateRegion {
        MKCoordinateRegion(center: center, span: span)
    }
}

@MainActor
@Observable
final class MapHomeHeadingMonitor: NSObject, @preconcurrency CLLocationManagerDelegate {
    /// 홈을 다시 만들 때마다 이 객체도 만들어졌다 버려진다. 위치 관리자는 쓸 때 만든다(PRF1202A01).
    @ObservationIgnored private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.headingFilter = 1
        manager.headingOrientation = .portrait
        return manager
    }()
    private(set) var rotationDegrees: Double?
    private(set) var headingDegrees: CLLocationDirection?

    func start() {
        guard CLLocationManager.headingAvailable() else {
            rotationDegrees = nil
            return
        }
        manager.startUpdatingHeading()
    }

    func stop() {
        manager.stopUpdatingHeading()
    }

    func locationManager(
        _ manager: CLLocationManager,
        didUpdateHeading newHeading: CLHeading
    ) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let heading = MapHomeCompassControlState.preferredHeadingDegrees(
            trueHeading: newHeading.trueHeading,
            magneticHeading: newHeading.magneticHeading
        )
        guard heading.isFinite else { return }
        headingDegrees = heading
        let next = MapHomeCompassControlState.continuousIconRotationDegrees(
            previousRotationDegrees: rotationDegrees,
            headingDegrees: heading
        )
        guard rotationDegrees != next else { return }
        rotationDegrees = next
    }
}

@MainActor
@Observable
final class MapHomeSearchCompleter: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    private let completer = MKLocalSearchCompleter()
    private(set) var results: [MKLocalSearchCompletion] = []
    /// 국내 입력 중 추천은 카카오다(대표 지시). 이때 Apple 추천은 부르지 않는다.
    private(set) var kakaoResults: [MapHomeSearchResult] = []
    private var kakaoTask: Task<Void, Never>?
    private static let kakaoDelay: Duration = .milliseconds(250)

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    /// 늘 지역을 묶어 찾는다(`.required`). 현재 위치 둘레(약 55km)에 없으면 반경을 6배씩 두 번까지만 넓힌다.
    /// 전 세계로 넘기면 한글 조합 중 잠깐 빈 결과에도 미국·홍콩 결과가 떴다(SRC1108A02). 일본에 가면 일본 둘레에서 찾는다.
    private var baseRegion = MKCoordinateRegion()
    private var widenStep = 0
    static let widenFactor = 6.0
    static let maxWidenSteps = 2

    func update(query: String, region: MKCoordinateRegion) {
        baseRegion = region
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            clear()
        } else if MapHomeKakaoSearch.isAvailable(at: region.center) {
            if !results.isEmpty { results = [] }
            // 앞서 해외에서 부른 Apple 추천이 늦게 와서 섞이지 않게 멈춘다.
            if !completer.queryFragment.isEmpty { completer.queryFragment = "" }
            kakaoTask?.cancel()
            kakaoTask = Task { @MainActor [weak self] in
                // 글자를 칠 때마다 부르지 않고 잠깐 멈췄을 때 한 번 부른다.
                try? await Task.sleep(for: Self.kakaoDelay)
                guard !Task.isCancelled else { return }
                let found = await MapHomeKakaoSearch.suggestions(query: value, center: region.center)
                guard !Task.isCancelled, let self else { return }
                kakaoResults = found
                // 카카오는 해외 장소를 거의 찾지 못한다. 비면 Apple 추천으로 넘긴다.
                if found.isEmpty { startApple(value, region: region) }
            }
        } else {
            // 해외로 옮기면 받던 카카오 추천을 버린다.
            kakaoTask?.cancel()
            if !kakaoResults.isEmpty { kakaoResults = [] }
            startApple(value, region: region)
        }
    }

    private func startApple(_ value: String, region: MKCoordinateRegion) {
        guard completer.queryFragment != value else { return }
        widenStep = 0
        completer.regionPriority = .required
        completer.region = region
        completer.queryFragment = value
    }

    func clear() {
        widenStep = 0
        kakaoTask?.cancel()
        if !kakaoResults.isEmpty { kakaoResults = [] }
        if !completer.queryFragment.isEmpty {
            completer.queryFragment = ""
        }
        if !results.isEmpty {
            results = []
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let fragment = completer.queryFragment
        if completer.results.isEmpty, !fragment.isEmpty, widenStep < Self.maxWidenSteps {
            widenStep += 1
            completer.region = Self.widened(baseRegion, step: widenStep)
            completer.cancel()
            completer.queryFragment = ""
            completer.queryFragment = fragment
            return
        }
        let next = Array(completer.results.prefix(8))
        guard results.map(\.title) != next.map(\.title)
                || results.map(\.subtitle) != next.map(\.subtitle)
        else { return }
        results = next
    }

    static func widened(_ region: MKCoordinateRegion, step: Int) -> MKCoordinateRegion {
        let factor = pow(widenFactor, Double(step))
        return MKCoordinateRegion(
            center: region.center,
            span: MKCoordinateSpan(
                latitudeDelta: min(region.span.latitudeDelta * factor, 60),
                longitudeDelta: min(region.span.longitudeDelta * factor, 60)
            )
        )
    }

    func completer(
        _ completer: MKLocalSearchCompleter,
        didFailWithError error: Error
    ) {
        results = []
    }
}

enum MapHomeUserTrackingPolicy {
    enum Interaction: Equatable {
        case pan
        case pinch
        case rotation
    }

    static func keepsFollowing(after interaction: Interaction) -> Bool {
        interaction != .pan
    }

    static func focusesLocationUpdates(in mode: MapHomeUserTrackingMode) -> Bool {
        mode == .following
    }

    static func isSingleFingerPanStart(
        state: UIGestureRecognizer.State,
        numberOfTouches: Int
    ) -> Bool {
        (state == .began || state == .changed) && numberOfTouches == 1
    }
}

enum MapHomeUserTrackingMode: String, Equatable {
    case idle
    case locating
    case following

    var keepsCameraLocked: Bool { self != .idle }
}

enum MapHomeLocationButtonState: Equatable {
    case unavailable
    case locating
    case available
    case following

    static func resolve(
        hasLocation: Bool,
        trackingMode: MapHomeUserTrackingMode,
        isCentered: Bool
    ) -> MapHomeLocationButtonState {
        if trackingMode == .locating { return .locating }
        guard hasLocation else { return .unavailable }
        return trackingMode == .following && isCentered
            ? .following
            : .available
    }

    var showsTrackingDot: Bool { self == .following }
}

enum MapHomeCurrentGPSPolicy {
    static func isConfirmed(in readings: [SensorReading]) -> Bool {
        let iPhoneReadings = readings.filter {
            $0.sourceDevice != .appleWatch
                && $0.gpsAvailable
                && $0.locationFixQuality != .approximate
        }
        return MapCurrentLocationAnchorPolicy.latestValidReading(
            in: iPhoneReadings
        ) != nil
    }
}
