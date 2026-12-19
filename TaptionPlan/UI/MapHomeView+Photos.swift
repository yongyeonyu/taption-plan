import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

extension MapHomeView {
    func loadPhotoMoments(asksPermission: Bool) async {
        #if DEBUG && targetEnvironment(simulator)
        if SimulatorDay.active != nil || ProcessInfo.processInfo.arguments.contains("-visitMapPreview") { photoMoments = model.snapshot.photos; return }
        #endif
        guard !FirstRunTutorialStore().defersPermissionPrompts else {
            photoMoments = []
            return
        }
        var state = photoLibrary.permissionState()
        if state == .notDetermined, asksPermission { state = await photoLibrary.requestAccess() }
        guard state == .authorized || state == .limited else {
            photoMoments = []
            return
        }
        let calendar = Calendar.autoupdatingCurrent
        let requestedDay = model.selectedDate
        let dayStart = calendar.startOfDay(for: requestedDay)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let library = photoLibrary
        let readings = currentDayReadings
        // 사진 조회는 PhotoLibraryQueue 하나로 줄 세운다(M5).
        let moments = await PhotoLibraryQueue.run {
            MapHomePhotoPolicy.placingUnlocated(
                library.moments(in: TimeSpan(start: dayStart, end: dayEnd), includingVideos: true),
                readings: readings
            )
        }
        // 조회하는 사이 날짜가 바뀌었으면 버린다. 늦게 끝난 조회가 다른 날 사진으로 덮어쓰지 않게(RVW1124A02).
        guard !Task.isCancelled, requestedDay == model.selectedDate else { return }
        // 위치를 끝내 못 구한 사진이 있으면 하루 데이터가 들어온 뒤 한 번 더 맞춘다.
        photosNeedReadingRetry = moments.contains { $0.location == nil }
        photoMoments = MapHomePhotoPolicy.locatedMoments(moments)
    }

    var photoClusters: [MapHomePhotoCluster] {
        // 재생 중 사진은 지도 대신 아래 사진 칸에 나온다.
        guard showsPhotosOnMap, !isDayPlaybackRunning, !photoMoments.isEmpty, recordingShows(\.photos) else { return [] }
        let radius = MapHomePhotoPolicy.clusterRadiusMeters(cameraDistance: visibleMapCamera?.distance)
        return photoClusterCache.clusters(for: photoMoments, radiusMeters: radius)
    }

    /// 핀에 보일 대표 사진·개수·강조 여부.
    func photoPinInfo(for cluster: MapHomePhotoCluster) -> (coverID: String, count: Int, highlighted: Bool)? {
        let highlighted = selectedTimelineMinute != nil
            && MapHomePhotoPolicy.isHighlighted(cluster, selectedMinute: Double(effectiveTimelineMinute))
        let cover = highlighted
            ? cluster.moments.min {
                abs(MapHomePhotoPolicy.minuteOfDay($0.capturedAt) - Double(effectiveTimelineMinute))
                    < abs(MapHomePhotoPolicy.minuteOfDay($1.capturedAt) - Double(effectiveTimelineMinute))
            } ?? cluster.moments[0]
            : cluster.moments[0]
        return (cover.id, cluster.count, highlighted)
    }

    func vectorPhotoMarkerID(_ id: String) -> String { "photo-\(id)" }

    /// 재생 중에는 화랑이를 피하지 않는다. 핀이 프레임마다 자리를 옮기게 된다.
    func photoPinPoint(_ cluster: MapHomePhotoCluster, in viewport: MapHomeVectorViewport?, places: [MapHomePlaceAnnotation]) -> CGPoint? {
        guard let pin = vectorPoint(in: viewport, for: vectorPhotoMarkerID(cluster.id)) else { return nil }
        var obstacles = places.compactMap { vectorPoint(in: viewport, for: vectorPlaceMarkerID($0.id)) }
            .map { MapHomePhotoPlacement.obstacle(center: $0, side: MapHomePlacePinLayout.avatarSize) }
        if !isDayPlaybackRunning, let cat = displayedCatViewportPoint {
            obstacles.append(MapHomePhotoPlacement.obstacle(center: cat, side: MapHomeCatTapRouting.hitRadius * 2))
            if counterWindowFrame.frame.width > 0 { obstacles.append(counterWindowFrame.frame) }
        }
        obstacles += mapMemosOnMap.compactMap { vectorPoint(in: viewport, for: vectorMapMemoMarkerID($0.id)) }
            .map { MapHomePhotoPlacement.obstacle(center: $0, side: 56) }
        return MapHomePhotoPlacement.point(for: pin, avoiding: obstacles)
    }

