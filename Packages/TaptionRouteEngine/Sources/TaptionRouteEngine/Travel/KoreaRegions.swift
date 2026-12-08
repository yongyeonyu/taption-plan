import Foundation

/// 좌표 → 국내 행정구역 이름(시·도, 시·군, 구, 행정동). 앱에 든 경계 자료로 기기 안에서만 찾는다(RGN1206A01).
/// 자료: 통계청 SGIS 행정동 경계(공공누리 제1유형)를 가공한 vuski/admdongkor(CC BY 4.0)를 `scripts/regions/build.py`로 줄인 것.
/// 경계는 약 35 m까지 단순화했다. 국외·바다는 nil.
public struct KoreaRegions: Sendable {
    public struct Place: Equatable, Sendable {
        public let province: String
        public let city: String?
        public let district: String?
        public let town: String

        public init(province: String, city: String? = nil, district: String? = nil, town: String) {
            self.province = province
            self.city = city
            self.district = district
            self.town = town
        }
    }

    /// 출처 표기(자료 이용 조건). 화면의 출처 목록에 그대로 보인다.
    public static let attribution = "통계청 SGIS 행정동 경계(공공누리 제1유형) · 가공 vuski/admdongkor (CC BY 4.0)"

    public static let shared: KoreaRegions? = TravelBundledData.data("korea-regions", "bin").flatMap { KoreaRegions(data: $0) }

    /// 자료 판(예: 20261001).
    public let version: Int
    public var count: Int { regions.count }

    private struct Region: Sendable {
        var names: [UInt16]
        var west: Int32, south: Int32, east: Int32, north: Int32
        /// 고리마다 x0, y0, x1, y1, …(1e-5도). 처음과 끝이 같다.
        var rings: [[Int32]]
    }

    private static let quantum = 1e-5
    private static let none: UInt16 = 0xFFFF
    private let names: [String]
    private let regions: [Region]

    public init?(data: Data) {
        var reader = Reader(data: data)
        guard reader.bytes(4) == Array("KRRG".utf8), reader.u8() == 1, let version = reader.u32(), let nameCount = reader.u16() else { return nil }
        var names: [String] = []
        names.reserveCapacity(Int(nameCount))
        for _ in 0..<nameCount {
            guard let length = reader.u8(), let raw = reader.bytes(Int(length)) else { return nil }
            names.append(String(decoding: raw, as: UTF8.self))
        }
        guard let regionCount = reader.u16() else { return nil }
        var regions: [Region] = []
        regions.reserveCapacity(Int(regionCount))
        for _ in 0..<regionCount {
            var ids: [UInt16] = []
            for _ in 0..<4 {
                guard let id = reader.u16(), id == Self.none || Int(id) < names.count else { return nil }
                ids.append(id)
            }
            guard let west = reader.i32(), let south = reader.i32(), let east = reader.i32(), let north = reader.i32(), let ringCount = reader.u16() else { return nil }
            var rings: [[Int32]] = []
            rings.reserveCapacity(Int(ringCount))
            for _ in 0..<ringCount {
                guard let pointCount = reader.u16(), pointCount >= 1, var x = reader.i32(), var y = reader.i32() else { return nil }
                var ring: [Int32] = [x, y]
                ring.reserveCapacity(Int(pointCount) * 2)
                for _ in 1..<pointCount {
                    guard let dx = reader.i16(), let dy = reader.i16() else { return nil }
                    x += Int32(dx)
                    y += Int32(dy)
                    ring.append(x)
                    ring.append(y)
                }
                rings.append(ring)
            }
            regions.append(Region(names: ids, west: west, south: south, east: east, north: north, rings: rings))
        }
        guard reader.isAtEnd else { return nil }
        self.version = Int(version)
        self.names = names
        self.regions = regions
    }

    /// 그 자리의 행정구역. 단순화로 생긴 경계 틈에 떨어지면 약 40 m 옆을 한 번씩 더 본다.
    public func place(latitude: Double, longitude: Double) -> Place? {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        let x = (longitude / Self.quantum).rounded(), y = (latitude / Self.quantum).rounded()
        for (dx, dy) in [(0.0, 0.0), (40, 0), (-40, 0), (0, 40), (0, -40)] {
            if let found = region(x: x + dx, y: y + dy) { return place(found) }
        }
        return nil
    }

    private func region(x: Double, y: Double) -> Region? {
        guard let px = Int32(exactly: x), let py = Int32(exactly: y) else { return nil }
        return regions.first { $0.west <= px && px <= $0.east && $0.south <= py && py <= $0.north && Self.contains($0.rings, x: x, y: y) }
    }

    /// 짝홀 규칙: 바깥 고리와 구멍을 한꺼번에 센다.
    private static func contains(_ rings: [[Int32]], x: Double, y: Double) -> Bool {
        var inside = false
        for ring in rings {
            var index = 0
            while index + 3 < ring.count {
                let ax = Double(ring[index]), ay = Double(ring[index + 1]), bx = Double(ring[index + 2]), by = Double(ring[index + 3])
                if (ay > y) != (by > y), x < (bx - ax) * (y - ay) / (by - ay) + ax { inside.toggle() }
                index += 2
            }
        }
        return inside
    }

    private func place(_ region: Region) -> Place {
        let name = { (id: UInt16) -> String? in id == Self.none ? nil : names[Int(id)] }
        return Place(province: name(region.names[0]) ?? "", city: name(region.names[1]), district: name(region.names[2]), town: name(region.names[3]) ?? "")
    }

    private struct Reader {
        let data: [UInt8]
        var offset = 0
        init(data: Data) { self.data = Array(data) }
        var isAtEnd: Bool { offset == data.count }

        mutating func bytes(_ count: Int) -> [UInt8]? {
            guard count >= 0, offset + count <= data.count else { return nil }
            defer { offset += count }
            return Array(data[offset..<offset + count])
        }
        mutating func u8() -> UInt8? {
            guard offset < data.count else { return nil }
            defer { offset += 1 }
            return data[offset]
        }
        mutating func u16() -> UInt16? {
            guard offset + 2 <= data.count else { return nil }
            defer { offset += 2 }
            return UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
        }
        mutating func u32() -> UInt32? {
            guard offset + 4 <= data.count else { return nil }
            defer { offset += 4 }
            return UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
        }
        mutating func i16() -> Int16? { u16().map { Int16(bitPattern: $0) } }
        mutating func i32() -> Int32? { u32().map { Int32(bitPattern: $0) } }
    }
}
