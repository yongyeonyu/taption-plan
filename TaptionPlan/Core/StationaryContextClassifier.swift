import Foundation

/// 정지 구간을 하나의 "정지·휴식" 덩어리로 남기지 않고, 이미 모으고 있는
/// 장소·캘린더·시간 신호만으로 문맥 이름을 붙인다. 새 권한이나 새 수집은
/// 쓰지 않으며, 근거가 없으면 "머무름"으로 남긴다.
enum StationaryContextKind: String, Codable, CaseIterable, Sendable {
    case call
    case meeting
    case work
    case study
    case hobby
    case gymFacility
    case mealPlace
    case cafe
    case homeRest
    case housework
    case waiting
    case unknownStay

    var title: String {
        switch self {
        case .call: "통화"
        case .meeting: "회의"
        case .work: "근무"
        case .study: "수업·학습"
        case .hobby: "취미"
        case .gymFacility: "운동시설"
        case .mealPlace: "식사 장소"
        case .cafe: "카페"
        case .homeRest: "집에서 휴식"
        case .housework: "집안일"
        case .waiting: "대기"
        case .unknownStay: "머무름"
        }
    }

    /// 기록 화면의 공통 분류표에 있는 id 만 사용한다. 정지 구간은
    /// 모두 활동 줄에 남아야 하므로 "movement" 는 쓰지 않는다. 이동 종류로
    /// 두면 MovementDisplayEngine 이 앞뒤 이동과 겹친다고 보고 숨긴다.
    var categoryID: String {
        switch self {
        case .work, .meeting: "work"
        case .study: "study"
        case .hobby: "hobby"
        case .mealPlace: "food"
        case .cafe, .homeRest: "rest"
        case .gymFacility: "exercise"
        case .housework: "routine"
        case .call: "relationship"
        case .waiting, .unknownStay: "activity"
        }
    }

    var systemImage: String {
        switch self {
        case .call: "phone.fill"
        case .meeting: "person.3.fill"
        case .work: "briefcase.fill"
        case .study: "book.fill"
        case .hobby: "paintpalette.fill"
        case .gymFacility: "dumbbell.fill"
        case .mealPlace: "fork.knife"
        case .cafe: "cup.and.saucer.fill"
        case .homeRest: "house.fill"
        case .housework: "washer.fill"
        case .waiting: "hourglass"
        case .unknownStay: "questionmark.circle"
        }
    }
}

/// 문맥 종류와 경쟁하지 않고 따로 붙는 부가 신호.
enum StationaryContextModifier: String, Codable, CaseIterable, Sendable {
    case screenUse
    case mediaPlayback
    case onDesk
    case inPocket

    var label: String {
        switch self {
        case .screenUse: "화면 사용"
        case .mediaPlayback: "미디어 재생"
        case .onDesk: "책상 위"
        case .inPocket: "휴대 중"
        }
    }
}

struct StationaryContextInference: Codable, Hashable, Sendable {
    var kind: StationaryContextKind
    var modifiers: Set<StationaryContextModifier>
    var confidence: ConfidenceLevel
    var score: Double
    var evidence: [String]
    var modelVersion: String

    var title: String { kind.title }
}

/// 이미 보관 중이지만 iPhone 쪽에서 한 번도 읽지 않던 중력·가속 요약에서
/// 기기 자세를 파생한다. 새로 수집하는 값은 없다.
struct PhonePlacementSignal: Hashable, Sendable {
    var sampleCount: Int
    var flatRatio: Double
    var uprightRatio: Double
    var stillRatio: Double

    static let empty = PhonePlacementSignal(
        sampleCount: 0,
        flatRatio: 0,
        uprightRatio: 0,
        stillRatio: 0
    )

    static func make(from readings: [SensorReading]) -> PhonePlacementSignal {
        let gravities = readings.compactMap { $0.deviceMotion?.gravity }
        let deviations = readings.compactMap {
            $0.deviceMotionSummary?.userAccelerationStandardDeviationG
        }
        guard !gravities.isEmpty || !deviations.isEmpty else { return .empty }
        return PhonePlacementSignal(
            sampleCount: max(gravities.count, deviations.count),
            flatRatio: share(
                gravities.filter { abs($0.z) >= 0.94 }.count,
                of: gravities.count
            ),
            uprightRatio: share(
                gravities.filter { abs($0.z) <= 0.35 }.count,
                of: gravities.count
            ),
            stillRatio: share(
                deviations.filter { $0 < 0.005 }.count,
                of: deviations.count
            )
        )
    }

    /// 책상 위에 엎어 둔 상태. 회의 가중치와 `onDesk` 표시에 함께 쓴다.
    var isFlatOnDesk: Bool {
        sampleCount >= 3 && flatRatio >= 0.6 && stillRatio >= 0.7
    }

    /// 세워진 자세가 이어지면 몸에 지닌 것으로 본다.
    var isCarried: Bool {
        sampleCount >= 3 && uprightRatio >= 0.6 && flatRatio < 0.2
    }

    private static func share(_ count: Int, of total: Int) -> Double {
        total > 0 ? Double(count) / Double(total) : 0
    }
}

struct StationaryContextInput: Sendable {
    var stay: PlaceStay
    var placeKind: FrequentPlaceKind?
    var readings: [SensorReading] = []
    var calendarEvents: [CalendarRecord] = []
    /// 통화·미디어·화면 사용처럼 이미 만들어진 자동 기록.
    var actuals: [ActualRecord] = []
    var travel: [TravelSegment] = []
    var watchSummaries: [TaptionWatchSensorSummary] = []
    var watchAccelerationSamples: [TaptionWatchAccelerationSample] = []
    var calendar: Calendar = .autoupdatingCurrent
    var now: Date = .now
}

struct StationaryContextClassifier: Sendable {
    static let modelVersion = AutomaticModelVersion.context

