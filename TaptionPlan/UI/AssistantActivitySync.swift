import CryptoKit
import Foundation
import TaptionPlanCore
import UIKit

extension AssistantActivityUploadGate {
    static let dayLimit = 40

    /// `updatedAt`은 매번 바뀌므로 빼고 잰다.
    static func hash(_ day: AssistantActivityDay) -> String {
        var stable = day
        stable.updatedAt = nil
        let data = (try? encoder.encode(stable)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func changed(_ days: [AssistantActivityDay], defaults: UserDefaults = .standard) -> [AssistantActivityDay] {
        let sent = stored(defaults)
        return days.filter { sent[$0.date] != hash($0) }
    }

    static func markSent(_ days: [AssistantActivityDay], defaults: UserDefaults = .standard) {
        var sent = stored(defaults)
        for day in days { sent[day.date] = hash(day) }
        let kept = sent.keys.sorted().suffix(dayLimit)
        defaults.set(sent.filter { kept.contains($0.key) }, forKey: defaultsKey)
    }

    private static func stored(_ defaults: UserDefaults) -> [String: String] {
        defaults.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
    }

    static func sentHashes(_ defaults: UserDefaults = .standard) -> [String: String] { stored(defaults) }

    /// 하루 기록 만들기·해시·JSON 묶기는 메인 액터 밖에서 한다(REV1110A06). 바뀐 날만 묶어 돌려준다.
    nonisolated static func prepare(
        _ inputs: [AssistantActivityInput], level: AssistantShareLevel, stamp: String, sent: [String: String], retentionDays: Int
    ) async -> [(days: [AssistantActivityDay], body: Data)] {
        var changed: [AssistantActivityDay] = []
        for input in inputs {
            guard var day = AssistantActivityBuilder.make(input, level: level) else { continue }
            day.updatedAt = stamp
            if sent[day.date] != hash(day) { changed.append(day) }
            await Task.yield()
        }
        return bodies(changed, retentionDays: retentionDays)
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private struct Upload: Encodable {
        var format = "bokki-activity"
        var version = 1
        var retentionDays: Int
        var days: [AssistantActivityDay]
    }

    /// 64KB 제한 안에 들도록 여러 날을 나눠 담는다. 하루가 혼자 넘으면 그날은 뺀다.
    static func bodies(_ days: [AssistantActivityDay], retentionDays: Int, limit: Int = 60_000) -> [(days: [AssistantActivityDay], body: Data)] {
        var result: [(days: [AssistantActivityDay], body: Data)] = []
        var current: [AssistantActivityDay] = []
        func encode(_ group: [AssistantActivityDay]) -> Data? {
            try? encoder.encode(Upload(retentionDays: retentionDays, days: group))
        }
        var accepted: Data?
        for day in days {
            if current.count < 7, let body = encode(current + [day]), body.count <= limit {
                current.append(day)
                accepted = body
                continue
            }
            if let accepted { result.append((current, accepted)) }
            current = []
            accepted = nil
            if let single = encode([day]), single.count <= limit {
                current = [day]
                accepted = single
            }
        }
        if let accepted { result.append((current, accepted)) }
        return result
    }
}

/// 연속 변경은 합치되 전송 중 바뀐 설정은 완료 후 다시 읽는다.
@MainActor
final class AssistantSettingsSyncQueue {
    private var pending: (() async -> Void)?
    private var worker: Task<Void, Never>?

    @discardableResult
    func submit(_ action: @escaping () async -> Void) -> Task<Void, Never> {
        pending = action
        if let worker { return worker }
        let task = Task { @MainActor in
            defer { worker = nil }
            while pending != nil {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let current = pending else { break }
                pending = nil
                await current()
            }
        }
        worker = task
        return task
    }
}

/// 하루 기록을 중계 서버에 올린다. 앱을 열 때·떠날 때·기록이 저장된 뒤(5분에 한 번) 돈다. 실패는 진단 기록만 남긴다.
@MainActor
enum AssistantActivitySync {
    private static let settingsQueue = AssistantSettingsSyncQueue()

    static func settingsChanged(model: AppModel) {
        settingsQueue.submit { [weak model] in
            guard let model else { return }
            while isBusy {
                guard !model.isAppLocked, !TaptionExternalPrivacyStore.isLocked else { return }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            await run(model: model, settingsOnly: true)
        }
    }

    static let minimumInterval: TimeInterval = 5 * 60
    static let sharedKey = AssistantActivityFlags.sharedKey
    static let pendingClearKey = AssistantActivityFlags.pendingClearKey
    private static var lastRunAt = Date.distantPast
    private static var trailing: Task<Void, Never>?
    private static var isRunning = false
    /// 다른 올리기가 돌거나 주 키를 바꾸는 중이라 `run`이 바로 돌아오는 상태.
    static var isBusy: Bool { isRunning || AssistantRelayGate.isRotating }
    /// 서버가 잠시 뒤 다시 하라고 했으면(옮기는 중·쓰기 한도) 그때까지 올리지 않는다.
    private static var uploadsBlockedUntil = Date.distantPast

    /// 저장 뒤 부른다. 5분 안에 이미 올렸으면 남은 시간 뒤 한 번만 오늘을 올린다.
    static func requestSoon(model: AppModel) {
        guard trailing == nil, TripRelay.isAvailable else { return }
        let wait = max(0, minimumInterval - Date.now.timeIntervalSince(lastRunAt))
        trailing = Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            trailing = nil
            await run(model: model, dayCount: 1)
        }
    }

    /// 오늘과 지난 `dayCount - 1`일 중 바뀐 날을 올린다. 공유를 껐으면 서버 기록을 한 번 지운다.
    static func run(
        model: AppModel, dayCount: Int = 7, defaults: UserDefaults = .standard, env: AssistantRegistration.Environment = .live,
        settingsOnly: Bool = false
    ) async {
        guard env.host != nil, AssistantRegistration.isReady(env), !isRunning, AssistantRelayGate.begin() else { return }
        isRunning = true
        defer {
            isRunning = false
            AssistantRelayGate.end()
        }
        if settingsOnly {
            guard !model.isAppLocked, !TaptionExternalPrivacyStore.isLocked, AssistantShareLevel.current(defaults) != .off,
                  !AssistantServerErase.isPending(defaults), !defaults.bool(forKey: pendingClearKey),
                  Date.now >= uploadsBlockedUntil else { return }
            await AssistantAppStateSync.run(model: model, defaults: defaults, env: env)
            return
        }
        lastRunAt = .now
        // 「모든 데이터 삭제」의 서버 지우기를 마치기 전에는 아무것도 다시 올리지 않는다(ASR1124A01).
        if AssistantServerErase.isPending(defaults), await !AssistantServerErase.resume(env: env) { return }
        let level = AssistantShareLevel.current(defaults)
        guard level != .off else {
            if defaults.bool(forKey: sharedKey) || defaults.bool(forKey: pendingClearKey) { await clearRemote(defaults: defaults, env: env) }
            await AssistantAppStateSync.run(model: model, defaults: defaults, env: env)
            return
        }
        // 더 자세한 예전 기록이 서버에 남아 있으면 먼저 지운다. 못 지우면 다음에 다시 한다.
        if defaults.bool(forKey: pendingClearKey), await !clearRemote(defaults: defaults, env: env) { return }
        let live = env.session === TripRelay.relaySession || env.session === URLSession.shared
        guard !TaptionExternalPrivacyStore.isLocked, !live || Date.now >= uploadsBlockedUntil else { return }
        let now = Date.now, calendar = Calendar.autoupdatingCurrent
        let retention = AssistantRetention.current(defaults).rawValue
        guard let master = env.secrets.read(.master) else { return }
        func permitted() -> Bool {
            !Task.isCancelled && !model.isAppLocked && !TaptionExternalPrivacyStore.isLocked &&
            AssistantShareLevel.current(defaults) == level && AssistantRetention.current(defaults).rawValue == retention &&
            !AssistantServerErase.isPending(defaults) && !defaults.bool(forKey: pendingClearKey)
        }
        var inputs: [AssistantActivityInput] = []
        for offset in 0..<max(1, min(dayCount, retention, 7)) {
            guard permitted() else { return }
            guard let date = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now)),
                  let input = await model.assistantActivityInput(for: date, now: now, calendar: calendar) else { continue }
            inputs.append(input)
        }
        let sent = AssistantActivityUploadGate.sentHashes(defaults)
        let stamp = AssistantActivityBuilder.Stamp(calendar: calendar).instant(now)
        let batches = await AssistantActivityUploadGate.prepare(inputs, level: level, stamp: stamp, sent: sent, retentionDays: retention)
        guard permitted(), env.secrets.read(.master) == master else { return }
        var count = 0
        for batch in batches {
            guard await postActivity(batch.body, days: batch.days.count, level: level, retentionDays: retention,
                                     master: master, env: env, defaults: defaults, permitted: permitted) else { return }
            AssistantActivityUploadGate.markSent(batch.days, defaults: defaults)
            // AI가 읽을 수 있게 된 날에서만 확인 거리를 고른다(AIQ1111A02).
            AITaskProducer.enqueue(batch.days, language: MapHomeLanguage.current, now: now, defaults: defaults)
            count += batch.days.count
        }
        if count > 0 { record("assistant_activity_uploaded", status: 201, days: count) }
        // 설정·가계부·받은 문자 같은 앱 상태도 바뀌었으면 올린다(ACX1112A01).
        await AssistantAppStateSync.run(model: model, defaults: defaults, env: env)
    }

    static func uploadBackoff(status: Int, body: Data) -> TimeInterval? {
        guard status == 429 || (500...599).contains(status) else { return nil }
        return TripRelay.retryDelay(header: nil, body: body)
    }

    /// 자동 동기화와 직접 승인한 하루에 같은 철회·보관 기간 검사를 적용한다.
    static func postActivity(_ body: Data, days: Int, level: AssistantShareLevel, retentionDays: Int,
                             master: String, env: AssistantRegistration.Environment, defaults: UserDefaults,
                             permitted: @MainActor () -> Bool) async -> Bool {
        func current() -> Bool {
            !Task.isCancelled && permitted() && level != .off && AssistantShareLevel.current(defaults) == level &&
            AssistantRetention.current(defaults).rawValue == retentionDays && !AssistantServerErase.isPending(defaults) &&
            !defaults.bool(forKey: pendingClearKey) && env.secrets.read(.master) == master
        }
        guard current() else { return false }
        let reply = await RelayCall("/activity", method: "POST", body: body).send(token: master, env: env).reply
        guard env.secrets.read(.master) == master, !AssistantServerErase.isPending(defaults) else { return false }
        if AssistantShareLevel.isDowngrade(from: level, to: AssistantShareLevel.current(defaults))
            || AssistantRetention.current(defaults).rawValue < retentionDays {
            requestClear(defaults: defaults)
            await clearRemote(defaults: defaults, env: env)
            return false
        }
        guard reply?.status == 201 else {
            record("assistant_activity_upload_failed", status: reply?.status ?? -1, days: days)
            if let reply, let delay = uploadBackoff(status: reply.status, body: reply.data) {
                uploadsBlockedUntil = Date.now.addingTimeInterval(delay)
            }
            return false
        }
        // 화면에서 취소됐어도 이미 받은 서버 사본은 공유 해제 시 지워야 한다.
        defaults.set(true, forKey: sharedKey)
        return current()
    }

    /// 사용자가 승인한 하루만 기존 공유 규칙으로 다시 만든다. 다른 날짜의 자동 전송은 예약하지 않는다.
    static func shareRequestedDay(_ day: Date, model: AppModel, level: AssistantShareLevel, retention: AssistantRetention,
                                  stillSelected: @MainActor () -> Bool) async -> Bool {
        let env = AssistantRegistration.Environment.live
        let defaults = UserDefaults.standard
        @MainActor func permitted() -> Bool {
            !Task.isCancelled && stillSelected() && model.isSceneActive && !model.isAppLocked && !TaptionExternalPrivacyStore.isLocked &&
            level != .off && AssistantShareLevel.current() == level && AssistantRetention.current() == retention &&
            !AssistantServerErase.isPending(defaults) && !defaults.bool(forKey: pendingClearKey) && Date.now >= uploadsBlockedUntil
        }
        guard permitted(), day <= .now, !isRunning, AssistantRegistration.isReady(env),
              let master = env.secrets.read(.master), AssistantRelayGate.begin() else { return false }
        isRunning = true
        defer { isRunning = false; AssistantRelayGate.end() }
        let calendar = Calendar.current, now = Date.now
        guard await model.waitForFullHistory(), permitted(),
              let input = await model.assistantActivityInput(for: day, now: now, calendar: calendar, requireComplete: true),
              let batch = await AssistantActivityUploadGate.prepare([input], level: level,
                stamp: AssistantActivityBuilder.Stamp(calendar: calendar).instant(now), sent: [:], retentionDays: retention.rawValue).first,
              !AssistantActivityBuilder.hasCoordinates(String(decoding: batch.body, as: UTF8.self)),
              LedgerBook.shared.isLoaded, LedgerBook.shared.unreadable[LedgerBook.entryKind] == nil,
              permitted(), master == env.secrets.read(.master) else { return false }
        return await postActivity(batch.body, days: 1, level: level, retentionDays: retention.rawValue,
                                  master: master, env: env, defaults: defaults, permitted: permitted)
    }

    /// 공유 수준을 낮추거나 보관 기간을 줄였다. 서버의 날들을 지우도록 적어 둔다(다음 `run`이 지운 뒤 다시 올린다).
    static func requestClear(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: pendingClearKey)
        AssistantActivityUploadGate.reset(defaults: defaults)
    }

