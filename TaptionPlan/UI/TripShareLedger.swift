import Foundation
import TaptionLedgerCore
import TaptionPlanStore
import TaptionTripShare

// 여행 공유의 가계부(TSH1114A26 묶음 C).
// - 정본은 로컬 가계부(`LedgerEntry`)다. 방의 공유 지출과 **내** 공개 개인 지출만 가계부에 투영하고,
//   남의 개인 지출은 방 사본에서만 읽는다(가계부·백업에 넣지 않는다).
// - **방에 올리는 것은 사용자가 지출 폼에서 고른 범위뿐이다.** 문자·알림·AI가 자동으로 넣은 지출은
//   `LedgerBook.save`로만 들어오고 이 파일의 `save`를 거치지 않으므로 올라가지 않는다(대표 결정).
// - 서버가 받아 준 뒤에만 로컬에 쓴다. 공유 ↔ 개인을 바꾸면 방에서는 지우고 새로 만들므로 로컬 번호도 새 UUID가 된다.
// - 공유 예산은 `view.meta?.budget`이고 `LedgerTrip.budgetKRW`(내 일상에서 보낸 돈)는 건드리지 않는다.

/// 지출의 공개 범위. 비공개는 방에 올리지 않는다.
enum TripShareExpenseScope: String, CaseIterable, Sendable {
    /// 공유 지출: 정산에 들어간다.
    case shared
    /// 개인 지출, 일행에게 보임. 정산에는 들어가지 않는다.
    case ownOpen
    /// 개인 지출, 이 기기에만.
    case ownHidden
}

/// 일행이 공개한 개인 지출 한 줄(방 사본에서만 읽는다).
struct TripShareOpenExpense: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let title: String
    let amount: Double
    let currency: String
    let at: Date
}

/// 방의 지출을 가계부에 투영하고, 가계부의 지출을 범위에 맞게 방에 올린다.
@MainActor
enum TripShareLedger {
    enum Failure: Equatable, Sendable {
        /// 인터넷이 없거나 방을 열지 못했다(보기만).
        case viewOnly
        /// 주인이 정산을 마감했다.
        case closed
        /// 다른 사람이 고치는 중이다.
        case locked
        /// 낸 사람·나눌 사람 가운데 방에 없는 이름이 있다.
        case unknownPerson
        /// 그 사이 다른 기기가 고쳤다. 화면은 이미 최신본이다.
        case conflict
        case failed
    }

    /// 투영할 장부. 시험이 바꿔 넣는다.
    static var book: LedgerBook = .shared
    /// 지난번에 본 방의 지출 항목(방 번호 → 항목 id). 사라진 것을 가계부에서도 지우는 데 쓴다.
    private static var known: [String: Set<String>] = [:]
    /// 지금 내가 방에서 내리거나 옮기는 기록. 그 사이의 투영이 먼저 지우지 않게 한다.
    private static var moving: Set<UUID> = []
    /// 가계부에 넣어 둔 방 지출(방 번호 → 항목 id). 곁 파일에도 적어, 앱이 꺼진 동안 방에서 지워진 것을 다 받은 뒤 가려 지운다(TSF1115A01).
    private static var projected: [String: Set<String>] = [:]

    private static var store: TripShareStore { .shared }

    // MARK: 읽기

    /// 공유 여행의 기록인가. 그러면 지출 폼은 저장·지움을 여기로 보낸다.
    static func handles(_ entry: LedgerEntry) -> Bool {
        entry.transfer == nil && (entry.tripID.map(store.isShared) ?? false)
    }

    /// 방에 올릴 수 있는 기록인가: 지출 또는 방의 공유 지출에 연결된 환불 수입(일반 수입·짝 기록·취소한 결제는 이 기기에만).
    static func canShare(_ entry: LedgerEntry) -> Bool {
        guard entry.transfer == nil, entry.canceledAt == nil else { return false }
        return entry.kind == .expense || isSharedRefund(entry)
    }

    /// 방의 공유 지출에 연결된 환불 수입인지(TRP1215A02).
    static func isSharedRefund(_ entry: LedgerEntry) -> Bool {
        guard entry.kind == .income, entry.transfer == nil, entry.canceledAt == nil,
              let originalID = entry.refundOf, let tripID = entry.tripID,
              let view = store.view(tripID: tripID) else { return false }
        let targetRoomID = TripShareMapping.roomItemID(entryID: originalID)
        return view.items.contains { $0.id == targetRoomID && $0.kind == ShareKind.expenseShared.rawValue }
    }

