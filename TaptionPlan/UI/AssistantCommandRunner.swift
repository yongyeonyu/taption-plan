import Foundation
import Observation
import UIKit

/// 명령 처리 장부(REV1110A06). 반영 중인 명령 하나와, 아직 서버에 알리지 못한 결과를 기기에 둔다.
/// 결과를 서버가 받은 뒤에만 큐에서 지우므로, 도중에 앱이 꺼지거나 전송이 실패해도 AI가 결과를 잃지 않는다.
@MainActor
struct AssistantCommandJournal {
    static let inProgressKey = "assistantCommandInProgressID"
    static let outboxKey = "assistantCommandPendingResults"
    private static let reviewKey = "assistantTripEditReviewIDs"
    var reviewIDs: Set<String> { Set(defaults.stringArray(forKey: Self.reviewKey) ?? []) }

    func requireReview(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let stored = reviewIDs
        guard !ids.isSubset(of: stored) else { return }
        defaults.set(Array(stored.union(ids)), forKey: Self.reviewKey)
    }

    static let outboxLimit = 200
    /// 서버가 한 번에 받는 결과 수.
    static let chunk = 50

    var defaults: UserDefaults
    var logFile: URL

    /// 시험은 따로 만든 저장소마다 다른 「AI가 한 일」 파일을 쓴다.
    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard !defaults.isAppSettings else {
            logFile = AssistantActionLog.url
            return
        }
        let name = defaults.string(forKey: "assistantLogTestFile") ?? UUID().uuidString
        defaults.set(name, forKey: "assistantLogTestFile")
        logFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-log.json")
    }

    func begin(_ id: String) { defaults.set(id, forKey: Self.inProgressKey) }

    /// 명령 하나를 마쳤다. 되돌리기 정보와 결과를 적고 처리한 id로 기억한다.
    func finish(_ result: AssistantCommandOutcome.Result, entry: AssistantLogEntry?) {
        if let entry { AssistantActionLog.append([entry], to: logFile) }
        record([result])
        defaults.removeObject(forKey: Self.inProgressKey)
    }

    /// 결과와 따로 「AI가 한 일」에만 적는다(거절한 명령).
    func log(_ entries: [AssistantLogEntry]) { AssistantActionLog.append(entries, to: logFile) }

    func recordDecline(_ batch: AssistantCommandBatch) {
        record((batch.commands.map(\.id) + batch.invalidIDs).map { .init(id: $0, applied: false, reason: "declined") })
    }

    func record(_ results: [AssistantCommandOutcome.Result]) {
        guard !results.isEmpty else { return }
        let ids = Set(results.map(\.id))
        save(pending.filter { !ids.contains($0.id) } + results)
        AssistantCommandLedger.remember(results.map(\.id), defaults: defaults)
        let awaiting = reviewIDs
        if !awaiting.isDisjoint(with: ids) {
            let remaining = awaiting.subtracting(ids)
            if remaining.isEmpty { defaults.removeObject(forKey: Self.reviewKey) }
            else { defaults.set(Array(remaining), forKey: Self.reviewKey) }
        }
    }

    var pending: [AssistantCommandOutcome.Result] {
        (defaults.array(forKey: Self.outboxKey) as? [[String: String]] ?? []).compactMap { value in
            value["id"].map { .init(id: $0, applied: value["status"] == "applied", reason: value["reason"]) }
        }
    }

    func delivered(_ ids: [String]) { save(pending.filter { !ids.contains($0.id) }) }

    /// 반영하다 앱이 꺼진 명령. 「AI가 한 일」에 남았으면 반영된 것이고, 아니면 알 수 없어 `interrupted`로 알린다.
    /// 한 달 보관 기한을 보는 시점은 기본이 지금이다. 기록이 기한을 넘겨 사라지면
    /// 반영 여부를 알 수 없어 `interrupted`가 되므로, 시험은 고정 시각을 넘겨 실행일과 무관하게 본다.
    func resolveInterrupted(now: Date = .now) {
        guard let id = defaults.string(forKey: Self.inProgressKey) else { return }
        let applied = AssistantActionLog.load(from: logFile, now: now).contains { $0.commandID == id && $0.rejectedReason == nil }
        record([.init(id: id, applied: applied, reason: applied ? nil : "interrupted")])
        defaults.removeObject(forKey: Self.inProgressKey)
    }

    private func save(_ results: [AssistantCommandOutcome.Result]) {
        defaults.set(results.suffix(Self.outboxLimit).map { result -> [String: String] in
            var value = ["id": result.id, "status": result.applied ? "applied" : "rejected"]
            if let reason = result.reason { value["reason"] = reason }
            return value
        }, forKey: Self.outboxKey)
    }
}

