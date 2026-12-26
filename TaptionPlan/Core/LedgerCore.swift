import Foundation
import Observation
import os
@_exported import TaptionLedgerCore
/// 이동 수단 판정·지하철 자료(PKG1128A01)와 하루 기록 엔진(PKG1128A05)을 앱 타깃 전체가 보게 한다. 위젯·Watch는 링크하지 않는다.
@_exported import TaptionTransit
@_exported import TaptionDayEngine
/// 가계부 규칙(결제 문자·통행료·메모 금액, PKG1128A07).
@_exported import TaptionLedgerRules
import TaptionPlanStore

extension LedgerFX {
    @MainActor
    static func fetch(env: AssistantRegistration.Environment = .live) async -> Table? {
        guard let token = await AssistantRegistration.searchToken(),
              case .success(200, let data) = await RelayCall("/fx", method: "GET").send(token: token, env: env) else { return nil }
        return parse(data)
    }
}

/// 가계부 장부. 화면은 이것만 본다. 쓰기는 바로 메모리에 반영하고 SQLite에 이어서 쓴다.
@MainActor
@Observable
final class LedgerBook {
    #if DEBUG && targetEnvironment(simulator)
    static let shared = SimulatorDay.active == nil && !TaptionPlanApp.isTravelBoardPreview ? LedgerBook(retryDirectory: retryFolder, publishesLiveActivity: true) : LedgerBook.inMemory()

    func prepareSimulatorLedger(_ day: SimulatorDay) {
        let categories: [LedgerCategory] = [.transport, .cafe, .transport, .food, .culture, .lodging]
        entries = day.payments.enumerated().map { i, p in
            LedgerEntry(occurredAt: day.time(p.minute), amount: Double(p.amount), amountKRW: Double(p.amount),
                        category: i < categories.count ? categories[i] : .other, title: p.name, createdAt: day.time(p.minute))
        }
        isLoaded = true
        revision += 1
    }
    #else
    static let shared = LedgerBook(retryDirectory: retryFolder, publishesLiveActivity: true)
    #endif
    static let entryKind = "ledger-entry"
    static let budgetKind = "ledger-budget"
    static let manualRatesKey = "ledgerManualRates"
    /// 통화별로 직접 넣은 환율을 쓸 수 있는 마지막 시각(1970 기준 초).
    static let manualRateUntilKey = "ledgerManualRateUntil"

    private(set) var entries: [LedgerEntry] = []
    private(set) var budgets: [LedgerBudget] = []
    /// 환전 기록(L8). 그 돈을 다 쓸 때까지 그 환율로 원화를 셈한다.
    private(set) var exchanges: [LedgerExchange] = []
    /// 남은 외화를 되판 기록(TAU1202A01).
    private(set) var exchangeSales: [LedgerExchangeSale] = []
    /// 여행 장부(LED1111A05). 일상 장부 아래 칸이다.
    var trips: [LedgerTrip] = [] { didSet { revision += 1 } }
    private(set) var fx: LedgerFX.Table?
    private(set) var isLoaded = false
    /// 읽지 못한 행 수(저장 종류별, LDS1111A01). 행은 저장소에 그대로 남아 백업에 들어가고 다음 빌드가 다시 읽는다.
    private(set) var unreadable: [String: Int] = [:]
    /// 기록이 바뀔 때마다 1씩 는다. 카운터가 다시 셀지 정한다.
    private(set) var revision = 0
    private struct SpendingMonthCache {
        let revision: Int
        let calendar: Calendar.Identifier
        let timeZoneID: String
        let month: DateInterval
        let days: [Date: Double]
        let total: Double
    }
    /// 가계부가 바뀌기 전까지 선택한 달의 합계를 다시 계산하지 않는다.
    @ObservationIgnored private var spendingMonthCache: SpendingMonthCache?
    /// 아직 저장하지 못한 행. 다음 쓰기·읽기 때 함께 다시 쓴다(REL1128A01). 열쇠는 종류|id라 같은 행은 마지막 값만 남는다.
    @ObservationIgnored private var unsaved: [String: TaptionStoreRecord] = [:]
    /// 저장 실패를 이미 알렸는지. 모두 저장되면 다시 알릴 수 있다.
    @ObservationIgnored private var saveFailureNoticed = false
    @ObservationIgnored let storeFactory: () -> TaptionStoreV2?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// 메모마다 이어진 기록 맞추기를 차례로 한다(리뷰: 빨리 두 번 고치면 기록이 둘 생기던 것).
    @ObservationIgnored var memoQueues: [UUID: Task<Void, Never>] = [:]
    /// 여행마다 짝 기록 맞추기를 차례로 한다(TSF1115A01: 동시에 두 번 돌면 예산 이체 짝이 겹쳐 생기던 것).
    @ObservationIgnored var tripSyncs: [String: Task<Void, Never>] = [:]
    /// `reset()`마다 늘린다. 그 전에 시작한 읽기는 결과를 버린다.
    @ObservationIgnored private var generation = 0
    /// 환율을 마지막으로 받으려 한 때. 실패해도 10분 안에는 다시 기다리지 않는다.
    @ObservationIgnored private var lastRateAttempt = Date.distantPast