    /// 지금 그 지출이 놓인 범위. 방 사본에 대응이 없으면 비공개다.
    static func scope(of entry: LedgerEntry) -> TripShareExpenseScope {
        guard let tripID = entry.tripID, let view = store.view(tripID: tripID) else { return .ownHidden }
        let id = TripShareMapping.roomItemID(entryID: entry.id)
        switch view.items.first(where: { $0.id == id })?.kind {
        case ShareKind.expenseShared.rawValue: return .shared
        case ShareKind.expenseOwn.rawValue: return .ownOpen
        default: return .ownHidden
        }
    }

    /// 새 지출 폼이 처음 보일 범위. **자동으로 들어온 지출은 늘 비공개**이고, 직접 넣는 지출만 여행 기본값(「내 지출 전부 공유」)을 따른다.
    static func defaultScope(for entry: LedgerEntry) -> TripShareExpenseScope {
        guard entry.source == .manual, canShare(entry), let tripID = entry.tripID, let view = store.view(tripID: tripID),
              view.meta?.shareAllExpenses == true, !view.closed else { return .ownHidden }
        return .shared
    }

    /// 일행이 공개한 개인 지출(내 것 빼고, 새것부터).
    static func openExpenses(of view: ShareRoomView, names: TripShareNames) -> [TripShareOpenExpense] {
        view.items(of: .expenseOwn).compactMap { item -> TripShareOpenExpense? in
            guard item.createdBy != view.me, case .ownExpense(let content) = item.content else { return nil }
            return TripShareOpenExpense(
                id: item.id, name: names.name(.member(item.createdBy)), title: content.memo ?? "",
                amount: TripShareMapping.amount(minorUnits: content.amount, currency: content.currency), currency: content.currency,
                at: Date(timeIntervalSince1970: TimeInterval(content.at) / 1000)
            )
        }
        .sorted { ($0.at, $0.id) > ($1.at, $1.id) }
    }

    // MARK: 쓰기

    /// 방을 연다(이미 열려 있으면 그것). 가계부만 열었을 때도 범위를 읽고 올릴 수 있게 한다.
    @discardableResult
    static func open(tripID: String) async -> (session: ShareRoomSession, view: ShareRoomView)? {
        guard store.isShared(tripID) else { return nil }
        if store.session(tripID: tripID) == nil, let session = await store.open(tripID: tripID) {
            try? await session.catchUp()
            // 연결이 맺어지는 동안만 잠깐(많아야 2초) 기다린다. 인터넷이 없으면 바로 보기만으로 넘어간다.
            for _ in 0..<20 where await session.view().status == .connecting { try? await Task.sleep(for: .milliseconds(100)) }
            await store.refresh(tripID: tripID)
        }
        guard let session = store.session(tripID: tripID), let view = store.view(tripID: tripID) else { return nil }
        return (session, view)
    }

    /// 지출을 고른 범위로 저장한다. 방에 올리거나 내릴 것이 있으면 서버가 받아 준 뒤에만 가계부에 쓴다.
    /// 공유하지 않는 여행이면 그대로 가계부에 쓴다.
    /// 범위 고르기가 방을 열어 지금 범위를 읽는 중인 지출 폼(`TripShareExpenseScopePicker`). 읽는 동안의 폼 값은 믿지 않는다.
    static var pendingScopeForms: Set<UUID> = []

