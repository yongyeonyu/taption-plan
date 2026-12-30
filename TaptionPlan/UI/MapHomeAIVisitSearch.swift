import SwiftUI
import TaptionLedgerCore
import TaptionPlanCore

extension AppModel {
    #if BENCH
    /// 기기에 있는 연속 방문 사례를 고른다. 장소·날짜·답변은 기기 밖에 기록하지 않는다.
    func measureLocalVisitContinuity(now: Date, calendar: Calendar) async {
        typealias Engine = AssistantRecordQueryEngine
        var visits: [String: Set<String>] = [:]
        for stay in snapshot.places where stay.span.start < now {
            let name = stay.displayName
            guard Engine.visitKeyword(name + " 언제 갔어?") == name else { continue }
            visits[name, default: []].insert(Engine.dayText(stay.span.start, calendar))
        }
        var best: (word: String, anchor: Date, period: Set<String>)?
        for (word, dates) in visits {
            for key in dates.sorted(by: >) {
                guard let day = Engine.VisitContext.date(key, calendar) else { continue }
                let period = Engine.visitPeriod(dates, anchor: day, calendar: calendar)
                if period.count > (best?.period.count ?? 0) { best = (word, day, period) }
                if period.count >= 3 { break }
            }
            if (best?.period.count ?? 0) >= 3 { break }
        }
        guard let best else { return MapHomePerfBench.emit("visit", ["sample": 0]) }
        let (found, partial) = await localVisitMatches(best.word, anchor: best.anchor, now: now, calendar: calendar)
        let cards = Engine.visitCards(found, anchor: best.anchor, calendar: calendar)
        let context = Engine.VisitContext(keyword: best.word, dates: Set(found.items.map(\.date)), anchor: best.anchor, calendar: calendar)
        let reply = context.periodReply(to: "그때가 언제였지?")
        MapHomePerfBench.emit("visit", [
            "expected": Double(best.period.count), "partial": partial ? 1 : 0,
            "matched": Double(best.period.intersection(cards.items.map(\.date)).count),
            "follow_up": reply != nil && best.period.isSubset(of: context.dates) ? 1 : 0
        ])
    }
    #endif

    func localVisitMatches(_ keyword: String, anchor: Date, now: Date, calendar: Calendar) async -> (AssistantRecordResult, Bool) {
        let query = AssistantRecordQuery(kind: .activity, keyword: keyword)
        // 계획만으로 방문을 확정하지 않는다.
        let sources = AssistantRecordQueryEngine.Sources(sealedDays: Array(self.sealedDays.values), stays: self.snapshot.places)
        let searched = await AssistantRecordQueryEngine.searchInBackground(
            record: query, text: keyword, sources: sources, now: now, calendar: calendar, limit: Int.max)
        var indexed = searched.sources
        var found = searched.found
        var incomplete = false
        guard !Task.isCancelled else { return (found, true) }
        let initialCount = indexed.routeDays.count
        var minuteHits = Set<Date>()
        if let store = self.daySealStore {
            do {
                let covered = AssistantRecordQueryEngine.minuteSearchCoverage(found: found, routes: indexed.routeDays, calendar: calendar)
                let hits = try await StayRegionIndex.historicalHits(store: store, covered: covered,
                    keyword: keyword, now: now, calendar: calendar)
                indexed.routeDays += hits
                minuteHits = Set(hits.map(\.dayStart))
            } catch { incomplete = true }
        }
        guard !Task.isCancelled else { return (found, true) }
        for date in AssistantRecordQueryEngine.missingVisitDays(around: anchor, found: found, now: now,
                                                               calendar: calendar, minuteHits: minuteHits) {
            guard !Task.isCancelled else { return (found, true) }
            let raw = await self.routeReadingsForRange(in: self.daySpan(containing: date))
            if !raw.isComplete { incomplete = true }
            if let hit = await StayRegionIndex.routeHit(raw.readings, day: date, keyword: keyword, calendar: calendar) {
                indexed.routeDays.append(hit)
            }
        }
        guard !Task.isCancelled else { return (found, true) }
        if indexed.routeDays.count != initialCount {
            found = await AssistantRecordQueryEngine.visitResult(query, sources: indexed, now: now, calendar: calendar)
        }
        return (found, incomplete)
    }
}