    func classify(_ input: StationaryContextInput) -> StationaryContextInference {
        let stay = input.stay.span
        let placement = PhonePlacementSignal.make(
            from: input.readings.filter { stay.contains($0.timestamp) }
        )
        var candidates: [StationaryContextKind: (Double, [String])] = [:]
        func add(
            _ kind: StationaryContextKind,
            _ score: Double,
            _ evidence: String
        ) {
            var current = candidates[kind] ?? (0, [])
            current.0 += score
            current.1.append(evidence)
            candidates[kind] = current
        }

        // 1. CallKit 통화 기록만이 .high 까지 올라갈 수 있다.
        let callOverlap = overlap(
            with: stay,
            in: input.actuals.filter { $0.source == .call },
            asOf: input.now
        )
        if callOverlap >= 60, stay.duration > 0,
           callOverlap >= stay.duration * 0.5 {
            add(.call, 0.90, "CallKit 통화 기록")
        }

        // 2. 체류의 절반 이상을 덮는 캘린더 일정. 하루 종일 일정은 모든
        //    체류를 덮어 버리므로 회의 근거로 쓰지 않는다.
        if let event = coveringEvent(in: input.calendarEvents, stay: stay) {
            if containsMealWord(event.title) {
                add(.mealPlace, 0.74, "식사 일정 '\(event.title)'")
            } else {
                add(.meeting, 0.66, "캘린더 일정 '\(event.title)'")
                if (event.attendeeCount ?? 0) >= 2 {
                    add(.meeting, 0.14, "참석자 \(event.attendeeCount ?? 0)명")
                }
                if input.placeKind == .company {
                    add(.meeting, 0.20, "회사에서 진행")
                }
                if placement.isFlatOnDesk {
                    add(.meeting, 0.08, "기기를 책상에 둔 자세")
                }
            }
        }

        let placeName = input.stay.displayName.lowercased()
        if containsMealWord(placeName) {
            add(.mealPlace, 0.58, "장소 이름: 식사")
        } else if ["카페", "cafe", "coffee"].contains(where: placeName.contains) {
            add(.cafe, 0.55, "장소 이름: 카페")
        }

        // 3. 자주가는 곳 종류에서 오는 기본 문맥.
        switch input.placeKind {
        case .company:
            add(.work, 0.62, "자주가는 곳: 회사")
        case .school:
            add(.study, 0.62, "자주가는 곳: 학교")
        case .academy:
            add(.study, 0.62, "자주가는 곳: 학원")
        case .exercise:
            add(.gymFacility, 0.70, "자주가는 곳: 운동")
        case .restaurant:
            add(.mealPlace, 1.0, "자주가는 곳: 식당")
        case .home:
            add(.homeRest, 0.45, "자주가는 곳: 집")
        case .hobby:
            add(.hobby, 0.62, "자주가는 곳: 취미")
        case .custom:
            add(.unknownStay, 0.30, "자주가는 곳: 사용자 추가")
        case nil:
            break
        }
        // 시간대만으로 근무를 만들어 내지 않는다. 장소나 일정이 이미 근무를
        // 가리킬 때만 힘을 보탠다.
        if candidates[.work] != nil,
           isWeekdayWorkHours(stay: stay, calendar: input.calendar) {
            add(.work, 0.12, "평일 09–18시")
        }
        if stay.duration >= 90 * 60, let leader = leader(of: candidates) {
            add(leader, 0.08, "90분 이상 체류")
        }

        // 4. 휴대폰이 머문 동안 Watch의 손목 신호가 변하면 장소 문맥을
        // 세부 행동의 prior로 쓴다. 이동 구간은 장소보다 우선한다.
        let phoneIsStationary = isPhoneStationary(
            input.readings,
            travel: input.travel,
            stay: stay
        )
        let watchContextSignals = watchSignals(
            input.watchSummaries,
            rawSamples: input.watchAccelerationSamples,
            overlapping: stay
        )
        if phoneIsStationary {
            switch input.placeKind {
            case .home:
                let chores = HomeChorePattern.assess(input.readings, in: stay, calendar: input.calendar)
                // 표본 서너 개의 손목 움직임만으로는 집안일로 보지 않는다(HSW1114A01).
                if watchContextSignals.hasSustainedMotion, hasChoreMotion(input.watchAccelerationSamples, overlapping: stay) {
                    add(.housework, 0.55, "집에서 Apple Watch 가속도·손목 움직임")
                } else if let chores {
                    add(.housework, chores.score, chores.evidence)
                } else if isLowMotion(input.readings, stay: stay, placement: placement) {
                    add(.homeRest, 0.30, "집에서 움직임 거의 없음")
                }
            case .company:
                if let detail = watchContextSignals.bestBehavior {
                    add(
                        .work,
                        0.36,
                        "회사에서 Apple Watch \(detail.title) 감지"
                    )
                } else if watchContextSignals.hasSustainedMotion {
                    add(.work, 0.30, "회사에서 Apple Watch 손목 활동")
                }
            case .restaurant:
                if let detail = watchContextSignals.bestBehavior {
                    add(
                        .mealPlace,
                        0.36,
                        "식당에서 Apple Watch \(detail.title) 감지"
                    )
                } else if watchContextSignals.hasSustainedMotion {
                    add(.mealPlace, 0.30, "식당에서 Apple Watch 손목 활동")
                }
            default:
                break
            }
        }

        // 5. 이동과 이동 사이의 짧은 정지.
        if stay.duration < 15 * 60,
           abuts(input.travel, endingAt: stay.start),
           abuts(input.travel, startingAt: stay.end) {
            add(.waiting, 0.50, "이동 사이 정지")
        }

        // 6. 근거가 없으면 종류를 지어내지 않는다.
        if candidates.isEmpty {
            add(.unknownStay, 0.25, "장소 문맥 근거 부족")
        }

        let ranked = candidates.sorted {
            $0.value.0 == $1.value.0
                ? $0.key.rawValue < $1.key.rawValue
                : $0.value.0 > $1.value.0
        }
        let winner = ranked.first
            ?? (key: .unknownStay, value: (0.25, ["장소 문맥 근거 부족"]))
        let runnerUpScore = ranked.dropFirst().first?.value.0 ?? 0
        let margin = max(0, winner.value.0 - runnerUpScore)
        let score = min(
            1,
            min(1, winner.value.0) * (0.82 + min(0.18, margin))
        )
        // 통화만 .high 를 쓸 수 있다. 회의를 포함한 나머지는 점수와 무관하게
        // .medium 을 넘지 않는다.
        var confidence = ConfidenceLevel(score: score)
        if winner.key != .call, confidence == .high {
            confidence = .medium
        }
        return StationaryContextInference(
            kind: winner.key,
            modifiers: modifiers(for: input, stay: stay, placement: placement),
            confidence: confidence,
            score: score,
            evidence: Array(Set(winner.value.1)).sorted(),
            modelVersion: Self.modelVersion
        )
    }

    // MARK: - Modifiers