    @discardableResult
    static func save(_ entry: LedgerEntry, scope wanted: TripShareExpenseScope) async -> Failure? {
        guard let tripID = entry.tripID, handles(entry) else {
            await keep(entry)
            return nil
        }
        let room = await open(tripID: tripID)
        let current = Self.scope(of: entry)
        // 폼이 방에서 지금 범위를 읽기 전(`pendingScopeForms`)에 저장하면 폼의 값은 처음 값일 뿐이다: 범위는 그대로 둔다.
        // 공유 지출에 연결된 환불 수입(TRP1215A02)은 자동으로 공동 범위(`.shared`)로 올리고, 연결을 끊으면 방에서 내린다.
        let scope: TripShareExpenseScope = {
            if entry.kind == .income { return isSharedRefund(entry) ? .shared : .ownHidden }
            return canShare(entry) ? (pendingScopeForms.contains(entry.id) ? current : wanted) : .ownHidden
        }()
        var value = entry
        if value.amountKRW == nil { value.amountKRW = book.krw(value.amount, currency: value.currency) }
        guard scope != .ownHidden || current != .ownHidden else {
            // 방과 상관없는 기록: 인터넷이 없어도 된다.
            if canShare(value) { privatize(&value) }
            await keep(value)
            return nil
        }
        guard let room, room.view.canWrite, let names = store.names(tripID: tripID) else { return .viewOnly }
        let oldID = TripShareMapping.roomItemID(entryID: entry.id)
        var edits: [ShareEdit] = []
        if current != .ownHidden, current != scope {
            // 범위가 바뀌면 방의 종류가 바뀐다: 지우고 새 번호로 만든다(지운 번호는 다시 쓰지 못한다).
            edits.append(.delete(id: oldID))
            value.id = UUID()
        }
        let newID = TripShareMapping.roomItemID(entryID: value.id)
        switch scope {
        case .shared:
            guard !room.view.closed else { return .closed }
            guard let content = TripShareMapping.sharedExpense(value, names: names, by: room.view.me) else { return .unknownPerson }
            edits.append(current == .shared ? .update(id: oldID, content: .sharedExpense(content)) : .create(id: newID, content: .sharedExpense(content), group: nil))
            value = TripShareMapping.entry(content, roomItemID: newID, tripID: tripID, names: names, existing: value) ?? value
        case .ownOpen:
            guard let content = TripShareMapping.ownExpense(value, by: room.view.me) else { return .failed }
            edits.append(current == .ownOpen ? .update(id: oldID, content: .ownExpense(content)) : .create(id: newID, content: .ownExpense(content), group: nil))
            value = TripShareMapping.entry(content, roomItemID: newID, tripID: tripID, existing: value) ?? value
        case .ownHidden:
            privatize(&value)
        }
        moving.insert(entry.id)
        defer { moving.remove(entry.id) }
        if let failure = await send(edits, locking: current == .shared ? [oldID] : [], session: room.session, tripID: tripID) { return failure }
        if let roomID = store.link(tripID: tripID)?.roomID {
            if scope != .ownHidden { setProjected(projectedIDs(roomID).union([newID]), roomID: roomID) }
            // 사람이 고친 지출은 그 몫을 따른다: 들어온 동행을 더하지 않는다.
            setAllTogether(allTogetherIDs(roomID).subtracting([oldID]), roomID: roomID)
        }
        if value.id != entry.id { await book.delete(entry.id) }
        await keep(value)
        return nil
    }

    /// 지출을 지운다. 방에 있는 것이면 방에서 먼저 지운다.
    @discardableResult
    static func remove(_ entry: LedgerEntry) async -> Failure? {
        guard let tripID = entry.tripID, handles(entry) else {
            await book.remove(entry)
            return nil
        }
        let room = await open(tripID: tripID)
        let current = scope(of: entry)
        if current != .ownHidden {
            guard let room, room.view.canWrite else { return .viewOnly }
            guard current != .shared || !room.view.closed else { return .closed }
            let id = TripShareMapping.roomItemID(entryID: entry.id)
            moving.insert(entry.id)
            defer { moving.remove(entry.id) }
            if let failure = await send([.delete(id: id)], locking: current == .shared ? [id] : [], session: room.session, tripID: tripID) { return failure }
        }
        await book.remove(entry)
        return nil
    }

    /// 목록에서 밀어 지울 때: 못 지웠으면 까닭을 공유 안내 글로 남긴다.
    static func remove(_ entry: LedgerEntry, alertingIn language: MapHomeLanguage) async {
        if let failure = await remove(entry) { store.notice = failure.message(language) }
    }

    /// 공유 예산(원)을 고친다. 주인만 된다. **내 여행 장부의 예산(`LedgerTrip.budgetKRW`)은 그대로다.**
    @discardableResult
    static func setSharedBudget(_ budget: Int?, tripID: String) async -> Failure? {
        guard let room = await open(tripID: tripID), room.view.canWrite, room.view.isOwner, var meta = room.view.meta else { return .viewOnly }
        meta.budget = budget.flatMap { $0 > 0 ? $0 : nil }
        do {
            guard try await room.session.publish(meta: meta) == .done else { return .conflict }
        } catch { return failure(error) }
        await store.refresh(tripID: tripID)
        return nil
    }

