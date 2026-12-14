import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
import Foundation

/// 역 사이 길 찾기(SUB1111A01). 정거장 수가 아니라 거리와 환승 벌점으로 고른다.
extension SubwayStationCatalog {
    /// 환승 한 번을 이만큼(m) 더 가는 것으로 친다. 정거장 수만 세면 마곡나루→노량진이 9호선 직통 대신
    /// 공항철도·1호선으로 돌아간다(SUB1111A01).
    private static let transferPenaltyMeters = 1_500.0

    /// 역 사이 직선 거리와 환승 벌점의 합이 가장 작은 길.
    public static func shortestPath(
        from starts: [Int],
        to ends: [Int]
    ) -> [Int]? {
        let destinations = Set(ends)
        var cost = Array(repeating: Double.infinity, count: stations.count)
        var parents = Array(repeating: -1, count: stations.count)
        var queue = CostQueue()
        for start in starts where cost[start] == .infinity {
            cost[start] = 0
            parents[start] = start
            queue.push(start, cost: 0)
        }
        while let (current, reached) = queue.pop() {
            guard reached <= cost[current] else { continue }
            if destinations.contains(current) {
                var result: [Int] = []
                var node = current
                while parents[node] != node {
                    result.append(node)
                    node = parents[node]
                }
                result.append(node)
                return result.reversed()
            }
            for next in adjacency[current] {
                let total = reached + edgeMeters(current, next)
                guard total < cost[next] else { continue }
                cost[next] = total
                parents[next] = current
                queue.push(next, cost: total)
            }
        }
        return nil
    }

    /// 좌표가 빠진 역 사이는 도심 평균 역 간격으로 친다.
    private static let unknownEdgeMeters = 1_200.0

    private static func edgeMeters(_ from: Int, _ to: Int) -> Double {
        let a = stations[from], b = stations[to]
        guard a.lineName == b.lineName else { return transferPenaltyMeters }
        guard let aLatitude = a.latitude, let aLongitude = a.longitude,
              let bLatitude = b.latitude, let bLongitude = b.longitude else { return unknownEdgeMeters }
        return PlanarDistance.meters(
            GeoPoint(latitude: aLatitude, longitude: aLongitude, altitude: 0, horizontalAccuracy: 0, verticalAccuracy: 0),
            GeoPoint(latitude: bLatitude, longitude: bLongitude, altitude: 0, horizontalAccuracy: 0, verticalAccuracy: 0)
        )
    }

    /// 가장 싼 역을 먼저 꺼내는 최소 힙.
    private struct CostQueue {
        private var items: [(node: Int, cost: Double)] = []

        public mutating func push(_ node: Int, cost: Double) {
            items.append((node, cost))
            var child = items.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard items[child].cost < items[parent].cost else { break }
                items.swapAt(child, parent)
                child = parent
            }
        }

        public mutating func pop() -> (Int, Double)? {
            guard let top = items.first else { return nil }
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var parent = 0
                while true {
                    let left = 2 * parent + 1, right = left + 1
                    var smallest = parent
                    if left < items.count, items[left].cost < items[smallest].cost { smallest = left }
                    if right < items.count, items[right].cost < items[smallest].cost { smallest = right }
                    guard smallest != parent else { break }
                    items.swapAt(parent, smallest)
                    parent = smallest
                }
            }
            return (top.node, top.cost)
        }
    }

    // MARK: - 탑승 확인 시트용 역·노선 조회 및 경로 재계산 (ACC1214A04 C2)

    /// 카탈로그 전체 노선 이름(등장 순, 중복 제거).
    public static let allLineNames: [String] = {
        var seen = Set<String>()
        var result: [String] = []
        for station in stations where seen.insert(station.lineName).inserted {
            result.append(station.lineName)
        }
        return result
    }()

    /// 주어진 역 이름이 속한 노선 목록(중복 제거).
    public static func lineNames(for stationName: String) -> [String] {
        let key = normalized(stationName)
        guard !key.isEmpty, let indices = stationIndices[key] else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for idx in indices {
            let line = stations[idx].lineName
            if seen.insert(line).inserted { result.append(line) }
        }
        return result
    }

    /// 주어진 노선의 역 이름 목록(정거장 순, 중복 제거).
    public static func stationNames(onLine lineName: String) -> [String] {
        guard !lineName.isEmpty else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for station in stations where station.lineName == lineName {
            if seen.insert(station.stationName).inserted {
                result.append(station.stationName)
            }
        }
        return result
    }

    /// 역 이름 검색(빈 검색어면 선택한 노선 역 목록, 검색어가 있으면 앞 일치 우선).
    public static func searchStations(_ query: String, line: String? = nil, limit: Int = 20) -> [String] {
        guard limit > 0 else { return [] }
        let trimmed = normalized(query)
        let preferredLine = (line ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if !preferredLine.isEmpty {
                return Array(stationNames(onLine: preferredLine).prefix(limit))
            }
            return []
        }
        var prefixOnLine: [String] = []
        var prefixOther: [String] = []
        var containsOnLine: [String] = []
        var containsOther: [String] = []
        var seen = Set<String>()
        for station in stations {
            let norm = normalized(station.stationName)
            guard norm.contains(trimmed) else { continue }
            let onLine = !preferredLine.isEmpty && station.lineName == preferredLine
            if norm.hasPrefix(trimmed) {
                if onLine { prefixOnLine.append(station.stationName) }
                else { prefixOther.append(station.stationName) }
            } else {
                if onLine { containsOnLine.append(station.stationName) }
                else { containsOther.append(station.stationName) }
            }
        }
        var result: [String] = []
        for name in prefixOnLine + prefixOther + containsOnLine + containsOther {
            if seen.insert(name).inserted {
                result.append(name)
                if result.count >= limit { break }
            }
        }
        return result
    }

    /// 탄 역·내린 역·선택 노선으로 지하철 경로를 만든다.
    /// `preferredLine`에 두 역이 모두 있으면 그 노선 직통을 먼저 찾고, 아니면 전체 최단 경로로 잇는다.
    public static func route(
        from boardStation: String,
        to alightStation: String,
        preferredLine: String? = nil
    ) -> SubwayRoutePath? {
        let boardKey = normalized(boardStation)
        let alightKey = normalized(alightStation)
        guard !boardKey.isEmpty, !alightKey.isEmpty, boardKey != alightKey,
              let allStarts = stationIndices[boardKey],
              let allEnds = stationIndices[alightKey] else { return nil }

        let line = (preferredLine ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !line.isEmpty {
            let lineStarts = allStarts.filter { stations[$0].lineName == line }
            let lineEnds = allEnds.filter { stations[$0].lineName == line }
            if !lineStarts.isEmpty, !lineEnds.isEmpty,
               let path = shortestPath(from: lineStarts, to: lineEnds),
               let built = route(from: path) {
                return built
            }
        }
        guard let path = shortestPath(from: allStarts, to: allEnds) else { return nil }
        return route(from: path)
    }
}