    private func modifiers(
        for input: StationaryContextInput,
        stay: TimeSpan,
        placement: PhonePlacementSignal
    ) -> Set<StationaryContextModifier> {
        var values: Set<StationaryContextModifier> = []
        let screenUse = overlap(
            with: stay,
            in: input.actuals.filter { $0.source == .appUsage },
            asOf: input.now
        )
        if stay.duration > 0, screenUse >= stay.duration * 0.35 {
            values.insert(.screenUse)
        }
        let media = overlap(
            with: stay,
            in: input.actuals.filter { $0.source == .media },
            asOf: input.now
        )
        if media >= 60 { values.insert(.mediaPlayback) }
        if placement.isFlatOnDesk { values.insert(.onDesk) }
        if placement.isCarried { values.insert(.inPocket) }
        return values
    }

    // MARK: - Signals

    private func overlap(
        with stay: TimeSpan,
        in actuals: [ActualRecord],
        asOf now: Date
    ) -> TimeInterval {
        actuals.reduce(0) { total, actual in
            total + (
                actual.span(asOf: now).intersection(with: stay)?.duration ?? 0
            )
        }
    }

    fileprivate func coveringEvent(
        in events: [CalendarRecord],
        stay: TimeSpan
    ) -> CalendarRecord? {
        guard stay.duration > 0 else { return nil }
        return events
            .filter { !$0.isAllDay && $0.isCancelled != true }
            .filter {
                ($0.span.intersection(with: stay)?.duration ?? 0)
                    >= stay.duration * 0.5
            }
            .max { lhs, rhs in
                let leftAttendees = lhs.attendeeCount ?? 0
                let rightAttendees = rhs.attendeeCount ?? 0
                if leftAttendees != rightAttendees {
                    return leftAttendees < rightAttendees
                }
                let leftOverlap = lhs.span.intersection(with: stay)?.duration ?? 0
                let rightOverlap = rhs.span.intersection(with: stay)?.duration ?? 0
                if leftOverlap != rightOverlap {
                    return leftOverlap < rightOverlap
                }
                if lhs.calendarID != rhs.calendarID {
                    return lhs.calendarID > rhs.calendarID
                }
                if lhs.id != rhs.id { return lhs.id > rhs.id }
                return lhs.title > rhs.title
            }
    }

    private func isWeekdayWorkHours(stay: TimeSpan, calendar: Calendar) -> Bool {
        let middle = stay.start.addingTimeInterval(stay.duration / 2)
        let weekday = calendar.component(.weekday, from: middle)
        guard weekday != 1, weekday != 7 else { return false }
        let hour = calendar.component(.hour, from: middle)
        return hour >= 9 && hour < 18
    }

    /// D4(대표 결정 2026-11-24): 「저녁 회의」·「아침햇살 카페」는 식사가 아니다. 식사를 뜻하는 낱말이 있거나 짧은 제목에 때 낱말이 홀로 있을 때만.
    static func containsMealWord(_ value: String) -> Bool {
        let text = value.lowercased()
        if ["회의", "미팅", "면담", "세미나", "발표", "워크숍", "meeting", "call", "standup", "review", "sync"].contains(where: text.contains) { return false }
        if ["식사", "식당", "밥", "점심 약속", "저녁 약속", "점심식사", "저녁식사", "아침식사", "점심 식사", "저녁 식사", "아침 식사", "회식", "브런치",
            "restaurant", "lunch", "dinner", "breakfast", "brunch"].contains(where: text.contains) { return true }
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).map(String.init)
        return words.count <= 3 && words.contains { ["아침", "점심", "저녁"].contains($0) }
    }

    fileprivate func containsMealWord(_ value: String) -> Bool { Self.containsMealWord(value) }

    private func isLowMotion(
        _ readings: [SensorReading],
        stay: TimeSpan,
        placement: PhonePlacementSignal
    ) -> Bool {
        let inside = readings.filter { stay.contains($0.timestamp) }
        guard !inside.isEmpty else { return placement.stillRatio >= 0.7 }
        let stationary = inside.filter { $0.motion == .stationary }.count
        return Double(stationary) / Double(inside.count) >= 0.7
            || placement.stillRatio >= 0.7
    }

    private func isPhoneStationary(
        _ readings: [SensorReading],
        travel: [TravelSegment],
        stay: TimeSpan
    ) -> Bool {
        guard !travel.contains(where: {
            $0.span.intersection(with: stay) != nil
        }) else { return false }
        let inside = readings.filter { stay.contains($0.timestamp) }
        guard !inside.isEmpty else { return true }
        let moving = inside.filter {
            $0.motion == .walking
                || $0.motion == .running
                || $0.motion == .cycling
        }.count
        return Double(moving) / Double(inside.count) < 0.25
    }

    private struct WatchContextSignals {
        var hasSustainedMotion = false
        var bestBehavior: WatchBehaviorKind?
        var bestScore = 0.0
    }

    private func watchSignals(
        _ summaries: [TaptionWatchSensorSummary],
        rawSamples: [TaptionWatchAccelerationSample],
        overlapping stay: TimeSpan
    ) -> WatchContextSignals {
        var result = WatchContextSignals()
        result.hasSustainedMotion = hasRawMotion(
            rawSamples,
            overlapping: stay
        )
        for summary in summaries {
            guard let overlap = TimeSpan(
                start: summary.startedAt,
                end: summary.endedAt
            ).intersection(with: stay), overlap.duration > 0 else {
                continue
            }
            if AppleWatchSensorActivityEngine.sustainedMotion(summary) {
                result.hasSustainedMotion = true
            }
            if let behavior = summary.behavior,
               (summary.behaviorConfidenceScore ?? 0.5) >= 0.55 {
                let score = overlap.duration
                    * max(0.25, summary.behaviorConfidenceScore ?? 0.5)
                if score > result.bestScore {
                    result.bestScore = score
                    result.bestBehavior = behavior
                }
            }
            for segment in summary.behaviorSegments ?? [] {
                guard let segmentOverlap = TimeSpan(
                    start: segment.startedAt,
                    end: segment.endedAt
                ).intersection(with: stay), segmentOverlap.duration > 0,
                segment.confidenceScore >= 0.55 else {
                    continue
                }
                let score = segmentOverlap.duration * segment.confidenceScore
                if score > result.bestScore {
                    result.bestScore = score
                    result.bestBehavior = segment.behavior
                }
            }
        }
        return result
    }

    /// 집안일로 볼 만큼의 손목 움직임: 표본 20개 이상이 5분 넘게 걸쳐 있고, 흔들림이 일반 기준(0.018)보다 큰 0.03 이상.
    private func hasChoreMotion(
        _ samples: [TaptionWatchAccelerationSample],
        overlapping stay: TimeSpan
    ) -> Bool {
        let inside = samples.filter { stay.contains($0.capturedAt) }.sorted { $0.capturedAt < $1.capturedAt }
        guard inside.count >= 20, let first = inside.first, let last = inside.last,
              last.capturedAt.timeIntervalSince(first.capturedAt) >= 5 * 60, stay.duration >= 15 * 60 else { return false }
        let magnitudes = inside.map { $0.acceleration.magnitude }
        let mean = magnitudes.reduce(0, +) / Double(magnitudes.count)
        let variance = magnitudes.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(magnitudes.count - 1)
        let changes = zip(magnitudes.dropFirst(), magnitudes).map { abs($0 - $1) }
        return sqrt(max(0, variance)) >= 0.03 || changes.reduce(0, +) / Double(changes.count) >= 0.03
    }

    private func hasRawMotion(
        _ samples: [TaptionWatchAccelerationSample],
        overlapping stay: TimeSpan
    ) -> Bool {
        let inside = samples.filter { stay.contains($0.capturedAt) }
        guard inside.count >= 3 else { return false }
        let magnitudes = inside.map { $0.acceleration.magnitude }
        let mean = magnitudes.reduce(0, +) / Double(magnitudes.count)
        let variance = magnitudes.reduce(0) {
            $0 + ($1 - mean) * ($1 - mean)
        } / Double(max(1, magnitudes.count - 1))
        let changes = zip(magnitudes.dropFirst(), magnitudes).map {
            abs($0 - $1)
        }
        let meanChange = changes.isEmpty
            ? 0
            : changes.reduce(0, +) / Double(changes.count)
        return sqrt(max(0, variance)) >= 0.018 || meanChange >= 0.018
    }

    private func abuts(
        _ travel: [TravelSegment],
        endingAt boundary: Date,
        tolerance: TimeInterval = 5 * 60
    ) -> Bool {
        travel.contains {
            abs($0.span.end.timeIntervalSince(boundary)) <= tolerance
        }
    }

    private func abuts(
        _ travel: [TravelSegment],
        startingAt boundary: Date,
        tolerance: TimeInterval = 5 * 60
    ) -> Bool {
        travel.contains {
            abs($0.span.start.timeIntervalSince(boundary)) <= tolerance
        }
    }

    private func leader(
        of candidates: [StationaryContextKind: (Double, [String])]
    ) -> StationaryContextKind? {
        candidates
            .sorted {
                $0.value.0 == $1.value.0
                    ? $0.key.rawValue < $1.key.rawValue
                    : $0.value.0 > $1.value.0
            }
            .first?
            .key
    }
}

