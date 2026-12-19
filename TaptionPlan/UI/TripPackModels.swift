import CryptoKit
import SeasonPackKit
import TaptionPlanStore
import TaptionPlanCore
import Foundation

/// 도시 팩(ARCH1120A01 2단계)의 앱 쪽 모델. 팩은 공용 자료라 개인 일정·지출·위치가 섞이지 않는다.
/// 내려받기는 시즌 팩 다운로더(`SeasonPackDownloader`)를 그대로 쓴다(카탈로그 항목의 `archive`가 같은 모양이다).
/// 모르는 카테고리는 목록에서 제외한다(시즌 팩의 「모르는 열쇠는 무시」 규칙과 같다).

struct TripPackItem: Decodable, Equatable, Identifiable, Sendable {
    var id: String
    var category: String
    var name: String
    var nameKo: String
    var area: String
    var address: String?
    var lat: Double
    var lng: Double
    var phone: String?
    var hours: String?
    var priceHint: String?
    var tags: [String]?
    var note: String
    var source: String
    var sourceURL: String?
    var checkedAt: String
    var checkedBy: String
    var photo: String?
}

struct TripPack: Decodable, Equatable, Sendable {
    var format: String
    var schema: Int
    var city: String
    var version: Int
    var items: [TripPackItem]
}

/// 팩이 선언하는 카테고리. 이 앱이 아는 것만 쓰고 나머지는 걸러 낸다.
enum TripPackCategory: String, CaseIterable, Sendable {
    case stay, restaurant, cafe, sight, shop, hospital, pharmacy, themepark, rentcar
    case busStop = "bus_stop", railStation = "rail_station", airport, port

    /// 여행 일정 칸 종류(`TripImportItem.Kind`의 raw 값).
    var itemKind: String {
        switch self {
        case .stay: "lodging"
        case .restaurant: "meal"
        case .cafe: "cafe"
        case .sight: "sight"
        case .shop: "shopping"
        case .themepark: "activity"
        case .hospital, .pharmacy, .rentcar: "other"
        case .busStop, .railStation, .airport, .port: "transfer"
        }
    }

    /// 병원·약국은 안전 정보라 확인일을 같이 보이고, 오래되면 「확인 필요」로 표시한다.
    var isSafetyInfo: Bool { self == .hospital || self == .pharmacy }
}

enum TripPackReader {
    static let supportedSchema = 1
    static let staleDays = 90
    static let maximumBytes = 4_000_000

    /// 모양이 다르거나 크면 nil. 좌표가 범위 밖이거나 모르는 카테고리인 항목만 빼고 나머지는 쓴다.
    static func decode(_ data: Data) -> TripPack? {
        guard data.count <= maximumBytes, var pack = try? JSONDecoder().decode(TripPack.self, from: data),
              pack.format == "bokki-trip-pack", pack.schema == supportedSchema, !pack.city.isEmpty else { return nil }
        var seen = Set<String>()
        pack.items = pack.items.filter { item in
            TripPackCategory(rawValue: item.category) != nil && (-90...90).contains(item.lat) && (-180...180).contains(item.lng)
                && !item.id.isEmpty && seen.insert(item.id).inserted
        }
        return pack.items.isEmpty ? nil : pack
    }

    /// 확인일이 90일을 넘었는가(병원·약국은 화면에 「오래된 정보 · 확인 필요」로 보인다).
    static func isStale(_ item: TripPackItem, now: Date = .now, calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        var utc = calendar; utc.timeZone = .gmt
        let parts = item.checkedAt.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let checked = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return true }
        return now.timeIntervalSince(checked) > Double(staleDays) * 86_400
    }

    /// 카테고리·문구로 거른다(순수 함수라 시험하기 쉽다).
    static func filter(_ items: [TripPackItem], category: TripPackCategory? = nil, query: String = "") -> [TripPackItem] {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        return items.filter { item in
            if let category, item.category != category.rawValue { return false }
            guard !text.isEmpty else { return true }
            return ([item.name, item.nameKo, item.area] + (item.tags ?? [])).contains { $0.lowercased().contains(text) }
        }
    }
}

