import SwiftUI

/// 앱을 열 때 사용자 판단이 필요한 것을 한 번에 하나씩 묻는다(ASK1111A01, 대표 결정).
/// 순서: 위치 「항상 허용」 → 내 차 → 지하철·버스 탑승 확인 → 처음 보는 일정 분류 → 자주 가는 곳 → 미확인 시간.
/// 한 번 연 동안 같은 질문은 다시 묻지 않는다. 「나중에 확인」을 누르면 그날은 더 묻지 않고
/// 「확인할 것」 단추는 위쪽 단추 줄의 돋보기 오른쪽에 늘 있고, 누르면 다시 차례로 묻는다(LPR1111A01·LPR1112B01, 대표 결정).
enum MapHomeLaunchPrompt: Identifiable, Hashable {
    case carAudio(String)
    case boarding(String)
    /// 탈것 구간 확인(버스·기차·배·비행기·자전거, BCF1114A01). 값은 이동 구간 번호.
    case ride(String)
    case calendarTitle(String)
    case frequentPlace(String)
    case unconfirmed(minutes: Int)

    var id: String {
        switch self {
        case .carAudio(let name): "car:\(name)"
        case .boarding(let id): "boarding:\(id)"
        case .ride(let id): "ride:\(id)"
        case .calendarTitle(let title): "calendar:\(CalendarTitleClassification.key(title))"
        case .frequentPlace(let id): "place:\(id)"
        case .unconfirmed: "unconfirmed"
        }
    }
}

/// 「나중에 확인」을 누른 날을 기기에 적어 둔다. 날이 바뀌면 다시 묻는다.
enum MapHomeLaunchPromptDeferral {
    static let key = "launchPromptsDeferredDay"

    static func dayKey(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func isDeferred(_ stored: String?, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        stored == dayKey(now, calendar: calendar)
    }

    static func isDeferred(now: Date = .now, defaults: UserDefaults = .standard) -> Bool {
        isDeferred(defaults.string(forKey: key), now: now)
    }
}

/// 「확인할 것」을 AI에게 넘긴 기록(TDL1112A01, 대표 지시). 넘긴 것은 그날 다시 묻지 않는다.
/// 다섯 가지 모두 AI가 명령으로 끝낼 수 있다(HND1112A01에서 내 차·일정 제목·자주 머무는 곳 명령이 생김).
enum MapHomeLaunchPromptHandoff {
    static let key = "launchPromptsHandedToAI"

    struct AITask: Equatable { var kind: AITaskQueue.Kind; var text: String }

    static func day(for prompt: MapHomeLaunchPrompt, travel: [TravelSegment], now: Date = .now) -> Date {
        if case .ride(let id) = prompt, let segment = travel.first(where: { $0.id.uuidString == id }) {
            return segment.span.start
        }
        return now
    }

    static func task(for prompt: MapHomeLaunchPrompt) -> AITask? {
        task(for: prompt, travel: [])
    }