/// 명령 받기 → 반영 → 결과 보고 → 하루 기록 올리기. 앱을 열 때와 백그라운드 새로 고침이 함께 쓴다(AIR1110A02).
@MainActor
enum AssistantCommandRunner {
    enum Result {
        case nothing
        case applied(AssistantCommandOutcome)
        /// 기존 항목을 20개 넘게 바꾸는 묶음. 아무것도 반영하지 않았다.
        case needsConfirmation(AssistantCommandBatch)
    }

    private static var isRunning = false
    /// 마지막 명령 확인이 서버에 닿지 못했는지(RTA1120A01의 연속 실패 표시용).
    static var lastFetchFailed = false
    /// 확인을 요청한 명령은 5분이 지나도 자동 반영하지 않는다.
    static func needsEditReview(_ batch: AssistantCommandBatch, defaults: UserDefaults = .standard) -> Bool {
        let reviewIDs = AssistantCommandJournal(defaults: defaults).reviewIDs
        return batch.commands.contains { reviewIDs.contains($0.id) }
    }

    private static var claimed: Set<String> = []

    static func run(
        model: AppModel, defaults: UserDefaults = .standard, env: AssistantRegistration.Environment = .live
    ) async -> Result {
        // 연결이 없으면 이전 실패 값을 남기지 않는다(연결을 끊은 사용자에게 오래된 오류 문구가 다시 뜨지 않게).
        guard env.host != nil, AssistantRegistration.isReady(env) else { lastFetchFailed = false; return .nothing }
        guard !isRunning, AssistantRelayGate.begin() else { return .nothing }
        isRunning = true
        defer {
            isRunning = false
            AssistantRelayGate.end()
        }
        let journal = AssistantCommandJournal(defaults: defaults)
        journal.resolveInterrupted()
        await deliver(journal, env: env)
        guard let fetched = await TripRelay.fetchCommands(env: env) else { lastFetchFailed = true; return .nothing }
        lastFetchFailed = false
        let waiting = Set(journal.pending.map(\.id)).union(claimed)
        await deleteReported(fetched, waiting: waiting, defaults: defaults, env: env)
        var batch = AssistantCommandLedger.unseen(fetched, defaults: defaults).excluding(waiting)
        if !batch.commands.isEmpty {
            // 지금 살아 있는 연결 키가 보낸 것만 반영한다. 목록을 못 읽으면 다음에 다시 본다(SEC1110A02).
            guard let keys = await TripRelay.scopedKeys(env: env) else { return .nothing }
            let split = AssistantKeyFilter.split(batch, active: AssistantKeyFilter.activeIDs(keys), builtIn: AssistantAIConsent.current(defaults).cloud)
            batch = split.kept
            let disabled = batch.commands.filter { !TravelFeature.allowsAction($0.action) }
            if !disabled.isEmpty {
                journal.record(disabled.map { .init(id: $0.id, applied: false, reason: "disabled") })
                journal.log(disabled.map { AssistantLogEntry.rejected($0, reason: "disabled", defaults: defaults) })
                batch = batch.excluding(Set(disabled.map(\.id)))
            }
            journal.record(split.inactiveIDs.map { .init(id: $0, applied: false, reason: "revoked") })
            await deliver(journal, env: env)
        }
        guard !batch.commands.isEmpty || !batch.invalidIDs.isEmpty else { return .nothing }
        let plans = model.snapshot.plans
        let bulk = AssistantBatchPolicy.needsConfirmation(batch, defaults: defaults, plans: plans)
        var held = Set<String>(), reviewIDs = Set<String>()
        for command in batch.commands {
            let needsBYOA = AssistantBYOAWritePolicy.requiresApproval(command, defaults: defaults)
            switch AssistantLiveSync.shared.protection(for: command.action, plans: plans) {
            case .wait: held.insert(command.id)
            case .confirm: reviewIDs.insert(command.id)
            case .allow: if needsBYOA { reviewIDs.insert(command.id) }
            }
        }
        journal.requireReview(reviewIDs)
        if !held.isEmpty {
            AssistantLiveSync.shared.deferForEdit()
            if bulk { return .nothing }
        }
        batch = batch.excluding(held)
        if bulk { return .needsConfirmation(batch) }
        let activeReviewIDs = journal.reviewIDs
        let reviewCommands = batch.commands.filter { activeReviewIDs.contains($0.id) }
        if !reviewCommands.isEmpty {
            let reviewSet = Set(reviewCommands.map(\.id))
            let autoBatch = batch.excluding(reviewSet)
            if !autoBatch.commands.isEmpty || !autoBatch.invalidIDs.isEmpty {
                _ = await apply(autoBatch, model: model, defaults: defaults, env: env)
            }
            return .needsConfirmation(AssistantCommandBatch(commands: reviewCommands, invalidIDs: []))
        }
        return await apply(batch, model: model, defaults: defaults, env: env).map(Result.applied) ?? .nothing
    }

