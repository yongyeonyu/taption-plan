import Foundation
import TaptionPlanCore
import TaptionWatchSync

public struct HealthActual: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: String
    public var span: TimeSpan
    public var duration: TimeInterval
    public var distanceMeters: Double?
    public var energyKilocalories: Double?
    public var sourceName: String
    public var linkedPlanID: UUID? = nil
    public var linkedTitle: String? = nil
    public var linkedCategoryID: String? = nil

    public init(
        id: UUID,
        kind: String,
        span: TimeSpan,
        duration: TimeInterval,
        distanceMeters: Double? = nil,
        energyKilocalories: Double? = nil,
        sourceName: String,
        linkedPlanID: UUID? = nil,
        linkedTitle: String? = nil,
        linkedCategoryID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.span = span
        self.duration = duration
        self.distanceMeters = distanceMeters
        self.energyKilocalories = energyKilocalories
        self.sourceName = sourceName
        self.linkedPlanID = linkedPlanID
        self.linkedTitle = linkedTitle
        self.linkedCategoryID = linkedCategoryID
    }
}

// `GeoPoint`는 `TaptionPlanCore/Domain/GeoPoint.swift`에 있다.

// `DevicePowerState`·`LocationFixQuality`·`SensorReading`은 `TaptionPlanCore/Domain/SensorReading.swift`에 있다.