    static func task(
        for prompt: MapHomeLaunchPrompt,
        travel: [TravelSegment],
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> AITask? {
        switch prompt {
        case .unconfirmed(let minutes):
            return AITask(kind: .other, text: "오늘 무엇을 했는지 모르는 시간이 \(minutes)분 있습니다. get_activity의 unconfirmed와 앞뒤 기록·장소를 보고 classify_unconfirmed로 정해 주세요. 확신이 없으면 ask_user로 물어 주세요.")
        case .boarding:
            return AITask(kind: .routeCheck, text: "오늘 지하철·버스 탑승으로 보이는 이동이 있습니다. get_activity의 moves를 보고 이동 수단이 맞는지 판단해 틀리면 set_travel_mode로 고쳐 주세요. 확신이 없으면 ask_user로 물어 주세요.")
        case .ride(let id):
            if let segment = travel.first(where: { $0.id.uuidString == id }),
               !calendar.isDate(segment.span.start, inSameDayAs: now) {
                let dayKey = MapHomeLaunchPromptDeferral.dayKey(segment.span.start, calendar: calendar)
                return AITask(kind: .routeCheck, text: "\(dayKey)에 지하철·버스 탑승으로 보이는 이동이 있습니다. get_activity(date: \(dayKey))의 moves를 보고 이동 수단이 맞는지 판단해 틀리면 set_travel_mode로 고쳐 주세요. 확신이 없으면 ask_user로 물어 주세요.")
            }
            return AITask(kind: .routeCheck, text: "오늘 지하철·버스 탑승으로 보이는 이동이 있습니다. get_activity의 moves를 보고 이동 수단이 맞는지 판단해 틀리면 set_travel_mode로 고쳐 주세요. 확신이 없으면 ask_user로 물어 주세요.")
        // HND1112A01: 내 차·일정 제목·자주 머무는 곳도 AI가 명령으로 끝낸다.
        case .carAudio(let name):
            return AITask(kind: .other, text: "차 오디오 기기 「\(name)」이(가) 연결된 적이 있습니다. 내 차인지 판단해 set_car_audio(name은 이 이름 그대로, isMyCar true|false)로 답해 주세요. 알 수 없으면 ask_user로 물어 주세요.")
        case .calendarTitle(let title):
            return AITask(kind: .other, text: "캘린더 일정 제목 「\(title)」을(를) 어떤 활동으로 기록할지 정해 set_calendar_title_detail(title은 이 제목 그대로)로 답해 주세요. detailId는 다음 중 하나이거나 none(분류 안 함)입니다: \(Self.calendarDetailChoices). 확신이 없으면 ask_user로 물어 주세요.")
        case .frequentPlace:
            return AITask(kind: .stayPlace, text: "자주 머무는 곳으로 등록할지 묻는 자리가 있습니다. get_app_state의 placeSuggestion과 get_activity의 visits를 보고, 어떤 곳인지 알면 resolve_place_suggestion(decision register, name, kind)으로 등록하고 등록할 곳이 아니면 decision dismiss로 답해 주세요. 어떤 곳인지 모르면 ask_user로 물어 주세요.")
        }
    }

    /// 일정 제목으로 고를 수 있는 상세활동을 `id=이름`으로 늘어놓은 글.
    static var calendarDetailChoices: String {
        CalendarTitleClassification.selectableCategories.flatMap(\.details).map { "\($0.id)=\($0.title)" }.joined(separator: ", ")
    }

    /// 오늘 넘긴 질문 id. 예전 빌드가 남긴 좌표 꼴 장소 id는 안정 id로 바꿔 다시 적는다(HOF1118A01).
    static func handed(now: Date = .now, defaults: UserDefaults = .standard) -> Set<String> {
        let stored = defaults.dictionary(forKey: key) as? [String: [String]] ?? [:]
        let day = MapHomeLaunchPromptDeferral.dayKey(now)
        let ids = stored[day] ?? []
        let migrated = ids.map { id in
            id.hasPrefix("place:") ? "place:" + FrequentPlaceSuggestion.stableID(migrating: String(id.dropFirst("place:".count))) : id
        }
        if migrated != ids || stored.keys.contains(where: { $0 != day }) { defaults.set([day: Array(Set(migrated)).sorted()], forKey: key) }
        return Set(migrated)
    }

    static func markHanded(_ id: String, now: Date = .now, defaults: UserDefaults = .standard) {
        let day = MapHomeLaunchPromptDeferral.dayKey(now)
        defaults.set([day: Array(handed(now: now, defaults: defaults).union([id])).sorted()], forKey: key)
    }
}

enum MapHomeLaunchPromptPolicy {
    /// 미확인 시간이 이보다 짧으면 앱을 열 때 묻지 않는다. 사이드바의 「?」로 고칠 수 있다.
    static let minimumUnconfirmedMinutes = 10

    static func next(
        carAudio: String?,
        boardingIDs: [String],
        rideIDs: [String] = [],
        calendarTitles: [String],
        placeSuggestionID: String?,
        unconfirmedMinutes: Int,
        asked: Set<String>
    ) -> MapHomeLaunchPrompt? {
        all(carAudio: carAudio, boardingIDs: boardingIDs, rideIDs: rideIDs, calendarTitles: calendarTitles,
            placeSuggestionID: placeSuggestionID, unconfirmedMinutes: unconfirmedMinutes)
            .first { !asked.contains($0.id) }
    }

    /// 지금 확인할 것 전부, 묻는 순서대로(「확인할 것」 목록).
    static func all(
        carAudio: String?, boardingIDs: [String], rideIDs: [String] = [], calendarTitles: [String], placeSuggestionID: String?, unconfirmedMinutes: Int
    ) -> [MapHomeLaunchPrompt] {
        var queue: [MapHomeLaunchPrompt] = []
        if let carAudio { queue.append(.carAudio(carAudio)) }
        queue += boardingIDs.map(MapHomeLaunchPrompt.boarding)
        queue += rideIDs.map(MapHomeLaunchPrompt.ride)
        queue += calendarTitles.map(MapHomeLaunchPrompt.calendarTitle)
        if let placeSuggestionID { queue.append(.frequentPlace(placeSuggestionID)) }
        if unconfirmedMinutes >= minimumUnconfirmedMinutes { queue.append(.unconfirmed(minutes: unconfirmedMinutes)) }
        return queue
    }