    /// 서버의 날들을 지운다. 지웠을 때만 true이고, 다음 실행이 새 설정으로 다시 올린다.
    @discardableResult
    static func clearRemote(defaults: UserDefaults = .standard, env: AssistantRegistration.Environment = .live) async -> Bool {
        // 주 키가 없으면 연동 키로 대신 부르지 않는다.
        guard let master = env.secrets.read(.master) else { return false }
        let reply = await RelayCall("/activity", method: "DELETE").send(token: master, env: env).reply
        guard env.secrets.read(.master) == master else { return false }
        guard let reply, (200..<300).contains(reply.status) else {
            record("assistant_activity_clear_failed", status: reply?.status ?? -1, days: 0)
            return false
        }
        defaults.set(false, forKey: sharedKey)
        defaults.set(false, forKey: pendingClearKey)
        AssistantActivityUploadGate.reset(defaults: defaults)
        return true
    }

    /// 백그라운드로 갈 때도 올릴 수 있게 잠깐 시간을 받는다.
    static func runInBackground(model: AppModel) {
        let application = UIApplication.shared
        let box = BackgroundTaskBox()
        box.id = application.beginBackgroundTask(withName: "assistant-activity") {
            MainActor.assumeIsolated { box.end(application) }
        }
        Task { @MainActor in
            await run(model: model)
            box.end(application)
        }
    }