    @ViewBuilder
    var photoArcLayer: some View {
        let trailing = isSidebarVisible ? timeRailWidth + 12 : 12
        if isDayPlaybackRunning, recordingShows(\.photos), !photoMoments.isEmpty {
            // 사진 정렬과 여행 배치는 입력이 바뀔 때만 계산하고 재생 분은 띠 안에서 읽는다.
            let photos = playbackPhotos
            let travel = isTravelDaySelected
            MapHomeObservingView {
                if let minute = dayPlaybackCurrentMinute {
                    MapHomePlaybackPhotoStrip(minute: minute, photos: photos)
                        .padding(.horizontal, travel ? MapHomePlaybackPhotoStrip.travelSideInset : 0)
                        .scaleEffect(travel ? MapHomePlaybackPhotoStrip.travelScale : 1, anchor: .bottom)
                        .padding(.leading, 12).padding(.trailing, trailing)
                        .padding(.bottom, MapHomePlaybackPhotoStrip.bottomInset + (travel ? MapHomePlaybackPhotoStrip.travelBottomLift : 0))
                }
            }
        } else if let photoBrowserSelection, !isDayPlaybackRunning, !browsablePhotos.isEmpty {
            // 메뉴·달력·요약·장소 상세 같은 창이 뜨면 가리기만 한다. 뷰를 없애면 넘겨 보던 사진 번호가 사라진다(PHO1124A01 → REV1124A02).
            let isCovered = isPhotoRingCovered
            MapHomePhotoArcBrowser(
                moments: browsablePhotos,
                startID: photoBrowserSelection.startID,
                language: language,
                trailing: trailing
            ) { self.photoBrowserSelection = nil }
            .id(photoBrowserSelection.startID)
            .transition(.opacity)
            .opacity(isCovered ? 0 : 1)
            .allowsHitTesting(!isCovered)
            .accessibilityHidden(isCovered)
        } else if showsPhotoRingTab, isPhotoRingFolded {
            // 접히면 하단 메뉴 위 반달만 남는다(`bottomBar`가 그린다).
            EmptyView()
        } else if !isDayPlaybackRunning, !isScreenRecording, !isPhotoRingCovered, !browsablePhotos.isEmpty {
            let photos = browsablePhotos
            MapHomePhotoArcBrowser(
                moments: photos,
                startID: MapHomePhotoPolicy.nearest(photos, toMinute: Double(effectiveTimelineMinute))?.id,
                language: language,
                trailing: trailing,
                isRing: true,
                onPhotoChange: focusOnPhoto,
                onFold: { withAnimation(.easeInOut(duration: 0.25)) { isPhotoRingFolded = true } },
                onClose: {}
            )
            .id("\(model.selectedDate.timeIntervalSinceReferenceDate)|\(photos.count)")
        }
    }

    /// 하단 메뉴 위에 반달이 붙어 있는지(BAR1108A01). 사진링이 접혔으면 펼치기(︿), 펼쳐졌으면 접기(﹀) 단추다(ICN1119A03).
    var showsPhotoRingTab: Bool {
        photoBrowserSelection == nil && !isDayPlaybackRunning && !isScreenRecording && !isPhotoRingCovered
            && !browsablePhotos.isEmpty
    }

    /// 링 밖 지도를 누르면 링을 `집` 단추 위 반달로 접는다(RNG1106A01, 대표 지시). 링 위 터치는 지도에 오지 않는다.
    func foldPhotoRingOnMapTap() {
        guard !isPhotoRingFolded, !isDayPlaybackRunning, !browsablePhotos.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.25)) { isPhotoRingFolded = true }
    }

    /// 메뉴·달력 같은 창이 떠 있으면 하단 링을 숨긴다(RNG1105A03).
    var isPhotoRingCovered: Bool {
        let panels = isMenuOpen || isCalendarPresented || isDaySummaryPresented || isDailyCardPresented
            || isSearchExpanded || todayCalendarExpanded
        let sheets = isRecordingOptionsPresented || isPlaybackVideoPresented || isCarAudioSheetPresented
            || isSalarySettingsPresented || isStrideCalibrationPresented || isTransitLocationsPresented
            || isSearchPinMenuPresented || isAlarmSettingsPresented || isMapAttributionPresented || isPlaceBookPresented
            || isCalendarConnectPresented || isDataProtectionPresented || isCategoryAddPresented
            || isUnconfirmedReviewPresented || proAccess.isPurchaseSheetPresented
        let items = recordedVideoShare != nil || selectedMarkerInfo != nil || counterDetail != nil
            || selectedLocationDestination != nil || selectedUserLocation != nil || selectedMapStickerEditor != nil
            || selectedTransitBoardingCandidate != nil || selectedPredictedRoute != nil || pendingAlarm != nil
            || editingUserCategory != nil || sectionEditSelection != nil
        return panels || sheets || items
    }

    /// 링에서 고른 사진의 찍은 시각으로 사이드바를, 찍은 곳으로 지도를 옮긴다(RNG1105A01).
    func focusOnPhoto(_ photo: PhotoMoment) {
        selectedPawprintTimestamp = nil
        isTimelineSelectionPinned = true
        selectedTimelineMinute = min(1_439, max(0, Int(MapHomePhotoPolicy.minuteOfDay(photo.capturedAt))))
        if let location = photo.location { focusMap(on: location) }
    }

    /// 지도에서 넘겨 볼 그날 사진. 찍은 순서다.
    var browsablePhotos: [PhotoMoment] {
        photoMoments.filter { !$0.isHiddenFromTimeline }.sorted { $0.capturedAt < $1.capturedAt }
    }
}