/// 팩 항목 → 일정 칸에 넣을 값. 이름·좌표는 칸이 가져가므로 팩이 사라져도 칸은 남는다.
struct TripPackPlacement: Equatable {
    var kind: String
    var title: String
    var place: TravelItemPlace
    var note: String
    var source: String
    var packID: String
    var city: String
    var itemID: String
    var externalLink: String?

    static func make(_ item: TripPackItem, in pack: TripPack) -> TripPackPlacement? {
        guard let category = TripPackCategory(rawValue: item.category) else { return nil }
        return TripPackPlacement(
            kind: category.itemKind, title: item.nameKo, place: TravelItemPlace(name: item.nameKo, latitude: item.lat, longitude: item.lng),
            note: item.note, source: "pack", packID: "\(pack.city).v\(pack.version)", city: pack.city, itemID: item.id, externalLink: item.sourceURL.flatMap { TravelWikiPhoto.pageURL($0)?.absoluteString })
    }
}

extension TripPackPlacement {
    var reference: TravelPackRef { TravelPackRef(city: city, packID: packID, itemID: itemID) }
}

/// 공용 목록에는 도시별 한 판만 둔다. 서버가 지정한 임의 경로는 받지 않는다.
struct TripPackCatalog: Decodable, Sendable {
    struct Entry: Decodable, Identifiable, Sendable {
        let city: String
        let version: Int
        let nameKo: String
        let count: Int
        let archive: SeasonPackIndex.Archive
        var id: String { city }
        var download: SeasonPackIndex.Entry { .init(id: city, version: version, archive: archive) }

        var valid: Bool {
            city.range(of: #"^[a-z0-9][a-z0-9-]{1,39}\z"#, options: .regularExpression) != nil &&
            (1...Int(Int32.max)).contains(version) && count > 0 && count <= 40_000 &&
            !nameKo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && nameKo.count <= 80 &&
            archive.key == "packs/trip/\(city)/\(version)/items.json" &&
            (1...TripPackReader.maximumBytes).contains(archive.bytes) &&
            archive.sha256.utf8.count == 64 && archive.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }

        func verified(_ data: Data) -> TripPack? {
            guard valid, data.count == archive.bytes,
                  SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == archive.sha256,
                  let pack = TripPackReader.decode(data), pack.city == city, pack.version == version,
                  pack.items.count <= count else { return nil }
            return pack
        }
    }

    let format: String
    let schema: Int
    let packs: [Entry]
    static let limit = 256 * 1024