    @MainActor
    private final class BackgroundTaskBox {
        var id = UIBackgroundTaskIdentifier.invalid

        func end(_ application: UIApplication) {
            guard id != .invalid else { return }
            application.endBackgroundTask(id)
            id = .invalid
        }
    }

    private static func record(_ event: String, status: Int, days: Int) {
        TaptionDiagnosticsLog.record(event, metrics: ["status": Double(status), "days": Double(days)])
    }
}

extension AppModel {
    /// 하루 기록의 재료. 지도 카운터·잠금 화면 요약과 같은 계산을 쓴다. 읽지 못한 날은 nil.
    func assistantActivityInput(for day: Date, now: Date, calendar: Calendar, requireComplete: Bool = false) async -> AssistantActivityInput? {
        let data = await planDayDataSnapshot(for: day, forceReload: false)
        if requireComplete && !data.isComplete { return nil }
        if data.sourceRevision == 0, data.actuals.isEmpty, data.travel.isEmpty, data.places.isEmpty { return nil }
        let span = MapHomeCounterTimelinePolicy.daySpan(of: day)
        let language = MapHomeLanguage.current
        let seconds = TaptionSealedDayBuilder.categoryDurations(
            actuals: data.actuals, travel: data.travel, stays: data.places,
            placeKinds: FrequentPlaceResolutionEngine().kindsByPlaceKey(settings.frequentPlaces),
            day: span, asOf: now
        )
        var titles: [String: String] = [:]
        for id in Set(seconds.keys).union(data.actuals.map(\.categoryID)) { titles[id] = assistantCategoryTitle(id, language: language) }
        let categories = seconds
            .filter { $0.key != "unconfirmed" && $0.value >= 60 }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { AssistantActivityDay.Category(id: $0.key, title: titles[$0.key] ?? $0.key, minutes: Int($0.value / 60)) }
        let plans = TaptionWatchDaySummaryFactory.make(plans: snapshot.plans, actuals: [], at: day, calendar: calendar)
        return AssistantActivityInput(
            day: day, calendar: calendar, language: language, categories: categories,
            steps: MapHomeCounterTimelinePolicy.stepCount(readings: data.readings, cutoff: nil),
            plansScheduled: plans.scheduledCount, plansCompleted: plans.completedCount,
            actuals: data.actuals, categoryTitles: titles,
            memos: snapshot.memos.filter { $0.occurredAt >= span.start && $0.occurredAt < span.end },
            stays: data.places, travel: data.travel,
            registeredNames: Dictionary(settings.frequentPlaces.map { ($0.stablePlaceKey, $0.displayName) }, uniquingKeysWith: { first, _ in first }),
            now: now,
            plans: snapshot.plans.filter { $0.span.end > span.start && $0.span.start < span.end },
            goals: snapshot.plans.filter { GoalRecordPolicy.isGoal($0) && $0.span.end > span.start && $0.span.start < span.end },
            tripStops: TravelFeature.isEnabled ? settings.travelPlanStops : [],
            tripItems: TravelFeature.isEnabled ? settings.travelTripItems ?? [] : [],
            ledger: await assistantLedger(on: span),
            budget: calendar.isDate(day, inSameDayAs: now) ? assistantBudget(now: now, calendar: calendar) : nil
        )
    }