    /// 오늘·어제 일정 가운데 분류를 아직 정하지 않은 제목. 종일·취소 일정은 묻지 않는다.
    static func unansweredCalendarTitles(
        _ events: [CalendarRecord],
        stored: [String: CalendarTitleDetail],
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [String] {
        let today = calendar.startOfDay(for: now)
        let from = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var seen = Set<String>(), result: [String] = []
        for event in events.sorted(by: { $0.span.start < $1.span.start })
        where !event.isAllDay && event.isCancelled != true && event.span.start >= from && event.span.start < now {
            let key = CalendarTitleClassification.key(event.title)
            guard !key.isEmpty, stored[key] == nil, seen.insert(key).inserted else { continue }
            result.append(event.title)
        }
        return result
    }
}

/// 이번에 앱을 연 동안 이미 물은 질문(LPR1112A01). 화면 상태가 아니라 앱이 떠 있는 동안 유지한다:
/// 넓은 화면에서 지도 화면이 다시 만들어지면 화면 상태가 비워져 같은 질문이 되풀이해 떴다.
@MainActor
enum MapHomeLaunchPromptSession {
    static var asked: Set<String> = []
}

extension MapHomeView {
    var launchPromptsAsked: Set<String> {
        get { MapHomeLaunchPromptSession.asked }
        nonmutating set { MapHomeLaunchPromptSession.asked = newValue }
    }

    /// 앱이 앞으로 올 때마다 돈다. 앞 질문이 닫혀야 다음을 묻는다.
    func runLaunchPrompts() async {
        #if DEBUG
        if MapHomePerfBench.isRequested && ProcessInfo.processInfo.arguments.contains("-visitMapPreview") { return }
        // 일정 분류 질문 모양 확인용(CAT1111A01, Debug 전용).
        if ProcessInfo.processInfo.arguments.contains("-calendarPromptPreview") {
            launchPrompt = .calendarTitle("Invitation: MB ATHOS1.0 주간 회의")
            return
        }
        // 가계부 화면 확인용(UIR1111A01, Debug 전용): 기록이 없으면 보기 몇 줄을 넣고 가계부를 연다. 시뮬레이터에서만 쓴다.
        if LedgerScrollBench.isRequested { return await LedgerScrollBench.run() }
        if ProcessInfo.processInfo.arguments.contains("-ledgerPreview") {
            try? await Task.sleep(for: .seconds(3))
            await LedgerBook.shared.load()
            // 이번 달 기록이 없으면 지어낸 보기를 넣는다(App Store 화면도 이것으로 찍는다, APS1115A01).
            let monthStart = Calendar.autoupdatingCurrent.dateInterval(of: .month, for: .now)?.start ?? .now
            if !LedgerBook.shared.entries.contains(where: { $0.occurredAt >= monthStart && $0.tripID == nil }) {
                let hour: TimeInterval = 3_600
                let samples: [(String, Double, LedgerCategory, TimeInterval)] = [
                    ("아침 라떼", 4_500, .cafe, -1 * hour), ("점심 김치찌개", 9_000, .food, -3 * hour),
                    ("지하철", 1_550, .transport, -5 * hour), ("동네 마트 장보기", 32_400, .living, -26 * hour),
                    ("영화 관람", 15_000, .culture, -50 * hour), ("서점 에세이", 16_800, .education, -74 * hour),
                    ("월급", 2_800_000, .salary, -min(Date.now.timeIntervalSince(monthStart) - hour, 98 * hour)),
                ]
                for sample in samples {
                    var entry = LedgerEntry(occurredAt: Date.now.addingTimeInterval(sample.3), amount: sample.1, title: sample.0)
                    entry.category = sample.2
                    if sample.2 == .salary { entry.kind = .income }
                    await LedgerBook.shared.save(entry)
                }
            }
            LedgerPresenter.shared.isPresented = true
            return
        }
        // 데이터 보호 시트 확인용(UIR1111A01, Debug 전용).
        if ProcessInfo.processInfo.arguments.contains("-dataProtectionPreview") {
            try? await Task.sleep(for: .seconds(3))
            isDataProtectionPresented = true
            return
        }
        // 지도 모양 확인용(PLN1111A01, Debug 전용): `-mapStylePreview mapLibrePorcelain`.
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-mapStylePreview"),
           let raw = ProcessInfo.processInfo.arguments.dropFirst(index + 1).first, let style = MapDisplayStyle(rawValue: raw) {
            // 저장된 설정을 다 읽은 뒤에 바꿔야 덮어쓰이지 않는다.
            try? await Task.sleep(for: .seconds(4))
            model.setMapDisplayStyle(style)
            return
        }
        #endif
        await checkLocationAlways()
        while !Task.isCancelled, scenePhase == .active {
            // 「나중에 확인」을 누른 날은 더 묻지 않는다. 돋보기 오른쪽 단추로 다시 열 수 있다.
            #if DEBUG
            // 화면 시험은 시각·자료에 따라 뜨는 질문에 흔들리지 않게 끈다(RMN1114A25).
            if ProcessInfo.processInfo.arguments.contains("-noLaunchPrompts") { return }
            #endif
            if MapHomeLaunchPromptDeferral.isDeferred() { return }
            // 잠겨 있으면 풀릴 때까지 기다린다(LCK1204A01).
            while model.isAppLocked || isLocationAlwaysPromptPresented || launchPrompt != nil
                || selectedTransitBoardingCandidate != nil || isUnconfirmedReviewPresented {
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
            }
            if MapHomeLaunchPromptDeferral.isDeferred() { return }
            let skipped = launchPromptsAsked.union(MapHomeLaunchPromptHandoff.handed())
            guard let next = await launchPromptQueue().first(where: { !skipped.contains($0.id) }) else { return }
            presentLaunchPrompt(next)
        }
    }

