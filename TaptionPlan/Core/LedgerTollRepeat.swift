import Foundation
import SwiftUI
import TaptionPlanCore
/// 앱을 열 때·기록이 바뀐 뒤(5분에 한 번) 오늘과 어제의 자동차 이동을 본다.
@MainActor
enum LedgerTollRepeatRunner {
    static let rulesKey = "ledgerTollRules"
    static let handledKey = "ledgerTollHandledDrives"
    private static var lastRunAt = Date.distantPast
    private static var isRunning = false

    static func run(model: AppModel, defaults: UserDefaults = .standard, now: Date = .now, force: Bool = false) async {
        guard !isRunning, force || now.timeIntervalSince(lastRunAt) >= 5 * 60 else { return }
        isRunning = true
        lastRunAt = now
        defer { isRunning = false }
        let calendar = Calendar.autoupdatingCurrent
        var days: [(drives: [LedgerTollRepeat.Drive], readings: [SensorReading])] = []
        for offset in 0..<2 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now)),
                  let input = await model.assistantActivityInput(for: day, now: now, calendar: calendar),
                  let built = AssistantActivityBuilder.make(input, level: .visits) else { continue }
            let readings = await model.planDayDataSnapshot(for: day, forceReload: false).readings
            days.append((carDrives(built, language: input.language, includeUnnamed: true), readings))
        }
        // 영업소 목록은 자동차 이동이 있을 때만 받는다(TGT1118A01). 목록을 통째로 받아 기기에서 견주고, 위치는 보내지 않는다.
        let units = days.contains { !$0.drives.isEmpty } ? await TollUnitStore.units(now: now) : []
        let routed = await routes(days, units: units)
        // 같은 길·카카오는 출발·도착 이름이 있어야 하고, 지난 톨게이트는 위치만 본다(TGT1120A02).
        let drives = routed.filter(\.named)
        await LedgerBook.shared.load()
        // 가계부를 못 읽었으면 이미 있는 통행료를 알 수 없으니 넣지 않는다.
        guard LedgerBook.shared.isLoaded else { return }
        for id in LedgerTollRepeat.duplicates(in: LedgerBook.shared.entries) {
            await LedgerBook.shared.delete(id)
            TaptionDiagnosticsLog.record("ledger_toll_repeat_duplicate_removed", fields: [:])
        }
        let entries = LedgerBook.shared.entries
        let isOffDay = { (date: Date) in MapHomeCalendarDayStyle(date: date, calendar: calendar) != .weekday }
        let vehicle = LedgerTollDiscount.vehicle(defaults)
        // 결제 문자의 통행료는 차종·출퇴근 할인이 든 금액이다.
        let paidRate = { (date: Date) in LedgerTollDiscount.applied(at: date, vehicle: vehicle, isOffDay: isOffDay(date), calendar: calendar).rate }
        let stored = defaults.data(forKey: rulesKey).flatMap { try? JSONDecoder().decode([String: LedgerTollRepeat.Rule].self, from: $0) } ?? [:]
        // 예전 규칙에는 정가가 없어 먼저 채운다(TOL1118A01). 한 번 채우면 저장돼 다시 하지 않는다.
        let filled = LedgerTollRepeat.filled(stored, entries: entries, rate: paidRate)
        let rules = LedgerTollRepeat.learn(drives: drives, entries: entries, into: filled, rate: paidRate, unitsKnown: !units.isEmpty)
        if rules != stored, let data = try? JSONEncoder().encode(rules) { defaults.set(data, forKey: rulesKey) }
        var handled = defaults.stringArray(forKey: handledKey) ?? []
        let language = MapHomeLanguage.current
        // 이미 자동으로 넣은 통행료를 지금 차종·그 시각의 할인으로 맞춘다(최근 14일, 손으로 고친 금액은 두기).
        // 할인은 새로 넣을 때와 같이 이동 가운데 시각으로 보고, 그 이동을 모르면 넣은 시각으로 본다.
        for entry in entries where now.timeIntervalSince(entry.occurredAt) <= 14 * 86_400 {
            let time = LedgerTollRepeat.tollTime(of: entry, drives: drives)
            let applied = LedgerTollDiscount.applied(at: time, vehicle: vehicle, isOffDay: isOffDay(time), calendar: calendar)
            guard let fixed = LedgerTollRepeat.adjusted(
                entry, rules: rules, base: LedgerTollRepeat.fullPrice,
                legacyBase: { LedgerTollRepeat.legacyBase($0, isOffDay: isOffDay, calendar: calendar) },
                applied: applied, label: LedgerTollDiscount.label(applied, language: language)
            ) else { continue }
            await LedgerBook.shared.save(fixed)
        }
        // 집·회사로 가는 길이면 「(출근)」「(퇴근)」을 붙인다(TGT1120A03).
        let places = model.snapshot.settings.frequentPlaces
        let homes = Set(places.filter { $0.kind == .home }.map(\.displayName)), works = Set(places.filter { $0.kind == .company }.map(\.displayName))
        let direction: (LedgerTollRepeat.Drive) -> LedgerTollGate.Direction? = { drive in
            // 쉬는 날은 출퇴근이 아니다.
            guard !isOffDay(drive.end) else { return nil }
            if works.contains(drive.to) { return .toWork }
            if homes.contains(drive.to) || works.contains(drive.from) { return .toHome }
            return nil
        }
        // 예전 형식으로 들어간 지난 톨게이트 통행료의 제목을 맞춘다(최근 14일, 손으로 고친 제목은 두기).
        for entry in entries where now.timeIntervalSince(entry.occurredAt) <= 14 * 86_400 {
            guard let fixed = LedgerTollGate.retitled(entry, drives: routed, direction: direction, language: language) else { continue }
            await LedgerBook.shared.save(fixed)
        }
        for item in LedgerReviewStore.shared.items where item.reason == .toll {
            if let fixed = LedgerTollGate.retitled(item.entry, drives: routed, direction: direction, language: language) { LedgerReviewStore.shared.update(fixed) }
        }
        guard !routed.isEmpty else { return }
        // 지난 톨게이트로 먼저 알아내고, 못 알아낸 이동만 같은 길 방식으로 본다(TGT1118A01).
        let gate = await LedgerTollGateRunner.run(
            drives: routed, existing: entries, handled: Set(handled), now: now,
            vehicle: vehicle, isOffDay: isOffDay, calendar: calendar, language: language, direction: direction
        )
        handled += gate.done
        if !gate.done.isEmpty { defaults.set(Array(handled.suffix(200)), forKey: handledKey) }
        let additions = LedgerTollRepeat.entries(
            drives: drives, existing: entries, rules: rules, handled: Set(handled), now: now,
            vehicle: vehicle, isOffDay: isOffDay, calendar: calendar
        )
        for addition in additions {
            var entry = addition.entry
            entry.note = ([language.text("같은 길 통행료 자동 추가", "Same-route toll, added automatically"),
                           "\(addition.drive.from) → \(addition.drive.to)"]
                + [LedgerTollDiscount.label(addition.applied, language: language)].compactMap { $0 }).joined(separator: " · ")
            // 의심스러우면 넣지 않고 「확인 필요」에 올린다(대표 지시: 앱이 먼저 넣고, 의심스러우면 확인 요청).
            // 영업소는 알지만 요금이 0건이면 배운 금액이 맞는지 몰라 확인을 받는다(TGT1118A01).
            if addition.suspicious || gate.unknownFare.contains(addition.drive.key) { LedgerReviewStore.shared.add(entry, reason: .toll, now: now) } else { await LedgerBook.shared.save(entry) }
            handled.append(addition.drive.key)
            TaptionDiagnosticsLog.record("ledger_toll_repeat_added", fields: ["amount": String(Int(saturating: addition.entry.amount))])
        }
        // 지난 톨게이트도 같은 길도 아니면 카카오 길찾기에 묻는다(KDR1118A01). 결과는 늘 「확인 필요」로.
        // 출발 이름을 모르는 이동도 영업소를 지났으면 묻는다(TOL1123A01). 카카오는 이름이 아니라 위치 점만 쓴다.
        let kakaoDrives = drives + routed.filter { !$0.named && !$0.passes.isEmpty }
        let kakao = await LedgerTollKakaoRunner.run(drives: kakaoDrives, existing: entries, handled: Set(handled), now: now, defaults: defaults, language: language)
        handled += kakao
        // 영업소는 지났는데 요금을 끝내 모르면 「확인 필요」에 올린다(TOL1123A01). 아무 말 없이 빠뜨리지 않는다.
        let unknown = unknownFareReviews(
            drives: routed, unknownFare: gate.unknownFare, entries: entries, handled: Set(handled),
            asked: Set(defaults.stringArray(forKey: LedgerTollKakao.askedKey) ?? []), direction: direction, language: language,
            calendar: calendar, now: now
        )
        for item in unknown {
            // 날마다 같은 출퇴근 금액이면 바로 넣고, 아니면 「확인 필요」(TOL1123A05).
            if item.automatic { await LedgerBook.shared.save(item.entry) } else { LedgerReviewStore.shared.add(item.entry, reason: .toll, now: now, point: item.point) }
            handled.append(item.key)
            TaptionDiagnosticsLog.record("ledger_toll_gate_unknown_fare", fields: [
                "learned": item.entry.amount > 0 ? "1" : "0", "automatic": item.automatic ? "1" : "0",
            ])
        }
        if !additions.isEmpty || !kakao.isEmpty || !unknown.isEmpty { defaults.set(Array(handled.suffix(200)), forKey: handledKey) }
        logChecks(drives: routed, units: units.count, entries: entries, handled: Set(handled), outcomes: gate.outcomes, now: now)
    }

    /// 영업소를 지났는데 카카오 답을 기다리는 최대 시간.
    static let kakaoWait: TimeInterval = 60 * 60

    /// 요금을 모르는(요금표 0건) 이동 가운데 같은 길·카카오로도 넣지 못한 것. 카카오가 아직 물을 수 있는 이동(한도·네트워크로 미룸)은 기다린다.
    static func unknownFareReviews(
        drives: [LedgerTollRepeat.Drive], unknownFare: Set<String>, entries: [LedgerEntry], handled: Set<String>, asked: Set<String>,
        direction: (LedgerTollRepeat.Drive) -> LedgerTollGate.Direction?, language: MapHomeLanguage,
        calendar: Calendar = .current, now: Date = .now
    ) -> [(key: String, entry: LedgerEntry, automatic: Bool, point: GeoPoint?)] {
        LedgerTollRepeat.merged(drives).compactMap { drive in
            guard unknownFare.contains(drive.key), !handled.contains(drive.key), let trip = LedgerTollGate.trip(drive.passes) else { return nil }
            let way = direction(drive)
            // 같은 출퇴근 금액이 두 번 넘게 쌓였으면 카카오를 기다리지 않고 바로 넣는다(TOL1123A05).
            if let amount = LedgerTollGate.repeatedCommuteAmount(trip: trip, entries: entries, direction: way, language: language, calendar: calendar) {
                return (drive.key, LedgerTollGate.repeatedCommuteEntry(trip: trip, amount: amount, direction: way, language: language), true,
                        LedgerTollGate.paidPoint(trip))
            }
            // 카카오가 아직 물을 수 있으면 기다리되, 끝없이 기다리지는 않는다. 카카오가 계속 실패하면(키·한도·네트워크)
            // 아무것도 뜨지 않았다(11-23 퇴근 청라IC). 도착 뒤 `kakaoWait`이 지나면 묻지 못했어도 「확인 필요」에 올린다(TOL1123A07).
            let kakaoCanAsk = drive.cells.count >= LedgerTollKakao.minimumCells && drive.points.count >= 2
            let waitedEnough = now.timeIntervalSince(drive.end) >= kakaoWait
            guard !kakaoCanAsk || asked.contains(drive.key) || waitedEnough else { return nil }
            let learned = LedgerTollGate.learnedAmount(trip: trip, entries: entries, language: language)
            return (drive.key, LedgerTollGate.unknownFareEntry(trip: trip, learned: learned, direction: way, language: language), false,
                    LedgerTollGate.paidPoint(trip))
        }
    }

    /// 자리 잡은 자동차 이동마다 한 번, 통행료 판정이 어디서 멈췄는지 남긴다(TOL1123A01).
    /// 좌표·장소 이름은 담지 않고, 영업소 수·가장 가까웠던 거리(10m 단위)·결말만.
    private static var checkedKeys = Set<String>()

    static func checkFields(drive: LedgerTollRepeat.Drive, units: Int, entries: [LedgerEntry], handled: Set<String>, outcome: String?) -> [String: String] {
        let tolls = entries.filter(LedgerTollRepeat.isToll).map(\.occurredAt)
        let result: String = if units == 0 { "no_units" }
            else if drive.passes.isEmpty { "no_pass" }
            else if let outcome { outcome }
            else if tolls.contains(where: { LedgerTollRepeat.covers(drive, $0) }) { "existing_toll" }
            // 처리했는데 가계부에 없으면 「확인 필요」로 보냈거나 사용자가 지운 것(11-23 로그의 not_checked가 이것이었다).
            else if handled.contains(drive.key) { "handled" }
            else { "not_checked" }
        let nearest = drive.passes.map(\.meters).min().map { String(Int(saturating: ($0 / 10).rounded()) * 10) } ?? ""
        return [
            "units": String(units), "passes": String(drive.passes.count), "nearest_m": nearest,
            "precise": drive.passes.contains(where: \.isPrecise) ? "1" : "0", "named": drive.named ? "1" : "0",
            "gate": result, "done": handled.contains(drive.key) ? "1" : "0",
        ]
    }

    private static func logChecks(drives: [LedgerTollRepeat.Drive], units: Int, entries: [LedgerEntry], handled: Set<String>, outcomes: [String: String], now: Date) {
        for drive in LedgerTollRepeat.merged(drives)
        where drive.end <= now.addingTimeInterval(-LedgerTollRepeat.settle) && !checkedKeys.contains(drive.key) {
            checkedKeys.insert(drive.key)
            TaptionDiagnosticsLog.record("ledger_toll_gate_checked",
                                                       fields: checkFields(drive: drive, units: units, entries: entries, handled: handled, outcome: outcomes[drive.key]))
        }
    }

    /// 자동차 이동. 이름 모르는 「머문 곳」이 낀 이동은 같은 길로 보지 않아 `includeUnnamed`일 때만 `named = false`로 담는다.
    /// 영화관처럼 등록 안 한 곳에서 집으로 온 날도 지난 톨게이트로는 통행료를 알 수 있다(TGT1120A02).
    static func carDrives(_ day: AssistantActivityDay, language: MapHomeLanguage, includeUnnamed: Bool = false) -> [LedgerTollRepeat.Drive] {
        let unnamed: Set<String> = [language.text("머문 곳", "Place"), "머문 곳", "Place"]
        return (day.moves ?? []).compactMap { move in
            guard move.mode == "car",
                  let start = parser.date(from: move.start), let end = parser.date(from: move.end) else { return nil }
            let from = move.from ?? "", to = move.to ?? ""
            let named = !from.isEmpty && !to.isEmpty && from != to && !unnamed.contains(from) && !unnamed.contains(to)
            guard named || includeUnnamed else { return nil }
            // 이름 모르는 쪽은 비운다(언어를 바꿔도 처리 기록의 키가 같게). 아는 쪽(집·회사)은 출퇴근을 가리는 데 쓴다.
            func clean(_ name: String) -> String { unnamed.contains(name) ? "" : name }
            var drive = LedgerTollRepeat.Drive(from: named ? from : clean(from), to: named ? to : clean(to), start: start, end: end)
            drive.named = named
            return drive
        }
    }

    /// 이동 동안의 정확한 위치(대략 위치·오차 100m 넘는 것은 뺌)로 길 모양을 붙인다. 위치는 기기 밖으로 나가지 않는다.
    /// 지난 영업소도 같은 위치로 본다(TGT1118A01).
    nonisolated static func withRoute(_ drive: LedgerTollRepeat.Drive, readings: [SensorReading], units: [TollUnit] = []) -> LedgerTollRepeat.Drive {
        let fixes = readings
            .filter { $0.timestamp >= drive.start && $0.timestamp <= drive.end && $0.locationFixQuality != .approximate }
            .sorted { $0.timestamp < $1.timestamp }
            .compactMap { reading -> LedgerTollGate.Fix? in
                guard let point = reading.point, point.horizontalAccuracy >= 0, point.horizontalAccuracy <= 100 else { return nil }
                return LedgerTollGate.Fix(at: reading.timestamp, latitude: point.latitude, longitude: point.longitude, accuracy: point.horizontalAccuracy)
            }
        var routed = drive
        routed.cells = LedgerTollRoute.cells(along: fixes.map { ($0.latitude, $0.longitude) })
        routed.passes = units.isEmpty ? [] : LedgerTollGate.passes(units: units, fixes: fixes)
        routed.points = LedgerTollKakao.sampled(fixes.map { LedgerTollKakao.Point(at: $0.at, latitude: $0.latitude, longitude: $0.longitude) })
        return routed
    }

    /// 이동마다 하루 위치와 전국 영업소를 모두 견주므로 메인 액터 밖에서 셈한다(REL1128A01 L11).
    nonisolated static func routes(
        _ days: [(drives: [LedgerTollRepeat.Drive], readings: [SensorReading])], units: [TollUnit]
    ) async -> [LedgerTollRepeat.Drive] {
        await Task.detached(priority: .utility) {
            days.flatMap { day in day.drives.map { withRoute($0, readings: day.readings, units: units) } }
        }.value
    }

    private static var parser: DateFormatter { AssistantActivityBuilder.Stamp.instantParser }
}

