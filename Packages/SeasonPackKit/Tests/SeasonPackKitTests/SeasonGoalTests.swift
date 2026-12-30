import Foundation
import Testing
@testable import SeasonPackKit

struct SeasonGoalTests {
    private let period = SeasonGoalPeriod(at: Fixture.date(2026, 12, 29), windows: Fixture.windows, packs: [])

    @Test func localMidnightsAndTheKoreanSubstituteHoliday() {
        let saved = SeasonGoals(year: 2027, lines: ["산책"], revised: false)
        #expect(period.year == 2027)
        #expect(period.access(at: Fixture.date(2026, 12, 30, 23, 59), saved: nil) == .locked)
        #expect(period.access(at: Fixture.date(2026, 12, 31), saved: nil) == .write)
        #expect(period.access(at: Fixture.date(2027, 1, 3, 23, 59), saved: saved) == .write)
        #expect(period.access(at: Fixture.date(2027, 1, 4), saved: saved) == .locked)
        #expect(period.access(at: Fixture.date(2027, 2, 5, 23, 59), saved: saved) == .locked)
        #expect(period.access(at: Fixture.date(2027, 2, 6), saved: nil) == .locked)
        #expect(period.access(at: Fixture.date(2027, 2, 6), saved: saved) == .revise)
        #expect(period.access(at: Fixture.date(2027, 2, 9, 23, 59), saved: saved) == .revise)
        #expect(period.access(at: Fixture.date(2027, 2, 10), saved: saved) == .locked)
        #expect(period == SeasonGoalPeriod(at: Fixture.date(2027, 1, 1), windows: Fixture.windows, packs: []))
    }

    @Test func savesOnceAtSeollalPreservesOldWishesAndPastYears() throws {
        let root = Fixture.tempDirectory()
        let store = SeasonPackMemoStore(directory: root)
        try store.save("기존 소망", packID: "newyear", itemID: "wish", maxLength: 200, readOnlyAfter: nil)
        let first = try store.saveGoals(["  걷기 ", " "], period: period, previous: nil, confirmingRevision: false, now: period.writing.start)
        #expect(first.lines == ["걷기"])
        let last = try store.saveGoals(["걷기", "읽기", "쓰기", "그리기", "수영"], period: period, previous: first, confirmingRevision: false, now: period.writing.end.addingTimeInterval(-1))
        #expect(throws: SeasonPackMemoError.readOnly) {
            try store.saveGoals(["늦은 저장"], period: period, previous: last, confirmingRevision: false, now: period.writing.end)
        }
        let holiday = Fixture.date(2027, 2, 8)
        #expect(throws: SeasonPackMemoError.readOnly) {
            try store.saveGoals(["실수"], period: period, previous: last, confirmingRevision: false, now: holiday)
        }
        let unchanged = try store.saveGoals(last.lines, period: period, previous: last, confirmingRevision: true, now: holiday)
        #expect(!unchanged.revised)
        let final = try store.saveGoals(["달리기"], period: period, previous: last, confirmingRevision: true, now: holiday)
        #expect(final.revised)
        let reopened = SeasonPackMemoStore(directory: root)
        for stale in [last, final] {
            #expect(throws: SeasonPackMemoError.readOnly) {
                try reopened.saveGoals(["다시"], period: period, previous: stale, confirmingRevision: true, now: holiday)
            }
        }
        #expect(throws: SeasonPackMemoError.readOnly) {
            try reopened.saveGoals(["시계 변경"], period: period, previous: final, confirmingRevision: false, now: period.writing.start)
        }
        let next = SeasonGoalPeriod(at: Fixture.date(2027, 12, 31), windows: Fixture.windows, packs: [])
        _ = try reopened.saveGoals(["다음 해"], period: next, previous: nil, confirmingRevision: false, now: next.writing.start)
        #expect(try reopened.goals(year: next.year - 1) == final)
        #expect(reopened.load(packID: "newyear", itemID: "wish")?.text == "기존 소망")
    }

    @Test func invalidDraftsAndDamagedLettersCannotReplaceData() throws {
        let root = Fixture.tempDirectory()
        let store = SeasonPackMemoStore(directory: root)
        for draft in [["  "], Array(repeating: "한 줄", count: 6), [String(repeating: "가", count: 81)]] {
            #expect(throws: SeasonPackMemoError.badName) {
                try store.saveGoals(draft, period: period, previous: nil, confirmingRevision: false, now: period.writing.start)
            }
        }
        _ = try store.saveGoals(["처음"], period: period, previous: nil, confirmingRevision: false, now: period.writing.start)
        let url = root.appendingPathComponent(".goals/2027.json")
        try Data([1]).write(to: url)
        #expect(throws: SeasonPackMemoError.io) {
            try store.saveGoals(["덮어쓰기"], period: period, previous: nil, confirmingRevision: false, now: period.writing.start)
        }
        #expect(try Data(contentsOf: url) == Data([1]))
    }

    @Test @MainActor func goalAccessOutlivesTheArtWithoutExtendingThePack() async {
        for (month, day, id) in [(1, 1, "newyear"), (1, 3, "newyear"), (1, 4, ""), (2, 9, "seollal"), (2, 10, "")] {
            let center = SeasonPackCenter()
            center.calendar = Fixture.calendar
            let host = FakeHost(now: Fixture.date(2027, month, day, 12))
            center.configure(host: host, configuration: .init(storeRoot: Fixture.tempDirectory(), urlForKey: { _ in nil }, defaultsSuite: Fixture.suite()))
            await center.loadIfNeeded()
            #expect(center.toolbarIcons.map(\.packID) == (id.isEmpty ? [] : [id]))
            if month == 1 && day == 3 { #expect(center.active == nil) }
        }
    }

    @Test func datesMatchServerOverridesAndExcludeTheClosingMidnight() {
        var windows = Fixture.windows
        let pack = Fixture.seedPack("newyear")
        let span = DateInterval(start: Fixture.date(2026, 12, 29), end: Fixture.date(2027, 1, 3))
        windows.schedules[pack.id] = [span]
        #expect(windows.activeInterval(for: pack.manifest, at: span.start) == span)
        #expect(windows.activeInterval(for: pack.manifest, at: span.end) == nil)
        #expect(Fixture.windows.activeInterval(for: pack.manifest, at: Fixture.date(2027, 1, 1))?.start == period.writing.start)
    }
}