/// 사용자가 설정에서 직접 맞춘 자주가는 곳의 중심과 반경.
struct FrequentPlaceAnchor: Hashable, Sendable {
    var point: GeoPoint
    var radiusMeters: Double
}

extension FrequentPlaceResolutionEngine {
    /// `kindsByPlaceKey` 와 짝이다. 체류를 이을지 정할 때 쓰는 중심과 반경은
    /// 사용자가 설정에서 맞춘 값 그대로이고, 여기서 새 거리를 만들지 않는다.
    func anchorsByPlaceKey(
        _ frequentPlaces: [FrequentPlace]
    ) -> [String: FrequentPlaceAnchor] {
        frequentPlaces.reduce(into: [String: FrequentPlaceAnchor]()) {
            values, place in
            guard let point = place.point else { return }
            values[place.stablePlaceKey] = FrequentPlaceAnchor(
                point: point,
                radiusMeters: place.radiusMeters
            )
        }
    }
}

/// 체류 하나를 문맥 기록 하나로 바꾼다. 자동 기록이므로 원본을 보존하고
/// 사용자 편집은 허용하지 않는다.
enum StationaryContextActualEngine {
    /// 장소 체류가 없는 정지 구간에 붙이는 키. 자주가는 곳과 겹치지 않는다.
    static let motionOnlyPlaceKey = "stationary-context-motion"

    /// 등록하지 않은 곳에는 사용자가 맞춘 반경이 없다. 층이 갈려 둘로 나뉜
    /// 자국이나 표본이 잠깐 빈 자국만 메우고, 그보다 벌어지면 잇지 않는다.
    static let unregisteredJoinTolerance: TimeInterval = 5 * 60

    /// 등록한 곳에서 위치가 한 점도 찍히지 않은 시간을 잇는 한계. 실내에서는
    /// GPS가 통째로 끊기므로 머문 것도 벗어난 것도 보이지 않는다. 그때는
    /// 이어 주되, 보이지 않는 하루를 통째로 지어내지는 않는다.
    static let unprovenJoinLimit: TimeInterval = 60 * 60

    /// 등록한 곳에서 이보다 짧게 비면 자리를 떠난 것으로 보지 않는다. 건물
    /// 안을 걸어 다닌 시간은 그 곳에 있는 것이다(WRK1029A01).
    static let indoorBreakTolerance: TimeInterval = 20 * 60

    /// 실내 GPS 흔들림은 설정 반경을 넘기 일쑤다. 잇기 판단에서만 이 바닥
    /// 반경을 쓰고, 자주가는 곳 판정 자체의 반경은 손대지 않는다.
    static let indoorDriftRadiusMeters: Double = 150

    /// 사이 시간의 위치·조각 중심 가운데 이만큼이 반경 안이면 머문 것이다.
    /// 흘러 나간 한두 점이 하루를 쪼개지 않게 한다.
    static let insideShareToJoin: Double = 0.7

