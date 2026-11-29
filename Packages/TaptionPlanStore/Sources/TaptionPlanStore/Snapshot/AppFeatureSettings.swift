import Foundation
import TaptionWatchSync
import TaptionPlanCore

public struct AppFeatureSettings: Codable, Hashable, Sendable {
    public var startScale: TimelineLevel
    public var rememberLastScale: Bool
    public var catStyle: CatStyle
    public var reduceMotion: Bool
    public var showsPhotos: Bool
    public var showsPhotosInWidgets: Bool
    public var selectedCalendarIDs: [String]
    public var healthEnabled: Bool
    public var locationEnabled: Bool
    public var backgroundPreciseLocationEnabled: Bool
    public var sensorCollectionProfile: SensorCollectionProfile
    public var gpsLoggingPreferences: GPSLoggingPreferences
    /// 장소 도감의 여행 일정(PLB1109A03). 옛 저장본에는 없다.
    /// 비어 있으면 저장하지 않는다. 예전 기록·백업과 저장 바이트를 똑같이 둔다(TRP1110A02).
    @OmitIfEmpty public var travelPlanStops: [TravelPlanStop]
    /// AI로 만든 여행의 시간 일정과 현지 시차(TRP1110A01). 시간 막대를 현지 벽시계로 그린다.
    /// 없으면 nil이라 저장하지 않는다(예전 기록·백업 바이트를 그대로 둔다).
    public var travelTripItems: [TravelTripItem]?
    /// 여행 단위(TVA1111A01): 이름·기간·여행지·통화. 일정·핀·가계부 여행 장부가 같은 번호를 쓴다.
    /// 없으면 nil이라 저장하지 않는다(예전 기록·백업 바이트를 그대로 둔다).
    public var travelTrips: [TravelTrip]?
    /// 여행 준비물 카드(FLT1119A01): eSIM·숙소 예약·면세 주문. 계획표 열이 아니라 여행 상세의 별도 카드다.
    /// 없으면 nil이라 저장하지 않는다(예전 기록·백업 바이트를 그대로 둔다).
    public var travelPrepItems: [TravelPrepItem]?
    /// Optional user-selected overrides for the automatic major
    /// categories. Missing values intentionally keep the shared defaults.
    public var mapCategoryColors: [String: String]
    public var mapUserActivityCategories: [MapUserActivityCategory]
    // RPG 판타지 지도(무료 OpenFreeMap 벡터)를 기본으로 쓴다. 예전에는 벡터
    // 재생 경로가 준비되지 않아 항상 .standard(Apple)로 되돌렸으나, 이제
    // 벡터 스타일 선택을 허용한다. 알 수 없는 값만 안전값으로 보정.
    public var mapDisplayStyle: MapDisplayStyle
    public var mapMemoDisplayFilter: MapMemoDisplayFilter
    public var watchAccelerationProfile: TaptionWatchAccelerationProfile
    public var watchDataSyncProfile: TaptionWatchDataSyncProfile
    public var floorCalibration: FloorCalibration?
    public var floorCalibrationHistory: [FloorCalibrationEvent]
    public var frequentPlaces: [FrequentPlace]
    public var userTransitLocations: [UserTransitLocation]
    /// 지도상의 3분 이상 교통 장소 후보에 대한 사용자 확인·삭제 기록.
    /// 원본 센서와 지도 POI는 저장하지 않고 이 결정만 기기에 남긴다.
    public var transitBoardingDecisions: [TransitBoardingDecision]
    public var predictedRouteDecisions: [MapPredictedRouteDecision]
    /// 기기 위치 기록에서만 나오는 값이라 iCloud로 내보내지 않는다.
    public var dismissedPlaceSuggestions: [DismissedPlaceSuggestion]
    public var movementCorrections: [TravelModeCorrection]
    public var suppressedActualIDs: Set<UUID>
    /// 일정 제목(정규화)별 상세활동. 사용자가 고른 값이다. 기기에만 둔다(CAL1103A01).
    public var calendarTitleDetails: [String: CalendarTitleDetail]
    /// Prevents a deliberate deletion from being mistaken for local data loss
    /// when an older CloudKit snapshot is used as a recovery source.
    public var cloudDeletedRecordKeys: Set<String>
    /// A full reset invalidates every cloud record written before this time.
    public var cloudResetAt: Date?
    public var weatherEnabled: Bool
    public var weatherSidebarVisible: Bool
    public var notificationsEnabled: Bool
    public var permissions: [PermissionFeature: PermissionState]
    public var timelineRowOrder: [String]
    /// 사용자 교정은 원본 센서와 분리한 표시용 파생값이다.
    public var activityCorrections: [UUID: ActivityCorrection]
    public var customActivityLabels: [String]
    /// UUID가 바뀌는 자동 재분류 뒤에도 유지되는 사용자 확인 수면 구간.
    public var confirmedSleepSpans: [TimeSpan]
    /// 내 차로 등록한 차량 오디오 기기 이름. 연결된 이동은 자동차로 확정한다(CAR1029A01).
    public var registeredCarAudioNames: [String]
    /// 연결·해제가 이동과 맞아떨어진 미등록 기기, 최근 순 최대 10개.
    public var recentCarAudioNames: [String]
    /// 「내 차로 등록할까요?」에 아니요라고 한 기기. 다시 묻지 않는다(CAR1111A01).
    @OmitIfEmpty public var dismissedCarAudioNames: [String]

