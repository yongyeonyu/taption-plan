import Foundation
import CryptoKit
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync

public enum RouteTimelineLongitude: Sendable {
    public static func normalized(_ longitude: Double) -> Double {
        let wrapped = (longitude + 180).truncatingRemainder(dividingBy: 360)
        return (wrapped < 0 ? wrapped + 360 : wrapped) - 180
    }

    public static func shortestDelta(from start: Double, to end: Double) -> Double {
        let delta = (end - start).truncatingRemainder(dividingBy: 360)
        if delta > 180 { return delta - 360 }
        if delta < -180 { return delta + 360 }
        return delta
    }

    public static func interpolate(from start: Double, to end: Double, fraction: Double) -> Double {
        let delta = shortestDelta(from: start, to: end)
        let longitude = start + delta * fraction
        if (-180...180).contains(start),
           (-180...180).contains(end),
           (-180...180).contains(longitude),
           delta == end - start {
            return longitude
        }
        return normalized(longitude)
    }
}

public enum RouteTimelineTimestamp: Sendable {
    public static func isValid(_ date: Date) -> Bool {
        date.timeIntervalSinceReferenceDate.isFinite
            && date >= .distantPast
            && date <= .distantFuture
    }
}

public struct RouteConfirmedSubwayIntervalIndex: Sendable {
    private struct Entry {
        public let segment: TravelSegment
        public let inputOrder: Int
    }

    public let segments: [TravelSegment]
    private let leafCount: Int
    private let maximumEndTree: [Date?]

    public init(travel: [TravelSegment]) {
        var entries: [Entry] = []
        entries.reserveCapacity(travel.count)
        for (inputOrder, segment) in travel.enumerated()
        where Self.isConfirmedSubway(segment) {
            entries.append(Entry(segment: segment, inputOrder: inputOrder))
        }
        entries.sort {
            if $0.segment.span.start != $1.segment.span.start {
                return $0.segment.span.start < $1.segment.span.start
            }
            return $0.inputOrder > $1.inputOrder
        }
        segments = entries.map(\.segment)

        var leafCount = 1
        while leafCount < entries.count { leafCount *= 2 }
        self.leafCount = leafCount
        var maximumEndTree = Array<Date?>(
            repeating: nil,
            count: leafCount * 2
        )
        for (index, entry) in entries.enumerated() {
            maximumEndTree[leafCount + index] = entry.segment.span.end
        }
        if leafCount > 1 {
            for node in stride(from: leafCount - 1, through: 1, by: -1) {
                maximumEndTree[node] = Self.later(
                    maximumEndTree[node * 2],
                    maximumEndTree[node * 2 + 1]
                )
            }
        }
        self.maximumEndTree = maximumEndTree
    }

    public func segment(at date: Date) -> TravelSegment? {
        var operationCount: Int? = nil
        return segment(at: date, operationCount: &operationCount)
    }

    public func segment(
        at date: Date,
        operationCount: inout Int
    ) -> TravelSegment? {
        var recordedOperations: Int? = 0
        let result = segment(at: date, operationCount: &recordedOperations)
        operationCount += recordedOperations ?? 0
        return result
    }

    public static func isConfirmedSubway(_ segment: TravelSegment) -> Bool {
        hasTrustedSubwayRoute(segment)
            && segment.subwayRoute.map(SubwayStationCatalog.isValid) == true
    }

    private func segment(
        at date: Date,
        operationCount: inout Int?
    ) -> TravelSegment? {
        var lower = 0
        var upper = segments.count
        while lower < upper {
            operationCount? += 1
            let middle = lower + (upper - lower) / 2
            if segments[middle].span.start <= date {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        guard lower > 0,
              let index = rightmostContainingIndex(
                  in: 1,
                  lower: 0,
                  upper: leafCount,
                  before: lower,
                  date: date,
                  operationCount: &operationCount
              ) else { return nil }
        return segments[index]
    }

    private func rightmostContainingIndex(
        in node: Int,
        lower: Int,
        upper: Int,
        before limit: Int,
        date: Date,
        operationCount: inout Int?
    ) -> Int? {
        operationCount? += 1
        guard lower < limit,
              maximumEndTree[node].map({ $0 >= date }) == true else {
            return nil
        }
        guard upper - lower > 1 else {
            return lower < segments.count ? lower : nil
        }
        let middle = lower + (upper - lower) / 2
        if middle < limit,
           let index = rightmostContainingIndex(
               in: node * 2 + 1,
               lower: middle,
               upper: upper,
               before: limit,
               date: date,
               operationCount: &operationCount
           ) {
            return index
        }
        return rightmostContainingIndex(
            in: node * 2,
            lower: lower,
            upper: middle,
            before: limit,
            date: date,
            operationCount: &operationCount
        )
    }

    private static func later(_ lhs: Date?, _ rhs: Date?) -> Date? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        return max(lhs, rhs)
    }
}

public enum RouteTimelineCancellableSort: Sendable {
    public static func collect<Values: Sequence>(
        _ values: Values,
        cancellationCheck: () throws -> Void
    ) rethrows -> [Values.Element] {
        try cancellationCheck()
        var result: [Values.Element] = []
        result.reserveCapacity(values.underestimatedCount)
        for (index, value) in values.enumerated() {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            result.append(value)
        }
        return result
    }

    public static func sorted<Element>(
        _ values: [Element],
        by precedes: (Element, Element) -> Bool,
        cancellationCheck: () throws -> Void
    ) rethrows -> [Element] {
        try cancellationCheck()
        let count = values.count
        guard count > 1 else { return values }

        var source = try collect(
            values,
            cancellationCheck: cancellationCheck
        )
        var destination = try collect(
            source,
            cancellationCheck: cancellationCheck
        )
        var width = 1
        var operations = 0
        while width < count {
            var start = 0
            while start < count {
                let middle = start + min(width, count - start)
                let end = middle + min(width, count - middle)
                var left = start
                var right = middle
                var output = start
                while output < end {
                    operations += 1
                    if operations.isMultiple(of: 256) { try cancellationCheck() }
                    if left < middle,
                       right == end || !precedes(source[right], source[left]) {
                        destination[output] = source[left]
                        left += 1
                    } else {
                        destination[output] = source[right]
                        right += 1
                    }
                    output += 1
                }
                start = end
            }
            swap(&source, &destination)
            width = width > count / 2 ? count : width * 2
        }
        try cancellationCheck()
        return source
    }
}
extension RouteConfirmedSubwayIntervalIndex {
    /// 사용자가 확인했거나 하루 판정이 역 → 역으로 확정한 지하철만 노선을 그린다(SUB1103A01).
    /// 자동 판정은 `isConfirmed`를 쓰지 않아, 이것만 보면 지하철을 타도 예상 경로가 사라진다.
    public static func hasTrustedSubwayRoute(_ segment: TravelSegment) -> Bool {
        guard segment.mode == .subway else { return false }
        return segment.isConfirmed
            || (segment.confidence == .high
                && segment.evidence.contains("지하철 노선 후보 확정")
                && !isRememberedOnlySubway(segment))
    }

    /// 기억으로만 남은 지하철 확정: 사용자 확인 기억이 있지만 역 → 역 노선이 맞지 않는다.
    public static func isRememberedOnlySubway(_ segment: TravelSegment) -> Bool {
        segment.mode == .subway && segment.isConfirmed && segment.evidence.contains("사용자 확인 기억")
            && segment.subwayRoute.map(SubwayStationCatalog.isValid) != true
    }
}
