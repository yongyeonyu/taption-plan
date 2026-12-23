import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

extension MapHomeView {
    var transitAnnotations: [MapHomeTransitAnnotation] {
        model.settings.userTransitLocations.compactMap { location in
            guard isValid(location.point) else { return nil }
            return MapHomeTransitAnnotation(
                id: location.id,
                name: location.name,
                kind: location.kind,
                coordinate: CLLocationCoordinate2D(
                    latitude: location.point.latitude,
                    longitude: location.point.longitude
                )
            )
        }
    }

    var transitBoardingReadings: [SensorReading] {
        Self.normalizedTransitBoardingReadings(
            stored: routeReadings, live: homeLiveRoute.readings, latest: homeLatestReading
        )
    }

    var transitBoardingCandidates: [TransitBoardingCandidate] {
        let probe = MapHomePlaybackProbe.begin("boardingCandidates"); defer { MapHomePlaybackProbe.end(probe) }
        let dayData = currentDayDataSnapshot
        let registeredLocations = model.settings.userTransitLocations
        let nearbyPlaces = nearbyTransitPlaces
        let travel = dayData?.travel ?? []
        let decisions = model.settings.transitBoardingDecisions
        let cutoff = routeOverlayCutoff
        let group = MapHomeTransitBoardingGroup(
            dayProjectionRevision: model.dayProjectionRevision,
            settingsHash: {
                var hasher = Hasher()
                hasher.combine(registeredLocations)
                hasher.combine(decisions)
                return hasher.finalize()
            }(),
            readingsRevision: transitBoardingReadingsRevision,
            nearbyPlacesRevision: nearbyTransitPlacesRevision,
            day: Calendar.autoupdatingCurrent.startOfDay(for: model.selectedDate)
        )
        let step = MapHomeTransitBoardingRefreshPolicy.cutoffBucket(cutoff)
        // 분이 바뀔 때마다 후보를 다시 찾으면 한 번에 50ms씩 메인 스레드를 막았다. 같은 묶음 안에서는 이전 값을 먼저 보여 주고
        // 새 분의 값은 뒤에서 만든다(ARC1030A01). 하루 기록 정리도 과거 날짜에서는 백그라운드로 미룬다.
        let stored = routeReadings
        let live = homeLiveRoute.readings
        let latest = homeLatestReading
        let readingsSignature = readingsSignature(sourceRevision: group.readingsRevision)
        // 진단 기록은 재생 중이 아닐 때 그 자리 계산분에만 남긴다(기록용 계산도 하루 기록을 여러 번 훑는다).
        let isPlaying = isDayPlaybackRunning
        transitBoardingDerived.onFresh = { candidates in
            // AI가 답할 수 있게 지금 묻는 후보를 알려 둔다(ACT1114A07).
            guard isHomeLive, group.day == Calendar.autoupdatingCurrent.startOfDay(for: model.selectedDate) else { return }
            AssistantBoardingCandidates.current = candidates
            guard !isPlaying else { return }
            let readings = transitBoardingReadingsMemo.value(for: readingsSignature) {
                Self.normalizedTransitBoardingReadings(stored: stored, live: live, latest: latest)
            }
            var fields = transitBoardingDiagnostics(
                readings: readings,
                registeredLocations: registeredLocations,
                nearbyPlaces: nearbyPlaces,
                travel: travel,
                through: cutoff
            )
            fields["candidate_count"] = String(candidates.count)
            fields["candidate_names"] = Array(Set(candidates.map(\.name))).sorted().joined(separator: ";")
            fields["candidate_travel_segment_count"] = String(Set(candidates.flatMap(\.travelSegmentIDs)).count)
            fields["decision_count"] = String(decisions.count)
            TaptionDiagnosticsLog.record("transit_boarding_candidates_evaluated", fields: fields)
        }
        transitBoardingDerived.onUpdate = {
            if !isDayPlaybackRunning { derivedUpdateTick &+= 1 }
        }
        // 과거 날짜는 지도 표시를 먼저 마치고 탑승 후보를 뒤에서 채운다.
        let placeholder: [TransitBoardingCandidate]? = Calendar.autoupdatingCurrent.isDateInToday(group.day) ? nil : []
        return transitBoardingDerived.value(group: group, step: step, placeholder: placeholder, onReset: {
            AssistantBoardingCandidates.current = []
        }) {
            let readings = Self.normalizedTransitBoardingReadings(stored: stored, live: live, latest: latest)
            return TransitBoardingCandidateEngine.candidates(
                readings: readings,
                registeredLocations: registeredLocations,
                nearbyPlaces: nearbyPlaces,
                travel: travel,
                decisions: decisions,
                through: cutoff
            )
        }
    }

    func refreshTransitBoardingCandidatesIfNeeded(at date: Date) -> Bool {
        guard isHomeLive else { return false }
        guard MapHomeTransitBoardingRefreshPolicy.shouldRefresh(
            lastRefresh: lastTransitBoardingLiveRefreshAt,
            at: date
        ) else { return false }
        lastTransitBoardingLiveRefreshAt = date
        transitBoardingReadingsRevision &+= 1
        return true
    }