    public static let defaults = AppFeatureSettings(
        startScale: .day,
        rememberLastScale: false,
        catStyle: .calico,
        reduceMotion: false,
        showsPhotos: false,
        showsPhotosInWidgets: false,
        selectedCalendarIDs: [],
        healthEnabled: false,
        locationEnabled: false,
        backgroundPreciseLocationEnabled: false,
        sensorCollectionProfile: .balanced,
        gpsLoggingPreferences: .standard,
        mapCategoryColors: [:],
        mapUserActivityCategories: [],
        mapDisplayStyle: .mapLibreCasual,
        mapMemoDisplayFilter: .all,
        watchAccelerationProfile: .off,
        watchDataSyncProfile: .off,
        floorCalibration: nil,
        floorCalibrationHistory: [],
        frequentPlaces: FrequentPlace.defaults,
        userTransitLocations: [],
        transitBoardingDecisions: [],
        dismissedPlaceSuggestions: [],
        movementCorrections: [],
        suppressedActualIDs: [],
        calendarTitleDetails: [:],
        cloudDeletedRecordKeys: [],
        cloudResetAt: nil,
        weatherEnabled: false,
        weatherSidebarVisible: true,
        notificationsEnabled: false,
        permissions: Dictionary(
            uniqueKeysWithValues: PermissionFeature.allCases.map { ($0, .notDetermined) }
        ),
        timelineRowOrder: TimelineRowOrder.defaults,
        activityCorrections: [:],
        customActivityLabels: [],
        confirmedSleepSpans: [],
        registeredCarAudioNames: [],
        recentCarAudioNames: [],
        dismissedCarAudioNames: []
    )

    public init(
        startScale: TimelineLevel,
        rememberLastScale: Bool,
        catStyle: CatStyle,
        reduceMotion: Bool,
        showsPhotos: Bool,
        showsPhotosInWidgets: Bool,
        selectedCalendarIDs: [String],
        healthEnabled: Bool,
        locationEnabled: Bool,
        backgroundPreciseLocationEnabled: Bool,
        sensorCollectionProfile: SensorCollectionProfile,
        gpsLoggingPreferences: GPSLoggingPreferences = .standard,
        travelPlanStops: [TravelPlanStop] = [],
        mapCategoryColors: [String: String] = [:],
        mapUserActivityCategories: [MapUserActivityCategory] = [],
        mapDisplayStyle: MapDisplayStyle = .standard,
        mapMemoDisplayFilter: MapMemoDisplayFilter = .all,
        watchAccelerationProfile: TaptionWatchAccelerationProfile = .off,
        watchDataSyncProfile: TaptionWatchDataSyncProfile = .off,
        floorCalibration: FloorCalibration? = nil,
        floorCalibrationHistory: [FloorCalibrationEvent] = [],
        frequentPlaces: [FrequentPlace] = FrequentPlace.defaults,
        userTransitLocations: [UserTransitLocation] = [],
        transitBoardingDecisions: [TransitBoardingDecision] = [],
        predictedRouteDecisions: [MapPredictedRouteDecision] = [],
        dismissedPlaceSuggestions: [DismissedPlaceSuggestion] = [],
        movementCorrections: [TravelModeCorrection] = [],
        suppressedActualIDs: Set<UUID> = [],
        calendarTitleDetails: [String: CalendarTitleDetail] = [:],
        cloudDeletedRecordKeys: Set<String> = [],
        cloudResetAt: Date? = nil,
        weatherEnabled: Bool,
        weatherSidebarVisible: Bool = true,
        notificationsEnabled: Bool,
        permissions: [PermissionFeature: PermissionState],
        timelineRowOrder: [String] = TimelineRowOrder.defaults,
        activityCorrections: [UUID: ActivityCorrection] = [:],
        customActivityLabels: [String] = [],
        confirmedSleepSpans: [TimeSpan] = [],
        registeredCarAudioNames: [String] = [],
        recentCarAudioNames: [String] = [],
        dismissedCarAudioNames: [String] = []
    ) {
        self.startScale = startScale
        self.rememberLastScale = rememberLastScale
        self.catStyle = catStyle
        self.reduceMotion = reduceMotion
        self.showsPhotos = showsPhotos
        self.showsPhotosInWidgets = showsPhotosInWidgets
        self.selectedCalendarIDs = selectedCalendarIDs
        self.healthEnabled = healthEnabled
        self.locationEnabled = locationEnabled
        self.backgroundPreciseLocationEnabled = backgroundPreciseLocationEnabled
        self.sensorCollectionProfile = sensorCollectionProfile
        self.gpsLoggingPreferences = gpsLoggingPreferences
        self.travelPlanStops = travelPlanStops
        self.mapCategoryColors = Self.normalizedMapCategoryColors(
            mapCategoryColors
        )
        self.mapUserActivityCategories = Self.normalizedMapUserActivityCategories(
            mapUserActivityCategories
        )
        self.mapDisplayStyle = mapDisplayStyle.runtimeStyle
        self.mapMemoDisplayFilter = mapMemoDisplayFilter
        self.watchAccelerationProfile = watchAccelerationProfile
        self.watchDataSyncProfile = watchDataSyncProfile
        self.floorCalibration = floorCalibration
        self.floorCalibrationHistory = floorCalibrationHistory
        self.frequentPlaces = Self.mergedFrequentPlaces(frequentPlaces)
        self.userTransitLocations = userTransitLocations.map {
            var value = $0
            value.radiusMeters = 100
            return value
        }
        self.transitBoardingDecisions = transitBoardingDecisions
        self.predictedRouteDecisions = predictedRouteDecisions
        self.dismissedPlaceSuggestions = dismissedPlaceSuggestions
        self.movementCorrections = movementCorrections
        self.suppressedActualIDs = suppressedActualIDs
        self.calendarTitleDetails = calendarTitleDetails
        self.cloudDeletedRecordKeys = cloudDeletedRecordKeys
        self.cloudResetAt = cloudResetAt
        self.weatherEnabled = weatherEnabled
        self.weatherSidebarVisible = weatherSidebarVisible
        self.notificationsEnabled = notificationsEnabled
        self.permissions = permissions
        self.timelineRowOrder = Self.normalizedTimelineRowOrder(timelineRowOrder)
        self.activityCorrections = activityCorrections
        self.customActivityLabels = Self.normalizedActivityLabels(customActivityLabels)
        self.confirmedSleepSpans = Self.normalizedConfirmedSleepSpans(
            confirmedSleepSpans
        )
        self.registeredCarAudioNames = Self.normalizedCarAudioNames(registeredCarAudioNames)
        self.recentCarAudioNames = Self.normalizedCarAudioNames(recentCarAudioNames)
        self.dismissedCarAudioNames = Self.normalizedCarAudioNames(dismissedCarAudioNames)
    }

