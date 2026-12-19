import Accelerate
import AVFoundation
import CoreLocation
import CoreVideo
import VideoToolbox
@preconcurrency import Photos
@preconcurrency import MapLibre
import SwiftUI
import TaptionPlanStore
import UIKit

/// 하루 재생을 영상 시간 기준으로 미리 계산한다(VID1029A01).
///
/// 실시간 구동기(`MapHomePlaybackDriver`)와 같은 입력·같은 배속 규칙을 쓰되, 벽시계 대신
/// 프레임마다 정확히 `1/fps`초씩 재생 시간을 전진시킨다. 줌 스무딩도 재생 시간으로 돌려
/// 같은 입력이면 언제 돌려도 같은 프레임이 나온다.
struct MapHomePlaybackTimeline {
    typealias Frame = (minute: Double, coordinate: CLLocationCoordinate2D?, cameraDistance: Double)

    /// 1/fps초 누적 오차로 끝에서 프레임이 하나 더 생기지 않게 하는 여유(분).
    static let endTolerance = 0.000_001

    let inputs: MapHomePlaybackDriver.Inputs
    var projection: MapHomeWBSPlaybackProjection?
    /// 구동기처럼 하루 조회 자료를 한 번 만들어 프레임마다 쓴다(PRF1101A01).
    private let lookup: MapHomePlaybackLookup
    var preferredForecastLegIDs: Set<String> = []
    var expectedCoordinate: (Date) -> GeoPoint? = { _ in nil }
    var isAdaptiveZoom = true
    /// 첫 프레임 카메라 거리. 실시간 재생에서는 지금 지도 카메라 거리다.
    var initialCameraDistance: Double = MapHomeStartupCameraPolicy.distance
    /// 실시간 재생과 같은 경로 다듬기(PLY1029A07). 원본 좌표를 그대로 보려면 끈다.
    var smoothsPath = true

    init(inputs: MapHomePlaybackDriver.Inputs, projection: MapHomeWBSPlaybackProjection?) {
        self.inputs = inputs
        self.projection = projection
        lookup = MapHomePlaybackLookup(readings: inputs.readings, travel: inputs.travel, places: inputs.places)
    }

    var endMinute: Double { min(inputs.endMinute, 1_440) }

    func frames(fps: Int) -> some Sequence<Frame> {
        Frames(timeline: self, fps: max(1, fps))
    }

    /// 실시간 구동기와 같은 배속 규칙으로 분을 전진시킨다.
    func nextMinute(after minute: Double, elapsedSeconds: TimeInterval) -> Double {
        min(
            MapHomeDayPlaybackMath.advancedMinute(
                from: minute,
                elapsedSeconds: elapsedSeconds,
                normalizedMovingRanges: inputs.movingRanges
            ),
            endMinute
        )
    }

    /// 이 분의 화랑이(=카메라 중심) 좌표. 구동기와 같은 `resolveOrGap`에 같은 다듬기를 씌운다.
    func coordinate(atMinute minute: Double) -> CLLocationCoordinate2D? {
        let date = inputs.dayStart.addingTimeInterval(minute * 60)
        guard smoothsPath else { return rawCoordinate(at: date) }
        return MapHomePlaybackDriver.smoothed(at: date, position: rawCoordinate(at:))
    }