    func transitBoardingDiagnostics(
        readings: [SensorReading],
        registeredLocations: [UserTransitLocation],
        nearbyPlaces: [TransitBoardingPlace],
        travel: [TravelSegment],
        through cutoff: Date
    ) -> [String: String] {
        // 기록마다 한 번만 훑어 센다. 조건마다 기록 배열을 걸러 복사하면 날짜를 바꿀 때마다 2ms쯤 걸렸다(PRF1213A07).
        var withPoint = 0, gpsAvailable = 0, precise = 0, usable = 0, railMatches = 0, transitMatches = 0
        var readingStationNames = Set<String>()
        for reading in readings {
            if reading.point != nil { withPoint += 1 }
            if reading.gpsAvailable { gpsAvailable += 1 }
            if reading.locationFixQuality != .approximate { precise += 1 }
            if reading.gpsAvailable,
               reading.locationFixQuality != .approximate,
               let point = reading.point,
               point.latitude.isFinite,
               point.longitude.isFinite,
               (-90...90).contains(point.latitude),
               (-180...180).contains(point.longitude),
               point.horizontalAccuracy <= 0 || point.horizontalAccuracy <= 200 {
                usable += 1
            }
            if reading.matchesRailRoute { railMatches += 1 }
            if reading.matchesPublicTransitRoute { transitMatches += 1 }
            if let name = reading.nearbyStationName { readingStationNames.insert(name) }
        }
        let poweredModes: Set<TravelMode> = [
            .bus, .subway, .taxi, .car, .train, .airplane, .ship,
        ]
        let poweredTravel = travel.filter {
            poweredModes.contains($0.mode)
        }
        let stationNames = Array(Set(
            (registeredLocations.map(\.name)
                + nearbyPlaces.map(\.name)
                + readingStationNames)
                .map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .filter { !$0.isEmpty }
        )).sorted().joined(separator: ";")
        return [
            "cutoff": String(cutoff.timeIntervalSince1970),
            "readings": String(readings.count),
            "readings_with_point": String(withPoint),
            "readings_gps_available": String(gpsAvailable),
            "readings_precise": String(precise),
            "readings_usable": String(usable),
            "registered_transit_places": String(registeredLocations.count),
            "nearby_transit_places": String(nearbyPlaces.count),
            "transit_place_names": stationNames,
            "travel_segments": String(travel.count),
            "travel_powered_segments": String(poweredTravel.count),
            "travel_unconfirmed_powered_segments": String(
                poweredTravel.filter { !$0.isConfirmed }.count
            ),
            "travel_mode_counts": transitModeCounts(travel.map(\.mode)),
            "reading_station_name_count": String(readingStationNames.count),
            "reading_rail_match_count": String(railMatches),
            "reading_transit_match_count": String(transitMatches),
        ]
    }

    func transitModeCounts(_ modes: [TravelMode]) -> String {
        let counts = Dictionary(grouping: modes, by: { $0 })
        return TravelMode.allCases.compactMap { mode in
            guard let count = counts[mode]?.count else { return nil }
            return "\(mode.rawValue)=\(count)"
        }.joined(separator: ",")
    }

    var visibleExpectedRouteOverlays: [MapHomeExpectedRouteOverlay] {
        guard Calendar.autoupdatingCurrent.isDateInToday(model.selectedDate) else { return [] }
        let cutoff = routeOverlayCutoff
        return mapRenderCache.visibleExpectedRoutes(cutoff: cutoff) {
            expectedRouteOverlays.compactMap {
                $0.visible(through: cutoff)
            }
        }.filter { visible in
            !hasRouteDecision(predictedRoute(for: expectedRouteOverlays.first { $0.id == visible.id } ?? visible))
        }
    }

