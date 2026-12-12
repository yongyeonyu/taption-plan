import ActivityKit
import Foundation
import OSLog
import SwiftUI
import TaptionPlanCore
import TaptionPlanStore
import TaptionDiagnostics
import TaptionWatchSync

public enum SensorCollectionActivityPhase: String, Codable, Hashable {
    case waiting
    case pulse
    case flatline
    case hidden
}

public enum SensorCollectionProgressPolicy {
    public static func halfWindowDuration(intervalSeconds: Int?) -> TimeInterval? {
        guard let intervalSeconds, intervalSeconds > 0 else { return nil }
        return TimeInterval(intervalSeconds) / 2
    }

    public static func progress(
        at date: Date,
        startedAt: Date,
        lastSavedAt: Date?,
        intervalSeconds: Int?
    ) -> Double? {
        guard let duration = halfWindowDuration(intervalSeconds: intervalSeconds),
              duration > 0 else { return nil }
        let cycleStart = lastSavedAt ?? startedAt
        let elapsed = date.timeIntervalSince(cycleStart)
        guard elapsed.isFinite else { return 0 }
        return min(max(elapsed / duration, 0), 1)
    }
}

public enum SensorCollectionWaveformMath {
    public static func segmentedPosition(
        localPosition: Double,
        offset: Double,
        scale: Double
    ) -> Double {
        offset + min(max(localPosition, 0), 1) * max(scale, 0)
    }

    public static func rightToLeftEndpoint(
        progress: Double,
        width: Double
    ) -> Double {
        let clampedProgress = min(max(progress, 0), 1)
        return width * (1 - clampedProgress)
    }

    public static func leftToRightEndpoint(
        progress: Double,
        width: Double
    ) -> Double {
        width * min(max(progress, 0), 1)
    }

    public static func cycleProgress(
        at date: Date,
        origin: Date,
        duration: TimeInterval
    ) -> Double {
        guard duration.isFinite, duration > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(origin)
        guard elapsed.isFinite, elapsed >= 0 else { return 0 }
        let progress = (elapsed / duration).truncatingRemainder(dividingBy: 1)
        return progress >= 0 ? progress : progress + 1
    }

    public static func rightToLeftPhase(
        position: Double,
        progress: Double
    ) -> Double {
        let value = position - progress
        let remainder = value.truncatingRemainder(dividingBy: 1)
        return remainder >= 0 ? remainder : remainder + 1
    }

    public static func heartbeat(at phase: Double) -> Double {
        guard phase.isFinite else { return 0 }
        let normalizedPhase = phase.truncatingRemainder(dividingBy: 1)
        let wrappedPhase = normalizedPhase >= 0
            ? normalizedPhase
            : normalizedPhase + 1

        func gaussian(center: Double, width: Double, amplitude: Double) -> Double {
            let distance = abs(wrappedPhase - center)
            let wrappedDistance = min(distance, 1 - distance)
            return amplitude * exp(-0.5 * (wrappedDistance / width) * (wrappedDistance / width))
        }

        let value = gaussian(center: 0.18, width: 0.055, amplitude: 0.22)
            + gaussian(center: 0.37, width: 0.018, amplitude: -0.24)
            + gaussian(center: 0.405, width: 0.014, amplitude: 1.05)
            + gaussian(center: 0.44, width: 0.018, amplitude: -0.45)
            + gaussian(center: 0.63, width: 0.075, amplitude: 0.30)
        return min(max(value, -1), 1)
    }
}