    /// 비공개·개인 지출의 몫은 나만이다. 비워 두면 기존 계산이 「다 같이」로 나눈다. 수입은 건드리지 않는다.
    private static func privatize(_ entry: inout LedgerEntry) {
        guard entry.kind == .expense else { return }
        entry.payer = nil
        entry.shareNames = TripShareMapping.privateShare
    }

    private static func keep(_ entry: LedgerEntry) async {
        await book.save(entry)
        if let tripID = entry.tripID { await book.syncTrip(tripID) }
    }

    /// 공유 지출을 고치거나 지울 때는 그 항목을 잠그고 쓴 뒤 푼다. 한 번에 보낸 것은 전부 되거나 전부 안 된다.
    private static func send(_ edits: [ShareEdit], locking ids: [String], session: ShareRoomSession, tripID: String) async -> Failure? {
        guard !edits.isEmpty else { return nil }
        var result: Failure?
        do {
            if !ids.isEmpty { try await session.lock(items: ids) }
            if try await session.write(edits) != .done { result = .conflict }
        } catch { result = failure(error) }
        if !ids.isEmpty { try? await session.unlock(items: ids) }
        await store.refresh(tripID: tripID)
        return result
    }

    static func failure(_ error: any Error) -> Failure {
        guard let error = error as? ShareError else { return .failed }
        switch error {
        case .readOnly(.settlementClosed): return .closed
        case .readOnly, .offline, .transport, .interrupted: return .viewOnly
        default: break
        }
        switch error.serverCode {
        case .settlementClosed: return .closed
        case .locked, .lockRequired: return .locked
        case .conflict: return .conflict
        default: return .failed
        }
    }

    // MARK: 투영

    static func roomChanged(model: AppModel, link: TripShareLink, view: ShareRoomView, event: ShareSessionEvent) async {
        guard link.phase != .ended else {
            known[link.roomID] = nil
            projected[link.roomID] = nil
            return
        }
        var removed: [String] = []
        var complete = false
        switch event {
        case .locks: return
        case .status(let status) where status != .live:
            if known[link.roomID] == nil { known[link.roomID] = expenseIDs(view) }
            return
        case .items(_, let gone): removed = gone
        case .caughtUp: complete = true
        default: break
        }
        // 올리는 중에는 공유 전 지출을 나만으로 고정하지 않는다(`shareAllTogether`가 올린다).
        await project(tripID: link.tripID, roomID: link.roomID, view: view, removed: removed, pinsUnshared: link.phase == .sharing)
        if complete, link.phase == .sharing { await sweep(tripID: link.tripID, roomID: link.roomID, view: view) }
        if link.role == .owner, link.phase == .sharing { await widenAllTogether(tripID: link.tripID, roomID: link.roomID) }
    }

    /// 방을 **다 받은 뒤에만** 부른다: 가계부에 넣어 둔 방 지출 가운데 방에 더는 없는 것을 지운다(TSF1115A01).
    /// 앱이 꺼진 동안 지워진 것은 「지워졌다」는 알림이 오지 않을 수 있다(곁 파일의 방 사본이 그 지출을 담기 전에 꺼진 경우).
    /// 덜 받았을 수 있으면(연결이 살아 있지 않음·풀지 못한 항목이 있음) 아무것도 지우지 않는다.
    /// 지우는 것은 곁 파일에 적어 둔 「방에서 온」 기록뿐이다. 방에 올린 적 없는 내 기록은 건드리지 않는다.
    static func sweep(tripID: String, roomID: String, view: ShareRoomView) async {
        // 기다리는 사이 내가 방에 올린 것이 있으면 창구의 더 새 값으로 본다.
        var view = view
        if let newer = store.view(tripID: tripID), newer.generation > view.generation { view = newer }
        guard view.status == .live, view.unreadable.isEmpty else { return }
        let live = expenseIDs(view)
        var kept = projectedIDs(roomID)
        let stale = kept.subtracting(live)
        guard !stale.isEmpty else { return }
        await book.load()
        var touched = false
        for roomItemID in stale.sorted() {
            let id = TripShareMapping.entryID(roomItemID: roomItemID)
            if let id, moving.contains(id) { continue }
            kept.remove(roomItemID)
            guard let id, book.entries.contains(where: { $0.id == id && $0.tripID == tripID }) else { continue }
            await book.delete(id)
            touched = true
        }
        setProjected(kept, roomID: roomID)
        if touched, book.trip(tripID)?.hasEnded(asOf: .now, calendar: .autoupdatingCurrent) == true { await book.syncTrip(tripID) }
    }