#if DEBUG && targetEnvironment(simulator)
/// 시뮬레이터의 별도 번들에 넣은 합성 기록만 읽는다. 앱 저장소와 사진 보관함에는 쓰지 않는다.
@MainActor
@Observable
final class SimulatorBubble {
    static let shared = SimulatorBubble()
    var phrase = ""
}

@MainActor
struct SimulatorDay: Decodable {
    struct Stop: Decodable { let name: String; let begin, end, lat, lon: Double }
    struct Leg: Decodable { let mode: TravelMode; let begin, end, distance: Double }
    struct Media: Decodable { let minute: Double; let file: String }
    struct Payment: Decodable { let minute: Double; let name: String; let amount: Int }
    struct Cue: Decodable { let minute: Double; let text: String }
    let date: String
    let synthetic: Bool
    let points, keys: [[Double]]
    let stops: [Stop]
    let trips: [Leg]
    let media: [Media]
    let payments: [Payment]
    let cues: [Cue]
    let memo: String
    let memoMinute: Double

    static let active: SimulatorDay? = {
        guard ProcessInfo.processInfo.arguments.contains("-demoDay"),
              let url = Bundle.main.url(forResource: "day", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.synthetic, value.stops.count >= 2, value.keys.count > 1,
              value.points.allSatisfy({ $0.count == 4 }), value.keys.allSatisfy({ $0.count == 2 }) else { return nil }
        return value
    }()

    var start: Date {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
    }

    func time(_ minute: Double) -> Date { start.addingTimeInterval(minute * 60) }

    static let cardMetrics = ["steps", "distance", "photos", "expense"]
    var totalSpent: Int { payments.reduce(0) { $0 + $1.amount } }
    var replaySeconds: Double { keys.last![0] }
    var movieSeconds: Double { replaySeconds + 5 }

    func seconds(at minute: Double) -> Double {
        guard let i = keys.indices.dropFirst().first(where: { keys[$0][1] > minute }) else { return replaySeconds }
        let a = keys[i-1], b = keys[i]
        return a[0] + (b[0]-a[0]) * (minute-a[1]) / (b[1]-a[1])
    }

    func minute(at elapsed: Double) -> Double {
        guard let i = keys.indices.dropFirst().first(where: { keys[$0][0] > elapsed }) else { return keys.last![1] }
        let a = keys[i-1], b = keys[i]
        return a[1] + (b[1]-a[1]) * (elapsed-a[0]) / (b[0]-a[0])
    }

    /// 합성 경로는 시간순이다. 화면 재생을 정지한 뒤에도 같은 위치를 내보낸다.
    func movieCoordinate(at minute: Double, cursor: inout Int) -> CLLocationCoordinate2D? {
        guard !points.isEmpty else { return nil }
        if !points.indices.contains(cursor) || points[cursor][0] > minute { cursor = 0 }
        while cursor + 1 < points.count, points[cursor + 1][0] <= minute { cursor += 1 }
        let a = points[cursor]
        let b = points[min(cursor + 1, points.count - 1)]
        let t = b[0] > a[0] ? max(0, min(1, (minute - a[0]) / (b[0] - a[0]))) : 0
        return CLLocationCoordinate2D(latitude: a[1] + (b[1] - a[1]) * t, longitude: a[2] + (b[2] - a[2]) * t)
    }

    // 출발 직전에 시야를 넓히고 도착하면 다시 동네까지 내려온다.
    func cameraDistance(at minute: Double) -> Double {
        let near = 3400.0
        guard let leg = trips.first(where: { $0.begin - 10 <= minute && minute <= $0.end + 10 }) else { return near }
        let far = min(780000.0, max(25000.0, Double(leg.distance) * 1.65))
        let progress = min(1.0, min(minute - leg.begin + 10, leg.end + 10 - minute) / 16)
        return near * pow(far / near, progress * progress * (3 - 2 * progress))
    }

    func point(_ lat: Double, _ lon: Double) -> GeoPoint {
        GeoPoint(latitude: lat, longitude: lon, altitude: 0, horizontalAccuracy: 6, verticalAccuracy: 8)
    }

    func makeModel() -> AppModel {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil, registersHealthBackgroundHandler: false)
        var snapshot = TaptionDataSnapshot.empty
        snapshot.settings.mapDisplayStyle = ProcessInfo.processInfo.arguments.contains("-demoApple") ? .standard : .mapLibreRPG
        snapshot.settings.weatherSidebarVisible = false
        snapshot.places = stops.enumerated().map { i, s in
            PlaceStay(placeKey: "demo-\(i)", displayName: s.name, span: TimeSpan(start: time(s.begin), end: time(s.end)),
                      confidence: .high, point: point(s.lat,s.lon), isConfirmed: true)
        }
        snapshot.travel = trips.enumerated().map { i, t in
            TravelSegment(fromPlaceID: snapshot.places[i].id, toPlaceID: snapshot.places[i+1].id, mode: t.mode,
                          span: TimeSpan(start: time(t.begin), end: time(t.end)), distanceMeters: t.distance,
                          confidence: .high, evidence: ["시뮬레이터 합성"], isConfirmed: true)
        }
        let activities: [(Double, Double, String, String)] = [
            (0, 360, "수면", "sleep"), (360, 420, "여행 준비", "activity"),
            (420, 450, "역 주변 산책", "exercise"), (475, 515, "공항 카페", "eating"),
            (515, 560, "탑승 대기", "activity"), (625, 680, "렌터카 인수", "activity"),
            (721, 770, "전복돌솥밥", "eating"), (770, 790, "해변 산책", "exercise"),
            (837, 882, "전망대 산책", "exercise"), (882, 970, "바다 사진 촬영", "hobby"),
            (1040, 1140, "호텔 체크인과 노을 감상", "hobby"), (1140, 1200, "저녁", "eating"),
            (1200, 1330, "여행 사진 정리", "hobby"), (1330, 1440, "수면", "sleep")
        ]
        snapshot.actuals = activities.map { a, b, title, category in
            ActualRecord(planID: nil, title: title, categoryID: category, startedAt: time(a), endedAt: time(b),
                         source: category == "exercise" ? .appleWatch : .location,
                         createdAt: time(a), evidence: ["시뮬레이터 합성"])
        }
        snapshot.memos = [ActionMemo(occurredAt: time(memoMinute), mapPoint: snapshot.places.first { $0.span.start <= time(memoMinute) && time(memoMinute) < $0.span.end }?.point, kind: .idea, text: memo, createdAt: time(memoMinute), updatedAt: time(memoMinute))]
        snapshot.photos = media.map { item in
            let stop = stops.last { $0.begin <= item.minute } ?? stops[0]
            return PhotoMoment(id: item.file, capturedAt: time(item.minute), pixelWidth: 1448, pixelHeight: 1086, isFavorite: false, isHiddenFromTimeline: false, location: point(stop.lat,stop.lon))
        }
        model.selectedDate = time(720)
        model.snapshot = snapshot
        model.isBootstrapped = true
        return model
    }
}