    private enum CodingKeys: String, CodingKey {
        case startScale
        case rememberLastScale
        case catStyle
        case reduceMotion
        case showsPhotos
        case showsPhotosInWidgets
        case selectedCalendarIDs
        case healthEnabled
        case locationEnabled
        case backgroundPreciseLocationEnabled
        case sensorCollectionProfile
        case gpsLoggingPreferences
        case travelPlanStops
        case travelTripItems
        case travelTrips
        case travelPrepItems
        case mapCategoryColors
        case mapUserActivityCategories
        case mapDisplayStyle
        case mapMemoDisplayFilter
        case watchAccelerationProfile
        case watchDataSyncProfile
        case floorCalibration
        case floorCalibrationHistory
        case frequentPlaces
        case userTransitLocations
        case transitBoardingDecisions
        case predictedRouteDecisions
        case dismissedPlaceSuggestions
        case movementCorrections
        case suppressedActualIDs
        case calendarTitleDetails
        case cloudDeletedRecordKeys
        case cloudResetAt
        case weatherEnabled
        case weatherSidebarVisible
        case notificationsEnabled
        case permissions
        case timelineRowOrder
        case activityCorrections
        case customActivityLabels
        case confirmedSleepSpans
        case registeredCarAudioNames
        case recentCarAudioNames
        case dismissedCarAudioNames
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        startScale = try values.decodeIfPresent(
            TimelineLevel.self,
            forKey: .startScale
        ) ?? defaults.startScale
        rememberLastScale = try values.decodeIfPresent(
            Bool.self,
            forKey: .rememberLastScale
        ) ?? defaults.rememberLastScale
        catStyle = try values.decodeIfPresent(
            CatStyle.self,
            forKey: .catStyle
        ) ?? defaults.catStyle
        reduceMotion = try values.decodeIfPresent(
            Bool.self,
            forKey: .reduceMotion
        ) ?? defaults.reduceMotion
        showsPhotos = try values.decodeIfPresent(
            Bool.self,
            forKey: .showsPhotos
        ) ?? defaults.showsPhotos
        showsPhotosInWidgets = try values.decodeIfPresent(
            Bool.self,
            forKey: .showsPhotosInWidgets
        ) ?? defaults.showsPhotosInWidgets
        selectedCalendarIDs = try values.decodeIfPresent(
            [String].self,
            forKey: .selectedCalendarIDs
        ) ?? defaults.selectedCalendarIDs
        healthEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .healthEnabled
        ) ?? defaults.healthEnabled
        locationEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .locationEnabled
        ) ?? defaults.locationEnabled
        backgroundPreciseLocationEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .backgroundPreciseLocationEnabled
        ) ?? defaults.backgroundPreciseLocationEnabled
        // 기록 간격 메뉴를 없애고 값을 고정했다(대표 결정 2026-11-09). 옛 저장 값과 백업의 값은 읽지 않는다.
        sensorCollectionProfile = defaults.sensorCollectionProfile
        gpsLoggingPreferences = defaults.gpsLoggingPreferences
        travelPlanStops = try values.decodeIfPresent([TravelPlanStop].self, forKey: .travelPlanStops) ?? []
        travelTripItems = try values.decodeIfPresent([TravelTripItem].self, forKey: .travelTripItems)
        travelTrips = try values.decodeIfPresent([TravelTrip].self, forKey: .travelTrips)
        travelPrepItems = try values.decodeIfPresent([TravelPrepItem].self, forKey: .travelPrepItems)
        mapCategoryColors = Self.normalizedMapCategoryColors(
            try values.decodeIfPresent(
                [String: String].self,
                forKey: .mapCategoryColors
            ) ?? defaults.mapCategoryColors
        )
        mapUserActivityCategories = Self.normalizedMapUserActivityCategories(
            try values.decodeIfPresent(
                [MapUserActivityCategory].self,
                forKey: .mapUserActivityCategories
            ) ?? defaults.mapUserActivityCategories
        )
        mapDisplayStyle = (try values.decodeIfPresent(
            MapDisplayStyle.self,
            forKey: .mapDisplayStyle
        ) ?? defaults.mapDisplayStyle).runtimeStyle
        mapMemoDisplayFilter = try values.decodeIfPresent(
            MapMemoDisplayFilter.self,
            forKey: .mapMemoDisplayFilter
        ) ?? defaults.mapMemoDisplayFilter
        watchAccelerationProfile = try values.decodeIfPresent(
            TaptionWatchAccelerationProfile.self,
            forKey: .watchAccelerationProfile
        ) ?? defaults.watchAccelerationProfile
        watchDataSyncProfile = try values.decodeIfPresent(
            TaptionWatchDataSyncProfile.self,
            forKey: .watchDataSyncProfile
        ) ?? defaults.watchDataSyncProfile
        floorCalibration = try values.decodeIfPresent(
            FloorCalibration.self,
            forKey: .floorCalibration
        ) ?? defaults.floorCalibration
        floorCalibrationHistory = try values.decodeIfPresent(
            [FloorCalibrationEvent].self,
            forKey: .floorCalibrationHistory
        ) ?? defaults.floorCalibrationHistory
        frequentPlaces = Self.mergedFrequentPlaces(
            try values.decodeIfPresent(
                [FrequentPlace].self,
                forKey: .frequentPlaces
            ) ?? defaults.frequentPlaces
        )
        userTransitLocations = try values.decodeIfPresent(
            [UserTransitLocation].self,
            forKey: .userTransitLocations
        ) ?? defaults.userTransitLocations
        transitBoardingDecisions = try values.decodeIfPresent(
            [TransitBoardingDecision].self,
            forKey: .transitBoardingDecisions
        ) ?? defaults.transitBoardingDecisions
        predictedRouteDecisions = try values.decodeIfPresent(
            [MapPredictedRouteDecision].self, forKey: .predictedRouteDecisions
        ) ?? defaults.predictedRouteDecisions
        dismissedPlaceSuggestions = try values.decodeIfPresent(
            [DismissedPlaceSuggestion].self,
            forKey: .dismissedPlaceSuggestions
        ) ?? defaults.dismissedPlaceSuggestions
        movementCorrections = try values.decodeIfPresent(
            [TravelModeCorrection].self,
            forKey: .movementCorrections
        ) ?? defaults.movementCorrections
        suppressedActualIDs = try values.decodeIfPresent(
            Set<UUID>.self,
            forKey: .suppressedActualIDs
        ) ?? defaults.suppressedActualIDs
        calendarTitleDetails = try values.decodeIfPresent(
            [String: CalendarTitleDetail].self,
            forKey: .calendarTitleDetails
        ) ?? defaults.calendarTitleDetails
        cloudDeletedRecordKeys = try values.decodeIfPresent(
            Set<String>.self,
            forKey: .cloudDeletedRecordKeys
        ) ?? defaults.cloudDeletedRecordKeys
        cloudResetAt = try values.decodeIfPresent(
            Date.self,
            forKey: .cloudResetAt
        ) ?? defaults.cloudResetAt
        weatherEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .weatherEnabled
        ) ?? defaults.weatherEnabled
        weatherSidebarVisible = try values.decodeIfPresent(
            Bool.self,
            forKey: .weatherSidebarVisible
        ) ?? defaults.weatherSidebarVisible
        notificationsEnabled = try values.decodeIfPresent(
            Bool.self,
            forKey: .notificationsEnabled
        ) ?? defaults.notificationsEnabled
        permissions = try values.decodeIfPresent(
            [PermissionFeature: PermissionState].self,
            forKey: .permissions
        ) ?? defaults.permissions
        timelineRowOrder = Self.normalizedTimelineRowOrder(
            try values.decodeIfPresent(
                [String].self,
                forKey: .timelineRowOrder
            ) ?? defaults.timelineRowOrder
        )
        activityCorrections = try values.decodeIfPresent(
            [UUID: ActivityCorrection].self,
            forKey: .activityCorrections
        ) ?? defaults.activityCorrections
        customActivityLabels = Self.normalizedActivityLabels(
            try values.decodeIfPresent(
                [String].self,
                forKey: .customActivityLabels
            ) ?? defaults.customActivityLabels
        )
        confirmedSleepSpans = Self.normalizedConfirmedSleepSpans(
            try values.decodeIfPresent(
                [TimeSpan].self,
                forKey: .confirmedSleepSpans
            ) ?? defaults.confirmedSleepSpans
        )
        registeredCarAudioNames = Self.normalizedCarAudioNames(
            try values.decodeIfPresent([String].self, forKey: .registeredCarAudioNames)
                ?? defaults.registeredCarAudioNames
        )
        recentCarAudioNames = Self.normalizedCarAudioNames(
            try values.decodeIfPresent([String].self, forKey: .recentCarAudioNames)
                ?? defaults.recentCarAudioNames
        )
        dismissedCarAudioNames = Self.normalizedCarAudioNames(
            try values.decodeIfPresent([String].self, forKey: .dismissedCarAudioNames)
                ?? defaults.dismissedCarAudioNames
        )
        for feature in PermissionFeature.allCases
        where permissions[feature] == nil {
            permissions[feature] = .notDetermined
        }
    }

    public static func mergedFrequentPlaces(
        _ places: [FrequentPlace]
    ) -> [FrequentPlace] {
        var result = places
        for item in FrequentPlace.defaults where !result.contains(where: {
            $0.kind == item.kind && $0.kind != .custom
        }) {
            result.append(item)
        }
        return result
    }

    public static func normalizedTimelineRowOrder(_ ids: [String]) -> [String] {
        var result: [String] = []
        for id in ids + TimelineRowOrder.defaults
        where !id.isEmpty && !result.contains(id) {
            result.append(id)
        }
        return result
    }

    public static func normalizedActivityLabels(_ labels: [String]) -> [String] {
        var result: [String] = []
        for label in labels {
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !result.contains(where: {
                      $0.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
                  }) else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// 기기 이름은 iOS가 보고한 그대로 두고 공백·중복만 거른다.
    public static func normalizedCarAudioNames(_ names: [String]) -> [String] {
        var result: [String] = []
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !result.contains(trimmed) else { continue }
            result.append(trimmed)
        }
        return result
    }

    public static func normalizedConfirmedSleepSpans(
        _ spans: [TimeSpan]
    ) -> [TimeSpan] {
        let ordered = spans
            .filter { $0.duration > 0 }
            .sorted { $0.start < $1.start }
        var result: [TimeSpan] = []
        for span in ordered {
            guard let previous = result.last,
                  span.start <= previous.end else {
                result.append(span)
                continue
            }
            result[result.count - 1] = TimeSpan(
                start: previous.start,
                end: max(previous.end, span.end)
            )
        }
        return result
    }

    public static func normalizedMapUserActivityCategories(
        _ categories: [MapUserActivityCategory]
    ) -> [MapUserActivityCategory] {
        var result: [MapUserActivityCategory] = []
        for category in categories {
            var value = category
            value.title = value.title.trimmingCharacters(in: .whitespacesAndNewlines)
            value.systemImage = value.systemImage.trimmingCharacters(in: .whitespacesAndNewlines)
            value.hex = value.hex.uppercased()
            guard !value.title.isEmpty,
                  !value.systemImage.isEmpty,
                  value.hex.count == 7,
                  value.hex.first == "#",
                  value.hex.dropFirst().allSatisfy({ $0.isHexDigit }),
                  !result.contains(where: {
                      $0.title.localizedCaseInsensitiveCompare(value.title) == .orderedSame
                  })
            else { continue }
            result.append(value)
        }
        return result
    }

    public static func normalizedMapCategoryColors(
        _ values: [String: String]
    ) -> [String: String] {
        let allowed = Set(RecordClassificationCatalog.categories.map(\.id))
        return values.reduce(into: [:]) { result, item in
            let hex = item.value.uppercased()
            guard allowed.contains(item.key),
                  hex.count == 7,
                  hex.first == "#",
                  hex.dropFirst().allSatisfy({ $0.isHexDigit }) else {
                return
            }
            result[item.key] = hex
        }
    }
}