    private static func projectedIDs(_ roomID: String) -> Set<String> {
        if let ids = projected[roomID] { return ids }
        let ids = store.environment.sidecar.projectedExpenses(roomID: roomID)
        projected[roomID] = ids
        return ids
    }

    private static func setProjected(_ ids: Set<String>, roomID: String) {
        guard ids != projectedIDs(roomID) else { return }
        projected[roomID] = ids
        try? store.environment.sidecar.saveProjectedExpenses(ids, roomID: roomID)
    }

    // MARK: 공유 전 「다 같이」 지출(대표 결정 2026-11-17, TSA1117A01)

    /// 공유 전 「다 같이」였던 공동 지출(방 번호 → 항목 id). 곁 파일에서 한 번 읽어 둔다.
    private static var allTogether: [String: Set<String>] = [:]
    /// 지금 몫을 늘리는 방(늘리기가 부른 방송이 다시 늘리기를 부르지 않게).
    private static var widening: Set<String> = []

    private static func allTogetherIDs(_ roomID: String) -> Set<String> {
        if let ids = allTogether[roomID] { return ids }
        let ids = store.environment.sidecar.allTogether(roomID: roomID)
        allTogether[roomID] = ids
        return ids
    }

    private static func setAllTogether(_ ids: Set<String>, roomID: String) {
        guard ids != allTogetherIDs(roomID) else { return }
        allTogether[roomID] = ids
        try? store.environment.sidecar.saveAllTogether(ids, roomID: roomID)
    }

    /// 공유를 시작할 때(주인이 올리는 중) 직접 넣은 「다 같이」 지출을 공동 지출로 올린다. 몫은 그때 방에 있는 사람이고,
    /// 동행이 들어오면 `widenAllTogether`가 더한다. 자동으로 들어온 지출은 사용자가 폼에서 몫을 고른 것(`shareChosen`)만
    /// 올리고, 손대지 않은 것은 대표 결정대로 올리지 않는다(나만으로 남는다).
    static func shareAllTogether(tripID: String, roomID: String, session: ShareRoomSession, store: TripShareStore = .shared) async throws {
        await book.load()
        var view = await session.view()
        let present = Set(view.items.map(\.id))
        let entries = book.tripEntries(tripID).filter {
            $0.kind == .expense && $0.shareNames == nil && ($0.source == .manual || $0.shareChosen == true) && canShare($0) && !present.contains(TripShareMapping.roomItemID(entryID: $0.id))
        }
        guard !entries.isEmpty else { return }
        let ids = Set(entries.map { TripShareMapping.roomItemID(entryID: $0.id) })
        // 쓰기 전에 적어 둔다: 올린 뒤 끊겨도 늘리기가 이 지출을 안다.
        let marked = store.environment.sidecar.allTogether(roomID: roomID).union(ids)
        try store.environment.sidecar.saveAllTogether(marked, roomID: roomID)
        allTogether[roomID] = marked
        let size = max(1, min(view.limits.batch, 50))
        for start in stride(from: 0, to: entries.count, by: size) {
            let names = store.names(view, roomID: roomID)
            let edits = entries[start..<min(start + size, entries.count)].compactMap { entry -> ShareEdit? in
                guard let content = TripShareMapping.sharedExpense(entry, names: names, by: view.me) else { return nil }
                return .create(id: TripShareMapping.roomItemID(entryID: entry.id), content: .sharedExpense(content), group: nil)
            }
            if !edits.isEmpty, case .conflict = try await session.write(edits) { throw ShareError.interrupted }
            view = await session.view()
        }
        await store.refresh(tripID: tripID)
    }