    /// 지금 확인할 것 전부(AI에게 넘긴 것 포함). 「확인할 것」 목록과 앱을 열 때의 질문이 같이 쓴다.
    /// `includeRecentRides == true`면 답하지 않은 최근 7일의 탈것 구간도 모은다(ACC1214A03 C5).
    func launchPromptQueue(includeRecentRides: Bool = false) async -> [MapHomeLaunchPrompt] {
        await model.registerConnectedCarPlay()
        model.refreshFrequentPlaceSuggestion()
        let isToday = Calendar.autoupdatingCurrent.isDateInToday(model.selectedDate)
        let unconfirmed = isToday
            ? MapHomeUnconfirmedReviewPolicy.segments(from: timeRailSegments, for: model.selectedDate)
                .reduce(0) { $0 + $1.endMinute - $1.startMinute }
            : 0
        let dayTravel = currentDayDataSnapshot?.travel ?? []
        let rideIDs = includeRecentRides
            ? RideConfirmation.mergedPending(dayTravel: dayTravel, allTravel: model.snapshot.travel, corrections: model.settings.movementCorrections)
            : RideConfirmation.pending(dayTravel, corrections: model.settings.movementCorrections)
        return MapHomeLaunchPromptPolicy.all(
            carAudio: model.pendingCarAudioSuggestion,
            boardingIDs: isToday ? transitBoardingCandidates.map(\.id) : [],
            // 앱을 열 때는 보고 있는 날 것만 묻고, 「확인」 탭에서는 최근 7일 미응답을 함께 모은다.
            rideIDs: rideIDs,
            calendarTitles: MapHomeLaunchPromptPolicy.unansweredCalendarTitles(
                model.snapshot.calendarEvents, stored: model.settings.calendarTitleDetails
            ),
            placeSuggestionID: model.frequentPlaceSuggestion?.id,
            unconfirmedMinutes: unconfirmed
        )
    }

    /// 질문 하나를 띄운다(탑승 확인은 그 시트로).
    func presentLaunchPrompt(_ prompt: MapHomeLaunchPrompt) {
        launchPromptsAsked.insert(prompt.id)
        if case .boarding(let id) = prompt {
            selectedTransitBoardingCandidate = transitBoardingCandidates.first { $0.id == id }
        } else {
            launchPrompt = prompt
        }
    }
}

/// 왼쪽 위 할 일 목록 단추(TDP1113A01). 누르면 확인할 것·일정·메모·지출·AI를 모은 패널을 열고 닫는다.
/// 늘 같은 자리에 둔다(대표 지시 2026-11-12). 「나중에 확인」을 누른 날에는 강조색.
struct MapHomeTodoButton: View {
    let language: MapHomeLanguage
    let isOpen: Bool
    /// 그날 메모 수. 닫혀 있을 때 작은 숫자로 보인다(없앤 메모 단추의 표시).
    let count: Int
    let action: () -> Void
    @AppStorage(MapHomeLaunchPromptDeferral.key) private var deferredDay = ""