    /// 이 달 예산을 정했을 때만. 쓴 돈은 가계부 화면이 예산과 견주는 값과 같다(일상 장부의 지출 + 이 달에 여행에서 쓴 내 몫, LTR1204A01).
    /// 가계부는 바로 앞에서 읽어 둔다.
    private func assistantBudget(now: Date, calendar: Calendar) -> AssistantActivityDay.Budget? {
        let month = LedgerBook.monthKey(now, calendar: calendar)
        guard let budget = LedgerBook.shared.budget(for: month) else { return nil }
        let tripSpent = calendar.dateInterval(of: .month, for: now)
            .map { LedgerBook.shared.tripRollups(from: $0.start, to: $0.end).reduce(0) { $0 + $1.amountKRW } } ?? 0
        let spent = LedgerBook.total(LedgerBook.shared.entries(inMonth: month, calendar: calendar).filter(LedgerBook.shared.isDaily), .expense) + tripSpent
        return AssistantActivityDay.Budget(month: month, amountKRW: budget.amountKRW, spentKRW: spent)
    }

    private func assistantLedger(on span: TimeSpan) async -> [LedgerEntry] {
        await LedgerBook.shared.load()
        // 실제로 쓰고 번 돈만: 일상↔여행 이체 짝 기록은 빼야 AI가 여행 돈을 두 번 세지 않는다(리뷰).
        return LedgerBook.shared.entries.filter { $0.transfer == nil && $0.occurredAt >= span.start && $0.occurredAt < span.end }
    }