    /// 주인 기기: 공유 전 「다 같이」였던 공동 지출의 몫에 새로 들어온 동행을 더한다. 나간 사람은 빼지 않는다.
    /// 남이 고치는 중이거나 인터넷이 없으면 다음 변화 때 다시 본다. 마감한 정산은 건드리지 않는다.
    static func widenAllTogether(tripID: String, roomID: String) async {
        let ids = allTogetherIDs(roomID)
        guard !ids.isEmpty, !widening.contains(roomID), let view = store.view(tripID: tripID), view.canWrite, view.isOwner, !view.closed,
              let session = store.session(tripID: tripID) else { return }
        let everyone = Set(store.names(view, roomID: roomID).parties)
        var edits: [ShareEdit] = []
        for item in view.items where ids.contains(item.id) {
            guard case .sharedExpense(var content) = item.content else { continue }
            let split = Set(content.split).union(everyone)
            guard split != Set(content.split) else { continue }
            content.split = split.sorted()
            edits.append(.update(id: item.id, content: .sharedExpense(content)))
        }
        guard !edits.isEmpty else { return }
        widening.insert(roomID)
        defer { widening.remove(roomID) }
        let size = max(1, min(view.limits.batch, view.limits.locksPerMember, 50))
        for start in stride(from: 0, to: edits.count, by: size) {
            let chunk = Array(edits[start..<min(start + size, edits.count)])
            guard await send(chunk, locking: chunk.map(\.id), session: session, tripID: tripID) == nil else { return }
        }
    }

    /// 메모리에 든 것을 잊는다(시험이 앱을 껐다 켠 것처럼 만든다). 곁 파일은 그대로다.
    static func forgetMemory() {
        known = [:]
        projected = [:]
        allTogether = [:]
        moving = []
    }

    private static func expenseIDs(_ view: ShareRoomView) -> Set<String> {
        Set(view.items.filter { projects($0, me: view.me) }.map(\.id))
    }

    /// 가계부에 넣는 방 항목: 공유 지출 전부와 내 공개 개인 지출.
    private static func projects(_ item: ShareLocalItem, me: Int) -> Bool {
        item.kind == ShareKind.expenseShared.rawValue || (item.kind == ShareKind.expenseOwn.rawValue && item.createdBy == me)
    }