    func currentExpectedRouteInputKey() -> MapHomeExpectedRouteInputKey {
        let calendar = Calendar.autoupdatingCurrent
        let selectedDay = calendar.startOfDay(for: model.selectedDate)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: selectedDay)
            ?? selectedDay.addingTimeInterval(24 * 60 * 60)
        let dayData = currentDayDataSnapshot
        let liveReadings = homeLiveRoute.readings
        let latestReading = homeLatestReading
        return MapHomeExpectedRouteInputKey(
            selectedDay: selectedDay,
            dayEnd: dayEnd,
            dayProjectionRevision: model.dayProjectionRevision,
            daySourceRevision: dayData?.sourceRevision,
            daySourceUpdatedAt: dayData?.sourceUpdatedAt,
            daySourceFingerprint: dayData?.sourceFingerprint,
            isPreview: dayDataIsPreview,
            readingsPreparationID: routeReadingsPreparationGeneration.currentID,
            normalizedReadings: MapHomeDayCacheReadingsFingerprint(
                readings: normalizedRouteReadings
            ),
            normalizedLastRouteInputSignature:
                MapHomeRouteReadingsPreparation.latestRouteInputSignature(
                    normalizedRouteReadings.last
                ),
            liveReadings: MapHomeDayCacheReadingsFingerprint(
                readings: liveReadings
            ),
            liveLastUpdatedAt: homeLiveRoute.lastUpdatedAt,
            liveLastRouteInputSignature:
                MapHomeRouteReadingsPreparation.latestRouteInputSignature(
                    liveReadings.last
                ),
            latestRouteInputSignature:
                MapHomeRouteReadingsPreparation.latestRouteInputSignature(
                    latestReading
                )
        )
    }

    func isCurrentExpectedRouteRefresh(
        generation: UInt64,
        inputKey: MapHomeExpectedRouteInputKey
    ) -> Bool {
        !Task.isCancelled
            && isHomeLive
            && generation == expectedRouteRefreshGeneration
            && inputKey == currentExpectedRouteInputKey()
    }

    func refreshExpectedRouteOverlays(generation: UInt64) async {
        guard isHomeLive, !Task.isCancelled,
              generation == expectedRouteRefreshGeneration else { return }
        let inputKey = currentExpectedRouteInputKey()
        let selectedDay = inputKey.selectedDay
        let dayEnd = inputKey.dayEnd
        let dayData = currentDayDataSnapshot
        let travel = dayData?.travel ?? []
        let placesCount = (dayData?.places ?? []).count
        let normalizedReadings = normalizedRouteReadings
        let playbackReadings = currentDayReadings
        let day = TimeSpan(start: selectedDay, end: dayEnd)
        let gpsLoggingInterval = model.settings.gpsLoggingPreferences.interval
        let buildSignature = MapHomeExpectedRouteBuildSignature(
            selectedDay: selectedDay,
            dayEnd: dayEnd,
            isPreview: dayDataIsPreview,
            travel: travel,
            places: dayData?.places ?? [],
            actuals: dayData?.actuals ?? [],
            normalizedReadings: normalizedReadings,
            playbackReadings: playbackReadings,
            sleepSessions: model.sleepSessions,
            confirmedSleepSpans: model.settings.confirmedSleepSpans,
            gpsLoggingInterval: gpsLoggingInterval
        )
        // 처음이면 "first", 화면이 지워져 같은 입력으로 다시 만들면 "none".
        let inputChanges = work.expectedRouteRefreshGate.lastBegun.map {
            let changed = buildSignature.changedFields(from: $0)
            return changed.isEmpty ? "none" : changed.joined(separator: ",")
        } ?? "first"
        // 머문 곳의 ID만 새로 매겨졌으면 예상 경로는 그대로 두고 재생 투영(머문 구간 ID)만 맞춘다.
        let placeIDsChanged = work.expectedRouteRefreshGate.completed.map { $0.places != buildSignature.places } ?? false
        guard work.expectedRouteRefreshGate.begin(
            buildSignature,
            isDisplayed: wbsExpectedRouteRequestsInputKey != nil
        ) else {
            // 내용이 같으니 만들어 둔 요청·경로가 새 세대에도 맞다. 재생 투영이 요청을 다시 계산하지 않게 열쇠만 맞춘다.
            if wbsExpectedRouteRequestsInputKey != inputKey {
                wbsExpectedRouteRequestsInputKey = inputKey
            }
            if placeIDsChanged {
                work.expectedRouteRefreshGate.complete(buildSignature)
                requestWBSPlaybackProjectionRefresh()
            }
            TaptionDiagnosticsLog.record(
                "expected_route_refresh_skipped",
                metrics: [
                    "built": Double(work.expectedRouteRefreshGate.builtCount),
                    "skipped": Double(work.expectedRouteRefreshGate.skippedCount),
                    "projection_refreshed": placeIDsChanged ? 1 : 0,
                ]
            )
            return
        }
        let worker = Task.detached(priority: .utility) {
            try Self.buildExpectedRouteRequestBatch(
                travel: travel,
                normalizedReadings: normalizedReadings,
                playbackReadings: playbackReadings,
                day: day,
                dayEnd: dayEnd,
                gpsLoggingInterval: gpsLoggingInterval
            )
        }
        let batch: MapHomeExpectedRouteRequestBatch
        do {
            batch = try await withTaskCancellationHandler(
                operation: { try await worker.value },
                onCancel: { worker.cancel() }
            )
        } catch {
            worker.cancel()
            return
        }
        guard isCurrentExpectedRouteRefresh(
            generation: generation,
            inputKey: inputKey
        ) else { return }
        if wbsExpectedRouteRequests != batch.playbackRequests {
            wbsExpectedRouteRequests = batch.playbackRequests
        }
        if wbsExpectedRouteRequestsInputKey != inputKey {
            wbsExpectedRouteRequestsInputKey = inputKey
        }
        TaptionDiagnosticsLog.record(
            "expected_route_requests_built",
            fields: expectedRouteRequestDiagnostics(
                requests: batch.overlayRequests,
                travelCount: travel.count,
                unconfirmedTravelCount: batch.unconfirmedTravelCount,
                placesCount: placesCount,
                readingsCount: normalizedReadings.count,
                readingsWithPointCount: batch.readingsWithPointCount,
                dayStart: selectedDay,
                dayEnd: dayEnd,
                operationCount: batch.overlayOperationCount,
                playbackOperationCount: batch.playbackOperationCount
            ).merging(["input_changed": inputChanges], uniquingKeysWith: { first, _ in first })
        )
        let limitedRequests = Array(
            batch.overlayRequests.prefix(
                MapHomeForecastRouteDisplayPolicy.maximumVisibleRoutes
            )
        )
        // 예상 경로가 모두 캐시에 있으면 직선 임시 경로를 먼저 그리지 않는다. 센서 갱신마다 투영을 두 번 만들고
        // 지도를 두 번 다시 그리던 것이 손짓 중 끊김으로 이어졌다(실사용 기록, PRF1030A02).
        let allExpectedCached = limitedRequests.allSatisfy { (expectedRouteCache.peek($0)?.count ?? 0) >= 2 }
        if !allExpectedCached {
            applyStraightLineExpectedRoutes(
                limitedRequests,
                playbackRequests: batch.playbackRequests,
                generation: generation,
                inputKey: inputKey
            )
        }

        // 길 찾기가 실패해 직선으로 둔 것이 있으면 다음 갱신에서 다시 찾는다.
        guard let expectedResult = await resolveExpectedRouteOverlays(
            limitedRequests,
            generation: generation,
            inputKey: inputKey
        ) else { return }
        let resolvedExpected = expectedResult.overlays
        var allRoutesResolved = expectedResult.allResolved
        guard isCurrentExpectedRouteRefresh(
            generation: generation,
            inputKey: inputKey
        ) else { return }

        let resolved = generatedRouteOverlays(
            around: resolvedExpected,
            playbackRequests: batch.playbackRequests
        )
        let resolvedProjection = resolved.projection
        var resolvedGenerated = resolved.generated
        let resolvedExcludedLegIDs = resolved.excludedLegIDs
        recordExpectedRouteProjectionDiagnostics(
            phase: "resolved_before_network_routes",
            projection: resolvedProjection,
            expected: resolvedExpected,
            generated: resolvedGenerated,
            excludedLegIDs: resolvedExcludedLegIDs
        )
        guard let networkResult = await resolveGeneratedRoutesOnNetwork(
            &resolvedGenerated,
            generation: generation,
            inputKey: inputKey
        ) else { return }
        let networkResolvedCount = networkResult.resolvedCount
        if !networkResult.allResolved { allRoutesResolved = false }
        TaptionDiagnosticsLog.record(
            "expected_route_network_resolution",
            fields: [
                "generated_requested": String(resolvedGenerated.count),
                "generated_network_resolved": String(networkResolvedCount),
                "generated_network_fallback": String(
                    resolvedGenerated.count - networkResolvedCount
                ),
            ]
        )
        recordExpectedRouteProjectionDiagnostics(
            phase: "resolved_after_network_routes",
            projection: resolvedProjection,
            expected: resolvedExpected,
            generated: resolvedGenerated,
            excludedLegIDs: resolvedExcludedLegIDs
        )
        guard isCurrentExpectedRouteRefresh(
            generation: generation,
            inputKey: inputKey
        ) else { return }
        let didApply = applyForecastRouteState(
            MapHomeForecastRouteState(
                expected: resolvedExpected,
                generated: resolvedGenerated,
                refreshGeneration: generation,
                inputKey: inputKey
            )
        )
        guard didApply else { return }
        if allRoutesResolved {
            work.expectedRouteRefreshGate.complete(buildSignature)
        }
        applyInitialMapFocusIfNeeded()
        // 현재 위치를 따라가는 중에는 예상 경로가 갱신돼도 "경로 전체 보기"로 카메라를 끌어가지 않는다.
        // 갱신이 끝날 때마다 전체 보기와 현재 위치 따라가기가 번갈아 카메라를 옮겨 화면이 왔다 갔다 했다(대표 영상, ARC1030A02).
        if !userTrackingMode.keepsCameraLocked,
           MapHomePlaybackCameraPolicy.allowsAutomaticFit(
               isPlaybackRunning: isDayPlaybackRunning,
               hasUserAdjustedMap: hasUserAdjustedMap
           ) {
            focusMapOnAllRoutes()
        }
        persistMapDayCache()
    }

    /// 예상 경로 요청(지도용·재생용)을 만든다. 화면 밖 작업에서 부른다.
    nonisolated static func buildExpectedRouteRequestBatch(
        travel: [TravelSegment],
        normalizedReadings: [SensorReading],
        playbackReadings: [SensorReading],
        day: TimeSpan,
        dayEnd: Date,
        gpsLoggingInterval: TimeInterval
    ) throws -> MapHomeExpectedRouteRequestBatch {
        try Task.checkCancellation()
        var overlayOperationCount = 0
        let overlayRequests = ExpectedRouteRequestEngine.requests(
            travel: travel,
            places: [],
            readings: normalizedReadings,
            in: day,
            through: dayEnd,
            frequentPlaces: [],
            gpsLoggingInterval: gpsLoggingInterval,
            operationCount: &overlayOperationCount
        )
        try Task.checkCancellation()
        var playbackOperationCount = 0
        let playbackRequests = ExpectedRouteRequestEngine.requests(
            travel: travel,
            places: [],
            readings: playbackReadings,
            in: day,
            through: dayEnd,
            frequentPlaces: [],
            gpsLoggingInterval: gpsLoggingInterval,
            operationCount: &playbackOperationCount
        )
        try Task.checkCancellation()
        return MapHomeExpectedRouteRequestBatch(
            overlayRequests: overlayRequests,
            playbackRequests: playbackRequests,
            overlayOperationCount: overlayOperationCount,
            playbackOperationCount: playbackOperationCount,
            readingsWithPointCount: normalizedReadings.reduce(into: 0) {
                if $1.point != nil { $0 += 1 }
            },
            unconfirmedTravelCount: travel.reduce(into: 0) {
                if !$1.isConfirmed { $0 += 1 }
            }
        )
    }

    /// 예상 경로 둘레로 재생 투영을 만들고, 예상 경로·저장된 길과 겹치지 않는 이동 구간을 남은 칸만큼 고른다.
    func generatedRouteOverlays(
        around expected: [MapHomeExpectedRouteOverlay],
        playbackRequests: [ExpectedRouteRequest]
    ) -> (projection: MapHomeWBSPlaybackProjection, generated: [MapHomeWBSGeneratedRouteOverlay], excludedLegIDs: Set<String>) {
        let projection = makeWBSPlaybackProjection(
            expected: expected,
            generated: [],
            expectedRouteRequests: playbackRequests
        )
        let excludedLegIDs = Set(
            expected.map { "movement-\($0.id.uuidString)" }
                + storedWBSResolvedRoutes.map(\.legID)
        )
        let generated = Array(
            generatedWBSRouteOverlays(
                from: projection,
                excluding: excludedLegIDs
            ).prefix(
                max(
                    0,
                    MapHomeForecastRouteDisplayPolicy.maximumVisibleRoutes
                        - expected.count
                )
            )
        )
        return (projection, generated, excludedLegIDs)
    }

    /// 길 찾기 전, 모든 예상 경로를 출발·도착 직선으로 먼저 그린다.
    func applyStraightLineExpectedRoutes(
        _ limitedRequests: [ExpectedRouteRequest],
        playbackRequests: [ExpectedRouteRequest],
        generation: UInt64,
        inputKey: MapHomeExpectedRouteInputKey
    ) {
        let fallbackExpected = limitedRequests.map {
            expectedRouteOverlay(for: $0, coordinates: [
                CLLocationCoordinate2D(
                    latitude: $0.start.latitude,
                    longitude: $0.start.longitude
                ),
                CLLocationCoordinate2D(
                    latitude: $0.end.latitude,
                    longitude: $0.end.longitude
                ),
            ])
        }
        let fallback = generatedRouteOverlays(
            around: fallbackExpected,
            playbackRequests: playbackRequests
        )
        let fallbackGenerated = fallback.generated
        recordExpectedRouteProjectionDiagnostics(
            phase: "fallback",
            projection: fallback.projection,
            expected: fallbackExpected,
            generated: fallbackGenerated,
            excludedLegIDs: fallback.excludedLegIDs
        )
        _ = applyForecastRouteState(
            MapHomeForecastRouteState(
                expected: fallbackExpected,
                generated: fallbackGenerated,
                refreshGeneration: generation,
                inputKey: inputKey
            )
        )
    }

    /// 예상 경로마다 길을 찾는다(캐시 우선). 갱신이 낡으면 nil.
    func resolveExpectedRouteOverlays(
        _ limitedRequests: [ExpectedRouteRequest],
        generation: UInt64,
        inputKey: MapHomeExpectedRouteInputKey
    ) async -> (overlays: [MapHomeExpectedRouteOverlay], allResolved: Bool)? {
        var allRoutesResolved = true
        var resolvedExpected: [MapHomeExpectedRouteOverlay] = []
        for request in limitedRequests {
            guard isCurrentExpectedRouteRefresh(
                generation: generation,
                inputKey: inputKey
            ) else { return nil }
            let coordinates: [CLLocationCoordinate2D]
            if let cached = expectedRouteCache.peek(request), cached.count >= 2 {
                coordinates = cached
            } else {
                let resolved = await mapKitRouteCoordinates(for: request)
                guard isCurrentExpectedRouteRefresh(
                    generation: generation,
                    inputKey: inputKey
                ) else { return nil }
                if resolved.count >= 2 {
                    expectedRouteCache.insert(resolved, for: request)
                    coordinates = resolved
                } else {
                    allRoutesResolved = false
                    coordinates = [
                        CLLocationCoordinate2D(
                            latitude: request.start.latitude,
                            longitude: request.start.longitude
                        ),
                        CLLocationCoordinate2D(
                            latitude: request.end.latitude,
                            longitude: request.end.longitude
                        ),
                    ]
                }
            }
            resolvedExpected.append(
                expectedRouteOverlay(for: request, coordinates: coordinates)
            )
        }
        return (resolvedExpected, allRoutesResolved)
    }

    /// 만들어 낸 이동 구간을 Apple 길 찾기로 다시 잇는다. 갱신이 낡으면 nil.
    func resolveGeneratedRoutesOnNetwork(
        _ generated: inout [MapHomeWBSGeneratedRouteOverlay],
        generation: UInt64,
        inputKey: MapHomeExpectedRouteInputKey
    ) async -> (resolvedCount: Int, allResolved: Bool)? {
        var networkResolvedCount = 0
        var allResolved = true
        for index in generated.indices {
            guard isCurrentExpectedRouteRefresh(
                generation: generation,
                inputKey: inputKey
            ) else { return nil }
            guard let transport = wbsRouteTransport(for: generated[index].mode),
                  let start = generated[index].coordinates.first,
                  let end = generated[index].coordinates.last else { continue }
            let coordinates = await MapHomeAppleRouteResolver.shared.resolve(
                start: start,
                end: end,
                transport: transport,
                departureDate: generated[index].departureDate
            )
            guard isCurrentExpectedRouteRefresh(
                generation: generation,
                inputKey: inputKey
            ) else { return nil }
            if let coordinates, coordinates.count >= 2 {
                generated[index] = MapHomeWBSGeneratedRouteOverlay(
                    id: generated[index].id,
                    mode: generated[index].mode,
                    departureDate: generated[index].departureDate,
                    arrivalDate: generated[index].arrivalDate,
                    coordinates: coordinates
                )
                networkResolvedCount += 1
            } else {
                allResolved = false
            }
        }
        return (networkResolvedCount, allResolved)
    }

    func expectedRouteOverlay(
        for request: ExpectedRouteRequest,
        coordinates: [CLLocationCoordinate2D]
    ) -> MapHomeExpectedRouteOverlay {
        MapHomeExpectedRouteOverlay(
            id: request.id,
            segmentID: request.segmentID,
            mode: request.mode,
            departureDate: request.departureDate,
            arrivalDate: request.arrivalDate,
            coordinates: coordinates
        )
    }

    func expectedRouteRequestDiagnostics(
        requests: [ExpectedRouteRequest],
        travelCount: Int,
        unconfirmedTravelCount: Int,
        placesCount: Int,
        readingsCount: Int,
        readingsWithPointCount: Int,
        dayStart: Date,
        dayEnd: Date,
        operationCount: Int,
        playbackOperationCount: Int
    ) -> [String: String] {
        let requestModes = Dictionary(grouping: requests, by: \.mode)
        let requestSegmentIDs = Set(requests.map(\.segmentID))
        return [
            "day_start": String(dayStart.timeIntervalSince1970),
            "day_end": String(dayEnd.timeIntervalSince1970),
            "travel_segments": String(travelCount),
            "unconfirmed_travel_segments": String(unconfirmedTravelCount),
            "places": String(placesCount),
            "readings": String(readingsCount),
            "readings_with_point": String(readingsWithPointCount),
            "request_count": String(requests.count),
            "request_unique_segment_count": String(requestSegmentIDs.count),
            "request_duplicate_segment_count": String(
                max(0, requests.count - requestSegmentIDs.count)
            ),
            "request_mode_counts": TravelMode.allCases.compactMap { mode in
                guard let count = requestModes[mode]?.count else { return nil }
                return "\(mode.rawValue)=\(count)"
            }.joined(separator: ","),
            "route_cache_count": String(expectedRouteCache.count),
            "request_operations": String(operationCount),
            "playback_request_operations": String(playbackOperationCount),
        ]
    }

    @discardableResult
    func applyForecastRouteState(
        _ state: MapHomeForecastRouteState
    ) -> Bool {
        guard state.refreshGeneration == expectedRouteRefreshGeneration,
              state.inputKey == currentExpectedRouteInputKey() else {
            return false
        }
        guard !isTimelineInteractionActive || isDayPlaybackRunning else {
            pendingForecastRouteState = state
            hasDeferredWBSPlaybackRefresh = true
            TaptionDiagnosticsLog.record(
                "expected_route_state_deferred",
                fields: [
                    "expected_overlay_count": String(state.expected.count),
                    "generated_overlay_count": String(state.generated.count),
                ]
            )
            return false
        }
        pendingForecastRouteState = nil
        mapRenderCache.invalidateExpectedRoutes()
        expectedRouteOverlays = state.expected
        wbsGeneratedRouteOverlays = state.generated
        refreshWBSPlaybackProjection()
        TaptionDiagnosticsLog.record(
            "expected_route_state_applied",
            fields: [
                "expected_overlay_count": String(state.expected.count),
                "generated_overlay_count": String(state.generated.count),
            ]
        )
        return true
    }

    func mapKitRouteCoordinates(
        for routeRequest: ExpectedRouteRequest
    ) async -> [CLLocationCoordinate2D] {
        await MapHomeAppleRouteResolver.shared.resolve(
            start: CLLocationCoordinate2D(
                latitude: routeRequest.start.latitude,
                longitude: routeRequest.start.longitude
            ),
            end: CLLocationCoordinate2D(
                latitude: routeRequest.end.latitude,
                longitude: routeRequest.end.longitude
            ),
            transport: routeRequest.transport,
            departureDate: routeRequest.departureDate
        ) ?? []
    }

    var subwayRouteOverlays: [MapHomeSubwayRouteOverlay] {
        let probe = MapHomePlaybackProbe.begin("subwayOverlays"); defer { MapHomePlaybackProbe.end(probe) }
        let dayData = currentDayDataSnapshot
        let calendar = Calendar.autoupdatingCurrent
        // 과거 하루를 읽는 동안 이전 날짜의 지하철 경로를 다시 해석하지 않는다.
        guard dayData != nil || calendar.isDateInToday(model.selectedDate) else { return [] }
        guard let dayStart = calendar.startOfDay(for: model.selectedDate) as Date?,
              let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
        else { return [] }
        let day = TimeSpan(start: dayStart, end: dayEnd)
        let cutoff = routeOverlayCutoff
        let cutoffMinute = calendar.dateComponents(
            [.minute],
            from: dayStart,
            to: cutoff
        ).minute ?? effectiveTimelineMinute
        // 분이 바뀔 때마다 지하철 구간을 다시 풀면 재생이 100ms씩 멈췄다. 같은 날·같은 기록이면 이전 값을 먼저 보여 주고
        // 새 분의 값은 뒤에서 만든다(ARC1030A01).
        let travel = dayData?.travel ?? []
        let stored = routeReadings
        let live = homeLiveRoute.readings
        let latest = homeLatestReading
        subwayOverlayDerived.onUpdate = { [mapRenderCache] in
            mapRenderCache.invalidateRouteBounds()
            // 재생 중에는 0.25초마다 오는 분 알림이 화면을 다시 그린다. 재생이 아닐 때만 직접 깨운다.
            if !isDayPlaybackRunning { derivedUpdateTick &+= 1 }
        }
        return subwayOverlayDerived.value(
            group: readingsSignature(sourceRevision: dayData?.sourceRevision),
            step: cutoffMinute,
            placeholder: calendar.isDateInToday(dayStart) ? nil : [],
            onReset: { mapRenderCache.invalidateRouteBounds() }
        ) {
            MapHomeSubwayRouteOverlayEngine.overlays(
                travel: travel,
                readings: stored + live + (latest.map { [$0] } ?? []),
                day: day,
                through: cutoff
            )
        }
    }

    func makeTimelineRouteOverlays(
        _ projection: RouteTimelineProjection
    ) -> [MapHomeTimelineRouteOverlay] {
        projection.segments.compactMap { segment in
            guard segment.confirmedSubwayTravelID == nil else { return nil }
            let coordinates = segment.coordinates.compactMap { point -> CLLocationCoordinate2D? in
                guard isValid(point) else { return nil }
                return CLLocationCoordinate2D(
                    latitude: point.latitude,
                    longitude: point.longitude
                )
            }
            guard coordinates.count >= 2 else { return nil }
            return MapHomeTimelineRouteOverlay(
                id: segment.id,
                categoryID: segment.category.rawValue,
                opacity: segment.opacity,
                speedMetersPerSecond: segment.speedMetersPerSecond,
                coordinates: coordinates,
                coordinateTimestamps: segment.coordinateTimestamps
            )
        }
    }

    var activeExpectedRoute: MapHomeExpectedRouteOverlay? {
        let date = displayedLocationDate
        let visibleIDs = Set(displayedExpectedRouteOverlays.map(\.id))
        return expectedRouteOverlays
            .filter {
                visibleIDs.contains($0.id)
                    && $0.coordinates.count >= 2
                    && $0.departureDate <= date
                    && date <= $0.arrivalDate
            }
            .min { $0.departureDate < $1.departureDate }
    }

    var routeTimelineDate: Date {
        displayedPlaybackDate
            ?? clampedTimelineDate(
                RouteTimelineDataEngine.timelineDate(
                    selectedDate: model.selectedDate,
                    minute: effectiveTimelineMinute
                )
            )
    }

    func refreshRouteReadings(
        for date: Date,
        forceReload: Bool = false,
        preloadedDayData: PlanDayDataSnapshot? = nil,
        cachedMapDay: MapHomeDayCachePayload? = nil,
        isPreview: Bool = false
    ) async {
        let viewSignpostID = OSSignpostID(log: Self.dayViewSignpostLog)
        os_signpost(
            .begin,
            log: Self.dayViewSignpostLog,
            name: "day_view",
            signpostID: viewSignpostID
        )
        defer {
            os_signpost(
                .end,
                log: Self.dayViewSignpostLog,
                name: "day_view",
                signpostID: viewSignpostID
            )
        }
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: date)
        let dataGeneration = TaptionDataDeletionFence.currentGeneration()
        let selectionGeneration = model.selectedDateRefreshGeneration
        let rawRevision = model.rawDataRevision(for: date)
        func isCurrent() -> Bool {
            !Task.isCancelled && (calendar.isDateInToday(date) || (selectionGeneration == model.selectedDateRefreshGeneration
                && rawRevision == model.rawDataRevision(for: date))) && TaptionDataDeletionFence.allows(generation: dataGeneration)
                && calendar.isDate(date, inSameDayAs: model.selectedDate) && !model.isAppLocked
        }
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return }
        var dayData: PlanDayDataSnapshot
        var showsCachedPreview = isPreview
        if let preloadedDayData, !forceReload {
            dayData = preloadedDayData
        } else {
            dayData = await model.planDayDataSnapshot(
                for: date,
                forceReload: forceReload
            )
        }
        guard isCurrent() else { return }
        if dayData.sourceRevision != model.dayProjectionRevision, model.isBootstrapped {
            guard let rebased = await model.rebasePlanDayDataSnapshot(
                from: dayData,
                for: date
            ) else { return }
            guard isCurrent() else { return }
            dayData = rebased
        }
        if !isPreview, !dayData.isComplete {
            let previous = await MapHomeRouteReadingsPolicy.fallbackSnapshot(for: date, displayed: dayDataSnapshot) {
                await model.cachedPlanDayDataSnapshot(for: date)
            }
            guard isCurrent() else { return }
            if let previous {
                if previous.sourceRevision != model.dayProjectionRevision {
                    guard let rebased = await model.rebasePlanDayDataSnapshot(from: previous, for: date),
                          isCurrent() else { return }
                    dayData = rebased
                } else {
                    dayData = previous
                }
                showsCachedPreview = true
                TaptionDiagnosticsLog.record("map_incomplete_reload_kept_preview",
                    fields: ["readings": String(previous.readings.count)])
            }
        }
        guard isCurrent(), calendar.isDate(dayData.day, inSameDayAs: date),
              dayData.projectionVersion == TaptionPlanV3Store.projectionVersion else { return }
        var snapshotFields = TaptionPlanDiagnosticsTravelSummary.fields(
            for: dayData.travel
        )
        snapshotFields["day_start"] = String(dayStart.timeIntervalSince1970)
        snapshotFields["source_revision"] = String(dayData.sourceRevision)
        snapshotFields["projection_version"] = String(dayData.projectionVersion)
        snapshotFields["source_updated_at"] = String(
            dayData.sourceUpdatedAt.timeIntervalSince1970
        )
        snapshotFields["is_complete"] = String(dayData.isComplete)
        snapshotFields["is_preview"] = String(showsCachedPreview)
        snapshotFields["readings"] = String(dayData.readings.count)
        snapshotFields["readings_with_point"] = String(
            dayData.readings.lazy.filter { $0.point != nil }.count
        )
        snapshotFields["places"] = String(dayData.places.count)
        snapshotFields["travel"] = String(dayData.travel.count)
        TaptionDiagnosticsLog.record(
            "map_day_snapshot_loaded",
            fields: snapshotFields
        )
        dayReadingsCache.invalidate()
        dayDataSnapshot = dayData
        #if DEBUG || BENCH
        MapHomePerfBench.stage(isPreview ? "day_snapshot_preview" : "day_snapshot_loaded")
        #endif
        routeActualIndex = nil
        if dayDataIsPreview != showsCachedPreview { dayDataIsPreview = showsCachedPreview }
        // 저장해 둔 오늘은 미리 보기 표시가 켜진 뒤에야 준비된 것으로 본다.
        reportInitialMapShellReadyIfNeeded(for: model.selectedDate)
        let merged = Self.fastMergedDayReadings(
            existing: routeReadings,
            loaded: dayData.readings,
            in: TimeSpan(start: dayStart, end: dayEnd),
            replacingPhotoLocations: dayData.isComplete
        )
        let nextLoadState: MapHomeRouteReadingsLoadState = isPreview ? .loading(dayStart)
            : dayData.isComplete ? .loaded(dayStart) : .failed(dayStart)
        if routeReadingsLoadState != nextLoadState { routeReadingsLoadState = nextLoadState }
        if merged != routeReadings {
            routeReadings = merged
            transitBoardingReadingsRevision &+= 1
        }
        if !showsCachedPreview, dayData.isComplete, photosNeedReadingRetry {
            Task { await loadPhotoMoments(asksPermission: false) }
        }
        if showsCachedPreview {
            refreshTimeRailSegments()
            prepareRouteProjectionReadings()
            if routeReadingsPreparationTask == nil || routeProjection != nil {
                refreshRouteProjection()
            }
            focusMapIfNeeded()
            return
        }
        let restoredCachedRoutes = cachedMapDay.map {
            applyMapDayCacheRoutes($0, for: date, dayData: dayData)
        } ?? false
        refreshTimeRailSegments()
        scheduleTransitPOIRefresh()
        scheduleExpectedRouteRefresh()
        guard !isTimelineInteractionActive || isDayPlaybackRunning else {
            routeDocumentProjectionGate.deferRefresh(preparingReadings: true)
            return
        }
        if restoredCachedRoutes, selectedTimelineMinute == nil, !isDayPlaybackRunning {
            fitHistoryRouteIfReady()
            // 선을 복원해도 재생용 시간순 위치 배열은 별도로 준비해야 한다.
            prepareRouteProjectionReadings()
            focusMapIfNeeded()
            return
        }
        prepareRouteProjectionReadings()
        if routeReadingsPreparationTask == nil || routeProjection != nil {
            refreshRouteProjection()
        }
        if selectedTimelineMinute != nil {
            recordCurrentPlaybackAlignment()
            if let point = displayedPlaybackFocusPoint {
                focusMap(
                    on: point,
                    followsTracking: true
                )
            }
        } else {
            focusMapIfNeeded()
        }
        persistMapDayCache()
    }

    func applyMapDayCacheRoutes(
        _ payload: MapHomeDayCachePayload,
        for date: Date,
        dayData: PlanDayDataSnapshot
    ) -> Bool {
        // Route cache is only a display accelerator. Never publish it before
        // the current raw-backed day snapshot has been validated.
        guard dayData.isComplete,
              let sourceFingerprint = dayData.sourceFingerprint,
              payload.sourceFingerprint == sourceFingerprint,
              payload.readingsFingerprint
                == MapHomeDayCacheReadingsFingerprint(
                    readings: dayData.readings
                ) else {
            TaptionDiagnosticsLog.record(
                "map_day_cache_rejected",
                fields: ["reason": "day_content_mismatch"]
            )
            return false
        }
        timelineRouteOverlays = payload.timeline.compactMap { overlay in
            let coordinates = overlay.coordinates.compactMap { coordinate -> CLLocationCoordinate2D? in
                guard coordinate.latitude.isFinite,
                      coordinate.longitude.isFinite,
                      (-90...90).contains(coordinate.latitude),
                      (-180...180).contains(coordinate.longitude) else { return nil }
                return CLLocationCoordinate2D(
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude
                )
            }
            guard coordinates.count >= 2,
                  coordinates.count == overlay.coordinateTimestamps.count,
                  overlay.coordinateTimestamps.allSatisfy(RouteTimelineTimestamp.isValid)
            else { return nil }
            return MapHomeTimelineRouteOverlay(
                id: overlay.id,
                categoryID: overlay.categoryID,
                opacity: overlay.opacity,
                speedMetersPerSecond: overlay.speedMetersPerSecond,
                coordinates: coordinates,
                coordinateTimestamps: overlay.coordinateTimestamps
            )
        }
        cachedTemporaryLocations = (payload.temporaryLocations ?? []).compactMap { item in
            guard item.latitude.isFinite, item.longitude.isFinite,
                  (-90...90).contains(item.latitude), (-180...180).contains(item.longitude)
            else { return nil }
            return SubwayStationCatalog.TemporaryLocation(
                id: item.id, timestamp: item.timestamp, stationName: item.stationName,
                point: GeoPoint(
                    latitude: item.latitude, longitude: item.longitude,
                    altitude: .nan, horizontalAccuracy: .nan, verticalAccuracy: .nan
                ), reason: item.reason
            )
        }
        work.expectedRouteRefreshGate.invalidate()
        expectedRouteOverlays = (payload.expected ?? []).compactMap { overlay in
            guard let mode = TravelMode(rawValue: overlay.modeRawValue)
            else { return nil }
            let coordinates = overlay.coordinates.compactMap {
                cachedCoordinate($0)
            }
            guard coordinates.count >= 2 else { return nil }
            return MapHomeExpectedRouteOverlay(
                id: overlay.id,
                segmentID: overlay.segmentID,
                mode: mode,
                departureDate: overlay.departureDate,
                arrivalDate: overlay.arrivalDate,
                coordinates: coordinates
            )
        }
        // 재생 투영은 호출부가 센서 배열을 준비한 뒤 갱신한다.
        mapRenderCache.invalidateExpectedRoutes()
        if let subwayMinute = payload.subwayMinute {
            let overlays: [MapHomeSubwayRouteOverlay] =
                (payload.subway ?? []).compactMap { overlay in
                let coordinates = overlay.coordinates.compactMap {
                    cachedCoordinate($0)
                }
                guard !overlay.estimated, coordinates.count >= 2 else {
                    return nil
                }
                return MapHomeSubwayRouteOverlay(
                    id: overlay.id,
                    coordinates: coordinates,
                    estimated: overlay.estimated,
                    travelID: overlay.travelID
                )
            }
            mapRenderCache.restoreSubwayRoutes(
                day: Calendar.autoupdatingCurrent.startOfDay(for: date),
                minute: subwayMinute,
                overlays: overlays
            )
        }
        TaptionDiagnosticsLog.record(
            "map_day_cache_restored",
            fields: [
                "day_start": String(
                    Calendar.autoupdatingCurrent.startOfDay(
                        for: date
                    ).timeIntervalSince1970
                ),
                "timeline_overlay_count": String(timelineRouteOverlays.count),
                "expected_overlay_count": String(expectedRouteOverlays.count),
                "temporary_location_count": String(cachedTemporaryLocations.count),
                "subway_overlay_count": String((payload.subway ?? []).count),
                "source_updated_at": payload.sourceUpdatedAt.map {
                    String($0.timeIntervalSince1970)
                } ?? "none",
            ]
        )
        return true
    }

    var routeOverlayCutoff: Date {
        let timelineDate = routeTimelineDate
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: model.selectedDate)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(24 * 60 * 60)
        return MapHomeRouteOverlayCutoffPolicy.cutoff(
            selectedDayEnd: dayEnd,
            timelineDate: timelineDate,
            isPlaybackRunning: isDayPlaybackRunning,
            interactiveProjectionCutoff: isTimelineInteractionActive
                && !isDayPlaybackRunning
                ? routeProjection?.cutoff
                : nil
        )
    }

    func requestRouteProjectionRefresh(
        preparingReadings: Bool = false
    ) {
        guard isHomeLive else { return }
        guard !isTimelineInteractionActive || isDayPlaybackRunning else {
            routeDocumentProjectionGate.deferRefresh(
                preparingReadings: preparingReadings
            )
            return
        }
        if preparingReadings {
            prepareRouteProjectionReadings()
        }
        refreshRouteProjection()
        recordCurrentPlaybackAlignment()
    }

    func removeCompletedExpectedRoutes(at timestamp: Date) {
        guard !expectedRouteOverlays.isEmpty else { return }
        let travel = currentDayDataSnapshot?.travel ?? []
        let travelByID = Dictionary(
            uniqueKeysWithValues: travel.map { ($0.id, $0) }
        )
        let readings = currentDayReadings
        let completed = Set<UUID>(expectedRouteOverlays.compactMap { overlay in
            guard overlay.departureDate <= timestamp,
                  let segment = travelByID[overlay.segmentID],
                  TaptionRouteEngineAdapter.hasCompleteRecordedRoute(
                      for: segment,
                      readings: readings
                  ) else { return nil }
            return overlay.id
        })
        guard !completed.isEmpty else { return }
        expectedRouteOverlays.removeAll { completed.contains($0.id) }
        mapRenderCache.invalidateExpectedRoutes()
        refreshWBSPlaybackProjection()
        persistMapDayCache()
    }

    @discardableResult
    func flushDeferredRouteProjection() -> RouteTimelineProjection? {
        guard let refresh = routeDocumentProjectionGate
            .consumeDeferredRefresh() else {
            return nil
        }
        if refresh.preparesReadings {
            prepareRouteProjectionReadings()
        }
        let projection = refreshRouteProjection()
        flushDeferredWBSPlaybackProjection()
        recordCurrentPlaybackAlignment()
        return projection
    }

    @discardableResult
    /// 경로 갱신을 요청하고 지금 가진 결과를 돌려준다. 계산은 백그라운드에서 하고, 끝나면 화면에 반영한다.
    func refreshRouteProjection() -> RouteTimelineProjection? {
        scheduleRouteProjection()
        return routeProjection
    }
}