/// 일정 제목에 붙인 상세활동. `detailID`가 nil이면 "분류 안 함"이다.
public struct CalendarTitleDetail: Codable, Hashable, Sendable {
    public var detailID: String?

    public init(
        detailID: String? = nil
    ) {
        self.detailID = detailID
    }
}

/// 도시 팩에서 온 일정 칸이 가리키는 팩 항목(ARCH1120A01). 팩이 사라져도 칸은 남는다(이름·좌표는 칸이 가진다).
public struct TravelPackRef: Codable, Hashable, Sendable {
    public var city: String
    public var packID: String
    public var itemID: String

    public init(city: String, packID: String, itemID: String) {
        self.city = city; self.packID = packID; self.itemID = itemID
    }
}

/// AI로 만든 여행의 일정 한 칸. 시작·끝마다 그곳의 UTC 차(초)를 함께 둔다.
public struct TravelTripItem: Codable, Hashable, Sendable {
    public var tripID: String
    public var itemID: String
    public var kind: String
    public var title: String
    public var start: Date
    public var end: Date
    public var startOffsetSeconds: Int
    public var endOffsetSeconds: Int
    public var planID: UUID?
    /// 예약 "booked"·미정 "tentative"만 둔다. 계획은 nil이라 키가 없고 예전 바이트가 그대로다(TRP1110A09).
    public var status: String?
    /// 일정 메모(TVY1112A01). 없으면 키를 쓰지 않아 예전 바이트가 그대로다.
    public var note: String?
    /// 일정 색(TVU1113A01, `#RRGGBB`). 없으면 종류 기본 색이고 키를 쓰지 않아 예전 바이트가 그대로다.
    public var colorHex: String?
    /// 예상 지출(원, 0보다 큰 값만). 없으면 키를 쓰지 않는다.
    public var plannedSpendKRW: Double?
    /// 세부 계획이 딸린 코스 곳의 일정 번호(TVV1113A01 C4). 없으면 굵은 코스 곳이고 키를 쓰지 않는다.
    public var parentItemID: String?
    /// 항공 구간 정보(FLT1119A01). 비행 일정이 아니면 모두 nil이라 키를 쓰지 않아 예전 바이트가 그대로다.
    /// 편명(`AB123`)과 출발·도착 공항 IATA 코드.
    public var flightNumber: String?
    public var originCode: String?
    public var destinationCode: String?
    public var terminal: String?
    public var gate: String?
    public var baggageClaim: String?
    /// 여러 구간 여정에서 몇 번째 구간인지(0부터)와 같은 여정을 묶는 번호.
    public var legIndex: Int?
    public var itineraryID: String?
    /// 예약번호. **기기 표시용**이라 백업 파일 안에만 있고 서버·AI·분석으로 보내지 않는다. 값은 화면에도 가려서 보인다.
    public var pnrLocal: String?
    /// 알림 병합 기록(출처·지연 이력·체크인·메모, JSON 글). 예약번호와 같이 기기 안에서만 쓴다. 없으면 키를 쓰지 않는다.
    public var flightLog: String?
    /// 실제로 결제한 항공권 가격(FLT1120A01 C). 정본은 가계부 지출이고 이 칸들은 사본이다. 없으면 키를 쓰지 않아 예전 바이트가 그대로다.
    /// 금액은 그 통화의 정수, 출처는 `paymentText`·`receipt`·`manual`(`:roundTrip`이 붙으면 왕복 한 건), 취소되면 `canceled`.
    public var fareAmount: Int?
    public var fareCurrency: String?
    public var fareSource: String?
    public var fareExpenseID: String?
    /// 소수점이 있는 금액(외화)의 원래 값(REL1128A01). 정수 금액이면 nil이라 키를 쓰지 않는다. `fareAmount`는 반올림한 값 그대로라 예전 빌드도 읽는다.
    public var fareAmountExact: Double?
    /// 이 칸이 어디서 왔는지(ARCH1120A01): `alert`(알림 자동)·`pack`(도시 팩)·`ai`·`manual`. 없으면 예전 저장본이라 알 수 없다. 키를 쓰지 않아 예전 바이트가 그대로다.
    public var source: String?
    /// 도시 팩 항목 참조(`source == "pack"`일 때).
    public var packRef: TravelPackRef?
    /// 예약·안내 링크(표시용, https만)와 제공처 이름. 앱은 예약·결제·가격을 다루지 않고 링크로 넘긴다.
    public var externalLink: String?
    public var externalProvider: String?
    /// 앞 일정에서 오는 이동 수단(`walk`·`transit`·`car`·`taxi`·`flight`)과 분(TRP1125A01). 없으면 키를 쓰지 않아 예전 바이트가 그대로다.
    public var travelMode: String?
    public var travelMinutes: Int?
    /// 기차·버스·배 구간 정보(TRN1120A01, `TravelRideFields` JSON 글). 예약번호·좌석은 기기 안(백업 파일 안)에만 있고
    /// 서버·AI·분석으로 보내지 않는다(`flightLog`와 같은 규칙). 없으면 키를 쓰지 않아 예전 바이트가 그대로다.
    public var rideLog: String?
    /// 숙박 예약 정보(STAY1120A01, `TravelStayFields` JSON 글). 숙소 이름·기간·채널·상태만 두고 예약번호·투숙객 이름은 두지 않는다.
    /// 없으면 키를 쓰지 않아 예전 바이트가 그대로다.
    public var stayLog: String?