public struct SensorCollectionActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var startedAt: Date
        public var lastSavedAt: Date?
        public var collectionKinds: [String]
        public var isCollecting: Bool
        public var intervalSeconds: Int?
        public var sessionStateRawValue: String?
        public var saveToken: Int?
        public var phaseRawValue: String?
        public var phaseUntil: Date?
        /// True when the most recent saved sample came from a supported
        /// external device such as Apple Watch. A different app's sensor use
        /// is never inferred.
        public var isExternalSample: Bool?
        public var latestHeartRate: Double?
        public var heartRateUpdatedAt: Date?
        public var sensorHUDUntil: Date?
        public var currentActivityTitle: String?
        public var currentActivityCategoryID: String?
        public var currentActivitySystemImage: String?
        public var currentActivityCatStyle: String?
        public var currentActivityFrame: Int?
        /// 잠금 화면에 보이는 연봉 카운터 글자(예: "53,761원"). 없으면 nil.
        public var salaryText: String? = nil
        /// 잠금 화면이 시간에 맞춰 스스로 올리는 연봉 카운터의 기준값(마지막 계산 시점의 오늘 근무 초).
        public var salaryBaseSeconds: Double? = nil
        public var salaryHourlyRate: Double? = nil
        public var salaryMeasuredAt: Date? = nil
        public var salaryIsWorking: Bool? = nil
        public var salaryTickSeconds: Int? = nil
        /// 금액 통화(ISO). 없으면 원이다.
        public var salaryCurrencyCode: String? = nil
        /// 다이나믹 아일랜드 펼침 화면의 오늘 요약. 옛 payload에는 없어 nil이다.
        public var daySummary: SensorCollectionDaySummary? = nil

        public var phase: SensorCollectionActivityPhase {
            guard let phaseRawValue,
                  let phase = SensorCollectionActivityPhase(
                      rawValue: phaseRawValue
                  ) else {
                return isCollecting ? .waiting : .hidden
            }
            return phase
        }

        public init(
            startedAt: Date,
            lastSavedAt: Date?,
            collectionKinds: [String],
            isCollecting: Bool,
            intervalSeconds: Int? = nil,
            sessionStateRawValue: String? = nil,
            saveToken: Int? = nil,
            phaseRawValue: String? = nil,
            phaseUntil: Date? = nil,
            isExternalSample: Bool? = nil,
            latestHeartRate: Double? = nil,
            heartRateUpdatedAt: Date? = nil,
            sensorHUDUntil: Date? = nil,
            currentActivityTitle: String? = nil,
            currentActivityCategoryID: String? = nil,
            currentActivitySystemImage: String? = nil,
            currentActivityCatStyle: String? = nil,
            currentActivityFrame: Int? = nil,
            salaryText: String? = nil,
            salaryBaseSeconds: Double? = nil,
            salaryHourlyRate: Double? = nil,
            salaryMeasuredAt: Date? = nil,
            salaryIsWorking: Bool? = nil,
            salaryTickSeconds: Int? = nil,
            salaryCurrencyCode: String? = nil,
            daySummary: SensorCollectionDaySummary? = nil
        ) {
            self.startedAt = startedAt
            self.lastSavedAt = lastSavedAt
            self.collectionKinds = collectionKinds
            self.isCollecting = isCollecting
            self.intervalSeconds = intervalSeconds
            self.sessionStateRawValue = sessionStateRawValue
            self.saveToken = saveToken
            self.phaseRawValue = phaseRawValue
            self.phaseUntil = phaseUntil
            self.isExternalSample = isExternalSample
            self.latestHeartRate = latestHeartRate
            self.heartRateUpdatedAt = heartRateUpdatedAt
            self.sensorHUDUntil = sensorHUDUntil
            self.currentActivityTitle = currentActivityTitle
            self.currentActivityCategoryID = currentActivityCategoryID
            self.currentActivitySystemImage = currentActivitySystemImage
            self.currentActivityCatStyle = currentActivityCatStyle
            self.currentActivityFrame = currentActivityFrame
            self.salaryText = salaryText
            self.salaryBaseSeconds = salaryBaseSeconds
            self.salaryHourlyRate = salaryHourlyRate
            self.salaryMeasuredAt = salaryMeasuredAt
            self.salaryIsWorking = salaryIsWorking
            self.salaryTickSeconds = salaryTickSeconds
            self.salaryCurrencyCode = salaryCurrencyCode
            self.daySummary = daySummary
        }
    }

    public var sessionID: UUID

    public init(
        sessionID: UUID
    ) {
        self.sessionID = sessionID
    }
}

public enum SensorCollectionActivityPolicy {
    public static let maximumDuration: TimeInterval = 8 * 3_600
    public static let pulseDuration: TimeInterval = 1
    public static let completionFlatlineDuration: TimeInterval = 1
    public static let waveformScanDuration: TimeInterval = 1
    public static let sensorHUDDuration: TimeInterval = 10

    public static func sensorHUDUntil(startedAt: Date) -> Date {
        startedAt.addingTimeInterval(sensorHUDDuration)
    }

    public static func canStart(
        isForeground: Bool,
        intervalSeconds: Int,
        activitiesEnabled: Bool
    ) -> Bool {
        isForeground
            && GPSLoggingPreferences.supportedIntervalSeconds.contains(
                intervalSeconds
            )
            && activitiesEnabled
    }

    public static func expirationDate(startedAt: Date) -> Date {
        startedAt.addingTimeInterval(maximumDuration)
    }

    public static func isExpired(startedAt: Date, now: Date) -> Bool {
        now >= expirationDate(startedAt: startedAt)
    }

    public static func pulseUntil(
        now: Date,
        intervalSeconds: Int? = nil
    ) -> Date {
        let duration = SensorCollectionProgressPolicy
            .halfWindowDuration(intervalSeconds: intervalSeconds)
            ?? pulseDuration
        return now.addingTimeInterval(duration)
    }

    public static func completionFlatlineUntil(now: Date) -> Date {
        now.addingTimeInterval(completionFlatlineDuration)
    }

    public static func hasNewSavedSample(
        previousSaveToken: Int?,
        currentSaveToken: Int?,
        previousSavedAt: Date?,
        currentSavedAt: Date?
    ) -> Bool {
        if let currentSaveToken {
            guard let previousSaveToken else {
                return previousSavedAt != currentSavedAt
                    && currentSavedAt != nil
            }
            return currentSaveToken > previousSaveToken
        }
        return currentSavedAt != previousSavedAt
            && currentSavedAt != nil
    }

    public static func isPhaseExpired(
        _ phase: SensorCollectionActivityPhase,
        until: Date?,
        now: Date
    ) -> Bool {
        guard phase == .pulse, let until else { return false }
        return now >= until
    }
}