#if DEBUG && targetEnvironment(simulator)
struct VisitChatPreview: View {
    private var question: String {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-activityDate") { return "2시간 넘게 밥먹은 날이 언제야" }
        if args.contains("-paymentDate") { return "23000원 지출한 날이 언제냐" }
        if args.contains("-dailyDate") { return "하루 총지출이 정확히 23000원인 날짜" }
        if args.contains("-ledgerToday") { return "나 오늘 얼마 썼어" }
        if args.contains("-ledgerLastWeek") { return "나 저번 주에 총 얼마 썼어" }
        return "나 가람에 언제 갔냐고"
    }

    static func lookupSources(now: Date, calendar: Calendar) -> AssistantRecordQueryEngine.Sources {
        var data = AssistantRecordQueryEngine.Sources()
        guard let lastWeek = calendar.date(byAdding: .day, value: -7, to: now) else { return data }
        guard let payment = calendar.date(byAdding: .day, value: -35, to: now),
              let split = calendar.date(byAdding: .day, value: -36, to: now) else { return data }
        if ProcessInfo.processInfo.arguments.contains("-activityDate") {
            if let midnight = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) {
                data.travel.append(TravelSegment(mode: .car, span: TimeSpan(start: midnight.addingTimeInterval(36000),
                    end: midnight.addingTimeInterval(37800)), distanceMeters: 3200, confidence: .high, evidence: []))
                data.actuals.append(ActualRecord(planID: nil, title: "시험 수면", categoryID: "sleep",
                                                startedAt: midnight.addingTimeInterval(-90 * 60),
                                                endedAt: midnight.addingTimeInterval(4 * 3600), source: .manual))
            }
            for (day, minutes) in [(payment, 120), (split, 121)] {
                guard let start = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) else { continue }
                data.actuals.append(ActualRecord(planID: nil, title: "시험 식사", categoryID: "eating", startedAt: start,
                                                endedAt: start.addingTimeInterval(Double(minutes * 60)), source: .manual))
            }
            return data
        }
        data.ledger = [
            LedgerEntry(occurredAt: payment, amount: 23000, category: .food, title: "시험 단건"),
            LedgerEntry(occurredAt: payment, amount: 500, category: .cafe, title: "시험 추가"),
            LedgerEntry(occurredAt: split, amount: 20000, category: .food, title: "시험 분할"),
            LedgerEntry(occurredAt: split, amount: 3000, category: .cafe, title: "시험 분할"),
            LedgerEntry(occurredAt: now, amount: 4500, category: .cafe, title: "시험 커피"),
            LedgerEntry(occurredAt: lastWeek, amount: 10000, category: .food, title: "시험 식사")
        ]
        return data
    }

    @State private var access = TaptionProAccessController(readsTrialRecordNow: false)
    @State private var model: AppModel?
    var body: some View {
        if let model {
            if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
                MapHomeView(model: model, proAccess: access)
            } else {
                MapHomeAIMiniChat(model: model, language: .korean, initialText: question, onWriteMemo: {})
            }
        } else {
            ProgressView().task {
                let calendar = Calendar.current
                let bench = MapHomePerfBench.isRequested && ProcessInfo.processInfo.arguments.contains("-visitMapPreview")
                guard let anchor = MapHomePerfBench.dateAnchor() else { return }
                let year = calendar.component(.year, from: anchor) - 1
                var directory = FileManager.default.temporaryDirectory
                if bench {
                    guard let path = ProcessInfo.processInfo.environment["TAPTION_RAIL_FOLDER"] else { return }
                    directory = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
                    guard directory.path.hasPrefix("/Volumes/TaptionPlanBuild/validation/") else { return }
                }
                guard let start = calendar.date(from: DateComponents(year: year, month: 12, day: 11, hour: 18)),
                      let end = calendar.date(from: DateComponents(year: year, month: 12, day: 14)),
                      let archive = try? SensorReadingArchive(fileURL: directory
                        .appendingPathComponent(UUID().uuidString).appendingPathComponent("readings.jsonl")) else { return }
                var data = TaptionDataSnapshot.empty
                if ProcessInfo.processInfo.arguments.contains("-visitMapPreview") {
                    let walk = start.addingTimeInterval(16 * 3600)
                    var samples: [SensorReading] = []
                    for i in 0...40 {
                        let point = GeoPoint(latitude: 37.5 + Double(i) * 0.0002, longitude: 127 + Double(i) * 0.0001,
                                             altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
                        samples.append(SensorReading(timestamp: walk.addingTimeInterval(Double(i * 15)),
                                                     point: point, speedMetersPerSecond: 1.6, stepCount: i * 25))
                    }
                    if bench {
                        let template = samples
                        samples.removeAll(keepingCapacity: true)
                        let rowArgument = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("-benchDateRows=") }
                        let rows = rowArgument.flatMap { Int($0.dropFirst("-benchDateRows=".count)) } ?? 420
                        guard (420...5_760).contains(rows) else { return }
                        let daysArgument = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("-benchDateDays=") }
                        let offsets = daysArgument.map {
                            $0.dropFirst("-benchDateDays=".count).split(separator: ",").compactMap { Int($0) }
                        } ?? [1, 2, 3]
                        guard offsets.count == 3, offsets.allSatisfy({ (1...365).contains($0) }),
                              Set(offsets).count == offsets.count else { return }
                        samples.reserveCapacity(rows * offsets.count)
                        MapHomePerfBench.emit("fixture", ["rows_per_day": Double(rows), "days": Double(offsets.count)])
                        for offset in offsets {
                            guard let date = calendar.date(byAdding: .day, value: -offset, to: anchor),
                                  let base = calendar.date(bySettingHour: rows == 5_760 ? 0 : 10, minute: 0, second: 0, of: date) else { return }
                            for index in 0..<rows {
                                let phase = index % 80
                                samples.append(SensorReading(timestamp: base.addingTimeInterval(Double(index * 15)),
                                    point: template[min(phase, 80 - phase)].point, speedMetersPerSecond: 1.6,
                                    stepCount: rows == 5_760 ? index * 3 : index * 25))
                            }
                            data.actuals.append(ActualRecord(planID: nil, title: "시험 산책", categoryID: "exercise",
                                startedAt: base, endedAt: base.addingTimeInterval(Double(rows * 15)), source: .appleWatch, createdAt: base))
                        }
                    } else {
                        data.actuals = [ActualRecord(planID: nil, title: "시험 산책", categoryID: "exercise",
                        startedAt: walk, endedAt: walk.addingTimeInterval(600), source: .appleWatch, createdAt: walk)]
                    }
                    do { try await archive.append(samples) } catch { return }
                }
                data.places = [PlaceStay(placeKey: "fixture", displayName: "", buildingName: "가람 시험관",
                    span: TimeSpan(start: start, end: end), confidence: .high, point: nil)]
                let app = AppModel(repository: InMemoryPlanRepository(snapshot: data),
                    sensorService: AppleSensorDataService(archive: archive), cloudSyncService: nil,
                    registersHealthBackgroundHandler: false)
                app.snapshot = data
                app.isBootstrapped = true
                if bench {
                    app.isSceneActive = true
                } else {
                    app.selectedDate = end.addingTimeInterval(-1)
                }
                model = app
            }
        }
    }
}
#endif

