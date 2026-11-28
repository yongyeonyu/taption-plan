import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync

/// 등록지점 범위의 들어옴·나감 판정. 반경의 ±15%는 히스테리시스 구간으로, 이 안에서는 이전 상태를 그대로 둔다.
/// 그래서 경계에서 흔들리는 GPS 값이 "나감·들어옴"을 반복 만들지 않는다.
public enum MapHomePlaceZone: Sendable {
    public static let band = 0.15

    public enum State: Equatable, Sendable {
        case inside
        case outside
    }

    /// 한 번의 거리 측정으로 다음 상태를 정한다.
    /// 안쪽 85%보다 가까우면 안, 바깥쪽 115%보다 멀면 밖, 그 사이는 이전 상태 유지.
    public static func next(distance: Double, radius: Double, previous: State) -> State {
        guard radius > 0, distance.isFinite else { return previous }
        if distance <= radius * (1 - band) { return .inside }
        if distance >= radius * (1 + band) { return .outside }
        return previous
    }

    /// 장소 판정 샘플: 시각, 장소 중심까지 거리, 움직이는 중인지.
    public struct Sample: Sendable {
        public let date: Date
        public let distance: Double
        public let isMoving: Bool

        public init(
            date: Date,
            distance: Double,
            isMoving: Bool
        ) {
            self.date = date
            self.distance = distance
            self.isMoving = isMoving
        }
    }

    /// 도착·출발 확정 결과.
    public enum Event: Equatable, Sendable {
        /// 안으로 들어온 뒤 `dwell` 동안 계속 안에 머물렀다.
        case arrived(Date)
        /// 밖으로 나간 뒤 움직이며 멀어졌다(이동 확인).
        case departed(Date)
    }

    /// 들어옴 후 머무름, 나감 후 이동을 확인해 도착·출발을 확정한다.
    /// - 도착: 안쪽 전환 뒤 `dwell`(기본 5분) 동안 밖으로 나가지 않을 때만.
    /// - 출발: 바깥쪽 전환 뒤 `moveWindow`(기본 10분) 안에 움직이는 측정이 있을 때만.
    public static func events(
        samples: [Sample],
        radius: Double,
        dwell: TimeInterval = 5 * 60,
        moveWindow: TimeInterval = 10 * 60
    ) -> [Event] {
        let ordered = samples.sorted { $0.date < $1.date }
        let changes = transitions(
            samples: ordered.map { (date: $0.date, distance: $0.distance) },
            radius: radius
        )
        var events: [Event] = []
        for change in changes {
            let after = ordered.filter { $0.date >= change.date }
            switch change.state {
            case .inside:
                // 다음 바깥쪽 전환 전에 dwell만큼 흘렀는지 본다(샘플이 dwell 이후까지 있어야 한다).
                let nextOut = changes.first { $0.date > change.date && $0.state == .outside }?.date
                let deadline = change.date.addingTimeInterval(dwell)
                let stayed = (nextOut ?? .distantFuture) >= deadline
                    && (after.last?.date ?? change.date) >= deadline
                if stayed { events.append(.arrived(change.date)) }
            case .outside:
                let window = after.filter { $0.date <= change.date.addingTimeInterval(moveWindow) }
                // 멀어졌다는 것만으로는 부족하다. 실제로 움직인 측정이 있어야 출발로 본다.
                let moved = window.contains { $0.isMoving }
                if moved { events.append(.departed(change.date)) }
            }
        }
        return events
    }

    /// 시간 순 측정열에서 상태가 바뀐 시각만 골라 돌려준다. 처음 상태는 밖으로 본다.
    public static func transitions(
        samples: [(date: Date, distance: Double)],
        radius: Double
    ) -> [(date: Date, state: State)] {
        var current = State.outside
        var result: [(date: Date, state: State)] = []
        for sample in samples.sorted(by: { $0.date < $1.date }) {
            let updated = next(distance: sample.distance, radius: radius, previous: current)
            if updated != current {
                result.append((sample.date, updated))
                current = updated
            }
        }
        return result
    }
}

/// 걸음 수를 거리로 바꾸는 보폭(m). 기본값은 대표가 알려주는 값으로 바꾼다.
