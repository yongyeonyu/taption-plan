import XCTest
import UIKit
import CoreLocation
import StoreKit
import StoreKitTest
import TaptionPlanCore
@testable import TaptionPlan

extension FeatureEngineTests {
    func testWatchDaySummaryTopCategoriesAndOldPayloadDecode() throws {
        let summary = TaptionWatchDaySummary(
            date: .now, scheduledCount: 0, completedCount: 0, recordedMinutes: 100, activeMinutes: 0,
            categories: [
                TaptionWatchCategoryMinutes(categoryID: "a", title: "A", hex: nil, minutes: 10),
                TaptionWatchCategoryMinutes(categoryID: "b", title: "B", hex: nil, minutes: 50),
                TaptionWatchCategoryMinutes(categoryID: "c", title: "C", hex: nil, minutes: 30),
                TaptionWatchCategoryMinutes(categoryID: "d", title: "D", hex: nil, minutes: 20),
                TaptionWatchCategoryMinutes(categoryID: "e", title: "E", hex: nil, minutes: 0),
            ]
        )
        XCTAssertEqual(summary.topCategories().map(\.categoryID), ["b", "c", "d"])
        let old = #"{"date":0,"scheduledCount":1,"completedCount":0,"recordedMinutes":5,"activeMinutes":1}"#
        let decoded = try JSONDecoder().decode(TaptionWatchDaySummary.self, from: Data(old.utf8))
        XCTAssertNil(decoded.categories)
        XCTAssertEqual(decoded.topCategories(), [])
    }

    func testWatchRecordedFractionComparesToElapsedDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        let dayStart = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        func summary(_ minutes: Int) -> TaptionWatchDaySummary {
            TaptionWatchDaySummary(date: dayStart, scheduledCount: 0, completedCount: 0, recordedMinutes: minutes, activeMinutes: 0)
        }
        let noon = dayStart.addingTimeInterval(12 * 3_600)
        XCTAssertEqual(summary(360).recordedFraction(at: noon, calendar: calendar), 0.5, accuracy: 0.001)
        XCTAssertEqual(summary(2_000).recordedFraction(at: noon, calendar: calendar), 1)
        XCTAssertEqual(summary(10).recordedFraction(at: dayStart, calendar: calendar), 0)
    }

    func testWatchNextPlanSkipsGoalsPastAndFinishedItems() {
        let now = Date(timeIntervalSince1970: 1_000)
        func item(_ title: String, _ offset: TimeInterval, status: String = "planned", isGoal: Bool = false) -> TaptionWatchPlanItem {
            var value = TaptionWatchPlanItem(
                id: UUID(), title: title, categoryID: "work",
                startsAt: now.addingTimeInterval(offset), endsAt: now.addingTimeInterval(offset + 60),
                status: status, actualStartedAt: nil, categoryName: nil, categoryHex: nil
            )
            value.isGoal = isGoal
            return value
        }
        let items = [item("past", -60), item("goal", 10, isGoal: true), item("done", 20, status: "completed"), item("later", 90), item("next", 30)]
        XCTAssertEqual(items.nextPlan(after: now)?.title, "next")
        XCTAssertNil([item("past", -60)].nextPlan(after: now))
    }

    /// 워치 페이로드가 지금 대분류를 실어 나르고, 그 값이 없던 예전 페이로드도 읽힌다.
    func testWatchPayloadCarriesCurrentActivity() throws {
        let startedAt = Date(timeIntervalSince1970: 900)
        let payload = TaptionWatchPayload(
            generatedAt: Date(timeIntervalSince1970: 1_000),
            viewportStart: Date(timeIntervalSince1970: 0),
            viewportEnd: Date(timeIntervalSince1970: 86_400),
            items: [],
            catStyle: "white",
            reducesMotion: false,
            todaySummary: nil,
            currentActivity: TaptionWatchCurrentActivity(
                categoryID: "movement.walking",
                koreanTitle: "이동",
                englishTitle: "Movement",
                startedAt: startedAt
            )
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(TaptionWatchPayload.self, from: data)
        XCTAssertEqual(decoded.currentActivity?.categoryID, "movement.walking")
        XCTAssertEqual(decoded.currentActivity?.startedAt, startedAt)
        XCTAssertEqual(decoded.currentActivity?.title(for: .english), "Movement")

        // 예전 빌드가 보낸 페이로드(currentActivity 키 없음)도 그대로 읽힌다.
        var legacy = payload
        legacy.currentActivity = nil
        let legacyData = try JSONEncoder().encode(legacy)
        let legacyJSON = try XCTUnwrap(
            String(data: legacyData, encoding: .utf8)
        )
        XCTAssertFalse(legacyJSON.contains("currentActivity"))
        let legacyDecoded = try JSONDecoder().decode(
            TaptionWatchPayload.self,
            from: legacyData
        )
        XCTAssertNil(legacyDecoded.currentActivity)
    }

    @MainActor
    func testBackgroundWorkReusesTheApplicationSensorAndWatchOwner() {
        let model = AppModel(
            repository: InMemoryPlanRepository(),
            cloudSyncService: nil
        )

        XCTAssertTrue(AppModel.backgroundTaskInstance() === model)
        XCTAssertTrue(
            AppModel.backgroundTaskInstance()
                === AppModel.backgroundTaskInstance()
        )
    }

    func testAppleWatchVibrationAloneDoesNotConfirmSubway() {
        let base = makeDate(2026, 7, 30, 8, 0)
        let readings: [SensorReading] = (0..<6).map { index -> SensorReading in
            SensorReading(
                timestamp: base.addingTimeInterval(Double(index) * 60),
                speedMetersPerSecond: index < 2 ? 14 : nil,
                motion: .automotive,
                motionConfidence: .high,
                relativeAltitudeMeters: Double(index) * -2,
                stepCount: 100,
                watchAccelerationStandardDeviationG: 0.04,
                watchAccelerationMeanJerkGPerSecond: 0.16,
                gpsAvailable: index < 2,
                nearbyStation: true,
                frequentStops: true
            )
        }

        // 워치 진동과 지하 신호만으로는 탑승·하차역을 알 수 없어 지하철로 확정하지 않는다(PAW1102A03).
        let result = TravelModeClassifier().classify(readings: readings)
        XCTAssertNotEqual(result.mode, .subway)
        XCTAssertTrue(result.evidence.contains { $0.hasPrefix("지하철 조건 부족") })
    }

    func testWatchVibrationWithoutUndergroundContextDoesNotBecomeSubway() {
        let base = makeDate(2026, 7, 30, 8, 0)
        let readings = (0..<4).map { index in
            SensorReading(
                timestamp: base.addingTimeInterval(Double(index) * 60),
                speedMetersPerSecond: 13,
                motion: .automotive,
                motionConfidence: .high,
                stepCount: 20,
                watchAccelerationStandardDeviationG: 0.04,
                watchAccelerationMeanJerkGPerSecond: 0.16,
                gpsAvailable: true
            )
        }

        XCTAssertNotEqual(
            TravelModeClassifier().classify(readings: readings).mode,
            .subway
        )
    }

    func testAppleWatchWorkoutTiesUseStableTravelModeOrder() {
        let start = makeDate(2026, 8, 10, 9, 0)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(5 * 60))
        let evidence = [
            AppleMovementEvidence(
                span: span,
                source: .appleWatch,
                kind: .workout,
                workoutMode: .walking,
                sourceName: "Apple Watch"
            ),
            AppleMovementEvidence(
                span: span,
                source: .appleWatch,
                kind: .workout,
                workoutMode: .running,
                sourceName: "Apple Watch"
            ),
        ]
        let classifier = TravelModeClassifier()
        let forward = classifier.classify(
            readings: [],
            inside: span,
            healthEvidence: evidence
        )
        let reversed = classifier.classify(
            readings: [],
            inside: span,
            healthEvidence: Array(evidence.reversed())
        )

        XCTAssertEqual(forward.mode, .walking)
        XCTAssertEqual(forward.confidence, .high)
        XCTAssertEqual(reversed, forward)
    }

    func testAppleWatchWorkoutOverridesConflictingIPhoneMotion() {
        let base = makeDate(2026, 7, 30, 9, 0)
        let span = TimeSpan(
            start: base,
            end: base.addingTimeInterval(10 * 60)
        )
        let readings = (0..<6).map { index in
            SensorReading(
                timestamp: base.addingTimeInterval(Double(index) * 2 * 60),
                // 걷는 속도. 8 m/s처럼 걷기와 맞지 않는 속도면 D2(대표 결정 2026-11-24)로 속도가 먼저다 —
                // `ClassifierRuleDecisionTests`가 그 경우를 본다.
                speedMetersPerSecond: 1.4,
                motion: .automotive,
                motionConfidence: .high,
                stepCount: index * 100
            )
        }
        let watchWorkout = AppleMovementEvidence(
            span: span,
            source: .appleWatch,
            kind: .workout,
            workoutMode: .walking,
            stepCount: 1_000,
            distanceMeters: 800,
            sourceName: "Apple Watch",
            deviceName: "Apple Watch"
        )

        let result = TravelModeClassifier().classify(
            readings: readings,
            inside: span,
            healthEvidence: [watchWorkout]
        )

        XCTAssertEqual(result.mode, .walking)
        XCTAssertEqual(result.confidence, .high)
        XCTAssertTrue(
            result.evidence.contains("Apple Watch 걷기 운동")
        )
    }

    /// 워치가 밤을 직접 쟀으면 아이폰 추정이 그 위에 섞이지 않는다.
    func testWatchStagesReplaceIPhoneEstimateForSameNight() {
        let base = makeDate(2026, 9, 2, 22)
        let sessions = SleepAnalysisEngine().sessions(from: [
            SleepSegment(
                stage: .asleepUnspecified,
                span: TimeSpan(start: base, end: base.addingTimeInterval(10 * hour)),
                sourceName: "iPhone",
                sourceBundleIdentifier: "com.apple.Health"
            ),
            SleepSegment(
                stage: .core,
                span: TimeSpan(
                    start: base.addingTimeInterval(hour),
                    end: base.addingTimeInterval(8 * hour)
                ),
                sourceName: "Apple Watch",
                deviceName: "Apple Watch"
            )
        ])

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].asleepDuration, 7 * hour)
        XCTAssertEqual(sessions[0].sourceTier, .appleWatch)
        XCTAssertFalse(sessions[0].isProvisional)
        XCTAssertTrue(sessions[0].isWatchAuthoritative)
    }

    func testWatchReconciliationRecordsReplacedIPhoneEstimate() {
        let base = makeDate(2026, 9, 4, 22)
        let estimate = SleepAnalysisEngine().sessions(from: [
            SleepSegment(
                stage: .asleepUnspecified,
                span: TimeSpan(start: base, end: base.addingTimeInterval(10 * hour)),
                sourceName: "iPhone",
                sourceBundleIdentifier: "com.apple.Health"
            )
        ])
        let confirmed = SleepAnalysisEngine().sessions(from: [
            SleepSegment(
                stage: .core,
                span: TimeSpan(
                    start: base.addingTimeInterval(hour),
                    end: base.addingTimeInterval(8 * hour)
                ),
                sourceName: "Apple Watch",
                deviceName: "Apple Watch"
            )
        ])
        let records = SleepAnalysisEngine().reconciliations(
            previous: estimate,
            resolved: confirmed,
            now: base.addingTimeInterval(9 * hour)
        )

        XCTAssertEqual(records.count, 1)
        let record = records[0]
        XCTAssertEqual(record.reason, .watchReplacedEstimate)
        XCTAssertEqual(record.estimatedTier, .iPhone)
        XCTAssertEqual(record.authoritativeTier, .appleWatch)
        XCTAssertEqual(record.estimatedAsleepDuration, 10 * hour)
        XCTAssertEqual(record.authoritativeAsleepDuration, 7 * hour)
        XCTAssertEqual(record.asleepDurationDelta, -3 * hour)
        XCTAssertEqual(record.spanStartDelta, hour)
    }

    /// 워치가 이미 확정한 밤은 다시 보정 기록을 만들지 않는다.
    func testWatchReconciliationIgnoresAlreadyConfirmedNight() {
        let base = makeDate(2026, 9, 5, 23)
        let confirmed = SleepAnalysisEngine().sessions(from: [
            SleepSegment(
                stage: .core,
                span: TimeSpan(start: base, end: base.addingTimeInterval(7 * hour)),
                sourceName: "Apple Watch",
                deviceName: "Apple Watch"
            )
        ])

        XCTAssertTrue(
            SleepAnalysisEngine().reconciliations(
                previous: confirmed,
                resolved: confirmed
            ).isEmpty
        )
    }

    func testWatchCollectionAndDataSyncProfilesAreIndependent() throws {
        XCTAssertEqual(
            TaptionWatchAccelerationProfile.batterySaver.interval,
            15 * 60
        )
        XCTAssertEqual(
            TaptionWatchAccelerationProfile.accuracy.interval,
            60
        )
        XCTAssertEqual(
            TaptionWatchDataSyncProfile.balanced.interval,
            5 * 60
        )
        XCTAssertNil(TaptionWatchDataSyncProfile.off.intervalMinutes)

        let settings = TaptionWatchAccelerationSettings(
            profile: .accuracy,
            samplingWindowSeconds: 90
        )
        XCTAssertEqual(settings.samplingWindowSeconds, 60)
        XCTAssertTrue(settings.isEnabled)

        let data = try JSONEncoder().encode(
            TaptionWatchPayload(
                generatedAt: .now,
                viewportStart: .now,
                viewportEnd: .now,
                items: [],
                catStyle: "calico",
                reducesMotion: false,
                accelerationSettings: settings,
                dataSyncProfile: .batterySaver,
                locationTrackingEnabled: true,
                locationPermissionState: PermissionState.authorized.rawValue,
                commerceLocked: true
            )
        )
        let decoded = try JSONDecoder().decode(
            TaptionWatchPayload.self,
            from: data
        )
        XCTAssertEqual(decoded.accelerationSettings, settings)
        XCTAssertEqual(decoded.dataSyncProfile, .batterySaver)
        XCTAssertEqual(decoded.locationTrackingEnabled, true)
        XCTAssertEqual(decoded.commerceLocked, true)
        XCTAssertEqual(
            decoded.locationPermissionState,
            PermissionState.authorized.rawValue
        )
    }

    func testMergingTravelPreservesPrimaryThenWatchPriority() {
        let base = makeDate(2026, 8, 1, 9, 0)
        let span = TimeSpan(
            start: base,
            end: base.addingTimeInterval(10 * 60)
        )
        let watchWorkout = AppleMovementEvidence(
            span: span,
            source: .appleWatch,
            kind: .workout,
            workoutMode: .walking,
            distanceMeters: 800,
            sourceName: "Apple Watch"
        )
        let motion = MotionActivityRecord(
            span: span,
            motion: .automotive,
            confidence: .high
        )

        let watchWins = AppleDeviceGroundTruthEngine.mergingTravel(
            gpsSegments: [],
            motionActivities: [motion],
            pedometer: nil,
            healthEvidence: [watchWorkout]
        )

        XCTAssertEqual(watchWins.count, 1)
        XCTAssertEqual(watchWins[0].mode, .walking)
        XCTAssertTrue(watchWins[0].evidence.contains("Apple Watch 운동 기록"))

        let gps = TravelSegment(
            mode: .car,
            span: span,
            distanceMeters: 5_000,
            confidence: .high,
            evidence: ["GPS"]
        )
        let primaryWins = AppleDeviceGroundTruthEngine.mergingTravel(
            gpsSegments: [gps],
            motionActivities: [motion],
            pedometer: nil,
            healthEvidence: [watchWorkout]
        )

        XCTAssertEqual(primaryWins, [gps])
    }

    func testLinkedWatchWorkoutSupersedesItsTimerActual() {
        let base = makeDate(2026, 7, 30, 9, 0)
        let planID = UUID()
        let timer = ActualRecord(
            planID: planID,
            title: "아침 달리기",
            categoryID: "exercise",
            startedAt: base,
            endedAt: base.addingTimeInterval(30 * 60),
            source: .timer
        )
        let otherTimer = ActualRecord(
            planID: UUID(),
            title: "다른 계획",
            categoryID: "project",
            startedAt: base,
            endedAt: base.addingTimeInterval(30 * 60),
            source: .timer
        )
        let watchWorkout = ActualRecord(
            planID: planID,
            title: "아침 달리기",
            categoryID: "exercise",
            startedAt: base.addingTimeInterval(20),
            endedAt: base.addingTimeInterval(31 * 60),
            source: .healthKit
        )

        let result = AppleDeviceGroundTruthEngine.replacingHealthKitActuals(
            existing: [timer, otherTimer],
            with: [watchWorkout],
            inside: TimeSpan(
                start: base.addingTimeInterval(-60),
                end: base.addingTimeInterval(60 * 60)
            )
        )

        XCTAssertFalse(result.contains(timer))
        XCTAssertTrue(result.contains(otherTimer))
        XCTAssertTrue(result.contains(watchWorkout))
    }

    func testWatchPayloadAndCommandRoundTrip() throws {
        let planID = UUID()
        let command = TaptionWatchCommand(
            planID: planID,
            kind: .postponeThirtyMinutes
        )
        let commandData = try JSONEncoder().encode(command)
        XCTAssertEqual(
            try JSONDecoder().decode(
                TaptionWatchCommand.self,
                from: commandData
            ),
            command
        )

        let base = makeDate(2026, 7, 30, 9, 0)
        let payload = TaptionWatchPayload(
            generatedAt: base,
            viewportStart: base,
            viewportEnd: base.addingTimeInterval(24 * hour),
            items: [
                TaptionWatchPlanItem(
                    id: planID,
                    title: "워치 연동",
                    categoryID: "project",
                    startsAt: base,
                    endsAt: base.addingTimeInterval(hour),
                    status: PlanStatus.planned.rawValue,
                    actualStartedAt: nil,
                    categoryName: "프로젝트",
                    categoryHex: "#5C81B1"
                )
            ],
            catStyle: CatStyle.calico.rawValue,
            reducesMotion: false,
            todaySummary: TaptionWatchDaySummary(
                date: base,
                scheduledCount: 3,
                completedCount: 1,
                recordedMinutes: 95,
                activeMinutes: 40
            )
        )
        let payloadData = try JSONEncoder().encode(payload)
        XCTAssertEqual(
            try JSONDecoder().decode(
                TaptionWatchPayload.self,
                from: payloadData
            ),
            payload
        )
    }

    func testWatchLiveItemPolicyDropsPastItemsAndKeepsParallelCurrentItems() {
        let now = makeDate(2026, 8, 1, 10, 0)
        let past = TaptionWatchPlanItem(
            id: UUID(),
            title: "지난 계획",
            categoryID: "project",
            startsAt: now.addingTimeInterval(-2 * hour),
            endsAt: now.addingTimeInterval(-hour),
            status: PlanStatus.planned.rawValue,
            actualStartedAt: nil,
            categoryName: "프로젝트",
            categoryHex: "#5C81B1"
        )
        let goal = TaptionWatchPlanItem(
            id: UUID(),
            title: "목표: 운동",
            categoryID: "exercise",
            startsAt: now.addingTimeInterval(-30 * 60),
            endsAt: now.addingTimeInterval(90 * 60),
            status: PlanStatus.planned.rawValue,
            actualStartedAt: nil,
            categoryName: "운동",
            categoryHex: "#4E8E63",
            isGoal: true
        )
        let plan = TaptionWatchPlanItem(
            id: UUID(),
            title: "달리기",
            categoryID: "exercise",
            startsAt: now,
            endsAt: now.addingTimeInterval(30 * 60),
            status: PlanStatus.running.rawValue,
            actualStartedAt: now,
            categoryName: "운동",
            categoryHex: "#4E8E63",
            parentID: goal.id
        )
        let completed = TaptionWatchPlanItem(
            id: UUID(),
            title: "완료된 계획",
            categoryID: "project",
            startsAt: now.addingTimeInterval(-15 * 60),
            endsAt: now.addingTimeInterval(15 * 60),
            status: PlanStatus.completed.rawValue,
            actualStartedAt: nil,
            categoryName: "프로젝트",
            categoryHex: "#5C81B1"
        )
        let upcoming = TaptionWatchPlanItem(
            id: UUID(),
            title: "다음 계획",
            categoryID: "project",
            startsAt: now.addingTimeInterval(2 * hour),
            endsAt: now.addingTimeInterval(3 * hour),
            status: PlanStatus.planned.rawValue,
            actualStartedAt: nil,
            categoryName: "프로젝트",
            categoryHex: "#5C81B1"
        )

        let items = [past, goal, plan, completed, upcoming]
        XCTAssertEqual(
            TaptionWatchLiveItemPolicy.current(items, at: now).map(\.id),
            [goal.id, plan.id]
        )
        XCTAssertEqual(
            TaptionWatchLiveItemPolicy.upcoming(items, at: now).map(\.id),
            [upcoming.id]
        )
        XCTAssertFalse(TaptionWatchLiveItemPolicy.isLive(past, at: now))
        XCTAssertFalse(
            TaptionWatchLiveItemPolicy.isLive(completed, at: now)
        )
    }

    func testWatchPlanItemDecodesPayloadWithoutNewGoalFields() throws {
        let id = UUID()
        let base = makeDate(2026, 8, 1, 10)
        let legacy: [String: Any] = [
            "id": id.uuidString,
            "title": "기존 워치 계획",
            "categoryID": "project",
            "startsAt": base.timeIntervalSince1970,
            "endsAt": base.addingTimeInterval(hour).timeIntervalSince1970,
            "status": PlanStatus.planned.rawValue,
            "categoryName": "프로젝트",
            "categoryHex": "#5C81B1"
        ]
        let data = try JSONSerialization.data(withJSONObject: legacy)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let item = try decoder.decode(TaptionWatchPlanItem.self, from: data)
        XCTAssertFalse(item.isGoal)
        XCTAssertNil(item.parentID)
        XCTAssertEqual(item.id, id)
    }

    func testWatchDaySummaryMergesOverlappingActuals() {
        let base = makeDate(2026, 7, 30, 9)
        let plans = [
            PlanRecord(
                title: "완료한 계획",
                span: TimeSpan(
                    start: base,
                    end: base.addingTimeInterval(hour)
                ),
                categoryID: "project",
                status: .completed
            ),
            PlanRecord(
                title: "다음 계획",
                span: TimeSpan(
                    start: base.addingTimeInterval(2 * hour),
                    end: base.addingTimeInterval(3 * hour)
                ),
                categoryID: "study"
            ),
            PlanRecord(
                title: "건너뛴 계획",
                span: TimeSpan(
                    start: base,
                    end: base.addingTimeInterval(hour)
                ),
                categoryID: "hobby",
                status: .skipped
            ),
        ]
        let actuals = [
            ActualRecord(
                planID: nil,
                title: "걷기",
                categoryID: "movement",
                startedAt: base,
                endedAt: base.addingTimeInterval(hour),
                source: .appleWatch
            ),
            ActualRecord(
                planID: nil,
                title: "운동",
                categoryID: "exercise",
                startedAt: base.addingTimeInterval(30 * 60),
                endedAt: base.addingTimeInterval(90 * 60),
                source: .healthKit
            ),
            ActualRecord(
                planID: nil,
                title: "업무",
                categoryID: "project",
                startedAt: base.addingTimeInterval(3 * hour),
                endedAt: base.addingTimeInterval(4 * hour),
                source: .timer
            ),
        ]

        let summary = TaptionWatchDaySummaryFactory.make(
            plans: plans,
            actuals: actuals,
            at: base.addingTimeInterval(6 * hour),
            calendar: utcCalendar
        )

        XCTAssertEqual(summary.scheduledCount, 2)
        XCTAssertEqual(summary.completedCount, 1)
        XCTAssertEqual(summary.recordedMinutes, 150)
        XCTAssertEqual(summary.activeMinutes, 90)
    }

    /// 오늘 기록만 골라 만든 워치 자료가 전체 기록으로 만든 것과 같다(PRF1202A01).
    func testWatchSummaryFromRelevantActualsMatchesTheFullHistory() {
        let now = makeDate(2026, 7, 30, 0, 1)
        func record(_ start: TimeInterval, _ end: TimeInterval?, category: String = "movement") -> ActualRecord {
            ActualRecord(planID: nil, title: "기록", categoryID: category, startedAt: now.addingTimeInterval(start),
                         endedAt: end.map { now.addingTimeInterval($0) }, source: .motion)
        }
        let old = (1...500).map { record(-Double($0) * 4_000 - 90_000, -Double($0) * 4_000 - 88_000) }
        let kept = [record(-7_200, nil), record(-3_600, -30), record(-600, 300), record(60, 120)]
        let relevant = TaptionWatchDaySummaryFactory.relevantActuals(old + kept, at: now, calendar: utcCalendar)
        XCTAssertEqual(relevant.map(\.id), kept.map(\.id))

        func summary(_ actuals: [ActualRecord]) -> TaptionWatchDaySummary {
            TaptionWatchDaySummaryFactory.make(plans: [], actuals: actuals, at: now, calendar: utcCalendar)
        }
        XCTAssertEqual(summary(relevant), summary(old + kept))
        XCTAssertEqual(
            TaptionCurrentActivityPolicy.categoryID(actuals: relevant, plans: [], at: now, latestSavedAt: now.addingTimeInterval(-80)),
            TaptionCurrentActivityPolicy.categoryID(actuals: old + kept, plans: [], at: now, latestSavedAt: now.addingTimeInterval(-80))
        )
    }

    /// 화면 뒤에서 늦게 만든 위젯·워치 자료는 잠금, 삭제, 더 새로운 게시가 있으면 쓰지 않는다(PRF1202A01).
    @MainActor
    func testLateBackgroundPayloadIsDroppedAfterLockDeletionOrNewerPublish() {
        let wasLocked = TaptionExternalPrivacyStore.isLocked
        defer { TaptionExternalPrivacyStore.setLocked(wasLocked) }
        TaptionExternalPrivacyStore.setLocked(false)
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        model.widgetPayloadGeneration = 7
        XCTAssertTrue(model.acceptsBackgroundPayload(7))

        TaptionExternalPrivacyStore.setLocked(true)
        XCTAssertFalse(model.acceptsBackgroundPayload(7))
        TaptionExternalPrivacyStore.setLocked(false)

        model.isDeletingUserData = true
        XCTAssertFalse(model.acceptsBackgroundPayload(7))
        model.isDeletingUserData = false

        model.widgetPayloadGeneration = 8
        XCTAssertFalse(model.acceptsBackgroundPayload(7))
        XCTAssertTrue(model.acceptsBackgroundPayload(8))
    }

    func testWatchSensorSummaryRoundTripCreatesOneActivityAndHealthReplacesIt()
        throws {
        let base = makeDate(2026, 7, 30, 9, 0)
        let plan = PlanRecord(
            title: "출근 달리기",
            span: TimeSpan(
                start: base,
                end: base.addingTimeInterval(30 * 60)
            ),
            categoryID: "exercise"
        )
        let summary = TaptionWatchSensorSummary(
            sessionID: UUID(),
            sequence: 2,
            workoutKind: .running,
            linkedPlanID: plan.id,
            linkedPlanTitle: plan.title,
            linkedCategoryID: plan.categoryID,
            startedAt: base,
            endedAt: base.addingTimeInterval(30 * 60),
            isFinal: true,
            accelerometerSampleCount: 18_000,
            accelerometerAverageG: TaptionWatchSensorVector3(
                x: 0.1,
                y: -0.2,
                z: 0.9
            ),
            peakAccelerationG: 2.4,
            gyroscopeSampleCount: 18_000,
            gyroscopeAverageRadiansPerSecond: TaptionWatchSensorVector3(
                x: 0.2,
                y: 0.1,
                z: -0.1
            ),
            peakRotationRateRadiansPerSecond: 3.1,
            gravity: TaptionWatchSensorVector3(x: 0, y: 0, z: -1),
            userAccelerationG: TaptionWatchSensorVector3(
                x: 0.1,
                y: 0.2,
                z: 0.3
            ),
            rotationRateRadiansPerSecond: TaptionWatchSensorVector3(
                x: 0.2,
                y: 0.3,
                z: 0.4
            ),
            attitudeRadians: TaptionWatchSensorVector3(
                x: 0.3,
                y: 0.4,
                z: 0.5
            ),
            relativeAltitudeMeters: 8.4,
            pressureKilopascals: 100.8,
            stepCount: 3_210,
            distanceMeters: 4_800,
            floorsAscended: 2,
            floorsDescended: 1,
            latestHeartRate: 154,
            averageHeartRate: 146,
            maximumHeartRate: 171,
            activeEnergyKilocalories: 280
        )

        let encoded = try JSONEncoder().encode(summary)
        XCTAssertEqual(
            try JSONDecoder().decode(
                TaptionWatchSensorSummary.self,
                from: encoded
            ),
            summary
        )

        let watchActuals = AppleWatchSensorActivityEngine.upserting(
            summary,
            into: [],
            linkedPlan: plan
        )
        let repeated = AppleWatchSensorActivityEngine.upserting(
            summary,
            into: watchActuals,
            linkedPlan: plan
        )
        XCTAssertEqual(repeated.count, 1)
        XCTAssertEqual(repeated[0].id, summary.sessionID)
        XCTAssertEqual(repeated[0].source, .appleWatch)
        XCTAssertEqual(repeated[0].planID, plan.id)

        let healthActual = ActualRecord(
            id: summary.sessionID,
            planID: plan.id,
            title: plan.title,
            categoryID: plan.categoryID,
            startedAt: summary.startedAt,
            endedAt: summary.endedAt,
            source: .healthKit
        )
        let reconciled = AppleDeviceGroundTruthEngine
            .replacingHealthKitActuals(
                existing: repeated,
                with: [healthActual],
                inside: TimeSpan(
                    start: base.addingTimeInterval(-60),
                    end: base.addingTimeInterval(hour)
                )
            )
        XCTAssertEqual(reconciled, [healthActual])
    }

    func testWatchBehaviorRulesPrioritizeWorkoutAndDetectStairs() {
        let workout = WatchBehaviorClassifier.classify(
            WatchBehaviorInput(
                workoutKind: .running,
                duration: 30,
                steps: 20
            )
        )
        XCTAssertEqual(workout.kind, .running)
        XCTAssertGreaterThan(workout.confidenceScore, 0.9)
        XCTAssertTrue(workout.evidence.contains("Apple Watch 운동 종류"))

        let stairs = WatchBehaviorClassifier.classify(
            WatchBehaviorInput(
                duration: 120,
                accelerometerSampleCount: 3_000,
                accelerometerStandardDeviationG: 0.12,
                accelerometerMeanJerkGPerSecond: 0.3,
                steps: 140,
                floorsAscended: 3,
                altitudeDeltaMeters: 9
            )
        )
        XCTAssertEqual(stairs.kind, .stairsUp)
        XCTAssertTrue(stairs.evidence.contains("걸음·층수 증가"))
    }

    func testWatchHARWindowExtractsPeriodicWalkingFeatures() throws {
        let start = makeDate(2026, 8, 2, 9)
        let samples = (0..<65).map { index in
            let elapsed = Double(index) / 25
            let wave = sin(2 * .pi * 1.8 * elapsed) * 0.14
            return WatchMotionSample(
                capturedAt: start.addingTimeInterval(elapsed),
                acceleration: TaptionWatchSensorVector3(
                    x: 0,
                    y: 0,
                    z: 1 + wave
                ),
                rotationRate: TaptionWatchSensorVector3(x: 0.2, y: 0, z: 0),
                gravity: TaptionWatchSensorVector3(x: 0, y: 0, z: 1)
            )
        }
        let features = try XCTUnwrap(
            WatchBehaviorWindowAnalyzer.features(from: samples)
        )
        XCTAssertGreaterThan(features.bodyAccelerationRMSG, 0.05)
        XCTAssertGreaterThan(features.dominantFrequencyHz ?? 0, 1.2)
        XCTAssertLessThan(features.dominantFrequencyHz ?? 0, 4.2)

        let inference = WatchBehaviorClassifier.classifyWindow(
            features,
            context: WatchBehaviorInput(
                duration: features.duration,
                accelerometerSampleCount: features.sampleCount,
                steps: 3,
                gpsAvailable: false
            )
        )
        XCTAssertEqual(inference.kind, .walking)
        XCTAssertTrue(inference.evidence.contains("IMU 보행 주기"))
        XCTAssertEqual(inference.modelVersion, WatchBehaviorClassifier.rulesVersion)
    }

    func testWatchHARWindowDistinguishesFineHandBehaviors() {
        let typing = WatchBehaviorClassifier.classify(
            WatchBehaviorInput(
                duration: 2.56,
                accelerometerSampleCount: 64,
                steps: 0,
                accelerationBodyRMSG: 0.06,
                accelerationZeroCrossingRateHz: 0.8,
                gyroscopeRMSG: 0.3
            )
        )
        XCTAssertEqual(typing.kind, .typing)

        let brushing = WatchBehaviorClassifier.classify(
            WatchBehaviorInput(
                duration: 2.56,
                accelerometerSampleCount: 64,
                steps: 0,
                accelerationBodyRMSG: 0.08,
                gyroscopeRMSG: 1.8
            )
        )
        XCTAssertEqual(brushing.kind, .brushingTeeth)
    }

    func testWatchHARWindowRefinesBroadWorkoutWithoutLosingFallback() throws {
        let start = makeDate(2026, 8, 2, 9)
        let samples = (0..<65).map { index in
            let elapsed = Double(index) / 25
            let wave = sin(2 * .pi * 1.8 * elapsed) * 0.14
            return WatchMotionSample(
                capturedAt: start.addingTimeInterval(elapsed),
                acceleration: TaptionWatchSensorVector3(
                    x: 0,
                    y: 0,
                    z: 1 + wave
                ),
                rotationRate: nil,
                gravity: TaptionWatchSensorVector3(x: 0, y: 0, z: 1)
            )
        }
        let features = try XCTUnwrap(
            WatchBehaviorWindowAnalyzer.features(from: samples)
        )
        let refined = WatchBehaviorClassifier.classifyWindow(
            features,
            context: WatchBehaviorInput(
                workoutKind: .walking,
                duration: features.duration,
                steps: 3
            )
        )
        XCTAssertEqual(refined.kind, .walking)

        let fallback = WatchBehaviorClassifier.classifyWindow(
            WatchBehaviorWindowFeatures(
                startedAt: start,
                endedAt: start.addingTimeInterval(2.56),
                sampleCount: 64,
                sampleRateHz: 25,
                accelerationMeanG: 1,
                accelerationStandardDeviationG: 0,
                bodyAccelerationRMSG: 0,
                jerkRMSGPerSecond: 0,
                zeroCrossingRateHz: 0,
                dominantFrequencyHz: nil,
                gyroscopeRMSGPerSecond: 0,
                posturePitchRadians: 0,
                postureRollRadians: 0
            ),
            context: WatchBehaviorInput(
                workoutKind: .cycling,
                duration: 2.56
            )
        )
        XCTAssertEqual(fallback.kind, .cycling)
    }

    func testWatchHARFeatureVectorAndTemporalAggregation() throws {
        let start = makeDate(2026, 8, 2, 9)
        let samples = (0..<65).map { index in
            let elapsed = Double(index) / 25
            let wave = sin(2 * .pi * 1.8 * elapsed) * 0.14
            return WatchMotionSample(
                capturedAt: start.addingTimeInterval(elapsed),
                acceleration: TaptionWatchSensorVector3(
                    x: 0,
                    y: 0,
                    z: 1 + wave
                ),
                rotationRate: nil,
                gravity: TaptionWatchSensorVector3(x: 0, y: 0, z: 1)
            )
        }
        let features = try XCTUnwrap(
            WatchBehaviorWindowAnalyzer.features(from: samples)
        )
        XCTAssertEqual(
            features.featureVector.count,
            12
        )
        XCTAssertEqual(
            WatchBehaviorWindowFeatures.featureSchemaVersion,
            "watch-har-window-v1"
        )
        XCTAssertEqual(
            WatchBehaviorKind.fromModelLabel("달리기"),
            .running
        )
        XCTAssertEqual(
            WatchBehaviorKind.fromModelLabel("stairsUp"),
            .stairsUp
        )

        let walking = WatchBehaviorSegment(
            startedAt: start,
            endedAt: start.addingTimeInterval(10),
            behavior: .walking,
            confidenceScore: 0.8,
            evidence: ["보행"],
            modelVersion: WatchBehaviorClassifier.rulesVersion
        )
        let stationary = WatchBehaviorSegment(
            startedAt: start.addingTimeInterval(10),
            endedAt: start.addingTimeInterval(18),
            behavior: .stationary,
            confidenceScore: 0.95,
            evidence: ["저진동"],
            modelVersion: WatchBehaviorClassifier.rulesVersion
        )
        let aggregate = WatchBehaviorClassifier.aggregate(
            [walking, stationary],
            fallback: WatchBehaviorInference(
                kind: .unknown,
                confidenceScore: 0.2,
                evidence: [],
                modelVersion: WatchBehaviorClassifier.rulesVersion
            )
        )
        XCTAssertEqual(aggregate.kind, .walking)
        XCTAssertTrue(aggregate.evidence.contains("시간 가중 집계"))
    }

    func testWatchRawReplayUsesOverlappingChunkWithoutMatchingSequence() {
        let start = makeDate(2026, 8, 2, 9)
        let sessionID = UUID()
        let summary = TaptionWatchSensorSummary(
            sessionID: sessionID,
            sequence: 1,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: start,
            endedAt: start.addingTimeInterval(3.1),
            isFinal: false,
            accelerometerSampleCount: 32,
            accelerometerAverageG: nil,
            peakAccelerationG: 1.14,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: nil,
            distanceMeters: nil,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: nil,
            averageHeartRate: nil,
            maximumHeartRate: nil,
            activeEnergyKilocalories: nil,
            behavior: .stationary,
            behaviorConfidenceScore: 0.55,
            behaviorEvidence: ["기존 요약"],
            behaviorModelVersion: WatchBehaviorClassifier.rulesVersion
        )
        let samples = (0..<32).map { index in
            TaptionWatchAccelerationSample(
                capturedAt: start.addingTimeInterval(Double(index) * 0.1),
                acceleration: TaptionWatchSensorVector3(
                    x: 1 + sin(Double(index) * 0.8) * 0.14,
                    y: 0,
                    z: 0
                ),
                sessionID: sessionID,
                sequence: index + 1,
                isAmbient: false
            )
        }
        let chunk = TaptionWatchAccelerationChunk(
            sessionID: sessionID,
            sequence: 99,
            startedAt: start,
            endedAt: start.addingTimeInterval(3.1),
            samples: samples
        )

        let replayed = WatchActivityRawReplayEngine.replaying(
            summaries: [summary],
            chunks: [chunk]
        )

        XCTAssertEqual(replayed.count, 1)
        XCTAssertEqual(
            replayed.first?.behaviorModelVersion,
            WatchActivityRawReplayEngine.modelVersion
        )
        XCTAssertTrue(
            replayed.first?.behaviorEvidence?.contains("raw 표본 32개") == true
        )
    }

    func testWatchSensorChunksUpdateTheSameImmutableActivity() {
        let base = makeDate(2026, 8, 2, 9)
        let sessionID = UUID()
        let first = TaptionWatchSensorSummary(
            sessionID: sessionID,
            sequence: 1,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: base,
            endedAt: base.addingTimeInterval(30),
            isFinal: false,
            accelerometerSampleCount: 750,
            accelerometerAverageG: nil,
            peakAccelerationG: 0.9,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: 40,
            distanceMeters: 30,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: 90,
            averageHeartRate: 88,
            maximumHeartRate: 95,
            activeEnergyKilocalories: 4,
            behavior: .walking,
            behaviorConfidenceScore: 0.8,
            behaviorEvidence: ["걸음"],
            behaviorModelVersion: WatchBehaviorClassifier.rulesVersion
        )
        let second = TaptionWatchSensorSummary(
            sessionID: sessionID,
            sequence: 2,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: base,
            endedAt: base.addingTimeInterval(90),
            isFinal: true,
            accelerometerSampleCount: 2_250,
            accelerometerAverageG: nil,
            peakAccelerationG: 1.1,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: 130,
            distanceMeters: 100,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: 98,
            averageHeartRate: 92,
            maximumHeartRate: 105,
            activeEnergyKilocalories: 14,
            behavior: .walking,
            behaviorConfidenceScore: 0.9,
            behaviorEvidence: ["걸음"],
            behaviorModelVersion: WatchBehaviorClassifier.rulesVersion
        )
        let firstActual = AppleWatchSensorActivityEngine.upserting(
            first,
            into: [],
            linkedPlan: nil
        )
        let finalActual = AppleWatchSensorActivityEngine.upserting(
            second,
            into: firstActual,
            linkedPlan: nil
        )
        XCTAssertEqual(finalActual.count, 1)
        XCTAssertEqual(finalActual[0].endedAt, second.endedAt)
        XCTAssertEqual(finalActual[0].behavior, WatchBehaviorKind.walking.rawValue)
        XCTAssertEqual(finalActual[0].modelVersion, WatchBehaviorClassifier.rulesVersion)
    }

    func testAmbientWatchMotionAtHomeCreatesHouseworkRecord() {
        let base = makeDate(2026, 8, 2, 14)
        let sessionID = UUID()
        let first = TaptionWatchSensorSummary(
            sessionID: sessionID,
            sequence: 1,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: base,
            endedAt: base.addingTimeInterval(30),
            isFinal: false,
            accelerometerSampleCount: 150,
            accelerometerAverageG: nil,
            peakAccelerationG: 1.2,
            accelerometerStandardDeviationG: 0.08,
            accelerometerMeanJerkGPerSecond: 0.2,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: nil,
            distanceMeters: nil,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: nil,
            averageHeartRate: nil,
            maximumHeartRate: nil,
            activeEnergyKilocalories: nil,
            behavior: .stationary,
            behaviorConfidenceScore: 0.7,
            behaviorEvidence: ["지속 움직임"],
            behaviorModelVersion: WatchBehaviorClassifier.rulesVersion,
            isAmbient: true
        )
        var second = first
        second.sequence = 2
        second.endedAt = base.addingTimeInterval(60)

        let firstActuals = AppleWatchSensorActivityEngine.upserting(
            first,
            into: [],
            linkedPlan: nil,
            atHome: true
        )
        let finalActuals = AppleWatchSensorActivityEngine.upserting(
            second,
            into: firstActuals,
            linkedPlan: nil,
            atHome: true
        )

        XCTAssertEqual(finalActuals.count, 1)
        XCTAssertEqual(finalActuals[0].title, "집안일")
        XCTAssertEqual(finalActuals[0].behavior, WatchBehaviorKind.housework.rawValue)
        XCTAssertEqual(finalActuals[0].endedAt, second.endedAt)

        let outsideHome = AppleWatchSensorActivityEngine.upserting(
            second,
            into: [],
            linkedPlan: nil,
            atHome: false
        )
        XCTAssertTrue(outsideHome.isEmpty)
    }

    // MARK: - HSW1120A01 집을 나선 뒤의 시간은 「집안일」이 아니다

    /// 아이폰 18 11/19: 09:24–10:17 묶음이 집 체류(–09:31)와 조금 겹쳤다고 출근길·회사까지 집안일이 됐다.
    func testHomeWindowKeepsOnlyTheHomePartOfAWatchChunk() {
        let base = makeDate(2026, 11, 19, 9)
        let chunk = TimeSpan(start: base.addingTimeInterval(24 * 60), end: base.addingTimeInterval(77 * 60))
        let home = TimeSpan(start: base.addingTimeInterval(-120 * 60), end: base.addingTimeInterval(31 * 60))
        let office = TimeSpan(start: base.addingTimeInterval(68 * 60), end: base.addingTimeInterval(160 * 60))

        let window = WatchHomeWindow.window(summary: chunk, homeStays: [home], otherStays: [office], route: [], latestReadingAtHome: false)
        XCTAssertEqual(window, TimeSpan(start: chunk.start, end: home.end))

        // 집 체류와 30초만 겹치면 집으로 보지 않는다.
        let brush = TimeSpan(start: home.end.addingTimeInterval(-30), end: home.end.addingTimeInterval(600))
        XCTAssertNil(WatchHomeWindow.window(summary: brush, homeStays: [home], otherStays: [], route: [], latestReadingAtHome: false))
        // 시계 위치가 모두 집 밖이면 휴대폰 최근 위치가 집이어도 집이 아니다.
        XCTAssertNil(WatchHomeWindow.window(summary: chunk, homeStays: [], otherStays: [], route: [(chunk.start, false)], latestReadingAtHome: true))
        // 휴대폰 최근 위치만 집이면 묶음 안의 다른 곳 체류 뒤만 집이다.
        let errand = TimeSpan(start: base.addingTimeInterval(30 * 60), end: base.addingTimeInterval(50 * 60))
        XCTAssertEqual(
            WatchHomeWindow.window(summary: chunk, homeStays: [], otherStays: [errand], route: [], latestReadingAtHome: true),
            TimeSpan(start: errand.end, end: chunk.end)
        )
        XCTAssertNil(WatchHomeWindow.window(summary: chunk, homeStays: [], otherStays: [office], route: [], latestReadingAtHome: true))
    }

    func testAmbientHouseworkIsClippedToTheHomeWindow() {
        let base = makeDate(2026, 11, 19, 9)
        let busy: [(WatchBehaviorKind, TimeInterval, TimeInterval, [String])] = [
            (.walking, 0, 120, []), (.unknown, 120, 420, [WatchBehaviorClassifier.irregularMotionEvidence]), (.stationary, 420, 600, []),
        ]
        let summary = ambientSummary(
            sessionID: UUID(), sequence: 1, start: base.addingTimeInterval(24 * 60), standardDeviation: 0.07, segments: busy
        )
        let unclipped = AppleWatchSensorActivityEngine.upserting(summary, into: [], linkedPlan: nil, atHome: true)
        XCTAssertEqual(unclipped.first?.endedAt, summary.endedAt, "창이 없으면 묶음 전체")
        let window = TimeSpan(start: summary.startedAt, end: base.addingTimeInterval(31 * 60))
        let actuals = AppleWatchSensorActivityEngine.upserting(
            summary, into: [], linkedPlan: nil, atHome: true, homeWindow: window
        )
        let housework = actuals.filter { $0.behavior == WatchBehaviorKind.housework.rawValue }
        XCTAssertEqual(housework.count, 1)
        XCTAssertEqual(housework.first?.startedAt, window.start)
        XCTAssertEqual(housework.first?.endedAt, window.end, "집을 나선 09:31에서 끝난다")
    }

    func testStoredHouseworkIsTrimmedAwayFromRidesAndOtherPlaces() {
        let base = makeDate(2026, 11, 19, 9)
        let stored = ActualRecord(
            id: UUID(), planID: nil, routineID: nil, title: "집안일", categoryID: "activity",
            startedAt: base.addingTimeInterval(24 * 60), endedAt: base.addingTimeInterval(77 * 60),
            source: .appleWatch, confidence: .high, createdAt: base,
            behavior: WatchBehaviorKind.housework.rawValue, evidence: [], sensorChunkID: UUID(), modelVersion: "watch-har-v3"
        )
        let ride = TimeSpan(start: base.addingTimeInterval(28 * 60), end: base.addingTimeInterval(69 * 60))
        let office = TimeSpan(start: base.addingTimeInterval(68 * 60), end: base.addingTimeInterval(160 * 60))
        let trimmed = WatchHomeWindow.trimmingAwayFromHome([stored], away: [office, ride], asOf: base.addingTimeInterval(86_400))
        XCTAssertEqual(trimmed.count, 1)
        XCTAssertEqual(trimmed.first?.endedAt, ride.start)

        // 회사 체류 안에 통째로 든 집안일은 지운다(11/19 12:23 회사).
        var atOffice = stored
        atOffice.startedAt = office.start.addingTimeInterval(600)
        atOffice.endedAt = office.start.addingTimeInterval(900)
        XCTAssertTrue(WatchHomeWindow.trimmingAwayFromHome([atOffice], away: [office], asOf: base.addingTimeInterval(86_400)).isEmpty)

        // 사용자가 고친 기록은 그대로 둔다.
        var owned = atOffice
        owned.manuallyCorrected = true
        XCTAssertEqual(WatchHomeWindow.trimmingAwayFromHome([owned], away: [office], asOf: base.addingTimeInterval(86_400)), [owned])
    }

    // MARK: - WSN1112A01 평상시 묶음 → 집 안 활동

    private func ambientSummary(
        sessionID: UUID,
        sequence: Int,
        start: Date,
        duration: TimeInterval = 600,
        standardDeviation: Double,
        segments: [(WatchBehaviorKind, TimeInterval, TimeInterval, [String])] = []
    ) -> TaptionWatchSensorSummary {
        TaptionWatchSensorSummary(
            sessionID: sessionID,
            sequence: sequence,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: start,
            endedAt: start.addingTimeInterval(duration),
            isFinal: false,
            accelerometerSampleCount: Int(duration * 12.5),
            accelerometerAverageG: nil,
            peakAccelerationG: 1.2,
            accelerometerStandardDeviationG: standardDeviation,
            accelerometerMeanJerkGPerSecond: 0.2,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: nil,
            distanceMeters: nil,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: nil,
            averageHeartRate: nil,
            maximumHeartRate: nil,
            activeEnergyKilocalories: nil,
            behavior: .unknown,
            behaviorConfidenceScore: 0.4,
            behaviorEvidence: [],
            behaviorModelVersion: WatchBehaviorClassifier.rulesVersion,
            behaviorSegments: segments.map { kind, from, to, evidence in
                WatchBehaviorSegment(
                    startedAt: start.addingTimeInterval(from),
                    endedAt: start.addingTimeInterval(to),
                    behavior: kind,
                    confidenceScore: 0.6,
                    evidence: evidence,
                    modelVersion: WatchBehaviorClassifier.rulesVersion
                )
            },
            isAmbient: true
        )
    }

    private func applyingAmbient(
        _ summaries: [TaptionWatchSensorSummary],
        to existing: [ActualRecord] = []
    ) -> [ActualRecord] {
        summaries.reduce(existing) { actuals, summary in
            AppleWatchSensorActivityEngine.upserting(
                summary, into: actuals, linkedPlan: nil, atHome: true
            )
        }
    }

    /// 묶음이 건드릴 수 있는 기록만 떼어 반영해도 전체 기록에 반영한 것과 결과가 같다(PRF1211A02).
    func testWatchSummariesAppliedToTheirScopeMatchApplyingToEverything() {
        let base = makeDate(2026, 11, 6, 9)
        let sessionID = UUID()
        let busy: [(WatchBehaviorKind, TimeInterval, TimeInterval, [String])] = [
            (.walking, 0, 120, []), (.unknown, 120, 420, [WatchBehaviorClassifier.irregularMotionEvidence]), (.stationary, 420, 600, []),
        ]
        let summaries = [
            ambientSummary(sessionID: sessionID, sequence: 1, start: base, standardDeviation: 0.07, segments: busy),
            ambientSummary(sessionID: sessionID, sequence: 601, start: base.addingTimeInterval(600), standardDeviation: 0.08, segments: busy),
            ambientSummary(sessionID: sessionID, sequence: 100_001, start: base.addingTimeInterval(28 * 3_600), standardDeviation: 0.06, segments: busy),
        ]
        // 한 달 전의 무관한 기록 둘, 예전 방식의 세션 통짜 기록(먼 과거, id가 세션 id), 같은 세션의 옛 조각.
        let far = base.addingTimeInterval(-30 * 86_400)
        let existing = [
            ActualRecord(planID: nil, title: "업무", categoryID: "work", startedAt: far, endedAt: far.addingTimeInterval(3_600), source: .location),
            ActualRecord(planID: nil, title: "걷기", categoryID: "movement", startedAt: far.addingTimeInterval(7_200), endedAt: far.addingTimeInterval(9_000), source: .appleWatch),
            ActualRecord(id: sessionID, planID: nil, title: "집안일", categoryID: "activity", startedAt: far, endedAt: base, source: .appleWatch, sensorChunkID: sessionID),
            ActualRecord(planID: nil, title: "집안일", categoryID: "activity", startedAt: far.addingTimeInterval(86_400), endedAt: far.addingTimeInterval(90_000), source: .appleWatch, behavior: WatchBehaviorKind.housework.rawValue, sensorChunkID: sessionID),
        ]
        let whole = applyingAmbient(summaries, to: existing)

        let scope = WatchSummaryScope(summaries)
        let scoped = existing.filter { !scope.contains($0) } + applyingAmbient(summaries, to: existing.filter(scope.contains))

        func key(_ record: ActualRecord) -> String { "\(record.id)|\(record.startedAt.timeIntervalSince1970)|\(record.endedAt?.timeIntervalSince1970 ?? -1)|\(record.behavior ?? "")" }
        XCTAssertEqual(Set(scoped.map(key)), Set(whole.map(key)))
        XCTAssertEqual(scoped.count, whole.count)
        XCTAssertEqual(existing.filter { !scope.contains($0) }.count, 2)
    }

    func testAmbientSessionSpanningDaysDoesNotBecomeOneHouseworkRecord() {
        // 실제 기록: 세션 하나가 4.3일 동안 「집안일」 기록 하나로 이어졌다.
        let base = makeDate(2026, 11, 6, 9)
        let sessionID = UUID()
        let irregular = [WatchBehaviorClassifier.irregularMotionEvidence]
        let busy: [(WatchBehaviorKind, TimeInterval, TimeInterval, [String])] = [
            (.walking, 0, 120, []), (.unknown, 120, 420, irregular), (.stationary, 420, 600, []),
        ]
        let quiet: [(WatchBehaviorKind, TimeInterval, TimeInterval, [String])] = [
            (.stationary, 0, 600, []),
        ]
        let walk: [(WatchBehaviorKind, TimeInterval, TimeInterval, [String])] = [
            (.walking, 0, 560, []), (.stationary, 560, 600, []),
        ]
        let hour: TimeInterval = 3_600
        let summaries = [
            ambientSummary(sessionID: sessionID, sequence: 1, start: base, standardDeviation: 0.07, segments: busy),
            ambientSummary(sessionID: sessionID, sequence: 601, start: base.addingTimeInterval(600), standardDeviation: 0.08, segments: busy),
            // 예전 기준(0.018g)으로는 움직임이었던 조용한 묶음.
            ambientSummary(sessionID: sessionID, sequence: 1_201, start: base.addingTimeInterval(1_200), standardDeviation: 0.021, segments: quiet),
            ambientSummary(sessionID: sessionID, sequence: 7_201, start: base.addingTimeInterval(2 * hour), standardDeviation: 0.15, segments: walk),
            ambientSummary(sessionID: sessionID, sequence: 100_001, start: base.addingTimeInterval(28 * hour), standardDeviation: 0.06, segments: busy),
        ]

        let actuals = applyingAmbient(summaries)

        XCTAssertEqual(actuals.count, 2)
        XCTAssertEqual(actuals[0].startedAt, base)
        XCTAssertEqual(actuals[0].endedAt, base.addingTimeInterval(1_200))
        XCTAssertEqual(actuals[1].startedAt, base.addingTimeInterval(28 * hour))
        XCTAssertTrue(actuals.allSatisfy { $0.behavior == WatchBehaviorKind.housework.rawValue })
        XCTAssertTrue(actuals.allSatisfy { $0.id != sessionID && $0.sensorChunkID == sessionID })
        XCTAssertTrue(actuals[0].evidence.contains("가속도 변동 0.080g"))
        XCTAssertTrue(actuals[0].evidence.contains("걸음 창 20%"))
        XCTAssertTrue(actuals[0].evidence.contains("손동작 창 50%"))
        XCTAssertFalse(actuals[0].evidence.contains("저진동"))

        // 같은 묶음을 다시 받아도 기록이 늘지 않는다.
        XCTAssertEqual(applyingAmbient(summaries, to: actuals), actuals)
    }

    func testAmbientSummaryRemovesLegacySessionWideRecordButKeepsUserEdit() {
        let base = makeDate(2026, 11, 10, 20)
        let sessionID = UUID()
        let legacy = ActualRecord(
            id: sessionID,
            planID: nil,
            title: "집안일",
            categoryID: "activity",
            startedAt: base.addingTimeInterval(-4 * 86_400),
            endedAt: base,
            source: .appleWatch,
            confidence: .high,
            behavior: WatchBehaviorKind.housework.rawValue,
            evidence: ["저진동", "속도·케이던스 달리기 범위"],
            sensorChunkID: sessionID,
            modelVersion: "watch-har-v2",
            isClassificationLocked: true
        )
        let quiet = ambientSummary(
            sessionID: sessionID, sequence: 9, start: base, standardDeviation: 0.01,
            segments: [(.stationary, 0, 600, [])]
        )
        XCTAssertTrue(applyingAmbient([quiet], to: [legacy]).isEmpty)

        var edited = legacy
        edited.manuallyCorrected = true
        XCTAssertEqual(applyingAmbient([quiet], to: [edited]), [edited])
    }

    func testHealthKitSleepDoesNotInheritLockedHouseworkClassification() {
        let base = makeDate(2026, 11, 10, 1)
        let span = TimeSpan(start: base.addingTimeInterval(-3_600), end: base.addingTimeInterval(8 * 3_600))
        let sleep = ActualRecord(
            planID: nil,
            title: "수면",
            categoryID: "sleep",
            startedAt: base,
            endedAt: base.addingTimeInterval(5 * 3_600),
            source: .appleWatch,
            confidence: .high,
            behavior: WatchBehaviorKind.sleep.rawValue,
            evidence: ["HealthKit 수면 기록"],
            modelVersion: "healthkit-sleep-v1"
        )
        let lockedHousework = ActualRecord(
            planID: nil,
            title: "집안일",
            categoryID: "activity",
            startedAt: base.addingTimeInterval(-3_600),
            endedAt: base.addingTimeInterval(8 * 3_600),
            source: .appleWatch,
            confidence: .high,
            behavior: WatchBehaviorKind.housework.rawValue,
            modelVersion: "watch-har-v2",
            isClassificationLocked: true
        )
        let merged = ActivityClassificationLockEngine.mergingLockedClassifications(
            existing: [lockedHousework], fresh: [sleep], inside: span
        )
        XCTAssertEqual(merged.first { $0.id == sleep.id }?.categoryID, "sleep")
        XCTAssertEqual(merged.first { $0.id == sleep.id }?.behavior, WatchBehaviorKind.sleep.rawValue)

        // 사용자가 고친 분류는 그대로 물려받는다.
        var userNap = lockedHousework
        userNap.title = "독서"
        userNap.manuallyCorrected = true
        let kept = ActivityClassificationLockEngine.mergingLockedClassifications(
            existing: [userNap], fresh: [sleep], inside: span
        )
        XCTAssertEqual(kept.first { $0.id == sleep.id }?.title, "독서")
    }

    func testSparseAmbientArchiveDoesNotOverrideWatchWindowVerdict() {
        // 평상시 보관 표본은 5초에 하나라 2.56초 창을 다시 만들 수 없다.
        let base = makeDate(2026, 11, 10, 20)
        let sessionID = UUID()
        var summary = ambientSummary(
            sessionID: sessionID, sequence: 1, start: base, standardDeviation: 0.12,
            segments: [(.walking, 0, 600, [])]
        )
        summary.behavior = .walking
        summary.behaviorConfidenceScore = 0.79
        let samples = (0..<120).map { index in
            TaptionWatchAccelerationSample(
                capturedAt: base.addingTimeInterval(Double(index) * 5),
                acceleration: TaptionWatchSensorVector3(x: 0, y: 0, z: 1),
                sessionID: sessionID,
                sequence: index * 5 + 1,
                isAmbient: true
            )
        }
        let chunk = TaptionWatchAccelerationChunk(
            sessionID: sessionID,
            sequence: 1,
            startedAt: base,
            endedAt: base.addingTimeInterval(600),
            samples: samples
        )

        let replayed = WatchActivityRawReplayEngine.replaying(summaries: [summary], chunks: [chunk])

        XCTAssertEqual(replayed.first?.behavior, .walking)
        XCTAssertEqual(replayed.first?.behaviorConfidenceScore, 0.79)
        XCTAssertEqual(replayed.first?.behaviorModelVersion, WatchBehaviorClassifier.rulesVersion)
        XCTAssertEqual(replayed.first?.behaviorSegments, summary.behaviorSegments)
        XCTAssertTrue(replayed.first?.behaviorEvidence?.contains("raw 표본 120개 (창 재생성 불가)") == true)
    }

    // MARK: - WSN1112A02 HealthKit 심박·걸음, 기기 이름 가리기

    private func healthSample(
        _ type: String, _ value: Double, at start: Date, length: TimeInterval = 0,
        product: String? = "Watch7,1", bundle: String = "com.apple.health"
    ) -> HealthKitSampleRecord {
        HealthKitSampleRecord(
            uuid: UUID(), typeIdentifier: type, startDate: start,
            endDate: start.addingTimeInterval(length), numericValue: value,
            sourceBundleIdentifier: bundle, sourceProductType: product
        )
    }

    func testWatchChunkVitalsUseWatchStepsAndRestingHeartRate() throws {
        let base = makeDate(2026, 11, 10, 20)
        let span = TimeSpan(start: base, end: base.addingTimeInterval(600))
        var records = (0..<24).map {
            healthSample("HKQuantityTypeIdentifierHeartRate", 58 + Double($0 % 6) * 4,
                         at: base.addingTimeInterval(-Double($0 + 1) * 600))
        }
        records += [100, 104, 96].enumerated().map {
            healthSample("HKQuantityTypeIdentifierHeartRate", $0.element,
                         at: base.addingTimeInterval(Double($0.offset) * 200 + 10))
        }
        // Watch 300걸음(5분, 절반만 묶음에 겹침)과 iPhone 500걸음(같은 걸음을 따로 적은 것).
        records.append(healthSample("HKQuantityTypeIdentifierStepCount", 300,
                                    at: base.addingTimeInterval(-150), length: 300))
        records.append(healthSample("HKQuantityTypeIdentifierStepCount", 500,
                                    at: base, length: 600, product: "iPhone17,1"))

        let vitals = try XCTUnwrap(WatchChunkVitals.measured(in: span, records: records))

        XCTAssertEqual(try XCTUnwrap(vitals.averageHeartRate), 100, accuracy: 0.001)
        XCTAssertEqual(vitals.heartRateSampleCount, 3)
        XCTAssertEqual(try XCTUnwrap(vitals.restingHeartRate), 62, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(vitals.stepsPerMinute), 15, accuracy: 0.001)
        XCTAssertFalse(vitals.isExerciseLevel)
        XCTAssertNil(WatchChunkVitals.measured(in: span, records: []))
    }

    func testHealthKitStepsAndHeartRateRefineAmbientHomeActivity() {
        let base = makeDate(2026, 11, 10, 20)
        let sessionID = UUID()
        let irregular = [WatchBehaviorClassifier.irregularMotionEvidence]
        let busy = ambientSummary(
            sessionID: sessionID, sequence: 1, start: base, standardDeviation: 0.09,
            segments: [(.unknown, 0, 400, irregular), (.stationary, 400, 600, [])]
        )
        func apply(_ vitals: WatchChunkVitals?) -> [ActualRecord] {
            AppleWatchSensorActivityEngine.upserting(
                busy, into: [], linkedPlan: nil, atHome: true, vitals: vitals
            )
        }

        // 건강 자료가 없으면 가속도만으로 집안일.
        XCTAssertEqual(apply(nil).first?.behavior, WatchBehaviorKind.housework.rawValue)

        // 걸음이 분당 80이면 걷던 시간이라 집안일을 만들지 않는다.
        XCTAssertTrue(apply(WatchChunkVitals(stepsPerMinute: 80)).isEmpty)

        // 심박이 평소보다 뚜렷이 높으면 운동, 근거에 값이 남는다.
        let workout = apply(WatchChunkVitals(
            averageHeartRate: 134, heartRateSampleCount: 4, restingHeartRate: 62, stepsPerMinute: 8
        ))
        XCTAssertEqual(workout.first?.behavior, WatchBehaviorKind.exercise.rawValue)
        XCTAssertEqual(workout.first?.title, "운동")
        XCTAssertTrue(workout.first?.evidence.contains("심박 평균 134bpm(표본 4개)") == true)
        XCTAssertTrue(workout.first?.evidence.contains("평소 낮은 심박 62bpm") == true)
        XCTAssertTrue(workout.first?.evidence.contains("걸음 분당 8") == true)

        // 조금 높은 심박은 집안일 그대로.
        let chores = apply(WatchChunkVitals(
            averageHeartRate: 98, heartRateSampleCount: 3, restingHeartRate: 62, stepsPerMinute: 12
        ))
        XCTAssertEqual(chores.first?.behavior, WatchBehaviorKind.housework.rawValue)
        // 평소 심박을 모르면 높은 심박만으로 운동이라 하지 않는다.
        let unknownBaseline = apply(WatchChunkVitals(averageHeartRate: 134, heartRateSampleCount: 4))
        XCTAssertEqual(unknownBaseline.first?.behavior, WatchBehaviorKind.housework.rawValue)
    }

    func testHealthSourceNamesKeepOnlyDeviceKind() {
        XCTAssertEqual(HealthSourcePrivacy.label("홍길동의 Apple\u{00A0}Watch"), "Apple Watch")
        XCTAssertEqual(HealthSourcePrivacy.label("Gildong’s iPhone"), "iPhone")
        XCTAssertEqual(HealthSourcePrivacy.label("홍길동의 반지"), "건강 앱")
        XCTAssertEqual(HealthSourcePrivacy.label("AutoSleep"), "AutoSleep")

        let sanitized = HealthSourcePrivacy.sanitized([
            "HealthKit 수면 기록",
            "홍길동의 Apple\u{00A0}Watch",
            "sources=홍길동의 Apple Watch,홍길동의 iPhone",
            "Apple Watch + iPhone 조합",
            "자주가는 곳: 집",
        ])
        XCTAssertEqual(sanitized, [
            "HealthKit 수면 기록",
            "Apple Watch",
            "sources=Apple Watch,iPhone",
            "Apple Watch + iPhone 조합",
            "자주가는 곳: 집",
        ])
        XCTAssertFalse(sanitized.joined().contains("홍길동"))
    }

    func testWatchAsksAboutShowerFromHomeWaterLockAndMotion() throws {
        let base = makeDate(2026, 8, 9, 7)
        let summary = TaptionWatchSensorSummary(
            sessionID: UUID(),
            sequence: 1,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: base,
            endedAt: base.addingTimeInterval(2 * 60),
            isFinal: true,
            accelerometerSampleCount: 1_500,
            accelerometerAverageG: nil,
            peakAccelerationG: 1.3,
            accelerometerStandardDeviationG: 0.08,
            accelerometerMeanJerkGPerSecond: 0.2,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: 1.2,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: 0,
            distanceMeters: nil,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: nil,
            averageHeartRate: 82,
            maximumHeartRate: nil,
            activeEnergyKilocalories: nil,
            behavior: .housework,
            behaviorConfidenceScore: 0.62,
            behaviorEvidence: ["손목 움직임"],
            behaviorModelVersion: WatchBehaviorClassifier.rulesVersion,
            isAmbient: true,
            waterLockEnabled: true
        )

        let resolution = WatchActivityPersonalizationEngine.resolve(
            summary,
            atHome: true,
            learnedSamples: [],
            now: base.addingTimeInterval(2 * 60)
        )
        let suggestion = try XCTUnwrap(resolution.suggestion)
        XCTAssertNil(resolution.learnedBehavior)
        XCTAssertEqual(suggestion.proposedBehavior, .showering)
        XCTAssertTrue(suggestion.alternativeBehaviors.contains(.housework))
        XCTAssertTrue(suggestion.evidence.contains("Water Lock 켜짐"))
    }

    func testThreeMatchingWatchConfirmationsEnableAutomaticClassification()
        throws {
        let pattern = WatchActivityPattern(
            duration: 120,
            accelerationVariationG: 0.08,
            jerkGPerSecond: 0.2,
            peakRotationRate: 1.2,
            stepsPerMinute: 0,
            averageHeartRate: 82,
            atHome: true,
            waterLockEnabled: true,
            observedBehavior: .housework
        )
        let samples = (0..<3).map { index in
            WatchActivityPatternSample(
                capturedAt: makeDate(2026, 8, 6 + index, 7),
                pattern: pattern,
                label: .showering
            )
        }

        let learned = try XCTUnwrap(
            WatchActivityPersonalizationEngine.learnedBehavior(
                for: pattern,
                samples: samples
            )
        )
        XCTAssertEqual(learned.kind, .showering)
        XCTAssertGreaterThanOrEqual(learned.confidenceScore, 0.8)
        XCTAssertTrue(learned.evidence.first?.contains("3회") == true)
    }

    func testWatchConfirmationUsesOnlyPredefinedActivities() {
        let choices = WatchBehaviorKind.confirmationChoices

        XCTAssertFalse(choices.isEmpty)
        XCTAssertFalse(choices.contains(.unknown))
        XCTAssertEqual(Set(choices).count, choices.count)
        XCTAssertTrue(choices.contains(.showering))
        XCTAssertTrue(choices.contains(.housework))
    }

    func testRecentWatchContactOverridesTransientInstallationFlag() {
        let now = makeDate(2026, 8, 9, 22, 0)
        XCTAssertEqual(
            AppleWatchConnectionPolicy.state(
                isSupported: true,
                isPaired: true,
                isWatchAppInstalled: false,
                isReachable: false,
                lastContactAt: now.addingTimeInterval(-60),
                now: now
            ),
            .background
        )
        XCTAssertEqual(
            AppleWatchConnectionPolicy.state(
                isSupported: true,
                isPaired: true,
                isWatchAppInstalled: false,
                isReachable: false,
                lastContactAt: now.addingTimeInterval(-31 * 60),
                now: now
            ),
            .appNotInstalled
        )
    }

    func testStationaryContextUsesWatchRawMotionForPlaceDetails() {
        let start = makeDate(2026, 8, 4, 10, 0)
        let end = start.addingTimeInterval(2 * hour)
        let readings = [
            makeContextReading(at: start, flat: true),
            makeContextReading(at: start.addingTimeInterval(hour), flat: true),
            makeContextReading(at: start.addingTimeInterval(90 * 60), flat: true),
        ]
        let sessionID = UUID()
        let rawSamples = makeWatchRawSamples(
            start: start,
            sessionID: sessionID,
            count: 12
        )
        let typing = makeWatchSummary(
            start: start,
            duration: end.timeIntervalSince(start),
            sessionID: sessionID,
            behavior: .typing
        )

        let home = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .home,
                readings: readings,
                watchSummaries: [typing],
                // 집안일은 손목 움직임이 5분 넘게 이어져야 한다(HSW1114A01).
                watchAccelerationSamples: makeWatchRawSamples(start: start, values: (0..<40).map { $0.isMultiple(of: 2) ? 0 : 0.08 }),
                calendar: utcCalendar,
                now: end.addingTimeInterval(hour)
            )
        )
        XCTAssertEqual(home.kind, .housework)
        XCTAssertTrue(
            home.evidence.contains("집에서 Apple Watch 가속도·손목 움직임")
        )

        let company = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .company,
                readings: readings,
                watchSummaries: [typing],
                watchAccelerationSamples: rawSamples,
                calendar: utcCalendar,
                now: end.addingTimeInterval(hour)
            )
        )
        XCTAssertEqual(company.kind, .work)
        XCTAssertTrue(
            company.evidence.contains("회사에서 Apple Watch 타이핑 감지")
        )

        let restaurant = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .restaurant,
                readings: readings,
                watchSummaries: [
                    makeWatchSummary(
                        start: start,
                        duration: end.timeIntervalSince(start),
                        sessionID: sessionID,
                        behavior: .eating
                    )
                ],
                watchAccelerationSamples: rawSamples,
                calendar: utcCalendar,
                now: end.addingTimeInterval(hour)
            )
        )
        XCTAssertEqual(restaurant.kind, .mealPlace)
        XCTAssertTrue(
            restaurant.evidence.contains("식당에서 Apple Watch 식사 감지")
        )

        let summaryOnly = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .home,
                readings: readings,
                watchSummaries: [typing],
                calendar: utcCalendar,
                now: end.addingTimeInterval(hour)
            )
        )
        XCTAssertEqual(summaryOnly.kind, .homeRest)
    }

    func testWatchRawReplayRecomputesOnlyWhenRawChunkExists() {
        let start = makeDate(2026, 8, 4, 10, 0)
        let sessionID = UUID()
        let summary = makeWatchSummary(
            start: start,
            duration: 30,
            sessionID: sessionID,
            behavior: .automotive
        )
        let legacy = WatchActivityRawReplayEngine.replaying(
            summaries: [summary],
            chunks: []
        )
        XCTAssertEqual(legacy.first?.behavior, .automotive)
        XCTAssertEqual(
            legacy.first?.behaviorModelVersion,
            WatchBehaviorClassifier.rulesVersion
        )

        let samples = makeWatchRawSamples(
            start: start,
            sessionID: sessionID,
            count: 65
        )
        let chunk = TaptionWatchAccelerationChunk(
            sessionID: sessionID,
            sequence: 1,
            startedAt: start,
            endedAt: start.addingTimeInterval(30),
            samples: samples
        )
        let replayed = WatchActivityRawReplayEngine.replaying(
            summaries: [summary],
            chunks: [chunk]
        ).first

        XCTAssertEqual(
            replayed?.behaviorModelVersion,
            WatchActivityRawReplayEngine.modelVersion
        )
        XCTAssertTrue(replayed?.behaviorEvidence?.contains("Apple Watch raw 재생성") == true)
        XCTAssertTrue(
            WatchActivityRawReplayEngine.hasRawEvidence(
                for: summary,
                in: [chunk]
            )
        )
    }

    func testStationaryContextUsesWatchRawMotionForHomeHousework() {
        let start = makeDate(2026, 8, 8, 14, 0)
        let end = start.addingTimeInterval(hour)
        // 표본 네 개(40초)의 손목 움직임만으로는 집안일이 아니다(HSW1114A01).
        let brief = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .home,
                readings: [makeContextReading(at: start, flat: true), makeContextReading(at: start.addingTimeInterval(20 * 60), flat: true),
                           makeContextReading(at: start.addingTimeInterval(40 * 60), flat: true)],
                watchAccelerationSamples: makeWatchRawSamples(start: start, values: [0, 0.08, 0, 0.08]),
                calendar: utcCalendar,
                now: end
            )
        )
        XCTAssertNotEqual(brief.kind, .housework)
        let inference = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .home,
                readings: [
                    makeContextReading(at: start, flat: true),
                    makeContextReading(
                        at: start.addingTimeInterval(20 * 60),
                        flat: true
                    ),
                    makeContextReading(
                        at: start.addingTimeInterval(40 * 60),
                        flat: true
                    ),
                ],
                watchAccelerationSamples: makeWatchRawSamples(
                    start: start,
                    values: (0..<40).map { $0.isMultiple(of: 2) ? 0 : 0.08 }
                ),
                calendar: utcCalendar,
                now: end
            )
        )

        XCTAssertEqual(inference.kind, .housework)
        XCTAssertTrue(
            inference.evidence.contains("집에서 Apple Watch 가속도·손목 움직임")
        )
    }

    func testStationaryContextAddsWatchEvidenceAtCompanyAndRestaurant() {
        let start = makeDate(2026, 8, 8, 14, 0)
        let end = start.addingTimeInterval(hour)
        let samples = makeWatchRawSamples(
            start: start,
            values: [0, 0.08, 0, 0.08]
        )
        let company = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .company,
                watchAccelerationSamples: samples,
                calendar: utcCalendar,
                now: end
            )
        )
        let restaurant = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .restaurant,
                watchAccelerationSamples: samples,
                calendar: utcCalendar,
                now: end
            )
        )

        XCTAssertEqual(company.kind, .work)
        XCTAssertTrue(
            company.evidence.contains("회사에서 Apple Watch 손목 활동")
        )
        XCTAssertEqual(restaurant.kind, .mealPlace)
        XCTAssertTrue(
            restaurant.evidence.contains("식당에서 Apple Watch 손목 활동")
        )
    }

    func testStationaryContextTravelWinsOverWatchFineDetail() {
        let start = makeDate(2026, 8, 8, 14, 0)
        let end = start.addingTimeInterval(hour)
        let travel = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: start.addingTimeInterval(20 * 60),
                end: start.addingTimeInterval(30 * 60)
            ),
            distanceMeters: 500,
            confidence: .medium,
            evidence: ["이동"]
        )
        let inference = StationaryContextClassifier().classify(
            StationaryContextInput(
                stay: makeContextStay(start: start, end: end),
                placeKind: .home,
                travel: [travel],
                watchAccelerationSamples: makeWatchRawSamples(
                    start: start,
                    values: [0, 0.08, 0, 0.08]
                ),
                calendar: utcCalendar,
                now: end
            )
        )

        XCTAssertNotEqual(inference.kind, .housework)
    }

    func testWatchWalkingWorkoutIsExerciseWithWalkingActivity() throws {
        let day = dayPhaseDay()
        let span = TimeSpan(
            start: day.start.addingTimeInterval(18 * hour),
            end: day.start.addingTimeInterval(19 * hour)
        )
        let workout = ActualRecord(
            planID: nil,
            title: "걷기",
            categoryID: "exercise",
            startedAt: span.start,
            endedAt: span.end,
            source: .appleWatch,
            behavior: WatchBehaviorKind.exercise.rawValue,
            evidence: [AutomaticRecordTimelineEngine.healthWorkoutEvidence]
        )
        let travel = TravelSegment(
            mode: .walking,
            span: span,
            distanceMeters: 5_600,
            confidence: .high,
            evidence: ["Apple Watch 운동 경로"]
        )

        let displayed = MovementDisplayEngine.reviewActuals(
            [workout],
            travel: [travel],
            asOf: day.end
        )
        let walking = try XCTUnwrap(
            displayed.first {
                ActualRecordCategoryResolver.categoryID(for: $0) == "movement"
            }
        )
        XCTAssertEqual(MovementPresentation.title(for: walking), "걷기")
        XCTAssertFalse(displayed.contains { $0.id == workout.id })

        let evidence = DayPhaseEvidenceEngine.records(
            from: [workout],
            intersecting: day,
            asOf: day.end
        )
        let phases = DayPhaseEngine.phases(
            actuals: evidence,
            travel: [travel],
            stays: [],
            placeKinds: [:],
            in: day,
            asOf: day.end
        )
        XCTAssertEqual(
            phases.filter { $0.phase == .exercise }.map(\.span),
            [span]
        )
    }

    func testDiagnosticsPackageIncludesIPhoneAndWatchLogs() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let package = try TaptionPlanDiagnosticsLogPackageBuilder(
            packageDirectoryURL: root
        ).makePackage(
            summary: ["build": "47", "actuals": "12"],
            iphoneLog: "iphone-event",
            watchLog: "health snapshot ready workouts=2\nwatch-event"
        )
        let text = String(decoding: try gunzipLogForTest(Data(contentsOf: package)), as: UTF8.self)

        XCTAssertTrue(text.contains("## iphone_log"))
        XCTAssertTrue(text.contains("iphone-event"))
        XCTAssertTrue(text.contains("## apple_watch_log"))
        XCTAssertTrue(text.contains("watch-event"))
        XCTAssertFalse(text.contains("workouts=2"))
        XCTAssertTrue(text.contains("raw health values are excluded"))
    }

    func testTransitBoardingUsesAppleWatchRouteReadings() {
        let start = makeDate(2026, 8, 28, 15)
        let point = GeoPoint(
            latitude: 37.5,
            longitude: 127,
            altitude: 0,
            horizontalAccuracy: 10,
            verticalAccuracy: 10
        )
        let station = TransitBoardingPlace(
            mapKitName: "서울역",
            kind: .trainStation,
            point: point
        )
        let watchReadings = [
            transitReading(
                at: start,
                point: point,
                sourceDevice: .appleWatch
            ),
            transitReading(
                at: start.addingTimeInterval(3 * 60),
                point: point,
                sourceDevice: .appleWatch
            ),
        ]

        XCTAssertTrue(
            TransitBoardingCandidateEngine.candidates(
                readings: watchReadings,
                registeredLocations: [],
                nearbyPlaces: [station]
            ).isEmpty
        )

        let candidates = TransitBoardingCandidateEngine.candidates(
            readings: watchReadings,
            registeredLocations: [],
            nearbyPlaces: [station],
            travel: [uncertainTransitTravel(at: start)]
        )

        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.source, .mapKit)
        XCTAssertEqual(candidates.first?.kind, .trainStation)

    let watchSummaryWithoutRoutePoint = SensorReading(
        timestamp: start,
        motion: .stationary,
        gpsAvailable: false,
        sourceDevice: .appleWatch
        )
        XCTAssertTrue(
            TransitBoardingCandidateEngine.candidates(
                readings: [watchSummaryWithoutRoutePoint],
                registeredLocations: [],
                nearbyPlaces: [station]
            ).isEmpty
        )
    }

}