    /// 확인 시트에서 「모두 반영」을 누르면 기준을 넘어도 반영한다.
    static func apply(
        _ batch: AssistantCommandBatch, model: AppModel, confirmed: Bool = false, defaults: UserDefaults = .standard, env: AssistantRegistration.Environment = .live
    ) async -> AssistantCommandOutcome? {
        // 확인 시트의 묶음은 오래됐을 수 있다: 그 사이 처리했거나 지금 다른 실행이 잡은 명령은 다시 보지 않는다(AIF1118A01).
        let batch = fresh(batch, defaults: defaults)
        let ids = Set(batch.commands.map(\.id) + batch.invalidIDs)
        guard !ids.isEmpty else { return nil }
        claimed.formUnion(ids)
        defer { claimed.subtract(ids) }
        let journal = AssistantCommandJournal(defaults: defaults)
        // 백그라운드 작업이 시간을 넘겨 취소돼도 반영 도중 저장이 끊기지 않게 따로 돌린다.
        let applying = Task { @MainActor in await model.applyAssistantCommands(batch, defaults: defaults, journal: journal, confirmed: confirmed) }
        guard let outcome = await applying.value, !outcome.results.isEmpty else { return nil }
        await deliver(journal, env: env)
        await AssistantActivitySync.run(model: model, defaults: defaults, env: env)
        return outcome
    }

    /// 「반영하지 않기」. 거절로 알리고 큐에서 지운다.
    static func decline(
        _ batch: AssistantCommandBatch, defaults: UserDefaults = .standard, env: AssistantRegistration.Environment = .live
    ) async {
        let journal = AssistantCommandJournal(defaults: defaults)
        let batch = fresh(batch, defaults: defaults)
        journal.recordDecline(batch)
        await deliver(journal, env: env)
    }

    /// 아직 처리하지 않았고 지금 반영 중도 아닌 명령만.
    private static func fresh(_ batch: AssistantCommandBatch, defaults: UserDefaults) -> AssistantCommandBatch {
        AssistantCommandLedger.unseen(batch, defaults: defaults).excluding(claimed)
    }

    /// 밀린 결과를 보낸다. 서버가 받은 것만 장부와 큐에서 지우고, 못 보낸 것은 다음에 다시 보낸다.
    static func deliver(_ journal: AssistantCommandJournal, env: AssistantRegistration.Environment) async {
        var rest = journal.pending
        while !rest.isEmpty {
            let part = Array(rest.prefix(AssistantCommandJournal.chunk))
            rest.removeFirst(part.count)
            guard await TripRelay.postResults(part, env: env) else { return }
            journal.delivered(part.map(\.id))
            await TripRelay.deleteCommands(part.map(\.id), env: env)
        }
    }