    private func rawCoordinate(at date: Date) -> CLLocationCoordinate2D? {
        let frame = projection?.frame(at: date, preferredForecastLegIDs: preferredForecastLegIDs)
        let location = MapHomePlaybackLocation.resolveOrGap(
            at: date,
            frame: frame,
            normalizedReadings: inputs.readings,
            travel: inputs.travel,
            lookup: lookup,
            expectedCoordinate: frame == nil ? expectedCoordinate(date) : nil
        )
        guard let point = location?.cameraCoordinate else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    /// 이 분의 목표 카메라 거리(스무딩 전).
    func targetDistance(atMinute minute: Double) -> Double {
        let date = inputs.dayStart.addingTimeInterval(minute * 60)
        let speed = lookup.speed(at: date, travel: inputs.travel)
        return inputs.zoomPlan.targetDistance(atMinute: minute, speedMetersPerSecond: speed)
    }

    struct Frames: Sequence {
        let timeline: MapHomePlaybackTimeline
        let fps: Int

        func makeIterator() -> Iterator { Iterator(timeline: timeline, fps: fps) }
    }

    struct Iterator: IteratorProtocol {
        let timeline: MapHomePlaybackTimeline
        let step: TimeInterval
        private var minute: Double
        private var distance: Double
        private var index = 0
        private var isFinished: Bool
        /// 매 순회마다 새로 만든다. 그래서 두 번 돌려도 결과가 같다.
        private let smoother = MapHomePlaybackZoomSmoother()

        init(timeline: MapHomePlaybackTimeline, fps: Int) {
            self.timeline = timeline
            step = 1 / Double(fps)
            minute = timeline.inputs.startMinute
            distance = timeline.initialCameraDistance
            isFinished = timeline.inputs.startMinute >= timeline.endMinute
        }

        mutating func next() -> Frame? {
            guard !isFinished else { return nil }
            minute = timeline.nextMinute(after: minute, elapsedSeconds: step)
            if minute >= timeline.endMinute - MapHomePlaybackTimeline.endTolerance {
                minute = timeline.endMinute
                isFinished = true
            }
            index += 1
            let coordinate = timeline.coordinate(atMinute: minute)
            advanceDistance(hasCoordinate: coordinate != nil)
            return (minute, coordinate, distance)
        }

        /// 좌표가 없으면 지도가 프레임을 무시하므로 카메라 거리도 그대로 둔다(구동기와 같다).
        private mutating func advanceDistance(hasCoordinate: Bool) {
            guard timeline.isAdaptiveZoom else { return }
            let next = smoother.next(
                current: distance,
                target: timeline.targetDistance(atMinute: minute),
                uptime: Double(index) * step
            )
            if hasCoordinate { distance = next }
        }
    }
}

/// 영상 속 화랑이 상태. 분마다 부모가 정한다.
struct MapHomePlaybackVideoStickman: Hashable {
    var action: MapHomeStickmanAction
    var isForecast = false
    var speedMetersPerSecond: Double?
    var equippedAccessoryID: String?
}

/// 영상마다 독립적으로 재생 시각을 사용한다. 합성 속도나 다른 화면의 방향은 영향을 주지 않는다.
struct PlaybackVideoFacing {
    private var point: CLLocationCoordinate2D?
    private var pending: (facesLeft: Bool, since: TimeInterval)?
    private(set) var left = false

    mutating func advance(to coordinate: CLLocationCoordinate2D, camera: Double,
                          action: MapHomeStickmanAction, seconds: Double) {
        defer { point = coordinate }
        guard action.isMoving, let point else { pending = nil; return }
        guard point.latitude != coordinate.latitude || point.longitude != coordinate.longitude else { return }
        let heading = MapHomeVectorNavigationMath.bearing(from: point, to: coordinate)
        let wanted = MapHomeStickmanFacing.resolve(headingDegrees: heading, cameraHeading: camera, previous: left)
        left = MapHomeStickmanFacing.settle(wanted: wanted, current: left, pending: &pending,
                                            now: seconds, hold: MapHomeStickmanFacing.turnHold(for: action))
    }
}

enum MapHomePlaybackVideoError: Error {
    case empty
    case noScene
    case mapLoadFailed
    case writerFailed(String)
}

struct DayVideoRecord: Identifiable, Hashable {
    let id: UUID
    let date: Date
    let minute: Double
    let heading: String
    let text: String
    let won: Double?
    var isBubble = false

    private var simultaneousOrder: Int { won != nil ? 0 : (isBubble ? 2 : 1) }