    func assistantCategoryTitle(_ id: String, language: MapHomeLanguage) -> String {
        if let major = MapHomeSidebarMajorCategory.all().first(where: { $0.id == id }) { return major.localizedTitle(language) }
        return snapshot.categories.first { $0.id == id }?.name ?? id
    }
}

// MARK: 등록부 동작 2묶음 — 일정 (ACT1114A07). 새 파일을 늘리지 않으려고 여기 둔다.

extension AssistantOperations.PlanQuickAction: AssistantOperation {
    /// 받는 이름(`actionNames`)과 위젯 동작.
    static let actions: [String: WidgetAction] = [
        "complete": .complete, "postpone30": .postponeThirtyMinutes, "moveToNextFree": .moveToNextFreeTime, "stop": .stopCurrentActivity,
    ]

    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard let action = Self.actions[actionName] else { return .rejected("invalid") }
        guard let plan = model.snapshot.plans.first(where: { $0.id == planID }) else { return .rejected("no_plan") }
        switch action {
        case .postponeThirtyMinutes, .moveToNextFreeTime:
            // 시각을 옮기는 것은 사용자가 만든 일정만(캘린더·루틴은 그쪽에서).
            guard AssistantPlanLookup.isEditable(plan), !GoalRecordPolicy.isGoal(plan) else { return .rejected("not_editable") }
            guard !model.isSharedTripPlan(plan.id) else { return .rejected("shared_trip") }
        case .stopCurrentActivity:
            guard plan.status == .running else { return .rejected("not_running") }
        case .complete:
            guard plan.status != .completed else { return .rejected("no_change") }
        }
        let actuals = Dictionary(model.snapshot.actuals.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let errorBefore = model.userFacingError
        await model.performQuickAction(action, planID: planID)
        guard let updated = model.snapshot.plans.first(where: { $0.id == planID }), updated != plan else {
            // 옮길 자리가 없는 것 같은 실패는 AI 결과로만 알린다.
            model.userFacingError = errorBefore
            return .rejected("schedule_failed")
        }
        let changed = model.snapshot.actuals.filter { actuals[$0.id] != $0 }.map(\.id)
        let done = updated.status == .completed ? " · " + host.language.text("완료", "Done") : ""
        return AssistantEditResult(before: AssistantEditText.plan(plan), after: AssistantEditText.plan(updated) + done, actualIDs: Set(changed))
    }
}