    /// 결과까지 보냈는데 큐에 남은 것(지우기 실패·서버 캐시)은 조용히 지운다.
    private static func deleteReported(
        _ fetched: AssistantCommandBatch, waiting: Set<String>, defaults: UserDefaults, env: AssistantRegistration.Environment
    ) async {
        let handled = Set(AssistantCommandLedger.handled(defaults))
        let ids = (fetched.commands.map(\.id) + fetched.invalidIDs).filter { handled.contains($0) && !waiting.contains($0) }
        await TripRelay.deleteCommands(ids, env: env)
    }

    /// 앱을 열지 않아도 iOS가 허락한 새로 고침 때 명령을 반영하고 바뀐 날을 올린다.
    /// 대표 결정(2026-11-10): 백그라운드·기기 잠금 중에도 명령을 전부 반영한다. 화면 알림은 띄우지 않고, 사생활 잠금 중에는 올리기만 쉰다.
    /// 큰 묶음은 반영하지 않고 서버에 남겨 다음에 앱을 열 때 묻는다. 남은 시간이 없으면 올리기는 건너뛴다.
    /// 위치 이벤트로 다시 켜졌을 때도 부른다(AIC1112A01). 그런 깨어남은 잦을 수 있어 5분에 한 번만 돌고, 프로세스가 새로 떠도 지키도록 기기에 적어 둔다.
    /// `force`(푸시로 깨어남, PSH1114A06)면 5분 간격을 보지 않고 바로 돌고, 질문·답도 올린다. 앨범은 보지 않는다.
    static func runInBackground(model: AppModel, budget: TimeInterval = 12, force: Bool = false) async {
        guard TripRelay.isAvailable, AssistantRegistration.isReady(), !model.isSceneActive,
              takeBackgroundTurn(minimum: force ? 0 : AssistantActivitySync.minimumInterval) else { return }
        // 지도 화면이 뜨지 않은 깨어남에서도 끝난 일 알림이 설정을 읽을 수 있게 한다(AIP1114A05).
        if AssistantCommandRefresh.model == nil { AssistantCommandRefresh.model = model }
        let deadline = Date.now.addingTimeInterval(budget)
        // 시간이 짧아 429는 기다리지 않는다.
        await TripRelay.$singleAttempt.withValue(true) {
            if case .needsConfirmation = await run(model: model) {
                TaptionDiagnosticsLog.record("assistant_background_batch_deferred")
            }
            if force, Date.now < deadline, !Task.isCancelled { await AssistantQuestionStore.shared.uploadIfNeeded() }
            guard Date.now < deadline, !Task.isCancelled else { return }
            await DeviceRecordQueryRunner.run(model: model)
            guard Date.now < deadline, !Task.isCancelled else { return }
            await AssistantActivitySync.run(model: model)
            // 규칙 묶음과 맡긴 일의 상태도 함께 맞춘다(AIX1114A01 P3·P5).
            guard Date.now < deadline, !Task.isCancelled else { return }
            await AssistantRuleStore.sync()
            guard Date.now < deadline, !Task.isCancelled else { return }
            await AITaskQueue.refresh()
        }
        // 남은 시간에 앨범의 새 영수증을 본다(RPA1114A01).
        if !force, Date.now < deadline, !Task.isCancelled { await ReceiptPhotoScanner.scan(deadline: deadline) }
    }
}

extension AssistantCommandRunner {
    static let backgroundRunKey = "assistantBackgroundRunAt"

    /// 마지막 백그라운드 실행에서 `minimum`이 지났으면 지금을 적고 true. 시계가 뒤로 갔으면 다시 허락한다.
    static func takeBackgroundTurn(
        now: Date = .now, defaults: UserDefaults = .standard, minimum: TimeInterval = AssistantActivitySync.minimumInterval
    ) -> Bool {
        let last = defaults.double(forKey: backgroundRunKey)
        let elapsed = now.timeIntervalSince1970 - last
        guard last == 0 || elapsed >= minimum || elapsed < 0 else { return false }
        defaults.set(now.timeIntervalSince1970, forKey: backgroundRunKey)
        return true
    }
}