    static func records(
        stays: [PlaceStay],
        placeKinds: [String: FrequentPlaceKind],
        placeAnchors: [String: FrequentPlaceAnchor] = [:],
        stationarySpans: [TimeSpan] = [],
        readings: [SensorReading] = [],
        calendarEvents allCalendarEvents: [CalendarRecord] = [],
        calendarTitleDetails: [String: CalendarTitleDetail] = [:],
        actuals: [ActualRecord] = [],
        travel: [TravelSegment] = [],
        watchSummaries: [TaptionWatchSensorSummary] = [],
        watchAccelerationSamples: [TaptionWatchAccelerationSample] = [],
        inside: TimeSpan,
        minimumDuration: TimeInterval = 5 * 60,
        calendar: Calendar = .autoupdatingCurrent,
        now: Date = .now
    ) -> [ActualRecord] {
        let classifier = StationaryContextClassifier()
        let calendarEvents = CalendarTitleClassification.counted(allCalendarEvents, stored: calendarTitleDetails)
        let records = contextStays(
            stays: stays,
            placeAnchors: placeAnchors,
            registeredKeys: Set(placeKinds.keys),
            readings: readings,
            stationarySpans: stationarySpans,
            explained: explainedSpans(calendarEvents, travel: travel),
            inside: inside,
            minimumDuration: minimumDuration
        )
        .flatMap { stay -> [PlaceStay] in
            let kind = placeKinds[stay.placeKey]
            let marked = calendarEvents.filter { event in
                guard !event.isAllDay, event.isCancelled != true else { return false }
                if kind == .company, !classifier.containsMealWord(event.title) { return true }
                return CalendarTitleClassification.detail(for: event.title, stored: calendarTitleDetails, at: kind) != nil
            }
            return splitting(stay, at: marked.map(\.span), minimumDuration: minimumDuration)
        }
        .map { stay in
            let inference = classifier.classify(
                StationaryContextInput(
                    stay: stay,
                    placeKind: placeKinds[stay.placeKey],
                    readings: readings,
                    calendarEvents: calendarEvents,
                    actuals: actuals,
                    travel: travel,
                    watchSummaries: watchSummaries,
                    watchAccelerationSamples: watchAccelerationSamples,
                    calendar: calendar,
                    now: now
                )
            )
            var evidence = inference.evidence
            evidence.append(contentsOf: StationaryContextModifier.allCases
                .filter { inference.modifiers.contains($0) }
                .map(\.label))
            // 통화는 일정보다 확실한 근거다. 일정 제목 분류는 그 밖의 체류에만 쓴다(CAL1103A01).
            let titled = inference.kind == .call ? nil : classifier.coveringEvent(in: calendarEvents, stay: stay.span).flatMap { event in
                CalendarTitleClassification.detail(for: event.title, stored: calendarTitleDetails, at: placeKinds[stay.placeKey])
            }
            evidence += [titled?.evidence, RestaurantRadiusEvidence.label(for: stay, placeKinds: placeKinds, anchors: placeAnchors)].compactMap { $0 }
            return ActualRecord(
                id: stableID(placeKey: stay.placeKey, span: stay.span),
                planID: nil,
                routineID: nil,
                title: titled?.detail.title ?? inference.kind.title,
                categoryID: titled?.categoryID ?? inference.kind.categoryID,
                startedAt: stay.span.start,
                endedAt: stay.span.end,
                source: .location,
                confidence: inference.confidence,
                createdAt: stay.span.start,
                behavior: titled?.detail.behavior ?? inference.kind.rawValue,
                evidence: evidence,
                modelVersion: inference.modelVersion
            )
        }
        return WorkBreakPattern.splitting(records, readings: readings, asOf: now)
    }

    /// 체류를 일정 경계에서 나눠 일정 시간만 회의·상세활동으로 판정되게 한다(HWK1103A01).
    /// 최소 길이보다 짧은 일정은 무시하고, 짧게 남는 조각은 옆 조각에 붙인다.
    private static func splitting(_ stay: PlaceStay, at events: [TimeSpan], minimumDuration: TimeInterval) -> [PlaceStay] {
        let meetings = ActualIntervalMergeEngine.union(events.compactMap { $0.intersection(with: stay.span) })
            .filter { $0.duration >= minimumDuration }
        guard !meetings.isEmpty else { return [stay] }
        var spans: [TimeSpan] = []
        var cursor = stay.span.start
        for meeting in meetings {
            let isShortGap = meeting.start.timeIntervalSince(cursor) < minimumDuration
            if !isShortGap { spans.append(TimeSpan(start: cursor, end: meeting.start)) }
            spans.append(TimeSpan(start: isShortGap ? cursor : meeting.start, end: meeting.end))
            cursor = meeting.end
        }
        if stay.span.end.timeIntervalSince(cursor) >= minimumDuration {
            spans.append(TimeSpan(start: cursor, end: stay.span.end))
        } else if let last = spans.popLast() {
            spans.append(TimeSpan(start: last.start, end: stay.span.end))
        }
        return spans.map { span in
            var piece = stay
            piece.span = span
            return piece
        }
    }

    /// 돌아온 지 얼마 안 돼 체류가 아직 생기지 않은 마지막 위치들. 모두 등록 장소 반경 안이면 그 곳의 조각으로 본다(CAL1111A02). 같은 곳의 앞 체류와
    /// 이어져야만 기록이 되고 원본 체류는 바꾸지 않는다. 반경이 겹치면(식당 옆 회사) 표본마다 가장 가까운 곳으로 보고, 곳이 바뀌면 나눈다(RST1124A01).
    private static func ongoingTail(
        after stays: [PlaceStay],
        readings: [SensorReading],
        anchors: [String: FrequentPlaceAnchor],
        registeredKeys: Set<String>,
        inside: TimeSpan
    ) -> [PlaceStay] {
        guard let last = stays.last else { return [] }
        let tail = readings
            .filter { $0.timestamp > last.span.end && inside.contains($0.timestamp) }
            .compactMap { reading -> (Date, GeoPoint)? in
                guard let point = reading.point, (0...50).contains(point.horizontalAccuracy) else { return nil }
                return (reading.timestamp, point)
            }
            .sorted { $0.0 < $1.0 }
        let registered = anchors.filter { registeredKeys.contains($0.key) }.sorted { $0.key < $1.key }
        let keys = tail.map { sample in
            registered.filter { !outside(sample.1, $0.value) }.min { distanceMeters(sample.1, $0.value.point) < distanceMeters(sample.1, $1.value.point) }?.key
        }
        guard tail.count >= 2, !keys.contains(nil) else { return [] }
        var runs: [(key: String, from: Int, to: Int)] = []
        for (index, key) in keys.enumerated() {
            if let run = runs.last, run.key == key { runs[runs.count - 1].to = index } else { runs.append((key!, index, index)) }
        }
        return runs.filter { $0.to > $0.from }.map { run in
            let name = stays.last { $0.placeKey == run.key }?.displayName ?? run.key
            return PlaceStay(placeKey: run.key, displayName: name, span: TimeSpan(start: tail[run.from].0, end: tail[run.to].0), confidence: .low, point: tail[run.from].1)
        }
    }