struct SimulatorDayHost: View {
    @State private var model: AppModel
    @State private var access = TaptionProAccessController(readsTrialRecordNow: false)
    init(_ day: SimulatorDay) { _model = State(initialValue: day.makeModel()) }
    var body: some View { MapHomeView(model: model, proAccess: access) }
}

extension MapHomeView {
    func simulatorCard(_ day: SimulatorDay) -> MapHomeDailyCardContent {
        var result = MapHomeDailyCardContent(data: dailyCardData, values: dailyMetricValues)
            .addingCounts(day: model.selectedDate, memos: model.snapshot.memos, photoCount: day.media.count)
        result.values["expense"] = Double(day.totalSpent)
        return result
    }

    func playSimulatorDay(_ day: SimulatorDay) async {
        isCounterCollapsed = true
        fogStrengthRaw = MapHomeFogStrength.off.rawValue
        var steps = 0
        let values = day.points.map { row -> SensorReading in
            if row[3] == 0 {
                if (837..<882).contains(row[0]) { steps += 85 }
                else if row[0] < 1040 { steps += 12 }
            }
            return SensorReading(timestamp: day.time(row[0]), point: day.point(row[1],row[2]), speedMetersPerSecond: row[3], stepCount: steps)
        }
        let data = model.snapshot
        LedgerBook.shared.prepareSimulatorLedger(day)
        dayDataSnapshot = PlanDayDataSnapshot(day: day.start, sourceRevision: model.dayProjectionRevision, sourceUpdatedAt: day.start,
                                             actuals: data.actuals, places: data.places, travel: data.travel, readings: values, isComplete: true)
        routeReadings = values
        normalizedRouteReadings = values
        historicalPlaybackReadings = values
        routeReadingsLoadState = .loaded(day.start)
        photoMoments = data.photos
        HwarangTouristLook.isOn = true
        let first = day.stops[0]
        mapPosition = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon), distance: 3000))
        mapCameraRevision += 1
        selectedTimelineMinute = Int(first.begin)
        let arguments = ProcessInfo.processInfo.arguments
        do {
            if arguments.contains("-demoExport") {
                try await Task.sleep(for: .seconds(3))
                isPlaybackVideoPresented = true
                return
            }
            if !arguments.contains("-demoSummary") {
                try await Task.sleep(for: .seconds(6))
                startDayPlayback(fromMidnight: false)
                while isDayPlaybackRunning, (dayPlaybackCurrentMinute ?? 0) < day.keys.last![1] - 1 {
                    try await Task.sleep(for: .milliseconds(100))
                }
                stopDayPlayback(resetProgress: false)
            } else { try await Task.sleep(for: .seconds(3)) }
            isDaySummaryPresented = true
            try await Task.sleep(for: .seconds(2))
            withAnimation { daySummaryDetent = .large }
            try await Task.sleep(for: .seconds(4))
            isDaySummaryPresented = false
            try await Task.sleep(for: .milliseconds(700))
            isDailyCardPresented = true
            try await Task.sleep(for: .seconds(17))
            isDailyCardPresented = false
            try await Task.sleep(for: .milliseconds(700))
            isPlaybackVideoPresented = true
        } catch { return }
    }
}