/// 확인을 기다리는 큰 묶음과 잠깐 보이는 알림. 지도 화면 본문 상태를 늘리지 않게 따로 둔다(AIR1110A02).
@MainActor
@Observable
final class AssistantInbox {
    static let current = AssistantInbox()
    var pending: AssistantCommandBatch?
    private(set) var notice: String?

    /// 사생활 잠금 중에는 알림을 띄우지 않는다.
    func show(_ text: String?) {
        let next = TaptionExternalPrivacyStore.isLocked ? nil : text
        if next != notice { notice = next }
    }
}

/// 주기 확인과 당겨서 새로고침이 함께 쓴다. 지도 화면이 모델을 넣어 둔다(SYN1111A01).
@MainActor
enum AssistantCommandRefresh {
    static weak var model: AppModel?

    /// 명령을 받아 반영하고 알림을 띄운다. 새 명령이 있었으면 true. 429는 기다리지 않는다.
    /// `manual`(현재 위치 단추·당겨서 새로고침)이면 빠른 확인을 다시 시작한다.
    @discardableResult
    /// `light`는 짧은 실시간 확인용: 명령 받기·반영·결과 보고만 하고 무거운 곁일(규칙·영수증·질문 올리기)은 5분 경로에 둔다(RTA1120A01).
    static func now(language: MapHomeLanguage = .current, manual: Bool = false, light: Bool = false, checkDeviceQueries: Bool = false) async -> Bool {
        if manual { AssistantCommandPolling.manualAt = .now }
        guard let model else {
            // 모델이 아직 없어도 못 올린 일은 다시 올린다(AIP1114A05).
            await AITaskQueue.upload()
            return false
        }
        if !light { await AssistantPush.syncRegistration() }
        if checkDeviceQueries || !light { await DeviceRecordQueryRunner.run(model: model) }
        let result = await TripRelay.$singleAttempt.withValue(true) { await AssistantCommandRunner.run(model: model) }
        if !light {
            // 새 질문(답 기다림)과 아직 못 올린 답을 올린다(ASK1112A01).
            await AssistantQuestionStore.shared.uploadIfNeeded()
            // 규칙 묶음을 서버와 맞추고, 맡긴 일의 상태도 「AI」 탭을 열지 않아도 갱신한다(AIX1114A01 P3·P5).
            await AssistantRuleStore.sync()
            await AITaskQueue.refresh()
            ReceiptPhotoWatcher.shared.startIfNeeded()
            await ReceiptPhotoScanner.scan()
        }
        // 끝난 일 알림이 이번 확인에서 떴으면 명령 반영 알림과 한 줄로 보인다(AIP1114A05).
        let taskNotice = AITaskNotice.takeBanner()
        switch result {
        case let .applied(outcome):
            AssistantInbox.current.show([outcome.notice(language), taskNotice].compactMap { $0 }.joined(separator: " · "))
            return true
        case let .needsConfirmation(batch):
            AssistantInbox.current.pending = batch
            return true
        case .nothing:
            return false
        }
    }
}

/// 푸시(APNs, PSH1114A06). 외부 AI가 무언가 하면 서버가 종류만 실어 깨우고, 앱은 평소 확인과 같은 일을 바로 한다.
/// 푸시가 오지 않아도 5분 확인이 같은 일을 하므로, 푸시에 기대는 것은 빠르기뿐이다.
@MainActor
enum AssistantPush {
    enum Kind: String { case cmd, q, task, rules, query }

    nonisolated static let uploadedKey = AssistantRegistration.pushUploadedKey
    nonisolated static let uploadedAtKey = "assistantPushUploadedAt"
    /// 서버가 토큰을 지웠을 수 있어(만료·모두 끊기) 이만큼 지나면 다시 올린다.
    nonisolated static let reuploadAfter: TimeInterval = 7 * 86_400
    private static var requested = false
    /// 이번 실행에서 iOS가 준 토큰. 올리지 못했으면 다음 확인 때 다시 올린다.
    private static var token: String?