extension MapHomeAIMiniChat {
    static let visitPreview: Bool = {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("-visitChatPreview")
        #else
        false
        #endif
    }()

    func activityClarification(_ text: String) -> Line? {
        guard MiniActivityQuestion.needsClarification(text) else { return nil }
        let prompt = language.text("어떤 활동의 시간을 볼까요? ‘어제 운동 몇 시간 했어?’처럼 한 가지씩 물어보세요.",
                                   "Which activity should I check? Ask about one at a time, like “How long did I exercise yesterday?”")
        return Line(role: .assistant, text: prompt, endsLocalLookup: true)
    }

    func lookupSources(for lookup: MiniChatLookup, now: Date, calendar: Calendar) async -> AssistantRecordQueryEngine.Sources? {
        #if DEBUG && targetEnvironment(simulator)
        if Self.visitPreview { return VisitChatPreview.lookupSources(now: now, calendar: calendar) }
        #endif
        let kind = lookup.query.kind
        guard kind == .activity || kind == .weather else {
            let ledger = lookup.memoDates != nil || kind == .ledger || kind == .trips
            return await lookupSources(needsLedger: ledger, ledgerOnly: kind == .ledger, now: now, calendar: calendar)
        }
        let start = AssistantRecordQueryEngine.range(lookup.query, now: now, calendar: calendar).start
        let recent = start.map { $0 >= AppModel.startupHistoryWindowStart(now: now, calendar: calendar) } ?? false
        if !recent || !model.isBootstrapped {
            guard await recordsReady(needsLedger: false) else { return nil }
        }
        guard !Task.isCancelled, model.allowsRepositoryLoadAttempt() else { return nil }
        var data = AssistantRecordQueryEngine.Sources()
        do {
            if let store = model.daySealStore {
                data = try await lookup.storedSources(store, now: now, calendar: calendar)
            } else {
                data.sealedDays = Array(model.sealedDays.values)
            }
        } catch {
            if !Task.isCancelled {
                say(language.text("기록을 모두 읽지 못했어요. 잠시 후 다시 물어봐 주세요.", "Some records could not be loaded. Please try again."))
            }
            return nil
        }
        guard !Task.isCancelled, model.allowsRepositoryLoadAttempt() else { return nil }
        if lookup.activity != nil { data.actuals = model.snapshot.actuals }
        if kind == .activity && lookup.daily?.kind != .steps { data.travel = model.snapshot.travel }
        return data
    }

