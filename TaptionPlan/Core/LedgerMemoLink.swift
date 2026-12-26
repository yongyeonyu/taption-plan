import Foundation
extension LedgerBook {
    func entry(forMemo id: UUID) -> LedgerEntry? { entries.first { $0.memoID == id } }

    /// 메모를 저장한 뒤 부른다. 금액이 있으면 이어진 기록을 만들거나 고치고, 없거나 「메모로만」이면 지운다.
    @discardableResult
    func syncMemo(id: UUID, text: String, occurredAt: Date, source: LedgerEntry.Source = .manual) async -> LedgerEntry? {
        await queued(id) { await self.syncMemoNow(id: id, text: text, occurredAt: occurredAt, source: source) }
    }

    func removeMemo(_ id: UUID) async {
        _ = await queued(id) { () -> LedgerEntry? in
            await self.load()
            if let existing = self.entry(forMemo: id) { await self.delete(existing.id) }
            return nil
        }
    }

    /// 같은 메모의 앞 작업이 끝난 뒤에 이 작업을 한다.
    private func queued(_ id: UUID, _ work: @escaping @MainActor () async -> LedgerEntry?) async -> LedgerEntry? {
        let previous = memoQueues[id]
        let task = Task { @MainActor () -> LedgerEntry? in
            await previous?.value
            return await work()
        }
        let tail = Task { _ = await task.value }
        memoQueues[id] = tail
        defer {
            if memoQueues[id] == tail { memoQueues[id] = nil }
        }
        return await task.value
    }

    private func syncMemoNow(id: UUID, text: String, occurredAt: Date, source: LedgerEntry.Source) async -> LedgerEntry? {
        await load()
        let existing = entry(forMemo: id)
        guard !LedgerMemoOptOut.contains(id), let found = LedgerMemoAmount.find(text) else {
            if let existing { await delete(existing.id) }
            return nil
        }
        let category = found.kind == .income
            ? (found.title.contains("월급") || found.title.contains("급여") ? LedgerCategory.salary : .other)
            : LedgerCategory.guess(found.title)
        let proposed = LedgerEntry.MemoSourceSnapshot(
            occurredAt: occurredAt, amount: found.amount, currency: found.currency,
            kind: found.kind, title: found.title, category: category
        )
        var value = existing ?? LedgerEntry(
            occurredAt: occurredAt, amount: found.amount, currency: found.currency,
            kind: found.kind, category: category, title: found.title, source: source
        )
        value.memoID = id
        if let previous = value.memoSourceSnapshot {
            // 사용자가 장부에서 직접 바꾸지 않은 칸만 새 메모 값으로 따라간다.
            if value.occurredAt == previous.occurredAt { value.occurredAt = proposed.occurredAt }
            if value.amount == previous.amount, value.currency == previous.currency,
               value.amount != proposed.amount || value.currency != proposed.currency {
                value.amount = proposed.amount
                value.currency = proposed.currency
                value.amountKRW = nil
            }
            if value.kind == previous.kind { value.kind = proposed.kind }
            if value.title == previous.title { value.title = proposed.title }
            if value.category == previous.category { value.category = proposed.category }
        }
        // 옛 장부는 직전 메모 값을 모르므로 기존 장부를 보존하고 앞으로의 비교 기준만 남긴다.
        value.memoSourceSnapshot = proposed
        if value == existing { return value }
        return await save(value)
    }

}

extension AppModel {
    /// 시험에서 넣는 장부. 시험 앱은 실제 장부를 건드리지 않고, 이 값이 있으면 여기에 맞춘다.
    @MainActor static var memoLedgerBookForTests: LedgerBook?

    var memoLedgerBook: LedgerBook? { AssistantRegistration.isTestHost ? Self.memoLedgerBookForTests : .shared }

    /// 메모를 더하고·고치고·지우는 모든 길(지도 편집·메모 상세·목표·AI·되돌리기)이 여기를 지나 가계부와 맞춘다(LED1111A03 리뷰).
    /// 메모가 없으면(지움) 이어진 기록을 지우고, 있으면 글의 금액대로 만들거나 고친다. 같은 메모는 차례로 처리한다.
    func syncMemoLedger(_ memoID: UUID) {
        guard let book = memoLedgerBook else { return }
        let memo = snapshot.memos.first { $0.id == memoID }
        let isDraft = isMemoDraft(memoID)
        Task { @MainActor in
            guard let memo, !isDraft else { return await book.removeMemo(memoID) }
            await book.syncMemo(id: memoID, text: memo.text, occurredAt: memo.occurredAt)
        }
    }

    /// 메모를 저장한 뒤에만 가계부를 맞춘다(리뷰: 저장이 실패해 되돌려져도 가계부만 바뀌던 것).
    func persistThenSyncMemoLedger(_ memoID: UUID) {
        Task { @MainActor in
            if await persist() { syncMemoLedger(memoID) }
        }
    }

    /// 앞뒤 메모 목록에서 글·시각이 바뀌었거나 생기고 사라진 메모.
    nonisolated static func changedMemoIDs(_ before: [ActionMemo], _ after: [ActionMemo]) -> Set<UUID> {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(old.keys).union(new.keys).filter { id in
            old[id]?.text != new[id]?.text || old[id]?.occurredAt != new[id]?.occurredAt
        }
    }

    /// 되돌리기처럼 메모 여러 개가 한꺼번에 바뀐 뒤 부른다. 바뀐 메모와 가계부에 이어진 메모를 모두 맞춘다.
    func resyncMemoLedger(changed ids: Set<UUID>) {
        guard let book = memoLedgerBook else { return }
        let linked = Set(book.entries.compactMap(\.memoID))
        for id in ids.union(linked.subtracting(Set(snapshot.memos.map(\.id)))) { syncMemoLedger(id) }
    }
}