    nonisolated static var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    nonisolated static func kind(from userInfo: [AnyHashable: Any]) -> Kind? {
        (userInfo["k"] as? String).flatMap(Kind.init(rawValue:))
    }

    nonisolated static func hex(_ deviceToken: Data) -> String {
        deviceToken.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func needsUpload(token: String, environment: String, defaults: UserDefaults, now: Date = .now) -> Bool {
        guard defaults.string(forKey: uploadedKey) == "\(environment):\(token)" else { return true }
        let elapsed = now.timeIntervalSince1970 - defaults.double(forKey: uploadedAtKey)
        return elapsed < 0 || elapsed >= reuploadAfter
    }

    /// AI 연결이 있으면 iOS에 토큰을 청하고(실행마다 한 번), 연결이 없어졌으면 서버에 올려 둔 토큰을 지운다.
    static func syncRegistration(env: AssistantRegistration.Environment = .live) async {
        if MemoPolishQueue.hasConnection(env.defaults) {
            if let token { return await upload(token: token, env: env) }
            guard !requested, env.defaults.isAppSettings else { return }
            requested = true
            UIApplication.shared.registerForRemoteNotifications()
            return
        }
        requested = false
        guard env.defaults.string(forKey: uploadedKey) != nil, let master = env.secrets.read(.master),
              await RelayCall("/push/token", method: "DELETE").send(token: master, env: env).isSuccess else { return }
        env.defaults.removeObject(forKey: uploadedKey)
        env.defaults.removeObject(forKey: uploadedAtKey)
    }

    static func registered(_ deviceToken: Data) async {
        let value = hex(deviceToken)
        token = value
        await upload(token: value)
    }

    /// 주인 키로 `POST /push/token`. 같은 토큰은 다시 올리지 않는다.
    static func upload(token: String, environment: String = AssistantPush.environment, env: AssistantRegistration.Environment = .live) async {
        guard MemoPolishQueue.hasConnection(env.defaults), needsUpload(token: token, environment: environment, defaults: env.defaults),
              let master = env.secrets.read(.master) else { return }
        var payload = ["token": token, "env": environment]
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, !build.isEmpty, build.count <= 8, build.allSatisfy({ ("0"..."9").contains($0) }) {
            payload["build"] = build
        }
        let body = try? JSONSerialization.data(withJSONObject: payload)
        let call = body.map { RelayCall("/push/token", method: "POST", body: $0) }
        guard await call?.send(token: master, env: env).isSuccess == true else { return }
        env.defaults.set("\(environment):\(token)", forKey: uploadedKey)
        env.defaults.set(Date.now.timeIntervalSince1970, forKey: uploadedAtKey)
    }

    /// 푸시를 받았다. 앱이 앞에 있으면 평소 확인을, 아니면 백그라운드 확인을 간격 제한 없이 바로 돈다. `budget`초에서 끊는다.
    static func receive(_ userInfo: [AnyHashable: Any], budget: TimeInterval = 20) async -> UIBackgroundFetchResult {
        guard let kind = kind(from: userInfo), TripRelay.isAvailable, AssistantRegistration.isReady() else { return .noData }
        TaptionDiagnosticsLog.record("assistant_push_received", fields: ["kind": kind.rawValue])
        let work = Task { @MainActor () -> Bool in
            if let model = AssistantCommandRefresh.model, model.isSceneActive {
                await AssistantCommandRefresh.now()
                return true
            }
            guard await TaptionProAccessController.currentAccessGranted() else { return false }
            await AssistantCommandRunner.runInBackground(model: AppModel.backgroundTaskInstance(), budget: budget * 0.75, force: true)
            return true
        }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(budget))
            work.cancel()
        }
        let ran = await work.value
        timeout.cancel()
        return ran ? .newData : .noData
    }
}