    var body: some View {
        Button(action: action) {
            Image(systemName: isOpen ? "xmark" : "checklist")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(MapHomeLaunchPromptDeferral.isDeferred(deferredDay) ? Color.tpAccent : Color.tpSecondary)
                .frame(width: 40, height: 40)
                .background { TaptionStickerDisc() }
                .overlay(alignment: .topTrailing) {
                    if count > 0, !isOpen {
                        Text("\(count)")
                            .font(.tp(10, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.tpReferenceBlue, in: Capsule())
                    }
                }
                .taptionTouchTarget(visualWidth: 40, visualHeight: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.text("할 일 목록", "To-do list"))
        .accessibilityIdentifier("launchPrompts.deferred")
    }
}

/// 「확인할 것」 줄들(TDL1112A01). 항목마다 내가 확인하거나, AI가 끝낼 수 있는 것은 AI에게 넘긴다.
struct MapHomeTodoRows: View {
    let language: MapHomeLanguage
    let items: [MapHomeLaunchPrompt]
    var travel: [TravelSegment] = []
    let canUseAI: Bool
    let onConfirm: (MapHomeLaunchPrompt) -> Void
    /// 넘겼으면 true.
    let onHandOff: (MapHomeLaunchPrompt) -> Bool
    @State private var handed = MapHomeLaunchPromptHandoff.handed()

    var body: some View {
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: 8) {
                Text(MapHomeTodoRows.title(item, travel: travel, language: language))
                    .font(.tp(13, .semibold))
                    .foregroundStyle(Color.tpInk)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(language.text("내가 확인", "I'll check")) { onConfirm(item) }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.tpAccent)
                    if handed.contains(item.id) {
                        Label(language.text("AI에게 넘김", "Handed to AI"), systemImage: "sparkles")
                            .foregroundStyle(Color.tpSecondary)
                    } else if canUseAI, MapHomeLaunchPromptHandoff.task(for: item) != nil {
                        Button(language.text("AI에게 넘기기", "Hand to AI")) { if onHandOff(item) { handed.insert(item.id) } }
                            .buttonStyle(.bordered)
                            .tint(Color.tpAccent)
                    }
                }
                .font(.tp(12, .medium))
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .mapHomeGlass(in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        }
    }

    static func title(_ item: MapHomeLaunchPrompt, language: MapHomeLanguage) -> String {
        title(item, travel: [], language: language)
    }

    static func title(
        _ item: MapHomeLaunchPrompt,
        travel: [TravelSegment],
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        language: MapHomeLanguage
    ) -> String {
        switch item {
        case .carAudio(let name): return language.text("‘\(name)’ 기기가 내 차인가요?", "Is ‘\(name)’ your car?")
        case .boarding: return language.text("지하철·버스 탑승 확인", "Check a subway or bus ride")
        case .ride(let id):
            let base = language.text("탈것 탑승 확인", "Check a ride")
            guard let segment = travel.first(where: { $0.id.uuidString == id }) else { return base }
            let start = clock(segment.span.start, calendar: calendar)
            let end = clock(segment.span.end, calendar: calendar)
            if calendar.isDate(segment.span.start, inSameDayAs: now) {
                return "\(base) · \(start)–\(end)"
            }
            let parts = calendar.dateComponents([.month, .day], from: segment.span.start)
            return "\(base) · \(parts.month ?? 0)/\(parts.day ?? 0) \(start)–\(end)"
        case .calendarTitle(let title): return language.text("‘\(title)’ 일정 분류", "Classify ‘\(title)’")
        case .frequentPlace: return language.text("자주 머무는 곳 등록", "Register a place you stay often")
        case .unconfirmed(let minutes): return language.text("미확인 시간 \(minutes)분", "\(minutes) min unconfirmed")
        }
    }

    private static func clock(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func footer(canUseAI: Bool, language: MapHomeLanguage) -> String {
        canUseAI
            ? language.text("확인할 것은 연결된 AI에게 넘길 수 있어요. 넘긴 것은 「AI」 탭에서 볼 수 있고, AI가 확신이 없으면 앱에서 다시 물어봐요.", "You can hand these to your connected AI. Handed items appear in the AI tab, and the AI asks you in the app when it isn't sure.")
            : language.text("AI를 연결하면 확인할 것을 AI에게 넘길 수 있어요.", "Connect an AI to hand these off.")
    }
}

extension View {
    func mapHomeLaunchPrompts(
        _ prompt: Binding<MapHomeLaunchPrompt?>,
        model: AppModel,
        language: MapHomeLanguage,
        onReviewUnconfirmed: @escaping () -> Void
    ) -> some View {
        modifier(MapHomeLaunchPromptAlerts(prompt: prompt, model: model, language: language, onReviewUnconfirmed: onReviewUnconfirmed))
    }
}

private struct MapHomeLaunchPromptAlerts: ViewModifier {
    @Binding var prompt: MapHomeLaunchPrompt?
    let model: AppModel
    let language: MapHomeLanguage
    let onReviewUnconfirmed: () -> Void
    /// 「나중에 확인」을 누른 날. 오늘이면 질문을 띄우지 않고 아이콘만 보인다.
    @AppStorage(MapHomeLaunchPromptDeferral.key) private var deferredDay = ""
    /// 일정 분류 두 번째 단계에서 고른 대분류(CAT1111A01: 대분류 → 상세 두 단계로 묻는다).
    @State private var calendarCategory: String?