    /// 직접 넣은 환율을 두는 저장소(TDB1213A07).
    @ObservationIgnored private let defaults: UserDefaults

    private static let retryFolder = URL.applicationSupportDirectory.appendingPathComponent("LedgerRetry", isDirectory: true)
    @ObservationIgnored private let retryDirectory: URL?
    @ObservationIgnored private let publishesLiveActivity: Bool
    @ObservationIgnored private var retryLoaded = false
    @ObservationIgnored private var hasRetryFile = false
    private static let retryKey = "ledgerRetryGeneration"

    init(retryDirectory: URL? = nil, publishesLiveActivity: Bool = false, store: @escaping () -> TaptionStoreV2? = { try? TaptionStoreV2.applicationSupport() }, defaults: UserDefaults = .standard) {
        self.retryDirectory = retryDirectory
        self.publishesLiveActivity = publishesLiveActivity
        storeFactory = store
        self.defaults = defaults
    }

    /// 한 번만 읽는다. 동시에 부르면 같은 읽기를 기다린다(늦게 끝난 읽기가 그 사이 저장한 기록을 덮지 않게).
    func load() async {
        await flushUnsaved()
        guard !isLoaded else { return }
        if let loading { return await loading.value }
        let started = generation
        let task = Task { await read(generation: started) }
        loading = task
        await task.value
        if generation == started { loading = nil }
        // 읽는 사이 reset됐으면 새로 읽는다.
        if !isLoaded, generation != started { await load() }
    }

    private func read(generation started: Int) async {
        guard !isLoaded, let store = storeFactory() else { return }
        // 한 종류라도 읽지 못하면 빈 장부로 보지 않는다(같은 통행료를 또 넣거나 예산이 사라진 것처럼 보인다). 다음에 다시 읽는다.
        let rows: [TaptionStoreRecord], budgetRows: [TaptionStoreRecord], tripRows: [TaptionStoreRecord], exchangeRows: [TaptionStoreRecord], saleRows: [TaptionStoreRecord]
        do {
            rows = try await store.records(kind: Self.entryKind)
            budgetRows = try await store.records(kind: Self.budgetKind)
            tripRows = try await store.records(kind: LedgerTrip.kind)
            exchangeRows = try await store.records(kind: LedgerExchange.kind)
            saleRows = try await store.records(kind: LedgerExchangeSale.kind)
        } catch {
            Self.log.error("ledger read failed: \(String(describing: type(of: error)), privacy: .public)")
            return
        }
        guard generation == started else { return }
        // 해석과 정렬은 본 스레드 밖에서 한다. 기록이 수천 건이면 가계부를 처음 열 때 화면이 그만큼 멈췄다(PRF1210A01).
        let decoded = await Self.decodeLedgerRows(
            trips: tripRows.map(\.body), entries: rows.map(\.body), budgets: budgetRows.map(\.body),
            exchanges: exchangeRows.map(\.body), sales: saleRows.map(\.body)
        )
        // 해석하는 사이 reset됐거나 다른 읽기가 먼저 끝났으면 버린다.
        guard generation == started, !isLoaded else { return }
        let readTrips = decoded.trips, readEntries = decoded.entries, readBudgets = decoded.budgets
        let readExchanges = decoded.exchanges, readSales = decoded.sales
        let failed = [
            LedgerTrip.kind: readTrips.failed, Self.entryKind: readEntries.failed, Self.budgetKind: readBudgets.failed,
            LedgerExchange.kind: readExchanges.failed, LedgerExchangeSale.kind: readSales.failed,
        ].filter { $0.value > 0 }
        if unreadable != failed { unreadable = failed }
        if !failed.isEmpty { Self.log.error("ledger rows left unread: \(failed.description, privacy: .public)") }
        trips = readTrips.values
        let saved = entries
        entries = readEntries.values
        budgets = readBudgets.values
        let savedExchanges = exchanges
        exchanges = readExchanges.values
        let savedSales = exchangeSales
        exchangeSales = readSales.values
        for sale in savedSales where !exchangeSales.contains(where: { $0.id == sale.id }) { exchangeSales.append(sale) }
        for exchange in savedExchanges where !exchanges.contains(where: { $0.id == exchange.id }) { exchanges.append(exchange) }
        // 읽는 동안 메모리에만 들어온 기록(저장소가 없는 시험 포함)은 남긴다.
        if !saved.isEmpty {
            let readIDs = Set(entries.map(\.id))
            let unsaved = saved.filter { !readIDs.contains($0.id) }
            if !unsaved.isEmpty {
                entries.append(contentsOf: unsaved)
                entries.sort(by: LedgerEntry.newestFirst)
            }
        }
        isLoaded = true
        revision += 1
    }