extension AssistantOperations {
    static func describe(_ item: TravelTripItem) -> String {
        "\(AssistantDataText.day(item.start)) \(AssistantEditText.clock(item.start))–\(AssistantEditText.clock(item.end)) \(item.title)"
    }
}

extension AssistantOperations.AddTripItem: AssistantOperation {
    var kind: TripImportItem.Kind { TripImportItem.Kind(rawValue: kindName) ?? .activity }

    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model, settings = model.snapshot.settings
        let known = (settings.travelTrips ?? []).contains { $0.id == tripID } || (settings.travelTripItems ?? []).contains { $0.tripID == tripID }
            || settings.travelPlanStops.contains { $0.tripID == tripID }
        guard known else { return .rejected("no_trip") }
        guard !model.isSharedTrip(tripID) else { return .rejected("shared_trip") }
        guard let itemID = await model.addTripItem(
            tripID: tripID, kind: kind, title: title, start: start, end: end, offsetSeconds: offset, note: note,
            plannedSpendKRW: plannedSpendKRW, travelMode: modeName, travelMinutes: minutes
        ),
              let item = model.snapshot.settings.travelTripItems?.first(where: { $0.tripID == tripID && $0.itemID == itemID })
        else { return .rejected("trip_failed") }
        // 조각(미정)이나 예약으로 올라온 일정은 상태를 함께 정한다(AIT1116A01).
        if let statusName, statusName != "planned" {
            model.setTripItemStatus(TripItemStatus(raw: statusName), tripID: tripID, itemID: itemID)
        }
        let saved = model.snapshot.settings.travelTripItems?.first(where: { $0.tripID == tripID && $0.itemID == itemID }) ?? item
        TravelAIHighlight.shared.show(trip: tripID, item: itemID)
        return AssistantEditResult(after: AssistantOperations.describe(saved))
    }
}

extension AssistantOperations.UpdateTripItem: AssistantOperation {
    var kind: TripImportItem.Kind? { kindName.flatMap(TripImportItem.Kind.init(rawValue:)) }

    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        func current() -> TravelTripItem? { model.snapshot.settings.travelTripItems?.first { $0.tripID == tripID && $0.itemID == itemID } }
        guard !model.isSharedTrip(tripID) else { return .rejected("shared_trip") }
        guard let item = current() else { return .rejected("no_trip_item") }
        let newStart = start ?? item.start
        let newEnd = end ?? (start == nil ? item.end : newStart.addingTimeInterval(item.end.timeIntervalSince(item.start)))
        guard newEnd > newStart else { return .rejected("invalid_time") }
        let newKind = kind ?? TripImportItem.Kind(rawValue: item.kind) ?? .other
        let newSpend: Double? = plannedSpendKRW.map { $0 > 0 ? $0 : nil } ?? item.plannedSpendKRW
        let newMode = modeName ?? item.travelMode
        let newMinutes = minutes ?? item.travelMinutes
        let same = (title ?? item.title) == item.title && newStart == item.start && newEnd == item.end && newKind.rawValue == item.kind
            && (note ?? item.note) == item.note && newSpend == item.plannedSpendKRW && newMode == item.travelMode && newMinutes == item.travelMinutes
        guard !same else { return .rejected("no_change") }
        let style: (colorHex: String?, plannedSpendKRW: Double?)? = plannedSpendKRW != nil ? (item.colorHex, newSpend) : nil
        let travel: (mode: String?, minutes: Int?)? = (modeName != nil || minutes != nil) ? (modeName, minutes) : nil
        guard await model.updateTripItem(
            tripID: tripID, itemID: itemID, kind: newKind, title: title ?? item.title, start: newStart, end: newEnd,
            note: note, style: style, travel: travel
        ),
              let updated = current() else { return .rejected("trip_failed") }
        return AssistantEditResult(before: AssistantOperations.describe(item), after: AssistantOperations.describe(updated))
    }
}