    private func isShowing(_ match: @escaping (MapHomeLaunchPrompt) -> Bool) -> Binding<Bool> {
        Binding(get: { prompt.map(match) ?? false }, set: { if !$0 { prompt = nil } })
    }

    /// 그날은 더 묻지 않는다.
    private func confirmLater() {
        deferredDay = MapHomeLaunchPromptDeferral.dayKey(.now)
        calendarCategory = nil
        prompt = nil
    }

    private var laterTitle: String { language.text("나중에 확인", "Check later") }

    func body(content: Content) -> some View {
        content
            .alert(language.text("이 기기가 내 차 같아요", "This looks like your car"), isPresented: isShowing { if case .carAudio = $0 { true } else { false } }, presenting: carName) { name in
                Button(language.text("내 차로 등록", "Register as my car")) { Task { await model.setCarAudio(name, isMyCar: true) } }
                Button(language.text("아니요", "No")) { Task { await model.setCarAudio(name, isMyCar: false) } }
                Button(laterTitle, role: .cancel) { confirmLater() }
            } message: { name in
                Text(language.text(
                    "‘\(name)’ 기기가 탈 때만 연결됐어요. 등록할까요? 등록하면 이 기기가 연결된 이동을 자동차로 기록해요.",
                    "‘\(name)’ connected only while you rode. Register it? Trips with it connected will be recorded as car."
                ))
            }
            // 고르기 질문은 시스템 대화상자 대신 앱 시트로 보인다(LaunchChoiceSheet, 대표 지시 2026-11-21).
            // 일정 분류: 1단계 대분류와 2단계 상세를 한 시트 안에서 바꿔 보여 시트가 겹쳐 뜨지 않는다. 제목 규칙이 고른 상세는 맨 위 추천.
            .launchChoiceSheet(
                isPresented: calendarSheetBinding, title: calendarSheetTitle, message: calendarSheetMessage,
                options: calendarOptions, laterTitle: laterTitle, onLater: confirmLater
            )
            // 탈것 구간 확인(BCF1114A01): 버스면 노선을 고르고, 아니면 내 차·다른 차로 확정한다.
            .launchChoiceSheet(
                isPresented: isShowing { if case .ride = $0 { true } else { false } }, title: rideTitle,
                message: rideSegment.map(rideMessage), options: rideOptions, laterTitle: laterTitle, onLater: confirmLater
            )
            .launchChoiceSheet(
                isPresented: isShowing { if case .frequentPlace = $0 { true } else { false } },
                title: language.text("자주 머무는 곳이 있어요", "You stay here often"), message: placeMessage,
                options: frequentPlaceOptions, laterTitle: laterTitle, onLater: confirmLater
            )
            .alert(language.text("미확인 시간이 있어요", "Some time is unconfirmed"), isPresented: isShowing { if case .unconfirmed = $0 { true } else { false } }, presenting: unconfirmedMinutes) { _ in
                Button(language.text("지금 정하기", "Review now")) { onReviewUnconfirmed() }
                Button(laterTitle, role: .cancel) { confirmLater() }
            } message: { minutes in
                Text(language.text("오늘 \(minutes)분이 무엇을 했는지 모르는 시간이에요. 지금 정할까요?", "\(minutes) min today are unconfirmed. Review them now?"))
            }
    }

    private var carName: String? { if case .carAudio(let name) = prompt { name } else { nil } }

    private var rideSegment: TravelSegment? {
        guard case .ride(let id) = prompt else { return nil }
        return model.snapshot.travel.first { $0.id.uuidString == id }
    }

    private var rideTitle: String {
        switch rideSegment?.mode {
        case .subway: language.text("어느 노선인가요?", "Which line?")
        case .train: language.text("기차를 탔나요?", "Did you take a train?")
        case .ship: language.text("배를 탔나요?", "Did you take a boat?")
        case .airplane: language.text("비행기를 탔나요?", "Did you take a flight?")
        case .cycling: language.text("자전거를 탔나요?", "Did you ride a bicycle?")
        default: language.text("버스를 탔나요?", "Did you take a bus?")
        }
    }

