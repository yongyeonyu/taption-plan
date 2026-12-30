import Foundation
import Synchronization

public struct SeasonPackMemo: Codable, Sendable, Equatable {
    public var text: String
    public var updatedAt: Date
}

public enum SeasonPackMemoError: Error, Sendable, Equatable {
    case readOnly
    case badName
    case io
}

/// `memos/<packId>/<itemId>.json`. 백업·스냅숏에 넣지 않고(백업 제외 표시), 팩 설치 폴더와 같은 뿌리 아래 둔다.
/// `readOnlyAfter`(`yyyy-MM-ddTHH:mm`, 그 분이 끝난 뒤)가 지나면 입력·저장·지우기를 막는다.
public final class SeasonPackMemoStore: Sendable {
    public let directory: URL
    private let lock = Mutex(())

    public init(directory: URL) { self.directory = directory }

    public static func isReadOnly(readOnlyAfter: String?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let readOnlyAfter, let limit = SeasonPackDateParsing.localDateTime(readOnlyAfter, calendar: calendar) else { return false }
        return now >= limit.addingTimeInterval(60)
    }

    public func load(packID: String, itemID: String) -> SeasonPackMemo? {
        guard let url = fileURL(packID, itemID) else { return nil }
        return lock.withLock { _ in (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SeasonPackMemo.self, from: $0) } }
    }

    @discardableResult
    public func save(_ text: String, packID: String, itemID: String, maxLength: Int?, readOnlyAfter: String?, now: Date = Date(), calendar: Calendar = .current) throws -> SeasonPackMemo {
        guard let url = fileURL(packID, itemID) else { throw SeasonPackMemoError.badName }
        if Self.isReadOnly(readOnlyAfter: readOnlyAfter, now: now, calendar: calendar) { throw SeasonPackMemoError.readOnly }
        let limit = maxLength.map { max(0, min($0, 2000)) } ?? 500
        let memo = SeasonPackMemo(text: String(text.prefix(limit)), updatedAt: now)
        return try lock.withLock { _ in
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                SeasonPackStore.excludeFromBackup(directory)
                SeasonPackStore.excludeFromBackup(url.deletingLastPathComponent())
                try JSONEncoder().encode(memo).write(to: url, options: .atomic)
            } catch { throw SeasonPackMemoError.io }
            return memo
        }
    }

    public func delete(packID: String, itemID: String, readOnlyAfter: String?, now: Date = Date(), calendar: Calendar = .current) throws {
        guard let url = fileURL(packID, itemID) else { throw SeasonPackMemoError.badName }
        if Self.isReadOnly(readOnlyAfter: readOnlyAfter, now: now, calendar: calendar) { throw SeasonPackMemoError.readOnly }
        lock.withLock { _ in try? FileManager.default.removeItem(at: url) }
    }

    /// 메모 첫 줄(말풍선·글자 칸용). 길면 말줄임.
    public func firstLine(packID: String, itemID: String, limit: Int = 24) -> String? {
        guard let line = load(packID: packID, itemID: itemID)?.text.split(whereSeparator: \.isNewline).first.map(String.init), !line.isEmpty else { return nil }
        return line.count > limit ? String(line.prefix(limit)) + "…" : line
    }

    public func removeAll() { lock.withLock { _ in try? FileManager.default.removeItem(at: directory) } }

    private func fileURL(_ packID: String, _ itemID: String) -> URL? {
        guard SeasonPackValidation.isKeyName(packID), SeasonPackValidation.isKeyName(itemID) else { return nil }
        return directory.appendingPathComponent(packID, isDirectory: true).appendingPathComponent("\(itemID).json")
    }
}

extension SeasonPackMemoStore {
    private func goalURL(_ year: Int) -> URL {
        directory.appendingPathComponent(".goals", isDirectory: true).appendingPathComponent("\(year).json")
    }

    private func readGoals(_ year: Int) throws -> SeasonGoals? {
        do {
            let goals = try JSONDecoder().decode(SeasonGoals.self, from: Data(contentsOf: goalURL(year)))
            guard goals.year == year else { throw SeasonPackMemoError.io }
            return goals
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw SeasonPackMemoError.io
        }
    }

    func hasGoals(year: Int) async -> Bool {
        (try? goals(year: year)) != nil
    }

    func goals(year: Int) throws -> SeasonGoals? {
        try lock.withLock { _ in try readGoals(year) }
    }

    /// 1회 수정은 화면을 열 때가 아니라 실제 저장에 성공할 때만 쓴다.
    func saveGoals(_ draft: [String], period: SeasonGoalPeriod, previous: SeasonGoals?,
                   confirmingRevision: Bool, now: Date) throws -> SeasonGoals {
        let lines = SeasonGoals.normalized(draft)
        guard (1...SeasonGoals.count).contains(lines.count), lines.allSatisfy({ $0.count <= SeasonGoals.limit }) else {
            throw SeasonPackMemoError.badName
        }
        return try lock.withLock { _ in
            let saved = try readGoals(period.year)
            let access = period.access(at: now, saved: saved)
            guard saved == previous, access != .locked, confirmingRevision == (access == .revise) else {
                throw SeasonPackMemoError.readOnly
            }
            if let saved, saved.lines == lines { return saved }
            let result = SeasonGoals(year: period.year, lines: lines, revised: confirmingRevision)
            let url = goalURL(period.year)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            SeasonPackStore.excludeFromBackup(directory)
            try JSONEncoder().encode(result).write(to: url, options: [.atomic, .completeFileProtection])
            return result
        }
    }
}