    static func choices(day: Date, memos: [ActionMemo], payments: [LedgerEntry], bubbles: [AssistantBubble] = [], language: MapHomeLanguage,
                        calendar: Calendar = .current, now: Date = .now) -> [Self] {
        guard let span = calendar.dateInterval(of: .day, for: day) else { return [] }
        func included(_ date: Date) -> Bool { date >= span.start && date < span.end && date <= now }
        func record(_ id: UUID, _ date: Date, _ label: String, _ text: String, _ won: Double?) -> Self {
            let time = String(format: "%02d:%02d", calendar.component(.hour, from: date), calendar.component(.minute, from: date))
            return Self(id: id, date: date, minute: date.timeIntervalSince(span.start) / 60,
                        heading: time + "   " + label, text: text, won: won)
        }
        var result: [Self] = []
        for bubble in bubbles where included(bubble.start) && !bubble.hidden && bubble.kind == .routine && bubble.end > bubble.start {
            guard let parsed = bubble.parsed, parsed.links.isEmpty else { continue }
            let text = parsed.display.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty else { continue }
            var item = record(bubble.id, bubble.start, language.text("화랑이", "Hwarang"),
                              text.count > 28 ? String(text.prefix(27)) + "…" : text, nil)
            item.isBubble = true
            result.append(item)
        }
        for memo in memos where included(memo.occurredAt) && !memo.isSticker && memo.isTimeless != true {
            let text = memo.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty else { continue }
            result.append(record(memo.id, memo.occurredAt, language.text("메모", "Note"),
                                 text.count > 28 ? String(text.prefix(27)) + "…" : text, nil))
        }
        for entry in payments where included(entry.occurredAt) && entry.kind == .expense &&
            entry.transfer == nil && entry.canceledAt == nil && entry.countedKRW.isFinite && entry.countedKRW > 0 {
            result.append(record(entry.id, entry.occurredAt, language.text("결제", "Payment"),
                                 entry.countedKRW.formatted() + language.text("원", " KRW"), entry.countedKRW))
        }
        return result.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.simultaneousOrder != $1.simultaneousOrder { return $0.simultaneousOrder < $1.simultaneousOrder }
            if $0.text != $1.text { return $0.text < $1.text }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    struct Caption: Equatable {
        let heading: String
        let text: String
        var isBubble = false
        var recordedAt: Date?
        @MainActor func draw(size: CGSize) {
            let box = CGRect(x: 18, y: 36, width: size.width - 36, height: 96)
            UIColor(red: 0.06, green: 0.16, blue: 0.19, alpha: 0.94).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 18).fill()
            if isBubble {
                let tail = UIBezierPath()
                tail.move(to: CGPoint(x: 52, y: box.maxY - 1))
                tail.addLine(to: CGPoint(x: 76, y: box.maxY - 1))
                tail.addLine(to: CGPoint(x: 49, y: box.maxY + 15))
                tail.close()
                tail.fill()
            }
            (heading as NSString).draw(at: CGPoint(x: 36, y: 49), withAttributes: [
                .font: UIFont.boldSystemFont(ofSize: 14), .foregroundColor: UIColor.systemMint])
            (text as NSString).draw(in: CGRect(x: 36, y: 73, width: box.width - 36, height: 52),
                withAttributes: [.font: UIFont.boldSystemFont(ofSize: 17), .foregroundColor: UIColor.white])
        }
    }

    // 같은 지도 프레임으로 압축된 항목은 촬영 시각순으로, 날짜·합계 카드는 항상 마지막에 둔다.
    static func interleave(_ cards: [Int: [Caption]], steps: [TravelShorts.MapStep],
                           photoDates: [Date]) -> [Int: [Caption]] {
        guard !cards.isEmpty, !photoDates.isEmpty else { return cards }
        var result: [Int: [Caption]] = [:]
        for (index, step) in steps.enumerated() where step.photo == nil {
            guard let group = cards[step.frame] else { continue }
            var cursor = index
            for card in group {
                while cursor + 1 < steps.count, let photo = steps[cursor + 1].photo,
                      photoDates.indices.contains(photo), photoDates[photo] <= (card.recordedAt ?? .distantFuture) {
                    cursor += 1
                }
                result[cursor, default: []].append(card)
            }
        }
        return result
    }

    static func visibleMeters(_ frames: [MapHomePlaybackTimeline.Frame]) -> Double {
        var meters = 0.0
        var previous: CLLocation?
        for frame in frames {
            guard let point = frame.coordinate, CLLocationCoordinate2DIsValid(point) else {
                previous = nil
                continue
            }
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            if let previous { meters += location.distance(from: previous) }
            previous = location
        }
        return meters
    }

    static func schedule(_ records: [Self], frames: [MapHomePlaybackTimeline.Frame],
                         totalLabel: String, suffix: String, summaryHeading: String? = nil, routeLabel: String = "") -> [Int: [Caption]] {
        guard !frames.isEmpty, !records.isEmpty || summaryHeading != nil else { return [:] }
        var cursor = 0
        var result: [Int: [Caption]] = [:]
        var total = 0.0
        for item in records {
            while cursor < frames.count - 1 && frames[cursor].minute < item.minute { cursor += 1 }
            result[cursor, default: []].append(Caption(heading: item.heading, text: item.text, isBubble: item.isBubble, recordedAt: item.date))
            total += item.won ?? 0
        }
        if let summaryHeading {
            let distance = Measurement(value: visibleMeters(frames), unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .road))
            let expense = total > 0 ? "\n" + totalLabel + "  " + total.formatted() + suffix : ""
            result[frames.count - 1, default: []].append(Caption(heading: summaryHeading, text: routeLabel + " ≈ " + distance + expense))
        } else if total > 0 {
            result[frames.count - 1, default: []].append(Caption(heading: totalLabel, text: total.formatted() + suffix))
        }
        return result
    }
}
