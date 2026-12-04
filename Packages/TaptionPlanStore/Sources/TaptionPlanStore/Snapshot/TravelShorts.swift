import Foundation

/// 여행 사진 쇼츠에 넣을 사진 고르기와 길이(TSV1204A01, 대표 지시 2026-12-04).
///
/// 여기에는 사진 번호·찍은 시각·즐겨찾기·머문 곳 열쇠만 들어온다. 사진 내용이나 좌표는 보지 않는다.
public enum TravelShorts {
    public struct Photo: Equatable, Sendable {
        public var id: String
        public var takenAt: Date
        public var isFavorite: Bool
        /// 그 사진을 찍은 머묾·일정의 열쇠. 모르면 nil이고 한 시간 단위로 묶는다.
        public var placeKey: String?

        public init(id: String, takenAt: Date, isFavorite: Bool = false, placeKey: String? = nil) {
            self.id = id
            self.takenAt = takenAt
            self.isFavorite = isFavorite
            self.placeKey = placeKey
        }
    }

    /// 이 안에 이어 찍은 사진은 연사로 보고 한 장만 남긴다(초).
    public static let burstSeconds: TimeInterval = 20
    public static let defaultLimit = 24
    /// 쇼츠 전체 길이의 위아래(초)와 한 장이 보이는 시간의 위아래(초).
    public static let minimumSeconds = 6.0
    public static let maximumSeconds = 30.0
    public static let shortestPhotoSeconds = 0.6
    public static let longestPhotoSeconds = 2.5

    /// 추천 사진 번호(찍은 순서). 연사는 한 장으로 줄이고, 곳마다 돌아가며 한 장씩 뽑아 한곳에 몰리지 않게 한다.
    /// 즐겨찾기한 사진을 먼저 뽑는다.
    public static func recommended(_ photos: [Photo], limit: Int = defaultLimit) -> [String] {
        guard limit > 0 else { return [] }
        let ordered = photos.sorted { $0.takenAt == $1.takenAt ? $0.id < $1.id : $0.takenAt < $1.takenAt }
        let kept = withoutBursts(ordered)
        // 같은 곳이 이어지는 동안을 한 묶음으로. 다시 들르면 새 묶음이다.
        var groups: [[Photo]] = []
        var lastKey: String?
        for photo in kept {
            let key = photo.placeKey ?? "t:\(Int((photo.takenAt.timeIntervalSince1970 / 3_600).rounded(.down)))"
            if key == lastKey, !groups.isEmpty {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
                lastKey = key
            }
        }
        // 묶음 안에서는 즐겨찾기 먼저, 그다음 찍은 순서.
        var queues: [[Photo]] = groups.map { group in
            group.filter(\.isFavorite) + group.filter { !$0.isFavorite }
        }
        var picked: [Photo] = []
        var progressed = true
        while picked.count < limit, progressed {
            progressed = false
            for index in queues.indices where picked.count < limit && !queues[index].isEmpty {
                picked.append(queues[index].removeFirst())
                progressed = true
            }
        }
        picked.sort { $0.takenAt == $1.takenAt ? $0.id < $1.id : $0.takenAt < $1.takenAt }
        return picked.map(\.id)
    }

    /// 연사 묶음마다 한 장: 즐겨찾기가 있으면 그 첫 장, 없으면 가운데 장.
    static func withoutBursts(_ ordered: [Photo]) -> [Photo] {
        var result: [Photo] = []
        var burst: [Photo] = []
        func flush() {
            guard !burst.isEmpty else { return }
            result.append(burst.first(where: \.isFavorite) ?? burst[burst.count / 2])
            burst = []
        }
        for photo in ordered {
            if let last = burst.last, photo.takenAt.timeIntervalSince(last.takenAt) > burstSeconds { flush() }
            burst.append(photo)
        }
        flush()
        return result
    }

    /// 사진 한 장이 보이는 시간(초). 전체가 6~30초에 들도록 맞추되 한 장은 0.6~2.5초.
    public static func secondsPerPhoto(count: Int) -> Double {
        guard count > 0 else { return 0 }
        let total = min(max(Double(count) * 1.2, minimumSeconds), maximumSeconds)
        return min(max(total / Double(count), shortestPhotoSeconds), longestPhotoSeconds)
    }

    /// `second`에 보일 사진 차례와 그 사진 안에서의 진행(0...1). 끝난 뒤에는 마지막 사진의 1.
    public static func frame(atSecond second: Double, count: Int) -> (index: Int, progress: Double)? {
        guard count > 0 else { return nil }
        let each = secondsPerPhoto(count: count)
        let clamped = max(0, second)
        let index = Int(clamped / each)
        guard index < count else { return (count - 1, 1) }
        return (index, (clamped - Double(index) * each) / each)
    }
}