    static func decode(_ data: Data) -> [Entry]? {
        guard data.count <= limit, let index = try? JSONDecoder().decode(Self.self, from: data),
              index.format == "bokki-trip-packs", index.schema == 1, index.packs.count <= 200,
              Set(index.packs.map(\.city)).count == index.packs.count,
              index.packs.allSatisfy(\.valid) else { return nil }
        return index.packs
    }
}

actor TripPackLibrary {
    static let shared = TripPackLibrary(root: URL.cachesDirectory.appendingPathComponent("TripPacks", isDirectory: true))
    private let root: URL
    private var busy = Set<String>()
    init(root: URL) { self.root = root }

    func catalog() async -> (entries: [TripPackCatalog.Entry], offline: Bool) {
        let file = root.appendingPathComponent("index.json")
        if let url = TripRelay.url("/public/assets/packs/trip/index.json"),
           case .success(let data) = await TripHTTP.read(.timed(url, timeout: 8), limit: TripPackCatalog.limit),
           let entries = TripPackCatalog.decode(data), !Task.isCancelled {
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return (entries, false)
        }
        let saved = (try? Data(contentsOf: file)).flatMap(TripPackCatalog.decode)
        return (saved ?? [], true)
    }

    func load(_ entry: TripPackCatalog.Entry, engine: (any SeasonPackDownloadEngine)?) async -> TripPack? {
        guard entry.valid, !Task.isCancelled, busy.insert(entry.city).inserted else { return nil }
        defer { busy.remove(entry.city) }
        let file = root.appendingPathComponent(entry.city + ".json")
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size == entry.archive.bytes,
           let data = try? Data(contentsOf: file), let cached = entry.verified(data) { return cached }
        guard let engine else { return nil }
        let downloader = SeasonPackDownloader(
            directory: root.appendingPathComponent("downloads", isDirectory: true), engine: engine,
            urlForKey: { TripRelay.url("/public/assets/\($0)") },
            allowsLargeDownload: { OfflineVectorNetworkStatus.shared.current.allowsCaching }
        )
        guard case .ready(let path) = await downloader.ensure(entry.download) else { return nil }
        guard !Task.isCancelled, let data = try? Data(contentsOf: path), let pack = entry.verified(data) else { return nil }
        do {
            try data.write(to: file, options: .atomic)
            downloader.finish(entry.download)
        } catch { return pack }
        return pack
    }
}

/// 선택한 날짜에서 기존 일정은 그대로 두고 15분 단위로 빈 구간을 찾는다.
struct TripPackSlot: Equatable {
    let day: String
    let start: Int
    let duration: Int

    static func first(day: String, kind: String, blocks: [TravelPlanTableModel.Block], now: Int?) -> Self? {
        let duration = TravelQuickEntry.defaultDuration(kind: kind)
        let step = TravelQuickEntry.step
        func rounded(_ value: Int) -> Int { (min(1440, max(0, value)) + step - 1) / step * step }
        var start = rounded(now ?? 540)
        for block in blocks.sorted(by: { $0.startMinute < $1.startMinute }) where !block.isCancelled {
            if start + duration <= block.startMinute { break }
            if block.endMinute > start { start = rounded(block.endMinute) }
        }
        guard start + duration <= 1440 else { return nil }
        return Self(day: day, start: start, duration: duration)
    }
}

extension TripPackSlot {
    static func assemble(day: String, kinds: [String], blocks: [TravelPlanTableModel.Block], now: Int?) -> [Self]? {
        guard !kinds.isEmpty else { return nil }
        var cursor = now
        var result: [Self] = []
        for kind in kinds {
            guard let next = first(day: day, kind: kind, blocks: blocks, now: cursor) else { return nil }
            result.append(next)
            cursor = next.start + next.duration
        }
        return result
    }

    @MainActor
    static func apply(_ slots: [Self], current: (Int) -> [Self]?, save: (Int) async -> Bool) async -> Int {
        for index in slots.indices {
            guard !Task.isCancelled, current(index) == Array(slots[index...]), await save(index) else { return index }
        }
        return slots.count
    }
}

#if DEBUG && targetEnvironment(simulator)
enum SampleTripPack {
    static let data: Data = {
        let rows = ["가람 정원", "구름 카페", "노을 공원"].enumerated().map { index, title in
            #"{"id":"p\#(index)","category":"\#(index == 1 ? "cafe" : "sight")","name":"Sample","nameKo":"\#(title)","area":"예시구","lat":10,"lng":20,"note":"시험용","source":"seed","checkedAt":"2026-12-01","checkedBy":"test"}"#
        }
        return Data(#"{"format":"bokki-trip-pack","schema":1,"city":"sample","version":1,"items":[\#(rows.joined(separator: ","))]}"#.utf8)
    }()
    static var entry: TripPackCatalog.Entry {
        .init(city: "sample", version: 1, nameKo: "가상 도시", count: 3,
              archive: .init(key: "packs/trip/sample/1/items.json", bytes: data.count,
                             sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()))
    }
}
#endif