    public init(tripID: String, itemID: String, kind: String, title: String, start: Date, end: Date, startOffsetSeconds: Int, endOffsetSeconds: Int, planID: UUID?, status: String? = nil, note: String? = nil, colorHex: String? = nil, plannedSpendKRW: Double? = nil, parentItemID: String? = nil,
                flightNumber: String? = nil, originCode: String? = nil, destinationCode: String? = nil, terminal: String? = nil, gate: String? = nil, baggageClaim: String? = nil,
                legIndex: Int? = nil, itineraryID: String? = nil, pnrLocal: String? = nil, flightLog: String? = nil,
                fareAmount: Int? = nil, fareCurrency: String? = nil, fareSource: String? = nil, fareExpenseID: String? = nil,
                source: String? = nil, packRef: TravelPackRef? = nil, externalLink: String? = nil, externalProvider: String? = nil,
                travelMode: String? = nil, travelMinutes: Int? = nil, fareAmountExact: Double? = nil) {
        self.tripID = tripID
        self.itemID = itemID
        self.kind = kind
        self.title = title
        self.start = start
        self.end = end
        self.startOffsetSeconds = startOffsetSeconds
        self.endOffsetSeconds = endOffsetSeconds
        self.planID = planID
        self.status = status
        self.note = note
        self.colorHex = colorHex
        self.plannedSpendKRW = plannedSpendKRW
        self.parentItemID = parentItemID
        self.flightNumber = flightNumber
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.terminal = terminal
        self.gate = gate
        self.baggageClaim = baggageClaim
        self.legIndex = legIndex
        self.itineraryID = itineraryID
        self.pnrLocal = pnrLocal
        self.flightLog = flightLog
        self.fareAmount = fareAmount
        self.fareCurrency = fareCurrency
        self.fareSource = fareSource
        self.fareExpenseID = fareExpenseID
        self.source = source
        self.packRef = packRef
        self.externalLink = Self.cleanExternalLink(externalLink)
        self.externalProvider = externalProvider
        self.travelMode = travelMode
        self.travelMinutes = travelMinutes
        self.fareAmountExact = fareAmountExact
    }