    /// 위치가 끊긴 체류 사이를 일정으로 이어도 되는 시간: 종일·취소 아닌 일정 가운데 차·대중교통 이동과 겹치지 않는 부분.
    private static func explainedSpans(_ events: [CalendarRecord], travel: [TravelSegment]) -> [TimeSpan] {
        let rides = travel.filter { ![.walking, .running].contains($0.mode) }.map(\.span)
        return events
            .filter { !$0.isAllDay && $0.isCancelled != true }
            .flatMap { ActualIntervalMergeEngine.subtracting(rides, from: $0.span) }
    }

    private static func contextStays(
        stays: [PlaceStay],
        placeAnchors: [String: FrequentPlaceAnchor],
        registeredKeys: Set<String>,
        readings: [SensorReading],
        stationarySpans: [TimeSpan],
        explained: [TimeSpan] = [],
        inside: TimeSpan,
        minimumDuration: TimeInterval
    ) -> [PlaceStay] {
        let clipped = stays.compactMap { stay -> PlaceStay? in
            guard let span = stay.span.intersection(with: inside) else {
                return nil
            }
            var value = stay
            value.span = span
            return value
        }
        .sorted { $0.span.start < $1.span.start }
        let withTail = clipped + ongoingTail(after: clipped, readings: readings, anchors: placeAnchors, registeredKeys: registeredKeys, inside: inside)
        // 짧은 체류를 먼저 버리면 이어 붙일 조각까지 사라진다. 잇고 난 뒤에
        // 재어야 한 곳에 오래 있었다는 사실이 그대로 남는다.
        let placed = joiningContinuousStays(
            withTail,
            anchors: placeAnchors,
            registeredKeys: registeredKeys,
            readings: readings,
            explained: explained
        )
        .filter { $0.span.duration >= minimumDuration }
        let covered = ActualIntervalMergeEngine.union(placed.map(\.span))
        let uncovered = ActualIntervalMergeEngine.union(
            stationarySpans.compactMap { $0.intersection(with: inside) },
            mergeGap: 60
        )
        .flatMap { ActualIntervalMergeEngine.subtracting(covered, from: $0) }
        .filter { $0.duration >= minimumDuration }
        // 위치 기록이 하나도 없는 정지 구간(위치를 끈 시간)은 머무름으로 지어내지 않고 미확인으로 둔다(SLP1110A01).
        // 위치가 붙은 표본만 근거로 친다. 기압·동작만 있는 표본은 위치를 끈 밤에도 남는다(REV1110A03).
        .filter { span in readings.contains { $0.point != nil && span.contains($0.timestamp) } }
        .map {
            PlaceStay(
                placeKey: motionOnlyPlaceKey,
                displayName: "정지 구간",
                span: $0,
                confidence: .low
            )
        }
        return (placed + uncovered).sorted { $0.span.start < $1.span.start }
    }

    /// 등록해 둔 곳 안에 계속 있었다면 시간표도 한 줄이어야 한다. 층이
    /// 바뀌어도, 자리를 떠나 건물 안을 걸어 다녀도 그 곳을 벗어난 것이 아니다.
    /// 사이 시간의 위치가 대부분 반경 밖이면 그때는 나갔다 온 것이라 잇지
    /// 않는다 — 그래야 출근·퇴근과 일과 고리가 뜻을 잃지 않는다.
    /// 이름표를 받지 못한 조각도 중심이 반경 안이면 같은 곳의 조각이다.
    private static func joiningContinuousStays(
        _ stays: [PlaceStay],
        anchors: [String: FrequentPlaceAnchor],
        registeredKeys: Set<String>,
        readings: [SensorReading],
        explained: [TimeSpan] = []
    ) -> [PlaceStay] {
        guard stays.count > 1 else { return stays }
        let located = readings
            .filter {
                RouteTimelineTimestamp.isValid($0.timestamp)
                    && $0.point != nil
            }
            .sorted { $0.timestamp < $1.timestamp }
        func joinKey(_ stay: PlaceStay) -> String {
            anchorKey(for: stay, anchors: anchors, registeredKeys: registeredKeys)
                ?? stay.placeKey
        }
        var result: [PlaceStay] = []
        for stay in stays {
            let key = joinKey(stay)
            guard let hostIndex = result.lastIndex(where: {
                joinKey($0) == key
            }), stayedThrough(
                between: result[hostIndex],
                and: stay,
                passing: Array(result[(hostIndex + 1)...]),
                placeKey: key,
                anchor: anchors[key],
                registeredKeys: registeredKeys,
                readings: located,
                explained: explained
            ) else {
                result.append(stay)
                continue
            }
            // 사이에 낀 조각은 이어진 구간이 덮어야 한다. 그 조각이 더 늦게
            // 끝났다면 거기까지 늘려야 시간을 잃지 않는다. 원본 체류는
            // snapshot.places 에 그대로 남아 근거를 잃지 않는다.
            let ends = result[hostIndex...].map(\.span.end) + [stay.span.end]
            result[hostIndex].span = TimeSpan(
                start: result[hostIndex].span.start,
                end: ends.max() ?? stay.span.end
            )
            // 앞 조각이 이름표를 못 받았어도 이어진 체류는 등록된 곳이다.
            if result[hostIndex].placeKey != key, stay.placeKey == key {
                result[hostIndex].placeKey = key
                result[hostIndex].displayName = stay.displayName
            }
            result.removeSubrange((hostIndex + 1)...)
        }
        return result
    }

    /// 등록된 조각은 제 키, 이름표 없는 조각은 중심이 들어가는 등록된 곳의
    /// 키. 걷기 조각은 어디에도 붙이지 않는다.
    private static func anchorKey(
        for stay: PlaceStay,
        anchors: [String: FrequentPlaceAnchor],
        registeredKeys: Set<String>
    ) -> String? {
        if registeredKeys.contains(stay.placeKey) { return stay.placeKey }
        guard !stay.isWalkingLocation, let point = stay.point else {
            return nil
        }
        return anchors
            .filter {
                registeredKeys.contains($0.key) && !outside(point, $0.value)
            }
            .min { lhs, rhs in
                distanceMeters(point, lhs.value.point)
                    < distanceMeters(point, rhs.value.point)
            }?
            .key
    }