// MARK: 동작 등록부의 적용 쪽 (ACT1114A07) — 새 파일을 늘리지 않으려고 여기 둔다.
// 읽기 형(`spec`·`init?(fields:)`)과 목록(`AssistantOperations.all`)은 `TaptionAssistantProtocol`에 있고(RMN1114A25),
// 앱은 형마다 `extension AssistantOperations.<형>: AssistantOperation`으로 `apply`를 단다. 빠진 형은 시험이 잡는다.

/// 등록부 동작 하나의 적용. `apply`가 화면이 쓰는 함수를 부른다.
protocol AssistantOperation: AssistantOperationReading {
    @MainActor func apply(host: AssistantOperationHost) async -> AssistantEditResult
}

/// 동작이 쓰는 것들: 앱 모델과 기기 저장소(시험은 따로 만든 것).
@MainActor
struct AssistantOperationHost {
    let model: AppModel
    let preferences: AssistantPreferenceStore

    var language: MapHomeLanguage { .current }
    var defaults: UserDefaults { preferences.defaults }
    var book: LedgerBook { preferences.ledger }
    var deleted: String { language.text("지움", "Deleted") }

    /// UserDefaults 값 하나를 바꾸고 전·후를 담는다. 바뀌지 않았으면 nil.
    func changing(_ key: String, _ body: () -> Void) -> AssistantAppChange.Stored? {
        let before = defaults.object(forKey: key)
        body()
        let after = defaults.object(forKey: key)
        guard !AssistantAppChange.Stored.same(before, after) else { return nil }
        return .init(key: key, before: AssistantAppChange.Stored.pack(before), after: AssistantAppChange.Stored.pack(after))
    }
}

// MARK: 등록부 동작 6묶음 — 시스템 (ACT1114A09). 권한 켜기·앱 잠금·PIN·전부 지우기는 넣지 않는다(대표 결정).

extension AssistantOperations.RefreshNow: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let language = host.language
        var result: AssistantEditResult
        switch target {
        case .records:
            // 시험 저장소로는 기기 자료를 다시 읽지 않는다.
            if host.preferences.isLive { await host.model.refreshConnectedRecordsNow() }
            result = AssistantEditResult(after: language.text("기록 새로고침", "Records refreshed"))
        case .cloud:
            guard host.model.cloudSyncService != nil else { return .rejected("not_available") }
            host.model.startManualCloudSync()
            result = AssistantEditResult(after: language.text("iCloud 동기화 시작", "iCloud sync started"))
        }
        result.cannotUndo = true
        return result
    }
}

extension AssistantOperations.StopTracking: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        guard let session = host.model.activeTrackingSession else { return .rejected("no_tracking") }
        await host.model.stopTracking()
        guard host.model.activeTrackingSession == nil else { return .rejected("edit_failed") }
        var result = AssistantEditResult(before: AssistantEditText.clock(session.startedAt), after: host.language.text("추적 끝냄", "Tracking stopped"))
        result.cannotUndo = true
        return result
    }
}

extension AssistantOperations.DisconnectCalendar: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let language = host.language
        var result: AssistantEditResult
        switch source {
        case .device:
            guard !host.model.settings.selectedCalendarIDs.isEmpty else { return .rejected("no_change") }
            await host.model.setCalendarEnabled(false)
            result = AssistantEditResult(before: language.text("기기 캘린더", "Device calendars"), after: language.text("연결 끊음", "Disconnected"))
        case .google:
            // 시험 저장소로는 실제 계정을 건드리지 않는다.
            guard host.preferences.isLive, GoogleCalendarAccount.shared.isConnected else { return .rejected("no_change") }
            await host.model.disconnectGoogleCalendar()
            result = AssistantEditResult(before: language.text("구글 캘린더", "Google Calendar"), after: language.text("연결 끊음", "Disconnected"))
        }
        result.cannotUndo = true
        return result
    }
}

extension AssistantOperations.RestoreFromBackup: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        host.preferences.screens.request(.dataProtection)
        var result = AssistantEditResult(after: AssistantScreen.dataProtection.title(host.language))
        result.appChange = AssistantAppChange(screen: .dataProtection)
        return result
    }
}