    /// 외부 링크는 https이고 300자 이하인 것만 저장한다(그 밖은 nil).
    public static func cleanExternalLink(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), text.count <= 300, text.lowercased().hasPrefix("https://"),
              let url = URL(string: text), url.host?.isEmpty == false else { return nil }
        return text
    }

    /// 결제한 항공권 가격을 붙인다(지출 하나에 카드 하나).
    public mutating func applyFare(amount: Int, currency: String, source: String, expenseID: String, exactAmount: Double? = nil) {
        fareAmount = amount; fareCurrency = currency; fareSource = source; fareExpenseID = expenseID
        fareAmountExact = exactAmount.flatMap { $0.isFinite && $0 != $0.rounded() ? $0 : nil }
    }

    /// 가격 연결을 푼다(지출을 지웠을 때). 카드는 남는다.
    public mutating func clearFare() {
        fareAmount = nil; fareCurrency = nil; fareSource = nil; fareExpenseID = nil; fareAmountExact = nil
    }

    /// 비행 구간 정보를 한 번에 넣는다.
    public mutating func apply(_ flight: TravelFlightFields) {
        flightNumber = flight.flightNumber; originCode = flight.originCode; destinationCode = flight.destinationCode
        terminal = flight.terminal; gate = flight.gate; baggageClaim = flight.baggageClaim
        legIndex = flight.legIndex; itineraryID = flight.itineraryID; pnrLocal = flight.pnrLocal
    }

    /// 기차·버스·배 구간 정보. 글이 없거나 읽지 못하면 nil이고, nil을 넣으면 칸을 지운다.
    public var ride: TravelRideFields? {
        get {
            guard let rideLog, rideLog.utf8.count <= TravelRideFields.maximumBytes else { return nil }
            return try? JSONDecoder().decode(TravelRideFields.self, from: Data(rideLog.utf8))
        }
        set {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            rideLog = newValue.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        }
    }

    /// 숙박 예약 정보. 글이 없거나 읽지 못하면 nil이고, nil을 넣으면 칸을 지운다.
    public var stay: TravelStayFields? {
        get {
            guard let stayLog, stayLog.utf8.count <= TravelStayFields.maximumBytes else { return nil }
            return try? JSONDecoder().decode(TravelStayFields.self, from: Data(stayLog.utf8))
        }
        set {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            stayLog = newValue.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
        }
    }

    /// 비행 일정이면 true(편명이나 공항 코드가 하나라도 있으면).
    public var isFlight: Bool { flightNumber != nil || originCode != nil || destinationCode != nil }

    /// 그 구간 정보를 모두 지운다(비행이 아니게 된 일정).
    public mutating func clearFlight() {
        flightNumber = nil; originCode = nil; destinationCode = nil; terminal = nil; gate = nil
        baggageClaim = nil; legIndex = nil; itineraryID = nil; pnrLocal = nil; flightLog = nil
    }

    /// 그 코스 곳에 딸린 세부 일정들(같은 여행, 자기 자신 제외).
    public static func details(of itemID: String, tripID: String, in items: [TravelTripItem]) -> [TravelTripItem] {
        items.filter { $0.tripID == tripID && $0.parentItemID == itemID && $0.itemID != itemID }
    }

    /// 저장할 색: `#RRGGBB`(대문자)만. 그 밖의 글은 nil(기본 색).
    public static func cleanColorHex(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces).uppercased(), text.count == 7, text.hasPrefix("#"),
              text.dropFirst().allSatisfy({ $0.isHexDigit }) else { return nil }
        return text
    }

    /// 저장할 예상 지출: 0보다 크고 유한한 값만(원 단위로 반올림).
    public static func cleanPlannedSpend(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0.5 else { return nil }
        return value.rounded()
    }
}