    /// 「10:15–10:30 · ○○ 정류소 → △△ 정류소」. 지난 날이면 날짜를 앞에 붙인다. 정류소 이름은 노선 조회에서 받았을 때만 붙는다.
    private func rideMessage(_ segment: TravelSegment) -> String {
        let time = "\(segment.span.start.formatted(date: .omitted, time: .shortened))–\(segment.span.end.formatted(date: .omitted, time: .shortened))"
        let when = Calendar.autoupdatingCurrent.isDateInToday(segment.span.start)
            ? time
            : "\(segment.span.start.formatted(.dateTime.month().day())) \(time)"
        guard segment.mode == .bus || segment.mode == .car, let names = BusRouteCheck.stopNames(segment) else { return when }
        return "\(when) · \(names.board) → \(names.alight)"
    }
    private var calendarTitle: String? { if case .calendarTitle(let title) = prompt { title } else { nil } }
    private var unconfirmedMinutes: Int? { if case .unconfirmed(let minutes) = prompt { minutes } else { nil } }

    private var calendarDialogTitle: String {
        language.text("‘\(calendarTitle ?? "")’ 일정은 무엇인가요?", "What is ‘\(calendarTitle ?? "")’?")
    }

    /// 일정 질문 시트. 쓸어 내려 닫으면 「나중에 확인」과 같다(고른 뒤 프로그램이 닫을 때는 불리지 않는다).
    private var calendarSheetBinding: Binding<Bool> {
        Binding(
            get: { calendarTitle != nil },
            set: { shown in if !shown, calendarTitle != nil { confirmLater() } }
        )
    }

    private var calendarSheetTitle: String { calendarCategory == nil ? calendarDialogTitle : calendarDetailTitle }

    private var calendarSheetMessage: String? {
        calendarCategory == nil
            ? language.text("먼저 대분류를 고르세요. 한 번 정하면 같은 제목의 일정은 다시 묻지 않아요.", "Pick a category first. Once set, events with the same title won't be asked again.")
            : calendarTitle.map { "‘\($0)’" }
    }

    private func finishCalendar(_ detailID: String?, title: String) {
        saveCalendar(detailID, title: title)
        prompt = nil
    }

    private var calendarOptions: [LaunchChoiceOption] {
        guard let title = calendarTitle else { return [] }
        if let categoryID = calendarCategory {
            let tint = CanonicalCategoryPalette.color(categoryID)
            let image = CalendarTitleClassification.selectableCategories.first { $0.id == categoryID }?.systemImage
            var list = calendarDetails.map { detail in
                LaunchChoiceOption(id: detail.id, title: detail.localizedTitle(language), systemImage: image, tint: tint) { finishCalendar(detail.id, title: title) }
            }
            list.append(LaunchChoiceOption(id: "back", title: language.text("뒤로", "Back"), kind: .quiet) { calendarCategory = nil })
            return list
        }
        var list: [LaunchChoiceOption] = []
        if let rule = calendarRule(for: title) {
            list.append(LaunchChoiceOption(id: "suggested", title: language.text("추천: \(rule.label)", "Suggested: \(rule.label)"), systemImage: "sparkles", kind: .suggested) {
                finishCalendar(rule.id, title: title)
            })
        }
        for category in calendarCategories(for: title) {
            list.append(LaunchChoiceOption(
                id: category.id, title: category.localizedTitle(language), systemImage: category.systemImage,
                tint: CanonicalCategoryPalette.color(category.id), showsChevron: category.details.count != 1
            ) {
                if category.details.count == 1, let only = category.details.first {
                    finishCalendar(only.id, title: title)
                } else {
                    calendarCategory = category.id
                }
            })
        }
        list.append(LaunchChoiceOption(id: "none", title: language.text("분류 안 함", "Don't classify"), kind: .quiet) { finishCalendar(nil, title: title) })
        return list
    }

