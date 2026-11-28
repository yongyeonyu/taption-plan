import Foundation
import TaptionPlanCore
import TaptionWatchSync

public enum TaptionDataDeletionFence: Sendable {
    private static let generationKey = "TaptionPlan.dataDeletionGeneration"
    private static let cutoffKey = "TaptionPlan.dataDeletionCutoff"
    private static let activeKey = "TaptionPlan.dataDeletionActive"
    private static let activeDateKey = "TaptionPlan.dataDeletionActiveDate"
    private static let activeTimeout: TimeInterval = 600

    private static var defaults: UserDefaults {
        UserDefaults(
            suiteName: TaptionPlanSharedContainer.appGroupIdentifier
        ) ?? .standard
    }

    public static func currentGeneration() -> UInt64 {
        UInt64(defaults.string(forKey: generationKey) ?? "") ?? 0
    }

    public static func cutoff() -> Date? {
        defaults.object(forKey: cutoffKey) as? Date
    }

    public static func advance(at date: Date = .now) -> UInt64 {
        let current = currentGeneration()
        let clock = UInt64(max(1, date.timeIntervalSince1970 * 1_000))
        let next = max(current == .max ? current : current + 1, clock)
        defaults.set(String(next), forKey: generationKey)
        defaults.set(date, forKey: cutoffKey)
        defaults.set(String(getpid()), forKey: activeKey)
        defaults.set(date, forKey: activeDateKey)
        defaults.synchronize()
        return next
    }

    public static func finish(generation: UInt64) {
        guard generation == currentGeneration() else { return }
        defaults.removeObject(forKey: activeKey)
        defaults.removeObject(forKey: activeDateKey)
        defaults.synchronize()
    }

    public static func allows(generation: UInt64, capturedAt: Date? = nil) -> Bool {
        if defaults.object(forKey: activeKey) != nil {
            let startedAt = defaults.object(forKey: activeDateKey) as? Date
            let expired = startedAt.map { Date.now.timeIntervalSince($0) > activeTimeout } ?? false
            if !expired,
               let marker = defaults.string(forKey: activeKey),
               let pid = Int32(marker),
               pid > 0,
               Darwin.kill(pid, 0) == 0 || errno == EPERM {
                return false
            }
            defaults.removeObject(forKey: activeKey)
            defaults.removeObject(forKey: activeDateKey)
            defaults.synchronize()
        }
        guard generation == currentGeneration() else { return false }
        guard let capturedAt, let cutoff = cutoff() else { return true }
        return capturedAt > cutoff
    }
}