/// 여행 준비물 카드 한 장(FLT1119A01). 비행·숙소 일정과 달리 계획표에 놓이지 않고 여행 상세의 준비물 목록에 보인다.
/// `refCode`(숙소 예약번호·면세 주문번호)는 같은 건의 다음 알림을 1:1로 찾는 열쇠이고 기기 안(백업 파일 안)에서만 쓴다.
public struct TravelPrepItem: Codable, Hashable, Sendable, Identifiable {
    /// `esim`·`lodging`·`dutyFree`·`other`.
    public var id: String
    public var tripID: String
    public var kind: String
    public var title: String
    /// 한 줄 설명(이용일수·인도장·유효 조건 등).
    public var detail: String?
    /// 개통·바우처 링크(https만).
    public var linkURL: String?
    /// 유효 기한 `YYYY-MM-DD`.
    public var validUntil: String?
    /// `tentative`(접수)·`booked`(확정)·`received`(수령). 상태가 없는 것은 nil.
    public var orderStatus: String?
    public var checked: Bool?
    public var refCode: String?
    /// 출장 예약(개인 경비와 섞지 않는다).
    public var isBusiness: Bool?
    /// 연도가 없는 기간이라 체크인·체크아웃 날짜를 확인해야 한다.
    public var needsDateConfirmation: Bool?
    public var createdAt: Date?

    public init(id: String, tripID: String, kind: String, title: String, detail: String? = nil, linkURL: String? = nil, validUntil: String? = nil, orderStatus: String? = nil,
                checked: Bool? = nil, refCode: String? = nil, isBusiness: Bool? = nil, needsDateConfirmation: Bool? = nil, createdAt: Date? = nil) {
        self.id = id
        self.tripID = tripID
        self.kind = kind
        self.title = title
        self.detail = detail
        self.linkURL = linkURL
        self.validUntil = validUntil
        self.orderStatus = orderStatus
        self.checked = checked
        self.refCode = refCode
        self.isBusiness = isBusiness
        self.needsDateConfirmation = needsDateConfirmation
        self.createdAt = createdAt
    }

    /// 저장할 링크: https이고 길이가 300자 이하인 것만. 그 밖은 nil.
    public static func cleanLink(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), text.count <= 300, text.lowercased().hasPrefix("https://"),
              let url = URL(string: text), url.host?.isEmpty == false else { return nil }
        return text
    }
}

/// 비행 구간 정보 묶음(FLT1119A01). `TravelTripItem`의 항공 선택 필드와 같은 칸이다.
public struct TravelFlightFields: Hashable, Sendable {
    public var flightNumber: String?
    public var originCode: String?
    public var destinationCode: String?
    public var terminal: String?
    public var gate: String?
    public var baggageClaim: String?
    public var legIndex: Int?
    public var itineraryID: String?
    public var pnrLocal: String?

    public init(flightNumber: String? = nil, originCode: String? = nil, destinationCode: String? = nil, terminal: String? = nil, gate: String? = nil,
                baggageClaim: String? = nil, legIndex: Int? = nil, itineraryID: String? = nil, pnrLocal: String? = nil) {
        self.flightNumber = flightNumber
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.terminal = terminal
        self.gate = gate
        self.baggageClaim = baggageClaim
        self.legIndex = legIndex
        self.itineraryID = itineraryID
        self.pnrLocal = pnrLocal
    }
}

