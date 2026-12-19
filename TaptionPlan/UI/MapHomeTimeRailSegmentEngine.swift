import SwiftUI
import UIKit

/// 오른쪽 시간 레일에서 공통으로 보이는 대분류 모형이다. 제목과 아이콘은
/// 단일 JSON 분류표에서, 색상은 앱 공통 팔레트에서 읽는다.
struct MapHomeSidebarMajorCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String
    let hex: String

    var tint: Color {
        Color(hex: hex)
    }

    var stickmanAction: MapHomeStickmanAction {
        MapHomeStickmanActionResolver.action(for: id, label: title)
    }

    func localizedTitle(_ language: MapHomeLanguage) -> String {
        guard language == .english else { return title }
        switch id {
        case "activity": return UITextPack.translate(english: "Activity")
        case "work": return UITextPack.translate(english: "Work")
        case "study": return UITextPack.translate(english: "Study")
        case "hobby": return UITextPack.translate(english: "Hobby")
        case "sleep": return UITextPack.translate(english: "Sleep")
        case "movement": return UITextPack.translate(english: "Movement")
        case "eating": return UITextPack.translate(english: "Eating")
        case "exercise": return UITextPack.translate(english: "Exercise")
        case "health": return UITextPack.translate(english: "Health")
        case "shower": return UITextPack.translate(english: "Shower")
        case "housework": return UITextPack.translate(english: "Housework")
        case "unconfirmed": return UITextPack.translate(english: "Unconfirmed")
        default: return title
        }
    }

    static var all: [Self] {
        all(categoryColors: [:])
    }

    static func custom(_ category: MapUserActivityCategory) -> Self {
        Self(
            id: "custom:\(category.id.uuidString)",
            title: category.title,
            systemImage: category.systemImage,
            hex: category.hex
        )
    }

    static func all(categoryColors: [String: String] = [:]) -> [Self] {
        let catalog = Dictionary(
            uniqueKeysWithValues: RecordClassificationCatalog.categories.map {
                ($0.id, $0)
            }
        )
        return CanonicalCategoryPalette.orderedIDs.compactMap { id in
            guard let category = catalog[id] else { return nil }
            return Self(
                id: category.id,
                title: category.title,
                systemImage: category.systemImage,
                hex: categoryColors[category.id]
                    ?? MapHomePastelPalette.hex(category.id)
            )
        }
    }

    static func presentation(
        for categoryID: String,
        categoryColors: [String: String] = [:]
    ) -> Self {
        let values = all(categoryColors: categoryColors)
        return values.first { $0.id == categoryID }
            ?? values.first { $0.id == "activity" }
            ?? Self(
                id: "activity",
                title: "활동",
                systemImage: "sparkles",
                hex: categoryColors["activity"]
                    ?? MapHomePastelPalette.hex("activity")
            )
    }
}

/// A single, clipped automatic-record interval on the right-hand time rail.
/// Intervals use a half-open minute range so adjacent records never overlap.
struct MapHomeTimeRailSegment: Identifiable, Hashable {
    let id: String
    let startMinute: Int
    let endMinute: Int
    let categoryID: String
    let title: String
    let behavior: String?
    let sourceIDs: [UUID]
    /// 등록 지점 안에서 걸은 분. 대분류는 그 곳의 것이고 상세 활동과 애니메이션만 걷기다.
    var walkSpans: [Range<Int>] = []
    /// 여행 일정 상태. 기록 구간은 nil(TRP1110A09).
    var tripStatus: TripItemStatus?

    var sourceID: UUID? { sourceIDs.first }

    init(
        startMinute: Int,
        endMinute: Int,
        categoryID: String,
        title: String,
        behavior: String? = nil,
        sourceID: UUID? = nil,
        sourceIDs: [UUID] = []
    ) {
        self.startMinute = min(max(startMinute, 0), 1_440)
        self.endMinute = min(max(endMinute, 0), 1_440)
        self.categoryID = CanonicalCategoryPalette.orderedIDs.contains(categoryID)
            ? categoryID
            : "activity"
        self.title = title
        self.behavior = behavior
        self.sourceIDs = Array(
            Set(sourceIDs + (sourceID.map { [$0] } ?? []))
        ).sorted { $0.uuidString < $1.uuidString }
        id = [
            String(self.startMinute),
            String(self.endMinute),
            self.categoryID,
            self.behavior ?? "none",
            self.sourceIDs.map(\.uuidString).joined(separator: ","),
        ].joined(separator: "-")
    }