    private static let log = Logger(subsystem: "TaptionPlan", category: "ledger")

    private struct DecodedLedgerRows: Sendable {
        var trips: (values: [LedgerTrip], failed: Int)
        var entries: (values: [LedgerEntry], failed: Int)
        var budgets: (values: [LedgerBudget], failed: Int)
        var exchanges: (values: [LedgerExchange], failed: Int)
        var sales: (values: [LedgerExchangeSale], failed: Int)
    }

    /// 다섯 종류를 본 스레드 밖에서 해석하고, 여행과 기록은 화면 순서(최신 먼저)로 정렬해 돌려준다.
    @concurrent private nonisolated static func decodeLedgerRows(
        trips: [String], entries: [String], budgets: [String], exchanges: [String], sales: [String]
    ) async -> DecodedLedgerRows {
        var readTrips = decodeRows(trips, as: LedgerTrip.self)
        readTrips.values.sort { $0.start > $1.start }
        var readEntries = decodeRows(entries, as: LedgerEntry.self)
        readEntries.values.sort(by: LedgerEntry.newestFirst)
        return DecodedLedgerRows(
            trips: readTrips, entries: readEntries, budgets: decodeRows(budgets, as: LedgerBudget.self),
            exchanges: decodeRows(exchanges, as: LedgerExchange.self), sales: decodeRows(sales, as: LedgerExchangeSale.self)
        )
    }

    /// 저장된 글을 하나씩 읽는다. 못 읽은 것은 건너뛰고 개수만 돌려준다(한 행 때문에 나머지를 잃지 않게).
    nonisolated static func decodeRows<Value: Decodable>(_ bodies: [String], as type: Value.Type) -> (values: [Value], failed: Int) {
        let decoder = JSONDecoder()
        var values: [Value] = []
        for body in bodies {
            if let value = try? decoder.decode(type, from: Data(body.utf8)) { values.append(value) }
        }
        return (values, bodies.count - values.count)
    }