/// 기차·고속/시외버스·여객선 구간 정보(TRN1120A01 D-1). 종류마다 칸을 만들지 않고 하나로 묶어 `rideLog`에 JSON으로 둔다.
/// 금액의 정본은 가계부 지출이고 `fare*`는 사본이다. 시각은 그곳 현지 `HH:mm`이고 배는 승선(`boardingTime`)과 출항(`departureTime`)을 따로 둔다.
public struct TravelRideFields: Codable, Hashable, Sendable {
    public static let maximumBytes = 4_096
    /// `train`·`expressBus`·`intercityBus`·`ferry`
    public var vehicleKind: String
    /// 열차번호(`KTX 101`)·버스는 「출발시각 터미널→터미널」·배는 선명
    public var serviceNumber: String?
    /// KTX·SRT·무궁화 / 우등·프리미엄 / 쾌속선
    public var serviceName: String?
    public var originName: String?
    public var destinationName: String?
    public var originCode: String?
    public var destinationCode: String?
    /// 차량·좌석·예약번호는 기기 안에서만 쓴다.
    public var carNumber: String?
    public var seatNumber: String?
    public var reservationLocal: String?
    public var fareAmount: Int?
    public var fareCurrency: String?
    public var fareSource: String?
    public var fareExpenseID: String?
    public var boardingTime: String?
    public var departureTime: String?
    public var arrivalTime: String?
    /// `booked`·`cancelled`(결항·취소)·`changed`(변경)
    public var status: String?

    public init(vehicleKind: String, serviceNumber: String? = nil, serviceName: String? = nil, originName: String? = nil, destinationName: String? = nil,
                originCode: String? = nil, destinationCode: String? = nil, carNumber: String? = nil, seatNumber: String? = nil, reservationLocal: String? = nil,
                fareAmount: Int? = nil, fareCurrency: String? = nil, fareSource: String? = nil, fareExpenseID: String? = nil,
                boardingTime: String? = nil, departureTime: String? = nil, arrivalTime: String? = nil, status: String? = nil) {
        self.vehicleKind = vehicleKind
        self.serviceNumber = serviceNumber
        self.serviceName = serviceName
        self.originName = originName
        self.destinationName = destinationName
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.carNumber = carNumber
        self.seatNumber = seatNumber
        self.reservationLocal = reservationLocal
        self.fareAmount = fareAmount
        self.fareCurrency = fareCurrency
        self.fareSource = fareSource
        self.fareExpenseID = fareExpenseID
        self.boardingTime = boardingTime
        self.departureTime = departureTime
        self.arrivalTime = arrivalTime
        self.status = status
    }
}

/// 숙박 예약(STAY1120A01 H-2). 체크인~체크아웃 날짜 범위이고, 금액의 정본은 지출 기록이다(카드는 사본).
public struct TravelStayFields: Codable, Hashable, Sendable {
    public static let maximumBytes = 2_048
    public var stayName: String
    /// 도시·지역
    public var stayArea: String?
    /// `YYYY-MM-DD`
    public var checkIn: String
    public var checkOut: String
    public var nights: Int
    /// 야놀자·트립닷컴 등. 직접 예약이면 nil.
    public var channel: String?
    public var fareAmount: Int?
    public var fareCurrency: String?
    public var fareExpenseID: String?
    /// `booked`·`tentative`·`cancelled`
    public var status: String?

    public init(stayName: String, stayArea: String? = nil, checkIn: String, checkOut: String, nights: Int, channel: String? = nil,
                fareAmount: Int? = nil, fareCurrency: String? = nil, fareExpenseID: String? = nil, status: String? = nil) {
        self.stayName = stayName; self.stayArea = stayArea; self.checkIn = checkIn; self.checkOut = checkOut; self.nights = nights
        self.channel = channel; self.fareAmount = fareAmount; self.fareCurrency = fareCurrency; self.fareExpenseID = fareExpenseID; self.status = status
    }
}

/// 여행 일정 한 곳. 하루 안에서 `order` 순서로 잇는다.
public struct TravelPlanStop: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var latitude: Double
    public var longitude: Double
    public var day: Date
    public var order: Int
    public var planID: UUID?
    /// AI로 만든 여행의 번호와 항목 번호(TRP1110A01). 같은 여행을 다시 붙이면 이 번호로 찾아 바꾼다. 예전 기록에는 없다.
    public var tripID: String?
    public var itemID: String?
    /// 여행 일정 상태(TRP1110A09). 계획은 nil로 둬 키를 쓰지 않는다.
    public var status: String?

    public init(id: UUID, title: String, latitude: Double, longitude: Double, day: Date, order: Int, planID: UUID?, tripID: String? = nil, itemID: String? = nil, status: String? = nil) {
        self.id = id
        self.title = title
        self.latitude = latitude
        self.longitude = longitude
        self.day = day
        self.order = order
        self.planID = planID
        self.tripID = tripID
        self.itemID = itemID
        self.status = status
    }
}

/// 비어 있으면 키째 저장하지 않는 배열. 나중에 더한 항목이 예전 저장 바이트를 바꾸지 않게 한다.
@propertyWrapper
public struct OmitIfEmpty<Element: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    public var wrappedValue: [Element]

    public init(wrappedValue: [Element]) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: Decoder) throws {
        wrappedValue = try [Element](from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try wrappedValue.encode(to: encoder)
    }
}

extension KeyedEncodingContainer {
    mutating func encode<Element>(_ value: OmitIfEmpty<Element>, forKey key: Key) throws {
        guard !value.wrappedValue.isEmpty else { return }
        try encode(value.wrappedValue, forKey: key)
    }
}

extension KeyedDecodingContainer {
    func decode<Element>(_ type: OmitIfEmpty<Element>.Type, forKey key: Key) throws -> OmitIfEmpty<Element> {
        OmitIfEmpty(wrappedValue: try decodeIfPresent([Element].self, forKey: key) ?? [])
    }
}