    func lookupSources(needsLedger: Bool, ledgerOnly: Bool = false, now: Date, calendar: Calendar) async -> AssistantRecordQueryEngine.Sources? {
        #if DEBUG && targetEnvironment(simulator)
        if Self.visitPreview { return VisitChatPreview.lookupSources(now: now, calendar: calendar) }
        #endif
        guard await recordsReady(needsLedger: needsLedger, ledgerOnly: ledgerOnly) else { return nil }
        if ledgerOnly { return .init(ledger: LedgerBook.shared.entries, ledgerTrips: LedgerBook.shared.trips) }
        return recordSources()
    }

    /// 이동 거리·시간: 하루 카드처럼 그날 기록에서 만든다. 확정한 날의 이동 시간은 저장해 둔 값을 먼저 쓴다.
    func onDeviceMovement(yesterday: Bool, metric: LiveMovementIntent.Metric?) async -> String {
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        let start = yesterday ? calendar.date(byAdding: .day, value: -1, to: today) ?? today : today
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        var snapshot = await model.planDayDataSnapshot(for: start, forceReload: false)
        // 읽는 사이 기록이 바뀌면 빈 하루가 온다. 「기록 없음」으로 답하기 전에 두 번 더 읽는다.
        for _ in 0..<2 where snapshot.actuals.isEmpty && snapshot.travel.isEmpty && snapshot.places.isEmpty {
            try? await Task.sleep(for: .milliseconds(400))
            snapshot = await model.planDayDataSnapshot(for: start, forceReload: false)
        }
        let day = TimeSpan(start: start, end: min(end, now))
        let seconds: [String: TimeInterval]
        if let sealed = model.sealedDay(for: start), !sealed.categorySeconds.isEmpty {
            seconds = sealed.categoryDurations
        } else {
            seconds = TaptionSealedDayBuilder.categoryDurations(
                actuals: snapshot.actuals, travel: snapshot.travel, stays: snapshot.places,
                placeKinds: FrequentPlaceResolutionEngine().kindsByPlaceKey(model.snapshot.settings.frequentPlaces),
                day: TimeSpan(start: start, end: end), asOf: now
            )
        }
        return MapHomeAIOnDevice.movementSentence(
            MapHomeAIOnDevice.movements(snapshot.travel, day: day), movingSeconds: seconds["movement"] ?? 0,
            yesterday: yesterday, language: language, metric: metric
        )
    }

    /// 불완전한 이력으로 ‘없음’을 답하거나 서버 색인을 지우지 않는다.
    func recordsReady(needsLedger: Bool, ledgerOnly: Bool = false) async -> Bool {
        // 장부는 독립적으로 읽는다. 금액만 묻는 경우 과거 장소·층수 이력을 기다리지 않는다.
        let loaded: Bool
        if ledgerOnly && needsLedger && model.isBootstrapped { loaded = model.allowsRepositoryLoadAttempt() }
        else { loaded = await model.waitForFullHistory() }
        if loaded && needsLedger { await LedgerBook.shared.load() }
        guard !Task.isCancelled else { return false }
        let ledger = LedgerBook.shared
        guard loaded, !needsLedger || (ledger.isLoaded && ledger.unreadable[LedgerBook.entryKind] == nil && ledger.unreadable[LedgerTrip.kind] == nil) else {
            say(language.text("기록을 모두 읽지 못했어요. 잠시 후 다시 물어봐 주세요.", "Some records could not be loaded. Please try again."))
            return false
        }
        return true
    }

    /// 기록 질문을 기기에서 찾을 자료. 기간 제한 없이 앱이 가진 전체.
    func recordSources() -> AssistantRecordQueryEngine.Sources {
        let snapshot = model.snapshot
        return .init(sealedDays: Array(model.sealedDays.values), stays: snapshot.places, plans: snapshot.plans,
                     calendarEvents: snapshot.calendarEvents, memos: snapshot.memos, ledger: LedgerBook.shared.entries,
                     trips: snapshot.settings.travelTrips ?? [], ledgerTrips: LedgerBook.shared.trips)
    }
}