    /// 두 체류 사이에 그 곳을 벗어난 자취가 없는지 본다.
    private static func stayedThrough(
        between host: PlaceStay,
        and next: PlaceStay,
        passing: [PlaceStay],
        placeKey: String,
        anchor: FrequentPlaceAnchor?,
        registeredKeys: Set<String>,
        readings: [SensorReading],
        explained: [TimeSpan] = []
    ) -> Bool {
        // 사이에 다른 등록된 곳에 머문 자국이 있으면 그리로 옮겨 간 것이다.
        if passing.contains(where: {
            $0.placeKey != placeKey && registeredKeys.contains($0.placeKey)
        }) {
            return false
        }
        let gap = TimeSpan(
            start: host.span.end,
            end: max(host.span.end, next.span.start)
        )
        guard let anchor else {
            return passing.isEmpty
                && gap.duration <= unregisteredJoinTolerance
        }
        // 잠깐 빈 시간은 건물 안을 걸은 것이다. 걷기 조각은 세지 않는다.
        if gap.duration <= indoorBreakTolerance { return true }
        let pieces = passing.filter { !$0.isWalkingLocation }
        let sampled = readings.filter { gap.contains($0.timestamp) }
        let points = pieces.compactMap(\.point) + sampled.compactMap(\.point)
        guard !points.isEmpty else {
            // 위치가 한 점도 없는 동안 일정이 있었으면 그 시간은 그 곳에 있던 것으로 본다(CAL1111A02: 회사 회의 중 실내에서 GPS가 끊김).
            let unexplained = ActualIntervalMergeEngine.subtracting(explained, from: gap).map(\.duration).reduce(0, +)
            return unexplained <= unprovenJoinLimit
        }
        // 반경 안에서 찍힌 위치가 대부분이면 얼마나 벌어졌든 머문 것이다.
        // 점심을 먹으러 건물 안을 돌아다닌 시간이 여기에 들어온다.
        let inside = points.filter { !outside($0, anchor) }.count
        return Double(inside) >= Double(points.count) * insideShareToJoin
    }

    /// 잇기 판단의 반경. 실내 흔들림을 받아 주되 설정 반경보다 좁히지 않는다.
    private static func outside(
        _ point: GeoPoint?,
        _ anchor: FrequentPlaceAnchor
    ) -> Bool {
        guard let point else { return false }
        return distanceMeters(point, anchor.point)
            > max(anchor.radiusMeters, indoorDriftRadiusMeters)
    }

    /// 문맥 기록이 덮은 구간의 옛 "정지·휴식" 기록을 같은 갱신에서 걷어낸다.
    static func suppressingStationaryMotion(
        _ actuals: [ActualRecord],
        coveredBy contextRecords: [ActualRecord],
        asOf now: Date
    ) -> [ActualRecord] {
        guard !contextRecords.isEmpty else { return actuals }
        return actuals.filter { actual in
            guard actual.source == .motion,
                  actual.behavior == MotionKind.stationary.rawValue else {
                return true
            }
            let span = actual.span(asOf: now)
            return !contextRecords.contains { context in
                guard let overlap = context.span(asOf: now)
                        .intersection(with: span) else { return false }
                return overlap.duration >= min(span.duration * 0.5, 30)
            }
        }
    }

    /// SensorFusion 의 자동 기록과 같은 방식으로 안정된 식별자를 만든다.
    private static func stableID(placeKey: String, span: TimeSpan) -> UUID {
        let key = [
            placeKey,
            String(Int(span.start.timeIntervalSinceReferenceDate.rounded())),
            String(Int(span.end.timeIntervalSinceReferenceDate.rounded())),
        ].joined(separator: "|")
        return StableRecordID.goldenMixedFNV(key)
    }
}

/// 등록 식당의 반경 안에서 센서 위치가 연속으로 관측된 구간만 식사로
/// 투영한다. 장소 체류 감지의 기본 반경(70m)과 등록 식당 반경이 달라도
/// 식당 기준을 그대로 적용하기 위해 원본 위치 표본을 직접 읽는다.
enum RestaurantMealActualEngine {
    static let modelVersion = AutomaticModelVersion.restaurantMeal
    /// 관측 10분이면 식사(대표 결정 2026-11-24, RST1124A02). 15분 넘게 관측돼야 확신 높음.
    static let minimumDuration: TimeInterval = 10 * 60, highConfidenceDuration: TimeInterval = 15 * 60
    /// 실내에서는 iOS가 위치를 멈춰 표본이 길게 빈다. 앞뒤가 식당 안이면 이만큼까지 이어 식사로 본다.
    static let maximumSampleGap: TimeInterval = 60 * 60