    /// 복원·전체 삭제 뒤 저장소에서 다시 읽게 한다.
    func reset() {
        generation += 1
        loading = nil
        entries = []
        budgets = []
        exchanges = []
        exchangeSales = []
        trips = []
        unreadable = [:]
        // 전체 삭제·복원 전의 못 쓴 행이 되살아나지 않게 버린다.
        unsaved = [:]
        if retryDirectory != nil {
            // 복원·전체 삭제 전의 대기 파일은 지우지 못하더라도 다시 읽지 않는다.
            let old = retryURL
            defaults.set(UUID().uuidString, forKey: Self.retryKey)
            if let old, FileManager.default.fileExists(atPath: old.path) {
                do { try Data("[]".utf8).write(to: old, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
                catch { Self.log.error("ledger retry reset failed") }
            }
            retryLoaded = true
            hasRetryFile = false
        }
        saveFailureNoticed = false
        isLoaded = memoryOnly
        revision += 1
    }

    func refreshRates(now: Date = .now) async {
        lastRateAttempt = now
        if let table = await LedgerFX.fetch() { fx = table }
    }

    /// 지금 쓸 수 있는 직접 넣은 환율. 그 여행 동안만 쓴다(대표 결정 2026-11-24, FXW1124A01).
    var manualRates: [String: Double] {
        let rates = (defaults.dictionary(forKey: Self.manualRatesKey) as? [String: Double]) ?? [:]
        return LedgerManualRateWindow.active(rates, until: Self.manualRateUntil(defaults), trips: trips, now: .now, calendar: .current)
    }

    /// 직접 넣은 환율을 그 날짜의 여행이 끝날 때까지 쓰게 적는다.
    func setManualRate(_ rate: Double, currency: String, date: Date, tripID: String?) {
        Self.storeManualRate(rate, currency: currency, until: LedgerManualRateWindow.until(for: date, tripID: tripID, trips: trips, calendar: .current), defaults: defaults)
    }

    static func storeManualRate(_ rate: Double, currency: String, until: Date, defaults: UserDefaults = .standard) {
        let rates = (defaults.dictionary(forKey: manualRatesKey) as? [String: Double]) ?? [:]
        defaults.set(rates.merging([currency: rate]) { $1 }, forKey: manualRatesKey)
        defaults.set(manualRateUntilStored(defaults).merging([currency: until.timeIntervalSince1970]) { $1 }, forKey: manualRateUntilKey)
    }

    static func manualRateUntilStored(_ defaults: UserDefaults) -> [String: Double] {
        (defaults.dictionary(forKey: manualRateUntilKey) as? [String: Double]) ?? [:]
    }

    static func manualRateUntil(_ defaults: UserDefaults) -> [String: Date] {
        manualRateUntilStored(defaults).mapValues { Date(timeIntervalSince1970: $0) }
    }

    /// 하루 환율로 셈한 원화. 환전한 돈으로 덮는 지출은 `save`가 환전 환율로 다시 셈한다.
    func krw(_ amount: Double, currency: String) -> Double? {
        dailyRate(currency).map { ($0 * amount).rounded() }
    }

    /// 1단위 = 원(서버 환율, 환전이 없는 통화면 직접 넣은 값이 먼저).
    func dailyRate(_ currency: String) -> Double? {
        LedgerFX.krwPerUnit(currency, table: fx, manual: manualRates, exchanges: exchanges)
    }

    /// 넣거나 바꾼다. 원화 환산이 비었으면 지금 환율로 채운다.
    @discardableResult
    func save(_ entry: LedgerEntry) async -> LedgerEntry {
        await load()
        var value = entry
        value.applyCardBilling(value.cardBilledKRW)
        // 단축어·AI처럼 가계부를 열기 전에 들어온 외화도 원화로 채운다. 환율을 못 받으면 비워 두고 다음에 채운다.
        if value.amountKRW == nil, value.currency != "KRW", fx == nil, dailyRate(value.currency) == nil,
           Date.now.timeIntervalSince(lastRateAttempt) > 600 { await refreshRates() }
        if value.amountKRW == nil { value.amountKRW = krw(value.amount, currency: value.currency) }
        let before = exchangeCovers()
        if let index = entries.firstIndex(where: { $0.id == value.id }) { entries[index] = value } else { entries.append(value) }
        entries.sort(by: LedgerEntry.newestFirst)
        let after = exchangeCovers()
        if let priced = exchangePriced(value, before: before[value.id], after: after[value.id], always: true) {
            value = priced
            if let index = entries.firstIndex(where: { $0.id == value.id }) { entries[index] = value }
        }
        revision += 1
        await write(value, deleted: false)
        await reprice(before: before, after: after, except: value.id)
        return value
    }

    func delete(_ id: UUID) async {
        await load()
        let entry = entries.first { $0.id == id } ?? LedgerEntry(id: id, occurredAt: .now, amount: 0, title: "")
        let before = exchangeCovers()
        entries.removeAll { $0.id == id }
        revision += 1
        // 메모리에 없어도 지움 표시를 남긴다(되돌리기가 저장소 행을 놓치지 않게).
        await write(entry, deleted: true)
        await reprice(before: before, after: exchangeCovers(), except: id)
        // 항공편 카드의 가격 연결을 푼다. 카드는 남는다(FLT1120A01 C).
        await FlightFareLinker.released(id)
    }

    /// 원화 환산이 빈 외화 기록을 지금 환율로 채운다(가계부를 열 때).
    func fillMissingKRW() async {
        guard entries.contains(where: { $0.amountKRW == nil }) else { return }
        // 원화 금액만 바뀌므로 순서와 외화 배분은 같다. 저장 대기 중 바뀐 행을 옛 값으로 덮지 않게 한 번에 준비한다.
        let covers = exchangeCovers()
        let manual = manualRates
        var changed = false
        for index in entries.indices where entries[index].amountKRW == nil {
            var filled = entries[index]
            guard let rate = LedgerFX.krwPerUnit(filled.currency, table: fx, manual: manual, exchanges: exchanges) else { continue }
            filled.applyCardBilling(filled.cardBilledKRW)
            if filled.amountKRW == nil {
                if let cover = covers[filled.id] {
                    filled.amountKRW = LedgerExchangeLots.krw(amount: filled.amount, cover: cover, fallback: rate)
                } else {
                    filled.amountKRW = (rate * filled.amount).rounded()
                }
            }
            guard let amount = filled.amountKRW, amount.isFinite,
                  let record = entryRecord(filled, deleted: false) else { continue }
            entries[index] = filled
            if !memoryOnly { unsaved[record.kind + "|" + record.id] = record }
            changed = true
        }
        guard changed else { return }
        revision += 1
        await flushAndRefresh()
    }

    func setBudget(_ budget: LedgerBudget?, for id: String, period: String, category: LedgerCategory?) async {
        budgets.removeAll { $0.id == id }
        let value = budget ?? LedgerBudget(period: period, category: category, amountKRW: 0)
        if let budget { budgets.append(budget) }
        guard let body = try? JSONEncoder().encode(value), let text = String(data: body, encoding: .utf8) else { return }
        await persist(TaptionStoreRecord(id: value.id, kind: Self.budgetKind, updatedAt: .now, origin: .user, isDeleted: budget == nil, body: text))
    }

    // MARK: 환전(L8, 대표 결정 2026-11-24)

    /// 환전을 넣거나 지운다. 그 뒤 덮는 몫이 바뀐 지출의 원화를 다시 셈한다.
    func saveExchange(_ exchange: LedgerExchange) async {
        await load()
        guard exchange.isUsable else { return }
        let before = exchangeCovers()
        if let index = exchanges.firstIndex(where: { $0.id == exchange.id }) { exchanges[index] = exchange } else { exchanges.append(exchange) }
        await writeExchange(exchange, deleted: false)
        await reprice(before: before, after: exchangeCovers(), except: nil)
    }

    func deleteExchange(_ id: UUID) async {
        await load()
        guard let exchange = exchanges.first(where: { $0.id == id }) else { return }
        let before = exchangeCovers()
        exchanges.removeAll { $0.id == id }
        await writeExchange(exchange, deleted: true)
        await reprice(before: before, after: exchangeCovers(), except: nil)
    }

    /// 이 기록을 넣었을 때 환전한 돈으로 덮는 몫이 있으면 그 원화. 없으면 nil(부른 쪽이 하루 환율로 둔다).
    func exchangeKRW(for entry: LedgerEntry) -> Double? {
        guard !exchanges.isEmpty, LedgerExchangeLots.isSpend(entry) else { return nil }
        let list = entries.filter { $0.id != entry.id } + [entry]
        guard let cover = LedgerExchangeLots.allocate(exchangeSpends(list), lots: exchanges)[entry.id] else { return nil }
        return LedgerExchangeLots.krw(amount: entry.amount, cover: cover, fallback: dailyRate(entry.currency))
    }

    /// 환전마다 남은 외화.
    func exchangeRemaining() -> [UUID: Double] {
        LedgerExchangeLots.remaining(exchangeSpends(entries), lots: exchanges)
    }

    /// 환전한 돈을 쓰는 것: 현금 지출과 되판 외화.
    func exchangeSpends(_ list: [LedgerEntry]) -> [LedgerExchangeLots.Spend] {
        LedgerExchangeLots.spends(list) + exchangeSales.filter(\.isUsable).map(\.spend)
    }

    private func exchangeCovers() -> [UUID: LedgerExchangeLots.Cover] {
        exchanges.isEmpty ? [:] : LedgerExchangeLots.allocate(exchangeSpends(entries), lots: exchanges)
    }

    /// 남은 외화를 되판다. 남은 것보다 많이 팔 수 없다. 차액만 그 여행의 지출(손실)·수입(이익)으로 남긴다.
    @discardableResult
    func sellLeftover(_ sale: LedgerExchangeSale) async -> Bool {
        await load()
        let before = exchangeCovers()
        guard sale.isUsable, let trip = trip(sale.tripID) else { return false }
        let left = LedgerExchangeLots.leftovers(exchangeSpends(entries), lots: exchanges).first { $0.currency == sale.currency }?.amount ?? 0
        guard sale.amount <= left + 0.005 else { return false }
        var value = sale
        value.amount = min(sale.amount, left)
        // 고른 때에 이미 환전해 둔 돈이어야 하고, 그 뒤 지출이 쓴 몫을 빼앗으면 안 된다.
        let planned = LedgerExchangeLots.allocate(exchangeSpends(entries) + [value.spend], lots: exchanges)
        guard (planned[value.id]?.covered ?? 0) >= value.amount - 0.005,
              before.allSatisfy({ abs((planned[$0.key]?.covered ?? 0) - $0.value.covered) < 0.005 }) else { return false }
        exchangeSales.append(value)
        await writeSale(value, deleted: false)
        let after = exchangeCovers()
        await reprice(before: before, after: after, except: value.id)
        await writeSaleDifference(value, cover: after[value.id], creates: true)
        await syncTrip(trip.id)
        return true
    }

    /// 되판 것을 되돌린다. 차액 기록도 지우고 외화는 다시 남는다.
    func undoSale(_ id: UUID) async {
        await load()
        guard let sale = exchangeSales.first(where: { $0.id == id }) else { return }
        let before = exchangeCovers()
        exchangeSales.removeAll { $0.id == id }
        await writeSale(sale, deleted: true)
        await reprice(before: before, after: exchangeCovers(), except: nil)
        if entries.contains(where: { $0.id == sale.entryID }) { await delete(sale.entryID) }
        await syncTrip(sale.tripID)
    }

    /// 차액 기록을 맞춘다. 사용자가 지운 차액 기록은 되살리지 않는다(`creates`는 새로 팔 때와 전에 차액이 0이던 때만).
    private func writeSaleDifference(_ sale: LedgerExchangeSale, cover: LedgerExchangeLots.Cover?, creates: Bool) async {
        let profit = sale.profitKRW(cover: cover)
        let old = entries.first { $0.id == sale.entryID }
        guard old != nil || creates else { return }
        guard profit != 0 else {
            if old != nil { await delete(sale.entryID) }
            return
        }
        let language = MapHomeLanguage.current
        var entry = old ?? LedgerEntry(id: sale.entryID, occurredAt: sale.occurredAt, amount: abs(profit), title: "", tripID: sale.tripID)
        entry.amount = abs(profit)
        entry.amountKRW = abs(profit)
        entry.kind = profit < 0 ? .expense : .income
        entry.category = .travel
        entry.title = profit < 0 ? language.text("외화 되팔기 손실 (\(sale.currency))", "Loss selling back \(sale.currency)")
            : language.text("외화 되팔기 이익 (\(sale.currency))", "Gain selling back \(sale.currency)")
        // 함께 간 사람과 나누지 않는다: 내 돈을 환전한 차액이다.
        entry.shareNames = [LedgerTrip.me]
        if entry != old { await save(entry) }
    }

    private func writeSale(_ sale: LedgerExchangeSale, deleted: Bool) async {
        revision += 1
        guard let body = try? JSONEncoder().encode(sale), let text = String(data: body, encoding: .utf8) else { return }
        await persist(TaptionStoreRecord(
            id: sale.id.uuidString, kind: LedgerExchangeSale.kind, start: sale.occurredAt, end: sale.occurredAt,
            updatedAt: .now, origin: .user, isDeleted: deleted, body: text
        ))
    }

    /// 덮는 몫이 있으면 환전 환율로, 덮던 것이 풀렸으면 하루 환율로 원화를 셈한다. 바꿀 것이 없으면 nil.
    /// `always`면 덮는 몫이 그대로여도 다시 셈한다(지금 저장하는 기록: 부른 쪽이 하루 환율로 채웠을 수 있다).
    private func exchangePriced(_ entry: LedgerEntry, before: LedgerExchangeLots.Cover?, after: LedgerExchangeLots.Cover?, always: Bool) -> LedgerEntry? {
        guard entry.cardBilledKRW == nil, after != nil || before != nil, always || before != after else { return nil }
        var value = entry
        value.amountKRW = LedgerExchangeLots.krw(amount: entry.amount, cover: after, fallback: dailyRate(entry.currency))
        return value.amountKRW == entry.amountKRW ? nil : value
    }

    /// 덮는 몫이 바뀐 다른 지출만 다시 쓴다(나머지 옛 기록의 원화는 그대로). 함께 쓰는 여행 기록은 방 값을 따르므로 두다.
    private func reprice(before: [UUID: LedgerExchangeLots.Cover], after: [UUID: LedgerExchangeLots.Cover], except: UUID?) async {
        let changed = Set(before.keys).union(after.keys).filter { $0 != except && before[$0] != after[$0] }
        guard !changed.isEmpty else { return }
        for sale in exchangeSales where changed.contains(sale.id) {
            await writeSaleDifference(sale, cover: after[sale.id], creates: sale.profitKRW(cover: before[sale.id]) == 0)
        }
        for id in changed {
            guard let index = entries.firstIndex(where: { $0.id == id }), !TripShareLedger.handles(entries[index]),
                  let value = exchangePriced(entries[index], before: before[id], after: after[id], always: false) else { continue }
            entries[index] = value
            await write(value, deleted: false)
        }
        revision += 1
    }

    private func writeExchange(_ exchange: LedgerExchange, deleted: Bool) async {
        revision += 1
        guard let body = try? JSONEncoder().encode(exchange), let text = String(data: body, encoding: .utf8) else { return }
        await persist(TaptionStoreRecord(
            id: exchange.id.uuidString, kind: LedgerExchange.kind, start: exchange.occurredAt, end: exchange.occurredAt,
            updatedAt: .now, origin: .user, isDeleted: deleted, body: text
        ))
    }

    private func entryRecord(_ entry: LedgerEntry, deleted: Bool) -> TaptionStoreRecord? {
        guard let body = try? JSONEncoder().encode(entry), let text = String(data: body, encoding: .utf8) else { return nil }
        return TaptionStoreRecord(
            id: entry.id.uuidString, kind: Self.entryKind, start: entry.occurredAt, end: entry.occurredAt,
            updatedAt: .now, origin: entry.source == .manual ? .user : .imported, isDeleted: deleted, body: text
        )
    }

    private func write(_ entry: LedgerEntry, deleted: Bool) async {
        guard let record = entryRecord(entry, deleted: deleted) else { return }
        await persist(record)
    }

    /// 아직 저장하지 못한 행 수.
    var unsavedCount: Int { unsaved.count }

    /// 시연·시험 전용. 실제 저장소를 열지 못한 장부는 이 경로로 전환하지 않는다.
    @ObservationIgnored private var memoryOnly = false

    static func inMemory() -> LedgerBook {
        let book = LedgerBook(store: { nil })
        book.memoryOnly = true
        book.isLoaded = true
        return book
    }

    func persist(_ record: TaptionStoreRecord) async {
        guard !memoryOnly else { return }
        unsaved[record.kind + "|" + record.id] = record
        await flushAndRefresh()
    }

    private func flushAndRefresh() async {
        await flushUnsaved()
        if publishesLiveActivity { TravelBudgetLiveActivityController.shared.scheduleRefresh(book: self) }
    }

    private struct PendingRow: Codable {
        let kind: String
        let id: String
        let start: Date?
        let end: Date?
        let updatedAt: Date
        let origin: String
        let deleted: Bool
        let body: String

        init(_ row: TaptionStoreRecord) {
            kind = row.kind
            id = row.id
            start = row.start
            end = row.end
            updatedAt = row.updatedAt
            origin = row.origin.rawValue
            deleted = row.isDeleted
            body = row.body
        }
    }

    private var retryURL: URL? {
        let key = defaults.string(forKey: Self.retryKey).flatMap(UUID.init(uuidString:))?.uuidString ?? "initial"
        return retryDirectory?.appendingPathComponent("v1-" + key + ".json")
    }

    private func restorePending() throws {
        guard !retryLoaded, let url = retryURL else { return }
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { retryLoaded = true; return }
        let rows = try JSONDecoder().decode([PendingRow].self, from: data)
        let allowed = [Self.entryKind, Self.budgetKind, LedgerTrip.kind, LedgerExchange.kind, LedgerExchangeSale.kind]
        var recovered = [String: TaptionStoreRecord]()
        for row in rows {
            guard allowed.contains(row.kind), let origin = TaptionStoreRecord.Origin(rawValue: row.origin) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            recovered[row.kind + "|" + row.id] = TaptionStoreRecord(
                id: row.id, kind: row.kind, start: row.start, end: row.end, updatedAt: row.updatedAt,
                origin: origin, isDeleted: row.deleted, body: row.body
            )
        }
        unsaved.merge(recovered) { current, old in current.updatedAt >= old.updatedAt ? current : old }
        hasRetryFile = !rows.isEmpty
        retryLoaded = true
    }

    private func checkpointPending() {
        guard retryLoaded, let url = retryURL, var directory = retryDirectory else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try directory.setResourceValues(flags)
            let data = try JSONEncoder().encode(unsaved.values.map(PendingRow.init))
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            hasRetryFile = !unsaved.isEmpty
        } catch {
            Self.log.error("ledger retry checkpoint failed")
        }
    }

    /// 못 쓴 행을 한 번에 다시 쓴다. 실패하면 남겨 두고 한 번만 알린다.
    private func flushUnsaved() async {
        guard !memoryOnly else { return }
        do { try restorePending() }
        catch {
            Self.log.error("ledger retry read failed")
            if !saveFailureNoticed {
                saveFailureNoticed = true
                AssistantInbox.current.show(MapHomeLanguage.current.text(
                    "저장 대기 중인 가계부 기록을 읽지 못했어요.", "Pending ledger entries could not be read."
                ))
            }
        }
        guard !unsaved.isEmpty else { return }
        let batch = unsaved, started = generation
        do {
            guard let store = storeFactory() else { throw CocoaError(.fileWriteUnknown) }
            if hasRetryFile {
                try await store.upsertRecordsKeepingNewer(Array(batch.values))
            } else {
                try await store.upsertRecords(Array(batch.values))
            }
            guard generation == started else { return }
            // 쓰는 동안 같은 행이 또 바뀌었으면 남긴다.
            for (key, record) in batch where unsaved[key] == record { unsaved[key] = nil }
            if hasRetryFile { checkpointPending() }
            if unsaved.isEmpty { saveFailureNoticed = false }
        } catch {
            Self.log.error("ledger write failed: \(batch.count, privacy: .public) rows, \(String(describing: type(of: error)), privacy: .public)")
            guard generation == started else { return }
            checkpointPending()
            guard !saveFailureNoticed else { return }
            saveFailureNoticed = true
            AssistantInbox.current.show(MapHomeLanguage.current.text(
                "가계부를 저장하지 못했어요. 다시 저장해 볼게요", "Couldn't save the ledger. BOKKI will try again"
            ))
        }
    }

    // MARK: 모아 보기

    nonisolated static func monthKey(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    func entries(inMonth month: String, calendar: Calendar = .autoupdatingCurrent) -> [LedgerEntry] {
        entries.filter { Self.monthKey($0.occurredAt, calendar: calendar) == month }
    }

    func entries(on day: Date, calendar: Calendar = .autoupdatingCurrent) -> [LedgerEntry] {
        entries.filter { calendar.isDate($0.occurredAt, inSameDayAs: day) }
    }

    static func total(_ list: [LedgerEntry], _ kind: LedgerEntry.Kind) -> Double {
        list.filter { $0.kind == kind }.reduce(0) { $0 + $1.countedKRW }
    }

    func budget(for period: String, category: LedgerCategory? = nil) -> LedgerBudget? {
        budgets.first { $0.period == period && $0.category == category && $0.amountKRW > 0 }
    }

    /// 그날과 그 달에 내가 쓴 돈: 일상 지출 + 여행에서 쓴 내 몫. 함께 간 사람 몫과 이체 짝 기록은 세지 않는다.
    /// 홈 지출 띠가 가계부 달 화면과 같은 금액을 보이게 한다(대표 결정 2026-12-05).
    func mySpend(day: Date, calendar: Calendar = .autoupdatingCurrent) -> (day: Double, month: Double) {
        let dayStart = calendar.startOfDay(for: day)
        guard let month = calendar.dateInterval(of: .month, for: day) else { return (0, 0) }
        if let cached = spendingMonthCache, cached.revision == revision,
           cached.calendar == calendar.identifier, cached.timeZoneID == calendar.timeZone.identifier,
           cached.month == month {
            return (max(0, cached.days[dayStart] ?? 0), max(0, cached.total))
        }
        // 월 밖 원거래의 환불까지 연결하기 위해 여행 몫은 전체 기록에서 한 번 계산한다.
        let shares = LedgerTripRollups.shares(trips: trips, entries: entries)
        var days: [Date: Double] = [:]
        var total = 0.0
        for entry in entries where entry.transfer == nil && entry.occurredAt >= month.start && entry.occurredAt < month.end {
            let value = shares[entry.id] ?? (entry.kind == .expense && isDaily(entry) ? entry.countedKRW : 0)
            days[calendar.startOfDay(for: entry.occurredAt), default: 0] += value
            total += value
        }
        spendingMonthCache = SpendingMonthCache(revision: revision, calendar: calendar.identifier,
                                                timeZoneID: calendar.timeZone.identifier,
                                                month: month, days: days, total: total)
        return (max(0, days[dayStart] ?? 0), max(0, total))
    }

    /// 오늘 손익: 오늘 번 돈(세후 월급을 그 달 날수로 나눔) − 오늘 쓴 돈 + 오늘 들어온 돈.
    func todayNet(now: Date = .now, calendar: Calendar = .autoupdatingCurrent, monthlyNet: Double) -> Double {
        let days = Double(calendar.range(of: .day, in: .month, for: now)?.count ?? 30)
        // 일상 기록에 오늘 여행에서 쓴 내 몫을 더한다(LTR1204A01). 여행 경비 이체 짝 기록은 `isDaily`가 걸러 겹치지 않는다.
        let today = entries(on: now, calendar: calendar).filter(isDaily)
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        var tripSpent = 0.0
        for rollup in tripRollups(from: dayStart, to: dayEnd) { tripSpent += rollup.amountKRW }
        // 월급 기록은 이미 하루 몫으로 나눠 넣었으니 수입에서 뺀다.
        return (monthlyNet / days).rounded() - Self.total(today, .expense) - tripSpent + Self.total(today.filter { $0.category != .salary }, .income)
    }
}
