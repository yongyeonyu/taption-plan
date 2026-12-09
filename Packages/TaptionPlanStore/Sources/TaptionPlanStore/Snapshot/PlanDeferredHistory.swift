import Foundation
import TaptionPlanCore

/// 시작 때 미뤄 둔 옛 장소·층 이동 기록(PRF1210A02).
///
/// 앱은 최근 구간만 담은 스냅샷으로 먼저 움직이고, 나머지가 읽히면 `merged(into:)`로 합친다.
/// 합친 결과의 순서는 한 번에 다 읽었을 때와 같다(저장 순서 `ord`, 같으면 id).
public struct PlanDeferredHistory: Sendable {
    public var places: [PlaceStay]
    public var floorTransitions: [FloorTransition]
    /// 저장소가 아는 모든 장소 행의 저장 순서(id 글자열 → ord).
    public var placeOrder: [String: Int]
    public var floorTransitionOrder: [String: Int]

    public init(
        places: [PlaceStay], floorTransitions: [FloorTransition],
        placeOrder: [String: Int], floorTransitionOrder: [String: Int]
    ) {
        self.places = places
        self.floorTransitions = floorTransitions
        self.placeOrder = placeOrder
        self.floorTransitionOrder = floorTransitionOrder
    }

    /// 지금 메모리에 있는 스냅샷(최근 구간 + 그 사이의 변경)에 옛 기록을 끼워 넣는다.
    /// 메모리에 이미 있는 id는 메모리 값이 이긴다. 저장소가 아직 모르는 새 항목은 뒤에 원래 순서대로 둔다.
    public func merged(into snapshot: TaptionDataSnapshot) -> TaptionDataSnapshot {
        var result = snapshot
        result.places = Self.merge(older: places, current: snapshot.places, order: placeOrder)
        result.floorTransitions = Self.merge(
            older: floorTransitions, current: snapshot.floorTransitions, order: floorTransitionOrder
        )
        return result
    }

    static func merge<T: Identifiable>(older: [T], current: [T], order: [String: Int]) -> [T] {
        guard !older.isEmpty else { return current }
        var held = Set<String>()
        held.reserveCapacity(current.count)
        var keyed: [(ord: Int, id: String, item: T)] = []
        keyed.reserveCapacity(older.count + current.count)
        var unsaved: [T] = []
        for item in current {
            let id = "\(item.id)"
            held.insert(id)
            if let ord = order[id] { keyed.append((ord, id, item)) } else { unsaved.append(item) }
        }
        for item in older {
            let id = "\(item.id)"
            guard !held.contains(id) else { continue }
            keyed.append((order[id] ?? Int.max, id, item))
        }
        keyed.sort { $0.ord != $1.ord ? $0.ord < $1.ord : $0.id < $1.id }
        return keyed.map(\.item) + unsaved
    }
}