/// 지도 화면에 붙는 보이지 않는 관찰자. 앱을 열 때·앞으로 올 때·기록이 바뀔 때 통행료를 본다.
struct LedgerTollRepeatObserver: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var ledgerRefresh: Task<Void, Never>?

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task { await runAll() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await runAll() } }
            }
            .onChange(of: model.rawDayRevisionSignal) { _, _ in Task { await runAll() } }
            // 지난 날을 열면 그 날 버스의 정류장·노선을 찾는다(RDX1114A01, 「그 날을 열 때만」).
            .onChange(of: model.selectedDate) { _, date in Task { await BusStopLookupRunner.runPastDay(model: model, day: date) } }
            // 결제를 넣거나 고치면 보고 있는 날의 결제 확정을 다시 맞춘다(ACC1114A01 B3). 여러 건이 잇달아 바뀌면 2초 모아 한 번.
            .onChange(of: LedgerBook.shared.revision) { _, _ in
                guard LedgerBook.shared.isLoaded else { return }
                ledgerRefresh?.cancel()
                ledgerRefresh = Task {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    await model.refreshSensorTimeline(containing: model.selectedDate)
                }
            }
    }

    /// 통행료와 버스·지하철 요금(TRF1113A01)을 차례로 본다.
    private func runAll() async {
        await LedgerTollRepeatRunner.run(model: model)
        // 예전에 은행 이름으로 들어간 이체·입금을 상대 이름으로(TPY1115A01).
        await LedgerTransferRename.run()
        // 승하차 지점이 정류장인지 먼저 물어 두면 다음 분류 갱신에서 버스로 바뀌고, 그 뒤 요금이 들어간다(BST1113A01).
        await BusStopLookupRunner.run(model: model)
        RideLineTasks.enqueue(model.snapshot.travel)
        await LedgerTransitFareRunner.run(model: model)
    }
}