struct SimulatorDayNotice: View {
    let day: SimulatorDay
    let minute: Double
    var body: some View {
        let paid = day.payments.filter { $0.minute <= minute }
        let total = paid.reduce(0) { $0 + $1.amount }
        let stop = day.stops.last { $0.begin <= minute && minute < $0.end }
        let target = day.stops.first { $0.begin > minute }
        let title = stop?.name ?? (target.map { $0.name + " 가는 길" } ?? day.stops.last?.name ?? "")
        let final = minute >= day.stops.last!.end - 30
        let note = minute >= day.memoMinute && minute < (day.media.last(where: { $0.file.hasSuffix(".mp4") })?.minute ?? 0)
        VStack(spacing: 7) {
            HStack(spacing: 5) {
                Text("DEMO").font(.system(size: 10, weight: .bold)).foregroundStyle(.teal)
                Text(String(format: "%02d:%02d", Int(minute)/60, Int(minute)%60)).monospacedDigit()
                Text(title).lineLimit(1)
            }.font(.system(size: 14,weight: .bold)).padding(.horizontal,13).padding(.vertical,8).background(.regularMaterial, in: Capsule())
            if note {
                Label(day.memo, systemImage: "note.text").font(.headline).padding(14).background(Color.yellow.opacity(0.93), in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.black)
            } else if let last = paid.last, minute < last.minute + 25 || final {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: final ? "checkmark.circle.fill" : "creditcard.fill").foregroundStyle(.teal)
                        Text(final ? "오늘의 여행 지출" : "결제 알림").font(.caption.bold())
                        Spacer()
                        Text(final ? "총 \(paid.count)건" : String(format: "%02d:%02d", Int(last.minute)/60, Int(last.minute)%60)).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(final ? "8월 29일" : last.name).font(.system(size: 14,weight: .semibold)).minimumScaleFactor(0.8).lineLimit(1)
                        Spacer()
                        Text("\((final ? total : last.amount).formatted())원").font(.system(size: 17,weight: .bold))
                    }
                    if !final { Text("오늘 누적  \(total.formatted())원").font(.caption).foregroundStyle(.secondary) }
                }.padding(14).frame(width: 296).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }.shadow(color: .black.opacity(0.13),radius: 7,y: 3).padding(.top,95).allowsHitTesting(false)
    }
}
#endif