    static let wholeDayUnconfirmed = MapHomeTimeRailSegment(
        startMinute: 0,
        endMinute: 1_440,
        categoryID: "unconfirmed",
        title: "미확인"
    )
}

enum MapHomeUnconfirmedReviewPolicy {
    static func recentDates(asOf now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0...7).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }

    static func segments(
        from segments: [MapHomeTimeRailSegment],
        for date: Date,
        asOf now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [MapHomeTimeRailSegment] {
        let dayStart = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        guard dayStart <= today else { return [] }
        let latestMinute = dayStart == today
            ? min(1_440, max(0, Int(now.timeIntervalSince(dayStart) / 60)))
            : 1_440
        return segments
            .filter { $0.categoryID == "unconfirmed" && $0.startMinute < latestMinute }
            .map {
                MapHomeTimeRailSegment(
                    startMinute: $0.startMinute,
                    endMinute: min($0.endMinute, latestMinute),
                    categoryID: $0.categoryID,
                    title: $0.title,
                    behavior: $0.behavior,
                    sourceIDs: $0.sourceIDs
                )
            }
            .filter { $0.startMinute < $0.endMinute }
            .sorted {
                $0.startMinute == $1.startMinute
                    ? $0.endMinute < $1.endMinute
                    : $0.startMinute < $1.startMinute
            }
    }

    static func nextSegment(
        after confirmed: MapHomeTimeRailSegment,
        in candidates: [MapHomeTimeRailSegment]
    ) -> MapHomeTimeRailSegment? {
        let remaining = candidates.filter {
            $0.categoryID == "unconfirmed"
                && !($0.startMinute == confirmed.startMinute
                    && $0.endMinute == confirmed.endMinute)
        }.sorted { $0.startMinute < $1.startMinute }
        return remaining.first { $0.startMinute >= confirmed.endMinute }
            ?? remaining.first
    }

    static func reviewTargets(
        from segments: [MapHomeTimeRailSegment],
        focusingOn focusedSegment: MapHomeTimeRailSegment?,
        for date: Date,
        asOf now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [MapHomeTimeRailSegment] {
        let candidates = focusedSegment.map { [$0] } ?? segments
        return Self.segments(
            from: candidates,
            for: date,
            asOf: now,
            calendar: calendar
        )
    }

    static func visibleReviewTargets(
        from segments: [MapHomeTimeRailSegment],
        in window: ClosedRange<Int>,
        for date: Date,
        asOf now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [MapHomeTimeRailSegment] {
        reviewTargets(
            from: segments,
            focusingOn: nil,
            for: date,
            asOf: now,
            calendar: calendar
        ).filter {
            max($0.startMinute, window.lowerBound)
                < min($0.endMinute, window.upperBound)
        }
    }

    static func hasSegments(
        from segments: [MapHomeTimeRailSegment],
        for date: Date,
        asOf now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Bool {
        let dayStart = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        guard dayStart <= today else { return false }
        let latestMinute = dayStart == today
            ? min(1_440, max(0, Int(now.timeIntervalSince(dayStart) / 60)))
            : 1_440
        return segments.contains {
            $0.categoryID == "unconfirmed"
                && $0.startMinute < min($0.endMinute, latestMinute)
        }
    }

    static func midpointMinute(for segment: MapHomeTimeRailSegment) -> Int {
        (segment.startMinute + segment.endMinute) / 2
    }
}

/// Keeps the rail input immutable while a gesture is rendering. A prefix
/// maximum-end index avoids scanning off-screen records for every frame while
/// retaining long intervals that overlap the visible window.
struct MapHomeTimeSidebarRailSnapshot: Equatable, Sendable {
    static let empty = Self([])
    let source: [MapHomeTimeRailSegment]
    private let day: Date?
    private let segments: [MapHomeTimeRailSegment]
    private let maximumEnds: [Int]

    init(_ segments: [MapHomeTimeRailSegment], date: Date? = nil) {
        self.source = segments
        self.day = date.map { Calendar.current.startOfDay(for: $0) }
        let normalized = segments.sorted {
            if $0.startMinute != $1.startMinute {
                return $0.startMinute < $1.startMinute
            }
            if $0.endMinute != $1.endMinute {
                return $0.endMinute < $1.endMinute
            }
            return $0.id < $1.id
        }
        self.segments = normalized
        var maximumEnd = 0
        self.maximumEnds = normalized.map {
            maximumEnd = max(maximumEnd, $0.endMinute)
            return maximumEnd
        }
    }

    func frozenForDrag(on date: Date) -> Self {
        guard day == Calendar.current.startOfDay(for: date) else { return Self([], date: date) }
        return self
    }

    func displayed(on date: Date, dragging frozen: Self?) -> Self {
        let selected = Calendar.current.startOfDay(for: date)
        if let frozen, frozen.day == selected { return frozen }
        return day == nil || day == selected ? self : .empty
    }

    func visibleSegments(in window: ClosedRange<Int>) -> [MapHomeTimeRailSegment] {
        guard !segments.isEmpty else { return [] }
        var index = firstPotentialIndex(after: window.lowerBound)

        var visible: [MapHomeTimeRailSegment] = []
        while index < segments.count {
            let segment = segments[index]
            guard segment.startMinute < window.upperBound else { break }
            if segment.endMinute > window.lowerBound {
                visible.append(segment)
            }
            index += 1
        }
        return visible
    }

    private func firstPotentialIndex(after minute: Int) -> Int {
        var lower = 0
        var upper = maximumEnds.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if maximumEnds[middle] > minute {
                upper = middle
            } else {
                lower = middle + 1
            }
        }
        return lower
    }
}

/// Produces one winning automatic category for every minute in a day.  It
/// derives a presentation copy only; source records remain untouched.
enum MapHomeTimeRailSegmentEngine {
    private struct SegmentAccumulator {
        let startMinute: Int
        var endMinute: Int
        let categoryID: String
        let title: String
        let behavior: String?
        let mergeKey: String
        var sourceIDs: Set<UUID>

        init(_ segment: MapHomeTimeRailSegment) {
            startMinute = segment.startMinute
            endMinute = segment.endMinute
            categoryID = segment.categoryID
            title = segment.title
            behavior = segment.behavior
            mergeKey = MapHomeTimeRailSegmentEngine.mergeKey(for: segment)
            sourceIDs = Set(segment.sourceIDs)
        }

        mutating func append(_ segment: MapHomeTimeRailSegment) {
            endMinute = segment.endMinute
            sourceIDs.formUnion(segment.sourceIDs)
        }

        func segment() -> MapHomeTimeRailSegment {
            MapHomeTimeRailSegment(
                startMinute: startMinute,
                endMinute: endMinute,
                categoryID: categoryID,
                title: title,
                behavior: behavior,
                sourceIDs: Array(sourceIDs)
            )
        }
    }

    private struct Candidate {
        let startMinute: Int
        let endMinute: Int
        let categoryID: String
        let title: String
        let sourceID: UUID?
        let behavior: String?
        let phasePrecedence: Int
        let isUserOverride: Bool
        let isConfirmed: Bool
        let confidence: ConfidenceLevel
        let sourceRank: Int
        let startedAt: Date
        let createdAt: Date
        let tieBreaker: String
    }

    static func segments(
        from actuals: [ActualRecord],
        on date: Date,
        asOf: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [MapHomeTimeRailSegment] {
        makeSegments(
            actuals: actuals,
            travel: [],
            on: date,
            asOf: asOf,
            calendar: calendar
        )
    }

    /// Builds the same rail from automatic records plus inferred travel. The
    /// overload keeps existing callers source-compatible while letting the
    /// map show persisted subway/bus segments that have no ActualRecord.
    static func segments(
        from actuals: [ActualRecord],
        travel: [TravelSegment],
        on date: Date,
        asOf: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [MapHomeTimeRailSegment] {
        makeSegments(
            actuals: actuals,
            travel: travel,
            on: date,
            asOf: asOf,
            calendar: calendar
        )
    }

    private static func makeSegments(
        actuals: [ActualRecord],
        travel: [TravelSegment],
        on date: Date,
        asOf: Date,
        calendar: Calendar
    ) -> [MapHomeTimeRailSegment] {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
        else { return [.wholeDayUnconfirmed] }
        let day = TimeSpan(start: dayStart, end: dayEnd)
        let automaticActuals = AutomaticRecordTimelineEngine.activities(
            from: actuals,
            inside: day,
            asOf: asOf
        )
        let displayOverrides = actuals.filter {
            $0.source == .manual
                && $0.manuallyCorrected
                && $0.span(asOf: asOf).intersection(with: day) != nil
        }
        let actualCandidates = (automaticActuals + displayOverrides).compactMap { actual -> Candidate? in
            candidate(
                start: actual.span(asOf: asOf).start,
                end: actual.span(asOf: asOf).end,
                dayStart: dayStart,
                dayEnd: dayEnd,
                categoryID: RecordAnalysisCategoryPolicy.categoryID(for: actual),
                title: title(for: actual),
                sourceID: actual.id,
                behavior: movementBehavior(for: actual),
                phasePrecedence: RecordAnalysisCategoryPolicy.phase(
                    for: RecordAnalysisCategoryPolicy.categoryID(for: actual)
                ).precedence,
                isUserOverride: actual.source == .manual
                    && actual.manuallyCorrected,
                isConfirmed: actual.manuallyCorrected,
                confidence: actual.confidence,
                sourceRank: sourceRank(actual.source),
                startedAt: actual.startedAt,
                createdAt: actual.createdAt,
                tieBreaker: actual.id.uuidString
            )
        }
        let travelCandidates = travel.compactMap { segment -> Candidate? in
            candidate(
                start: segment.span.start,
                end: segment.span.end,
                dayStart: dayStart,
                dayEnd: dayEnd,
                categoryID: "movement",
                title: title(for: segment),
                sourceID: segment.id,
                behavior: segment.mode.rawValue,
                phasePrecedence: RecordAnalysisCategoryPolicy.phase(
                    for: "movement"
                ).precedence,
                isUserOverride: false,
                isConfirmed: segment.isConfirmed,
                confidence: segment.confidence,
                sourceRank: 8,
                startedAt: segment.span.start,
                createdAt: segment.span.start,
                tieBreaker: segment.id.uuidString
            )
        }
        let candidates = actualCandidates + travelCandidates

        let boundaries = Set(
            candidates.flatMap { [$0.startMinute, $0.endMinute] } + [0, 1_440]
        ).sorted()
        var startsByMinute = Array(repeating: [Int](), count: 1_441)
        for (index, candidate) in candidates.enumerated() {
            startsByMinute[candidate.startMinute].append(index)
        }
        var active: [Int] = []
        var result: [SegmentAccumulator] = []

        for (start, end) in zip(boundaries, boundaries.dropFirst()) where start < end {
            for candidateIndex in startsByMinute[start] {
                push(candidateIndex, into: &active, candidates: candidates)
            }
            while let candidateIndex = active.first,
                  candidates[candidateIndex].endMinute <= start {
                popHighest(from: &active, candidates: candidates)
            }
            let winner = active.first.map { candidates[$0] }
            let next = MapHomeTimeRailSegment(
                startMinute: start,
                endMinute: end,
                categoryID: winner?.categoryID ?? "unconfirmed",
                title: winner?.title ?? "미확인",
                behavior: winner?.behavior,
                sourceID: winner?.sourceID
            )
            append(next, to: &result)
        }
        let segments = labelingAlighting(result.map { $0.segment() })
        return segments.isEmpty ? [.wholeDayUnconfirmed] : segments
    }

    private static func candidate(
        start: Date,
        end: Date,
        dayStart: Date,
        dayEnd: Date,
        categoryID: String,
        title: String,
        sourceID: UUID,
        behavior: String?,
        phasePrecedence: Int,
        isUserOverride: Bool,
        isConfirmed: Bool,
        confidence: ConfidenceLevel,
        sourceRank: Int,
        startedAt: Date,
        createdAt: Date,
        tieBreaker: String
    ) -> Candidate? {
        let clippedStart = max(start, dayStart)
        let clippedEnd = min(end, dayEnd)
        guard clippedStart < clippedEnd else { return nil }
        let startMinute = minute(
            for: clippedStart,
            relativeTo: dayStart,
            rounding: .down
        )
        let endMinute = minute(
            for: clippedEnd,
            relativeTo: dayStart,
            rounding: .up
        )
        guard startMinute < endMinute else { return nil }
        return Candidate(
            startMinute: startMinute,
            endMinute: endMinute,
            categoryID: categoryID,
            title: title,
            sourceID: sourceID,
            behavior: behavior,
            phasePrecedence: phasePrecedence,
            isUserOverride: isUserOverride,
            isConfirmed: isConfirmed,
            confidence: confidence,
            sourceRank: sourceRank,
            startedAt: startedAt,
            createdAt: createdAt,
            tieBreaker: tieBreaker
        )
    }

    private static func title(for actual: ActualRecord) -> String {
        let categoryID = RecordAnalysisCategoryPolicy.categoryID(for: actual)
        if categoryID == "movement" {
            return MovementPresentation.title(for: actual)
        }
        // 휴대폰 근거로 잡은 수면은 화면에서도 「추정」으로 드러낸다(SLP1210A01).
        if categoryID == "sleep" {
            return SleepProvenance.displayTitle(for: actual)
        }
        return actual.title
    }

    private static func title(for segment: TravelSegment) -> String {
        AppLanguagePreference.text(korean: "\(MovementPresentation.title(for: segment.mode)) 탑승", english: "\(MovementPresentation.englishTitle(for: segment.mode)) ride")
    }

    private static func movementBehavior(for actual: ActualRecord) -> String? {
        guard RecordAnalysisCategoryPolicy.categoryID(for: actual) == "movement"
        else { return actual.behavior }
        return MovementPresentation.mode(for: actual)?.rawValue
            ?? actual.behavior
            ?? actual.title
    }

    static func segment(
        at minute: Int,
        in segments: [MapHomeTimeRailSegment]
    ) -> MapHomeTimeRailSegment? {
        let resolved = min(max(minute, 0), 1_439)
        return segments.first {
            $0.startMinute <= resolved && resolved < $0.endMinute
        }
    }

    private static func minute(
        for date: Date,
        relativeTo dayStart: Date,
        rounding: FloatingPointRoundingRule
    ) -> Int {
        let raw = date.timeIntervalSince(dayStart) / 60
        return min(1_440, max(0, Int(raw.rounded(rounding))))
    }

    private static func append(
        _ segment: MapHomeTimeRailSegment,
        to result: inout [SegmentAccumulator]
    ) {
        if let previous = result.last,
           previous.endMinute == segment.startMinute,
           previous.mergeKey == mergeKey(for: segment) {
            result[result.count - 1].append(segment)
        } else {
            result.append(SegmentAccumulator(segment))
        }
    }

    private static func mergeKey(
        for segment: MapHomeTimeRailSegment
    ) -> String {
        switch segment.categoryID {
        case "movement":
            return "movement:\(segment.behavior ?? segment.title)"
        case "activity" where segment.behavior == nil:
            return "activity:\(segment.title.lowercased())"
        case "work" where segment.behavior == StationaryContextKind.meeting.rawValue:
            // 회의가 앞뒤 업무에 합쳐지면 업무 제목만 남아 보이지 않는다.
            return "work:meeting"
        default:
            return segment.categoryID
        }
    }

    private static func isHigherPriority(
        _ lhs: Candidate,
        than rhs: Candidate
    ) -> Bool {
        if lhs.isUserOverride != rhs.isUserOverride {
            return lhs.isUserOverride
        }
        if lhs.isConfirmed != rhs.isConfirmed {
            return lhs.isConfirmed
        }
        if lhs.phasePrecedence != rhs.phasePrecedence {
            return lhs.phasePrecedence > rhs.phasePrecedence
        }
        let lhsConfidence = confidenceRank(lhs.confidence)
        let rhsConfidence = confidenceRank(rhs.confidence)
        if lhsConfidence != rhsConfidence { return lhsConfidence > rhsConfidence }
        if lhs.sourceRank != rhs.sourceRank {
            return lhs.sourceRank > rhs.sourceRank
        }
        if lhs.startedAt != rhs.startedAt {
            return lhs.startedAt > rhs.startedAt
        }
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.tieBreaker > rhs.tieBreaker
    }

    private static func isHigherPriority(
        _ lhs: Int,
        than rhs: Int,
        candidates: [Candidate]
    ) -> Bool {
        let left = candidates[lhs]
        let right = candidates[rhs]
        if isHigherPriority(left, than: right) { return true }
        if isHigherPriority(right, than: left) { return false }
        return lhs < rhs
    }

    private static func push(
        _ candidateIndex: Int,
        into heap: inout [Int],
        candidates: [Candidate]
    ) {
        heap.append(candidateIndex)
        var child = heap.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard isHigherPriority(
                heap[child],
                than: heap[parent],
                candidates: candidates
            ) else { break }
            heap.swapAt(child, parent)
            child = parent
        }
    }

    private static func popHighest(
        from heap: inout [Int],
        candidates: [Candidate]
    ) {
        guard !heap.isEmpty else { return }
        guard heap.count > 1 else {
            heap.removeLast()
            return
        }
        heap[0] = heap.removeLast()
        var parent = 0
        while true {
            let left = parent * 2 + 1
            guard left < heap.count else { return }
            let right = left + 1
            let child = right < heap.count
                && isHigherPriority(
                    heap[right],
                    than: heap[left],
                    candidates: candidates
                )
                ? right
                : left
            guard isHigherPriority(
                heap[child],
                than: heap[parent],
                candidates: candidates
            ) else { return }
            heap.swapAt(parent, child)
            parent = child
        }
    }

    private static func confidenceRank(_ confidence: ConfidenceLevel) -> Int {
        switch confidence {
        case .high: 3
        case .medium: 2
        case .low: 1
        }
    }

    private static func sourceRank(_ source: ActualSource) -> Int {
        switch source {
        case .healthKit: 7
        case .appleWatch: 6
        case .location: 5
        case .motion: 4
        case .appUsage: 3
        case .media, .call: 2
        case .manual, .timer, .calendar, .photo: 0
        }
    }
}

/// Keeps high-frequency handle input independent from the rendered sidebar
/// state. The edge offset is calculated from elapsed time, not touch-event
/// count, so a 240 Hz stream cannot speed up automatic scrolling.
final class MapHomeTimeSidebarHandleDrag {
    private var baseState: MapHomeTimeSidebarNLEState?
    private var accumulatedEdgePoints: CGFloat = 0
    private var lastUptime: TimeInterval = 0

    func begin(
        with state: MapHomeTimeSidebarNLEState,
        nowUptime: TimeInterval
    ) {
        baseState = state
        accumulatedEdgePoints = 0
        lastUptime = nowUptime
    }

    func projectedState(
        locationY: CGFloat,
        trackHeight: CGFloat,
        verticalInset: CGFloat,
        maxMinute: Int,
        interactionMaxMinute: Int = MapHomeTimeSidebarMath.fullDayMinutes,
        nowUptime: TimeInterval
    ) -> MapHomeTimeSidebarNLEState? {
        guard let baseState, trackHeight > 0 else { return nil }

        let selectionMaxMinute = min(
            max(maxMinute, 0),
            MapHomeTimeSidebarMath.fullDayMinutes
        )
        let inputMaxMinute = min(
            max(interactionMaxMinute, selectionMaxMinute),
            MapHomeTimeSidebarMath.fullDayMinutes
        )

        let duration = min(
            max(baseState.visibleDurationMinutes, 60),
            MapHomeTimeSidebarMath.fullDayMinutes
        )
        let rawHandleY = locationY - verticalInset
        let edgeDirection: CGFloat
        if rawHandleY <= 0 {
            edgeDirection = -1
        } else if rawHandleY >= trackHeight {
            edgeDirection = 1
        } else {
            edgeDirection = 0
        }

        let elapsed = min(max(nowUptime - lastUptime, 0), 1.0 / 30.0)
        lastUptime = nowUptime
        accumulatedEdgePoints += edgeDirection
            * MapHomeTimeSidebarMath.edgeScrollPointsPerSecond
            * elapsed

        // Do not let a same-day rail auto-scroll past the selectable now
        // boundary. Without this clamp, dragging at the lower edge could
        // keep advancing through future blank minutes and look like an
        // accelerated sidebar scroll.
        let maximumStart = min(
            MapHomeTimeSidebarMath.maximumVisibleStart(
                durationMinutes: duration
            ),
            max(0, maxMinute - duration)
        )
        let pointsPerMinute = trackHeight / CGFloat(duration)
        let minimumOffset = CGFloat(-baseState.visibleStartMinute) * pointsPerMinute
        let maximumOffset = CGFloat(maximumStart - baseState.visibleStartMinute)
            * pointsPerMinute
        accumulatedEdgePoints = min(
            max(accumulatedEdgePoints, minimumOffset),
            maximumOffset
        )
        let edgeMinutes = Int(
            (accumulatedEdgePoints / trackHeight * CGFloat(duration)).rounded()
        )
        let localY = min(max(rawHandleY, 0), trackHeight)
        let localMinute = min(
            inputMaxMinute,
            baseState.visibleStartMinute + Int(
                (localY / trackHeight * CGFloat(duration)).rounded()
            )
        )

        return MapHomeTimeSidebarNLEState(
            selectedMinute: min(
                max(localMinute + edgeMinutes, 0),
                selectionMaxMinute
            ),
            visibleStartMinute: min(
                max(baseState.visibleStartMinute + edgeMinutes, 0),
                maximumStart
            ),
            visibleDurationMinutes: duration
        )
    }

    func reset() {
        baseState = nil
        accumulatedEdgePoints = 0
        lastUptime = 0
    }
}