    /// 탈것 구간 선택지. 고르면 확정하고 질문을 닫는다.
    private var rideOptions: [LaunchChoiceOption] {
        guard let segment = rideSegment else { return [] }
        var list: [LaunchChoiceOption] = []
        func add(_ id: String, _ title: String, image: String, kind: LaunchChoiceOption.Kind = .normal, _ action: @escaping () -> Void) {
            list.append(LaunchChoiceOption(id: id, title: title, systemImage: image, kind: kind) { action(); prompt = nil })
        }
        if segment.mode == .subway {
            for line in SubwayLineChoice.candidates(segment) {
                add("line-\(line)", line, image: "tram.fill") { model.confirmRideLine(segment.id, line: line) }
            }
        } else if segment.mode == .bus || segment.mode == .car {
            for route in RideConfirmation.routeChoices(segment) {
                add("route-\(route.number)", language.text("버스 · \(route.number)번", "Bus \(route.number)"), image: "bus.fill") {
                    model.confirmRide(segment.id, mode: .bus, busRoute: route)
                }
            }
            add("bus-unknown", language.text("버스(노선 모름)", "Bus (route unknown)"), image: "bus") { model.confirmRide(segment.id, mode: .bus, busRoute: nil) }
        } else {
            add("yes", language.text("맞아요", "Yes"), image: "checkmark.circle.fill", kind: .suggested) { model.confirmRide(segment.id, mode: segment.mode, busRoute: nil) }
        }
        add("car", language.text("자동차(내 차·택시)", "Car (mine or a taxi)"), image: "car.fill") { model.confirmRide(segment.id, mode: .car, busRoute: nil) }
        if segment.mode == .cycling {
            add("walking", language.text("걷기", "Walking"), image: "figure.walk") { model.confirmRide(segment.id, mode: .walking, busRoute: nil) }
        }
        return list
    }

    private var frequentPlaceOptions: [LaunchChoiceOption] {
        var list = FrequentPlaceKind.allCases.map { kind in
            LaunchChoiceOption(id: "\(kind)", title: placeKindTitle(kind), systemImage: placeKindImage(kind)) {
                model.registerFrequentPlaceSuggestion(as: kind)
                prompt = nil
            }
        }
        list.append(LaunchChoiceOption(id: "dismiss", title: language.text("등록 안 함", "Don't register"), kind: .quiet) {
            model.dismissFrequentPlaceSuggestion()
            prompt = nil
        })
        return list
    }

    private func placeKindImage(_ kind: FrequentPlaceKind) -> String {
        switch kind {
        case .home: "house"
        case .school: "graduationcap"
        case .academy: "book"
        case .company: "briefcase"
        case .hobby: "sparkles"
        case .exercise: "dumbbell"
        case .restaurant: "fork.knife"
        case .custom: "mappin.and.ellipse"
        }
    }

    private func saveCalendar(_ detailID: String?, title: String) {
        calendarCategory = nil
        Task { await model.setCalendarTitleDetail(detailID, title: title, on: model.selectedDate) }
    }

    private var calendarDetailTitle: String {
        let category = CalendarTitleClassification.selectableCategories.first { $0.id == calendarCategory }
        return language.text("‘\(category?.localizedTitle(language) ?? "")’ 중 무엇인가요?", "Which ‘\(category?.localizedTitle(language) ?? "")’?")
    }

    private var calendarDetails: [RecordClassificationDetail] {
        CalendarTitleClassification.selectableCategories.first { $0.id == calendarCategory }?.details ?? []
    }

    /// 제목 규칙이 고른 상세(있으면 1단계 맨 위 추천).
    private func calendarRule(for title: String) -> (id: String, label: String)? {
        guard let rule = CalendarTitleClassification.ruleDetailID(for: title) else { return nil }
        for category in CalendarTitleClassification.selectableCategories {
            if let detail = category.details.first(where: { $0.id == rule }) {
                return (rule, "\(category.localizedTitle(language)) · \(detail.localizedTitle(language))")
            }
        }
        return nil
    }

    /// 규칙이 고른 상세의 대분류를 맨 위에.
    private func calendarCategories(for title: String) -> [RecordClassificationCategory] {
        let all = CalendarTitleClassification.selectableCategories.filter { !$0.details.isEmpty }
        let ruleCategory = CalendarTitleClassification.ruleDetailID(for: title).flatMap { id in all.first { $0.details.contains { $0.id == id } }?.id }
        return all.filter { $0.id == ruleCategory } + all.filter { $0.id != ruleCategory }
    }

    private var placeMessage: String {
        guard let suggestion = model.frequentPlaceSuggestion else { return "" }
        let name = suggestion.suggestedName ?? language.text("이 자리", "This spot")
        return language.text(
            "‘\(name)’에 \(suggestion.visitCount)번 머물렀어요. 어떤 곳인가요?",
            "You stayed at ‘\(name)’ \(suggestion.visitCount) times. What is it?"
        )
    }

    private func placeKindTitle(_ kind: FrequentPlaceKind) -> String {
        switch kind {
        case .home: language.text("집", "Home")
        case .school: language.text("학교", "School")
        case .academy: language.text("학원", "Academy")
        case .company: language.text("회사", "Work")
        case .hobby: language.text("취미", "Hobby")
        case .exercise: language.text("운동", "Exercise")
        case .restaurant: language.text("식당", "Restaurant")
        case .custom: language.text("기타", "Other")
        }
    }
}