extension AssistantOperations.DeleteTripItem: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard let item = model.snapshot.settings.travelTripItems?.first(where: { $0.tripID == tripID && $0.itemID == itemID }) else { return .rejected("no_trip_item") }
        guard !model.isSharedTrip(tripID) else { return .rejected("shared_trip") }
        guard await model.deleteTripItemWithDetails(tripID: tripID, itemID: itemID) != nil else { return .rejected("trip_failed") }
        return AssistantEditResult(before: AssistantOperations.describe(item), after: host.deleted)
    }
}

extension AssistantOperations.ConfirmTripItem: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard !model.isSharedTrip(tripID) else { return .rejected("shared_trip") }
        guard let item = model.snapshot.settings.travelTripItems?.first(where: { $0.tripID == tripID && $0.itemID == itemID }) else { return .rejected("no_trip_item") }
        let mark: TravelVisitMark? = decision == "visited" ? .visited : decision == "skipped" ? .skipped : nil
        let beforeMark = TravelVisitMark(stored: item.status)
        guard beforeMark != mark else { return .rejected("no_change") }
        await model.setTripVisitMark(mark, tripID: tripID, itemID: itemID)
        func label(_ value: TravelVisitMark?) -> String {
            switch value {
            case .visited: host.language.text("갔음", "Visited")
            case .skipped: host.language.text("건너뜀", "Skipped")
            case nil: host.language.text("미확정", "Unconfirmed")
            }
        }
        return AssistantEditResult(
            before: "\(item.title) · \(label(beforeMark))",
            after: "\(item.title) · \(label(mark))"
        )
    }
}

// MARK: 등록부 동작 3묶음 — 기록 (ACT1114A07)

/// 지도 화면이 찾아 둔 탑승 후보. 화면이 새로 계산할 때마다 바꿔 둔다. 기기 밖으로는 이름·종류·시각만 나간다.
@MainActor
enum AssistantBoardingCandidates {
    static var current: [TransitBoardingCandidate] = []
    static let limit = 20

    /// 밖에 보이는 id. 후보 열쇠에는 장소 id가 들어 있어 그대로 내보내지 않는다.
    static func publicID(_ candidate: TransitBoardingCandidate) -> String {
        SHA256.hash(data: Data(candidate.id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

extension AssistantOperations.DeleteManualRecord: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard let actual = model.snapshot.actuals.first(where: { $0.id == recordID }) else { return .rejected("no_record") }
        guard actual.source == .manual else { return .rejected("not_editable") }
        let errorBefore = model.userFacingError
        await model.deleteActual(recordID)
        guard !model.snapshot.actuals.contains(where: { $0.id == recordID }) else {
            model.userFacingError = errorBefore
            return .rejected("edit_failed")
        }
        var result = AssistantEditResult(before: AssistantEditText.record(actual), after: host.deleted, actualIDs: [recordID])
        result.suppressedActualIDs = [recordID]
        return result
    }
}

extension AssistantOperations.LinkRecordToPlan: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard let actual = model.snapshot.actuals.first(where: { $0.id == recordID }) else { return .rejected("no_record") }
        guard let plan = model.snapshot.plans.first(where: { $0.id == planID }) else { return .rejected("no_plan") }
        guard actual.planID != planID, actual.routineID != planID else { return .rejected("no_change") }
        let errorBefore = model.userFacingError
        await model.connectActualRecord(recordID, toGoal: planID)
        guard let linked = model.snapshot.actuals.first(where: { $0.id == recordID }), linked.planID == planID || linked.routineID == planID else {
            // 시간이 겹치지 않는 것 같은 실패는 AI 결과로만 알린다.
            model.userFacingError = errorBefore
            return .rejected("not_linkable")
        }
        return AssistantEditResult(before: AssistantEditText.record(actual), after: "\(AssistantEditText.record(linked)) → \(plan.title)", actualIDs: [recordID])
    }
}