    /// 방의 지출을 가계부에 맞춘다: 넣고, 고치고, 방에서 사라진 것은 지운다. 닉네임이 바뀌었으면 이름도 다시 쓴다.
    /// 값이 그대로면 쓰지 않는다. **방에 없는 로컬 기록(비공개·자동 기록)은 지우지도 올리지도 않는다.**
    /// - Parameter pinsUnshared: 방에 없는 「다 같이」 지출을 나만으로 고정한다(공유 중일 때).
    static func project(tripID: String, roomID: String, view: ShareRoomView, removed: [String] = [], pinsUnshared: Bool = true) async {
        // 한 번 맞추는 동안은 처음 본 장부 하나만 쓴다. 도중에 `book`이 바뀌어도(시험이 장부를 갈아 끼울 때) 반만 옮겨 쓰지 않는다(TSB1213A01).
        let book = Self.book
        await book.load()
        let names = store.names(view, roomID: roomID)
        var touched = false
        for item in view.items where projects(item, me: view.me) {
            guard let id = TripShareMapping.entryID(roomItemID: item.id), !moving.contains(id) else { continue }
            let existing = book.entries.first { $0.id == id }
            var projected: LedgerEntry?
            switch item.content {
            case .sharedExpense(let content): projected = TripShareMapping.entry(content, roomItemID: item.id, tripID: tripID, names: names, existing: existing)
            case .ownExpense(let content): projected = TripShareMapping.entry(content, roomItemID: item.id, tripID: tripID, existing: existing)
            default: break
            }
            // 원화 환산이 방에 없으면 이 기기가 채워 둔 값을 지킨다(매번 다시 쓰지 않게). 금액·통화가 바뀌었으면 비워 두어 저장할 때 다시 환산한다.
            if projected?.amountKRW == nil, let existing, projected?.amount == existing.amount, projected?.currency == existing.currency {
                projected?.amountKRW = existing.amountKRW
            }
            guard let projected, projected != existing else { continue }
            await ensureTrip(tripID, view: view, book: book)
            await book.save(projected)
            touched = true
        }
        let live = expenseIDs(view)
        // 풀지 못하게 된 항목은 방에 그대로 있다. 지워진 것으로 보지 않는다.
        let gone = (known[roomID] ?? []).subtracting(live).union(removed).subtracting(live).subtracting(view.unreadable.map(\.id))
        known[roomID] = live
        // 가계부에 넣기 전에 「방에서 온 것」으로 적어 둔다. 방이 지웠다고 알린 것은 아래에서 지우고 뺀다.
        var marked = projectedIDs(roomID).union(live)
        for roomItemID in gone {
            guard let id = TripShareMapping.entryID(roomItemID: roomItemID) else { continue }
            guard !moving.contains(id) else { continue }
            marked.remove(roomItemID)
            guard let entry = book.entries.first(where: { $0.id == id && $0.tripID == tripID }) else { continue }
            await book.delete(entry.id)
            touched = true
        }
        setProjected(marked, roomID: roomID)
        // 방에 없는 지출은 내 것이다: 「다 같이」로 비어 있으면 나만으로 고정한다.
        for entry in book.tripEntries(tripID) where pinsUnshared && entry.kind == .expense && entry.shareNames == nil && canShare(entry) && !moving.contains(entry.id)
            && !live.contains(TripShareMapping.roomItemID(entryID: entry.id)) {
            var value = entry
            value.shareNames = TripShareMapping.privateShare
            await book.save(value)
            touched = true
        }
        // 동행은 방 사람들의 이름표를 따른다. 공유 전에 적어 둔 이름은 그 이름을 쓰는 기록이 남아 있는 동안만 둔다.
        // 지금 여행 값에 동행만 고친다. 앞에서 읽어 둔 여행을 통째로 저장하면 그사이 넣은 예산이 사라진다(TSB1213A01).
        let used = Set(book.tripEntries(tripID).flatMap { [$0.payer].compactMap { $0 } + ($0.shareNames ?? []) })
        let changed = await book.updateTrip(tripID) { trip in
            let members = names.others + trip.members.filter { !names.others.contains($0) && used.contains($0) }
            guard trip.members != members else { return false }
            trip.members = members
            return true
        }
        if changed == false, touched, book.trip(tripID)?.hasEnded(asOf: .now, calendar: .autoupdatingCurrent) == true {
            // 끝난 여행이면 정산 짝 기록을 다시 맞춘다. 여행 중에는 예산 이체가 그대로라 맞출 것이 없다.
            await book.syncTrip(tripID)
        }
    }

    /// 투영할 지출이 있는데 여행 장부가 없으면 여행 정보로 만든다(초대로 들어온 사람). 예산은 넣지 않는다.
    private static func ensureTrip(_ tripID: String, view: ShareRoomView, book: LedgerBook, calendar: Calendar = .autoupdatingCurrent) async {
        guard book.trip(tripID) == nil, let meta = view.meta else { return }
        let start = TravelTripDay.components(meta.startDay).flatMap(calendar.date(from:)) ?? .now
        let end = TravelTripDay.components(meta.endDay).flatMap(calendar.date(from:)) ?? start
        await book.saveTripIfMissing(LedgerTrip(id: tripID, name: meta.name, start: start, end: max(start, end)))
    }
}

extension TripShareLedger.Failure {
    func message(_ language: MapHomeLanguage) -> String {
        switch self {
        case .viewOnly: TripShareText.viewOnly(language)
        case .closed: language.text("정산을 마감해서 공동 지출은 바꿀 수 없어요.", "Settlement is closed, so shared expenses can't be changed.")
        case .locked: language.text("다른 사람이 고치는 중이에요. 잠시 뒤에 다시 해 주세요.", "Someone else is editing this. Try again in a moment.")
        case .unknownPerson: language.text("낸 사람이나 나눌 사람 가운데 이 여행에 없는 이름이 있어요.", "Someone in Paid by or For whom isn't in this trip.")
        case .conflict: language.text("그 사이 다른 사람이 고쳤어요. 최신 내용을 확인하고 다시 해 주세요.", "Someone else changed this meanwhile. Check the latest and try again.")
        case .failed: language.text("저장하지 못했어요. 잠시 뒤에 다시 해 주세요.", "Couldn't save. Try again in a moment.")
        }
    }
}