// MARK: 등록부 동작 — 승인 항목을 바로 실행으로 (APV1114A16). 승인 요청(`requestApproval`)의 종류마다 하나씩이고 스위치가 꺼져 있으면 거절된다.
// 자료 공유를 넓히거나 보관을 늘리거나 되돌릴 수 없는 것은 사용자가 켜기 전에는 꺼져 있다. 전부 지우기·PIN 바꾸기는 승인 요청으로만 한다(대표 결정).

extension AssistantOperations {
    /// 되돌리면 서버의 날들도 돌아간 설정으로 다시 맞춰야 하는 값.
    static let sharingKeys: Set<String> = [AssistantShareLevel.defaultsKey, AssistantRetention.defaultsKey]

    /// 공유 수준을 한쪽 방향으로만 바꾼다. 낮추면 서버에 올린 날들을 지우게 적어 둔다(설정 화면·승인과 같다).
    @MainActor
    fileprivate static func share(_ level: AssistantShareLevel, lowering: Bool, host: AssistantOperationHost) -> AssistantEditResult {
        let old = AssistantShareLevel.current(host.defaults)
        guard level != old else { return .rejected("no_change") }
        guard AssistantShareLevel.isDowngrade(from: old, to: level) == lowering else { return .rejected(lowering ? "not_lower" : "not_higher") }
        let change = host.changing(AssistantShareLevel.defaultsKey) { host.defaults.set(level.rawValue, forKey: AssistantShareLevel.defaultsKey) }
        if lowering { AssistantActivitySync.requestClear(defaults: host.defaults) }
        var result = AssistantEditResult(before: old.title(host.language), after: level.title(host.language))
        result.appChange = AssistantAppChange(stored: change.map { [$0] } ?? [])
        return result
    }

    /// 보관 기간을 한쪽 방향으로만 바꾼다. 줄이면 서버의 날들을 지우고, 늘리면 새 기간으로 다시 올리게 한다.
    @MainActor
    fileprivate static func retain(_ days: AssistantRetention, shortening: Bool, host: AssistantOperationHost) -> AssistantEditResult {
        let old = AssistantRetention.current(host.defaults)
        guard days != old else { return .rejected("no_change") }
        guard (days.rawValue < old.rawValue) == shortening else { return .rejected(shortening ? "not_shorter" : "not_longer") }
        let change = host.changing(AssistantRetention.defaultsKey) { host.defaults.set(days.rawValue, forKey: AssistantRetention.defaultsKey) }
        if shortening { AssistantActivitySync.requestClear(defaults: host.defaults) } else { AssistantActivityUploadGate.reset(defaults: host.defaults) }
        var result = AssistantEditResult(before: old.title(host.language), after: days.title(host.language))
        result.appChange = AssistantAppChange(stored: change.map { [$0] } ?? [])
        return result
    }
}

extension AssistantOperations.LowerShareLevel: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult { AssistantOperations.share(level, lowering: true, host: host) }
}

extension AssistantOperations.RaiseShareLevel: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult { AssistantOperations.share(level, lowering: false, host: host) }
}

extension AssistantOperations.ShortenRetention: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult { AssistantOperations.retain(days, shortening: true, host: host) }
}

extension AssistantOperations.ExtendRetention: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult { AssistantOperations.retain(days, shortening: false, host: host) }
}

extension AssistantOperations.TurnOffHealth: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        guard host.model.settings.healthEnabled else { return .rejected("no_change") }
        await host.model.setHealthEnabled(false)
        guard !host.model.settings.healthEnabled else { return .rejected("edit_failed") }
        var result = AssistantEditResult(after: host.language.text("건강 연동 끔", "Health sync off"))
        result.cannotUndo = true
        return result
    }
}

extension AssistantOperations.OpenBackup: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        host.preferences.screens.request(.dataProtection)
        var result = AssistantEditResult(after: AssistantScreen.dataProtection.title(host.language))
        result.appChange = AssistantAppChange(screen: .dataProtection)
        return result
    }
}