    static func records(
        restaurants: [FrequentPlace],
        readings: [SensorReading],
        watchSummaries: [TaptionWatchSensorSummary] = [],
        watchAccelerationSamples: [TaptionWatchAccelerationSample] = [],
        inside: TimeSpan,
        asOf: Date = .now
    ) -> [ActualRecord] {
        let observed = TimeSpan(start: inside.start, end: min(inside.end, asOf))
        guard observed.duration > 0 else { return [] }
        let ordered = readings
            .filter {
                RouteTimelineTimestamp.isValid($0.timestamp)
                    && observed.contains($0.timestamp)
            }
            .sorted { $0.timestamp < $1.timestamp }
        return restaurants
            .filter {
                $0.kind == .restaurant
                    && $0.isAutomaticRecordingEnabled
                    && $0.point != nil
            }
            .flatMap { restaurant in
                stays(for: restaurant, among: restaurants, in: ordered)
                    .compactMap { stay -> ActualRecord? in
                        let span = TimeSpan(
                            start: max(stay.span.start, observed.start),
                            end: min(stay.span.end, observed.end)
                        )
                        guard span.duration >= minimumDuration else {
                            return nil
                        }
                        var evidence = [
                            "등록 식당: \(restaurant.displayName)",
                            "반경 내 10분 이상 연속 체류",
                        ]
                        if !stay.unobserved.isEmpty {
                            evidence.append("관측 안 된 시간 \(Int((stay.span.duration - stay.observedDuration) / 60))분")
                        }
                        evidence.append(contentsOf: watchEvidence(
                            summaries: watchSummaries,
                            rawSamples: watchAccelerationSamples,
                            inside: span
                        ))
                        return ActualRecord(
                            id: stableID(restaurant: restaurant, span: span),
                            planID: nil,
                            title: "식사 · \(restaurant.displayName)",
                            categoryID: "eating",
                            startedAt: span.start,
                            endedAt: span.end,
                            source: .location,
                            confidence: stay.observedDuration < highConfidenceDuration ? .medium : .high,
                            createdAt: span.start,
                            behavior: "meal",
                            evidence: evidence,
                            modelVersion: modelVersion
                        )
                    }
            }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// 등록 식당의 체류 판정은 매번 새로 따른다(MEAL1103A1). 회사로 묶였던 때 잠긴 `근무`가
    /// 식당을 등록한 뒤에도 제목·분류를 지켜 식당 근거를 단 근무로 남던 것을 막는다. 사용자 기록은 그대로 이긴다.
    static func freshWins(previous: ActualRecord, candidate: ActualRecord) -> Bool {
        previous.source == .location && candidate.source == .location
            && !previous.manuallyCorrected && !ActualRecord.userOwned(previous)
            && (isRegisteredRestaurantStay(previous) || isRegisteredRestaurantStay(candidate))
    }

    static func isRegisteredRestaurantStay(_ actual: ActualRecord) -> Bool {
        actual.evidence.contains("자주가는 곳: 식당")
    }

    /// 앱이 자동으로 끝낸 걷기 세션. 정지 판정이 늦으면 식사 내내 이어져 이동으로 덮는다.
    private static func isAutomaticWalkSession(_ actual: ActualRecord) -> Bool {
        actual.title == "걷기" && actual.categoryID == "activity" && actual.source == .location
            && actual.planID == nil && actual.modelVersion == nil
    }

    /// 식사 시간을 자동 업무·수업·걷기 세션 기록에서 잘라 낸다. 회사 반경 안 식당에 머문 시간은 업무가 아니다(대표 지시).
    /// 사용자가 직접 고치거나 넣은 기록은 건드리지 않는다.
    static func carvingMeals(
        from actuals: [ActualRecord],
        activityCorrections: [UUID: ActivityCorrection] = [:],
        asOf: Date = .now
    ) -> [ActualRecord] {
        // 관측 안 된 체류의 식사 후보는 사용자가 확인한 뒤에만 업무를 자른다.
        let meals = actuals.filter {
            guard $0.source == .location else { return false }
            if AutomaticModelVersion.matches($0.modelVersion, modelVersion) { return true }
            return AutomaticModelVersion.matches($0.modelVersion, UnobservedStayEngine.modelVersion)
                && ActualRecord.userOwned($0, activityCorrections: activityCorrections)
        }.map { $0.span(asOf: asOf) }.sorted { $0.start < $1.start }
        guard !meals.isEmpty else { return actuals }
        return actuals.flatMap { actual -> [ActualRecord] in
            guard actual.categoryID == "work" || actual.categoryID == "study" || isAutomaticWalkSession(actual),
                  !ActualRecord.userOwned(actual, activityCorrections: activityCorrections)
            else { return [actual] }
            var pieces = [actual.span(asOf: asOf)]
            for meal in meals {
                pieces = pieces.flatMap { piece -> [TimeSpan] in
                    guard piece.intersection(with: meal) != nil else { return [piece] }
                    return [
                        TimeSpan(start: piece.start, end: min(piece.end, meal.start)),
                        TimeSpan(start: max(piece.start, meal.end), end: piece.end),
                    ].filter { $0.duration >= minimumCarvedPiece }
                }
            }
            if pieces.count == 1, pieces[0] == actual.span(asOf: asOf) { return [actual] }
            return pieces.enumerated().map { index, piece in
                var value = actual
                // 첫 조각은 원래 id를 지켜 재계산해도 같은 기록으로 이어진다.
                if index > 0 { value.id = stableUUID("carved|\(actual.id.uuidString)|\(Int(piece.start.timeIntervalSinceReferenceDate))") }
                value.startedAt = piece.start
                value.endedAt = piece.end
                return value
            }
        }
    }

    private static let minimumCarvedPiece: TimeInterval = 60

    private static func watchEvidence(
        summaries: [TaptionWatchSensorSummary],
        rawSamples: [TaptionWatchAccelerationSample],
        inside span: TimeSpan
    ) -> [String] {
        let rawCount = rawSamples.filter { span.contains($0.capturedAt) }.count
        guard rawCount >= 3 else { return [] }
        let overlapping = summaries.filter {
            TimeSpan(start: $0.startedAt, end: $0.endedAt)
                .intersection(with: span) != nil
        }
        if let behavior = overlapping
            .compactMap({ summary -> (WatchBehaviorKind, Double)? in
                guard let behavior = summary.behavior else { return nil }
                return (behavior, summary.behaviorConfidenceScore ?? 0.5)
            })
            .max(by: { $0.1 < $1.1 }), behavior.1 >= 0.55 {
            return ["Apple Watch \(behavior.0.title) 감지"]
        }
        return rawCount >= 3 ? ["Apple Watch 가속도 활동"] : []
    }

    /// 지도의 세 원과 같은 판정으로 체류를 찾는다. 겹친 장소와 높이가 어긋나는 체류는 뺀다.
    /// 간격은 식당 기준(`maximumSampleGap`)으로 끊어, 오래 비운 뒤 돌아온 것을 한 끼로 잇지 않는다.
    private static func stays(
        for restaurant: FrequentPlace,
        among places: [FrequentPlace],
        in readings: [SensorReading]
    ) -> [PlaceZoneStayTracker.Stay] {
        guard let anchor = restaurant.point else { return [] }
        var pieces: [[SensorReading]] = []
        for reading in readings {
            if let last = pieces.last?.last,
               reading.timestamp.timeIntervalSince(last.timestamp) <= maximumSampleGap {
                pieces[pieces.count - 1].append(reading)
            } else {
                pieces.append([reading])
            }
        }
        let overlapping = places.filter { place in
            guard let point = place.point else { return false }
            return PlaceZoneStayTracker.centerDistance(point, anchor) <= place.radiusMeters + restaurant.radiusMeters
        }
        return pieces.flatMap { piece in
            PlaceZoneStayTracker.stays(readings: piece, center: anchor, radius: restaurant.radiusMeters)
        }.filter { stay in
            let inside = readings.filter { stay.span.contains($0.timestamp) }
            return PlaceHeightMatch.isClearlyClosest(restaurant, among: overlapping, readings: inside)
                || !PlaceHeightMatch.isAtOtherHeight(restaurant, among: overlapping, readings: inside, maximumGPSVerticalError: 12)
        }
    }

    private static func stableID(
        restaurant: FrequentPlace,
        span: TimeSpan
    ) -> UUID {
        stableUUID(
            "\(modelVersion)|\(restaurant.id.uuidString)|"
                + "\(Int(span.start.timeIntervalSinceReferenceDate.rounded()))|"
                + "\(Int(span.end.timeIntervalSinceReferenceDate.rounded()))"
        )
    }

    private static func stableUUID(_ key: String) -> UUID {
        StableRecordID.indexMixedFNV(key)
    }
}