extension AssistantOperations.ResolveBoarding: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model, language = host.language
        // 지도 화면이 지금 묻고 있는 후보에만 답한다. 여기서 새로 찾지 않는다.
        guard let candidate = AssistantBoardingCandidates.current.first(where: { AssistantBoardingCandidates.publicID($0) == candidateID })
        else { return .rejected("no_candidate") }
        var result = AssistantEditResult(before: "\(AssistantEditText.clock(candidate.span.start)) \(candidate.name)")
        result.movementBefore = .init(model.snapshot, ids: Set(candidate.travelSegmentIDs))
        let errorBefore = model.userFacingError
        let saved: Bool
        if confirms { saved = await model.confirmTransitBoarding(candidate) } else { saved = await model.deleteTransitBoardingCandidate(candidate) }
        guard saved else {
            model.userFacingError = errorBefore
            return .rejected("edit_failed")
        }
        AssistantBoardingCandidates.current.removeAll { $0.id == candidate.id }
        result.after = confirms ? TravelMapMode(candidate.mode).title(language) : host.deleted
        return result
    }
}

extension AssistantOperations.SplitRecord: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard let actual = model.snapshot.actuals.first(where: { $0.id == recordID }),
              let endAt = actual.endedAt else { return .rejected("no_record") }
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: actual.startedAt)
        let splitDate = dayStart.addingTimeInterval(TimeInterval(splitMinutes * 60))
        guard splitDate > actual.startedAt, splitDate < endAt else { return .rejected("bad_time") }
        let validIDs = Set(model.snapshot.categories.map(\.id))
            .union(RecordClassificationCatalog.categoryIDs)
        if let firstCategoryID, !validIDs.contains(firstCategoryID) { return .rejected("bad_category") }
        if let secondCategoryID, !validIDs.contains(secondCategoryID) { return .rejected("bad_category") }

        let before = AssistantEditText.record(actual)
        guard let secondID = await model.splitActualRecord(
            recordID,
            at: splitDate,
            firstTitle: firstTitle,
            firstCategoryID: firstCategoryID,
            secondTitle: secondTitle,
            secondCategoryID: secondCategoryID
        ) else { return .rejected("edit_failed") }
        let firstAfter = model.snapshot.actuals.first { $0.id == recordID }.map(AssistantEditText.record) ?? before
        let secondAfter = model.snapshot.actuals.first { $0.id == secondID }.map(AssistantEditText.record) ?? ""
        return AssistantEditResult(
            before: before,
            after: "\(firstAfter) / \(secondAfter)",
            actualIDs: [recordID, secondID]
        )
    }
}

extension AssistantOperations.SetStayPlace: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let model = host.model
        guard let actual = model.snapshot.actuals.first(where: { $0.id == recordID }) else { return .rejected("no_record") }
        let pickedName: String
        if let index = candidateIndex {
            let candidates = StayPlaceNaming.candidateNames(actual)
            guard index >= 1, index <= candidates.count else { return .rejected("bad_candidate") }
            pickedName = candidates[index - 1]
        } else if let placeName {
            pickedName = placeName
        } else {
            return .rejected("bad_candidate")
        }
        let validIDs = Set(model.snapshot.categories.map(\.id))
            .union(RecordClassificationCatalog.categoryIDs)
        if let categoryID, !validIDs.contains(categoryID) {
            return .rejected("bad_category")
        }
        let before = AssistantEditText.record(actual)
        let title = StayPlaceNaming.title(picking: pickedName, current: actual.title)
        let option = AssistantActivityTarget.option(for: actual, title: title, categoryID: categoryID)
        await model.updateActualActivity(recordID, with: option)
        guard let updated = model.snapshot.actuals.first(where: { $0.id == recordID }) else {
            return .rejected("edit_failed")
        }
        return AssistantEditResult(
            before: before,
            after: AssistantEditText.record(updated),
            actualIDs: [recordID]
        )
    }
}

