import CoreLocation
import UIKit
import XCTest
import TaptionPlanStore
import TaptionLedgerCore
@testable import TaptionPlan

/// VID1029A01: 영상 렌더용 재생 타임라인은 1/fps초씩 결정적으로 전진한다.
@MainActor
final class PlaybackVideoTimelineTests: XCTestCase {
    private let dayStart = Calendar.autoupdatingCurrent.startOfDay(
        for: Date(timeIntervalSince1970: 1_750_000_000)
    )

    func testPhotoCardDimKeepsAlphaAndDarkensAllColorChannels() throws {
        var pixels: [UInt8] = [20, 40, 80, 255, 100, 50, 10, 255]
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: 2, height: 1, bitsPerComponent: 8,
                bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ))
            XCTAssertTrue(MapHomeVideoPhotoInserts.darkenBitmap(context, opacity: 0.25))
        }
        for (actual, expected) in zip(pixels, [15, 30, 60, 255, 75, 38, 8, 255]) {
            XCTAssertLessThanOrEqual(abs(Int(actual) - expected), 1)
        }
    }

    func testSaveValidatesAfterPermissionAndWritesOnlyOnce() async throws {
        var calls: [String] = []
        let url = URL(fileURLWithPath: "/synthetic.mp4")
        try await MapHomePlaybackVideoRenderer.saveToPhotos(url, requestAccess: {
            calls.append("permission")
            return true
        }, isLocked: { false }, validate: { calls.append("selection") }, write: { input in
            XCTAssertEqual(input, url)
            calls.append("write")
            return true
        })
        XCTAssertEqual(calls, ["permission", "selection", "write"])
    }

    func testSaveStopsOnDeniedRevokedOrLocked() async {
        typealias SaveError = MapHomePlaybackVideoRenderer.SaveError
        enum Case: CaseIterable { case denied, revoked, lockedWhileAsking, lockedWhileChecking, writeFailure }
        for scenario in Case.allCases {
            var locked = false
            var checks = 0
            var writes = 0
            do {
                try await MapHomePlaybackVideoRenderer.saveToPhotos(URL(fileURLWithPath: "/synthetic.mp4"),
                    requestAccess: {
                        locked = scenario == .lockedWhileAsking
                        return scenario != .denied
                    }, isLocked: { locked }, validate: {
                        checks += 1
                        locked = scenario == .lockedWhileChecking
                        if scenario == .revoked { throw SaveError.recordsChanged }
                    }, write: { _ in writes += 1; return false })
                XCTFail()
            } catch is CancellationError {
                XCTAssertTrue(locked)
            } catch SaveError.denied {
                XCTAssertEqual(scenario, .denied)
            } catch SaveError.recordsChanged {
                XCTAssertEqual(scenario, .revoked)
            } catch SaveError.writeFailed {
                XCTAssertEqual(scenario, .writeFailure)
            } catch { XCTFail() }
            XCTAssertEqual(checks, scenario == .denied || scenario == .lockedWhileAsking ? 0 : 1)
            XCTAssertEqual(writes, scenario == .writeFailure ? 1 : 0)
        }
    }

    func testCancelledDuringPermissionNeverWrites() async {
        let job = Task { @MainActor in
            try await MapHomePlaybackVideoRenderer.saveToPhotos(URL(fileURLWithPath: "/synthetic.mp4"),
                requestAccess: {
                    withUnsafeCurrentTask { $0?.cancel() }
                    return true
                }, isLocked: { false }, validate: { XCTFail() }, write: { _ in XCTFail(); return true })
        }
        do { try await job.value; XCTFail() }
        catch is CancellationError { }
        catch { XCTFail() }
    }

    func testDayVideoOnlyOffersVisibleRoutineBubblesFromSelectedDay() {
        func bubble(_ offset: Double, _ text: String = "산책", hidden: Bool = false) -> AssistantBubble {
            AssistantBubble(start: dayStart.addingTimeInterval(offset), end: dayStart.addingTimeInterval(offset + 60),
                            text: text, hidden: hidden)
        }
        var event = bubble(15)
        event.kind = .event
        let offered = DayVideoRecord.choices(day: dayStart, memos: [], payments: [],
            bubbles: [bubble(-60), bubble(60), bubble(61), bubble(20, hidden: true), event,
                      bubble(30, "[링크](https://example.org)")], language: .korean, now: dayStart.addingTimeInterval(60))
        XCTAssertEqual(offered.count, 1)
        XCTAssertEqual(offered.first?.isBubble, true)
        XCTAssertEqual(offered.first?.minute, 1)
        XCTAssertEqual(offered.first?.text, "산책")
    }

    func testDayVideoRecordsLimitScopeAndKeepSimultaneousCards() {
        let at = dayStart.addingTimeInterval(60)
        let memo = ActionMemo(occurredAt: at, kind: .idea, text: "시험 메모", createdAt: at, updatedAt: at)
        let payment = LedgerEntry(occurredAt: at, amount: 4200, amountKRW: 4200, title: "가상 상호")
        var cancelled = payment
        cancelled.canceledAt = at
        var income = payment
        income.kind = .income
        var other = payment
        other.occurredAt = dayStart.addingTimeInterval(-1)
        var transfer = payment
        transfer.transfer = LedgerTransfer(kind: .funding, tripID: "test")
        var future = payment
        future.occurredAt = at.addingTimeInterval(1)
        var timeless = memo
        timeless.isTimeless = true
        let choices = DayVideoRecord.choices(day: dayStart, memos: [memo, timeless],
                                             payments: [payment, cancelled, income, other, transfer, future],
                                             language: .korean, now: at)
        XCTAssertEqual(choices.count, 2)
        XCTAssertFalse(choices.contains { $0.text.contains("가상") })
        let frames: [MapHomePlaybackTimeline.Frame] = [(0, nil, 500), (1, nil, 500), (2, nil, 500)]
        let cards = DayVideoRecord.schedule(choices, frames: frames, totalLabel: "합계", suffix: "원")
        XCTAssertNil(cards[0])
        XCTAssertEqual(cards[1]?.count, 2)
        XCTAssertEqual(cards[2]?.first?.text, 4200.formatted() + "원")
        XCTAssertTrue(DayVideoRecord.schedule([], frames: frames, totalLabel: "", suffix: "").isEmpty)
        let notes = DayVideoRecord.schedule(choices.filter { $0.won == nil }, frames: frames, totalLabel: "", suffix: "")
        XCTAssertNil(notes[2])
    }

    func testSimultaneousRecordsKeepOrderAcrossNewIdentifiers() {
        let at = dayStart.addingTimeInterval(60)
        for texts in [["B", "A"], ["A", "B"]] {
            let memos = texts.map { ActionMemo(occurredAt: at, kind: .idea, text: $0, createdAt: at, updatedAt: at) }
            let payment = LedgerEntry(occurredAt: at, amount: 1200, amountKRW: 1200, title: "시험")
            let bubble = AssistantBubble(start: at, end: at.addingTimeInterval(60), text: "산책")
            let choices = DayVideoRecord.choices(day: dayStart, memos: memos, payments: [payment],
                                                 bubbles: [bubble], language: .korean, now: at)
            XCTAssertEqual(choices.map(\.text), [1200.formatted() + "원", "A", "B", "산책"])
        }
    }

    func testDayCardsBetweenClipsAndSummaryAfterLastClip() {
        let steps = TravelShorts.mapSteps(frameCount: 2, fps: 2, photoFrames: [1, 1], secondsPerPhoto: 1)
        let note = DayVideoRecord.Caption(heading: "메모", text: "산책", recordedAt: dayStart.addingTimeInterval(2))
        let summary = DayVideoRecord.Caption(heading: "요약", text: "하루")
        let cards = DayVideoRecord.interleave([1: [note, summary]], steps: steps,
            photoDates: [dayStart, dayStart.addingTimeInterval(3)])
        XCTAssertEqual(cards[3], [note])
        XCTAssertEqual(cards[steps.count - 1], [summary])
        XCTAssertEqual(cards.count, 2)
    }

    func testSummaryDoesNotBridgeHiddenRouteOrInventExpenses() {
        let frames: [MapHomePlaybackTimeline.Frame] = [
            (0, .init(latitude: 1, longitude: 1), 500), (1, .init(latitude: 1, longitude: 1.001), 500),
            (2, nil, 500), (3, .init(latitude: 3, longitude: 2), 500)]
        XCTAssertEqual(DayVideoRecord.visibleMeters(frames), 111, accuracy: 2)
        let cards = DayVideoRecord.schedule([], frames: frames, totalLabel: "합계", suffix: "원",
                                            summaryHeading: "하루", routeLabel: "경로")
        XCTAssertEqual(cards[3]?.first?.heading, "하루")
        XCTAssertEqual(cards[3]?.first?.text.contains("합계"), false)
    }

    func testOpeningBackgroundUsesFirstUnmaskedPointWithoutFillingGPSGap() throws {
        let gap: MapHomePlaybackTimeline.Frame = (0, nil, 3000)
        let hidden: MapHomePlaybackTimeline.Frame = (30, CLLocationCoordinate2D(latitude: 1, longitude: 2), 500)
        let visible: MapHomePlaybackTimeline.Frame = (60, CLLocationCoordinate2D(latitude: 2, longitude: 3), 800)
        let frames = MapHomeRangeTripPlan.masked([gap, hidden, visible], hiddenPlaces: [.init(latitude: 1, longitude: 2)])
        let opening = try XCTUnwrap(MapHomePlaybackVideoRenderer.openingBackground(frames))
        XCTAssertEqual(opening.coordinate?.latitude, 2)
        XCTAssertEqual(opening.coordinate?.longitude, 3)
        XCTAssertNil(frames[0].coordinate)
        XCTAssertNil(MapHomePlaybackVideoRenderer.openingBackground([visible]))
        XCTAssertNil(MapHomePlaybackVideoRenderer.openingBackground([gap]))
        XCTAssertNil(MapHomePlaybackVideoRenderer.openingBackground([]))
    }

    private func inputs(
        end: Double = 600,
        ranges: [MapHomePlaybackMovementRange] = [],
        readings: [SensorReading] = []
    ) -> MapHomePlaybackDriver.Inputs {
        MapHomePlaybackDriver.Inputs(
            startMinute: 0,
            endMinute: end,
            movingRanges: ranges,
            dayStart: dayStart,
            readings: readings,
            travel: [],
            places: [],
            zoomPlan: MapHomePlaybackZoomPlan(inputs: [])
        )
    }

    /// 10분마다 조금씩 북쪽으로 옮겨 가는 센서 기록.
    private func readings() -> [SensorReading] {
        (0...60).map { index in
            SensorReading(
                timestamp: dayStart.addingTimeInterval(Double(index) * 600),
                point: GeoPoint(latitude: 37.5 + Double(index) * 0.001, longitude: 127.0, altitude: 20,
                                horizontalAccuracy: 5, verticalAccuracy: 3),
                motion: .walking, motionConfidence: .high, sequence: index
            )
        }
    }

    private func timeline(_ inputs: MapHomePlaybackDriver.Inputs) -> MapHomePlaybackTimeline {
        MapHomePlaybackTimeline(inputs: inputs, projection: nil)
    }

    func testStationarySpanFrameCount() {
        let rate = MapHomeDayPlaybackMath.stationaryMinutesPerSecond
        let frames = Array(timeline(inputs()).frames(fps: 60))
        // 초당 120분이면 600분은 5초, 60fps로 300프레임.
        XCTAssertEqual(frames.count, Int((600 / rate * 60).rounded()))
        if rate == 120 { XCTAssertEqual(frames.count, 300) }
        XCTAssertEqual(frames.last?.minute ?? 0, 600, accuracy: 0.000_001)
    }

    func testMovingRangeSlowsPlayback() {
        let stationary = MapHomeDayPlaybackMath.stationaryMinutesPerSecond
        let moving = MapHomeDayPlaybackMath.movingMinutesPerSecond
        let range = MapHomePlaybackMovementRange(startMinute: 100, endMinute: 110)
        let frames = Array(timeline(inputs(ranges: [range])).frames(fps: 60))
        let seconds = 100 / stationary + 10 / moving + 490 / stationary
        XCTAssertEqual(frames.count, Int((seconds * 60).rounded()))
    }

    func testMinutesIncreaseMonotonically() {
        let range = MapHomePlaybackMovementRange(startMinute: 200, endMinute: 230, mode: .walking)
        let minutes = timeline(inputs(ranges: [range])).frames(fps: 60).map(\.minute)
        XCTAssertFalse(minutes.isEmpty)
        for (previous, next) in zip(minutes, minutes.dropFirst()) {
            XCTAssertGreaterThan(next, previous)
        }
    }

    func testCoordinatesMatchResolveOrGap() throws {
        let sample = readings()
        var raw = timeline(inputs(readings: sample))
        raw.smoothsPath = false
        let frames = Array(raw.frames(fps: 60))
        for index in stride(from: 0, to: frames.count, by: 37) {
            let frame = frames[index]
            let date = dayStart.addingTimeInterval(frame.minute * 60)
            let expected = try XCTUnwrap(MapHomePlaybackLocation.resolveOrGap(
                at: date, frame: nil, normalizedReadings: sample, travel: [], places: []
            )).cameraCoordinate
            let actual = try XCTUnwrap(frame.coordinate)
            XCTAssertEqual(actual.latitude, expected.latitude, accuracy: 0.000_000_1)
            XCTAssertEqual(actual.longitude, expected.longitude, accuracy: 0.000_000_1)
        }
    }

    func testNoPositionKeepsCameraDistance() {
        let frames = Array(timeline(inputs()).frames(fps: 60))
        XCTAssertTrue(frames.allSatisfy { $0.coordinate == nil })
        XCTAssertTrue(frames.allSatisfy { $0.cameraDistance == MapHomeStartupCameraPolicy.distance })
    }

    func testOutputIsDeterministic() {
        let range = MapHomePlaybackMovementRange(startMinute: 120, endMinute: 180, mode: .car)
        let line = timeline(inputs(ranges: [range], readings: readings()))
        let first = Array(line.frames(fps: 60))
        let second = Array(line.frames(fps: 60))
        XCTAssertEqual(first.count, second.count)
        for (lhs, rhs) in zip(first, second) {
            XCTAssertEqual(lhs.minute, rhs.minute)
            XCTAssertEqual(lhs.cameraDistance, rhs.cameraDistance)
            XCTAssertEqual(lhs.coordinate?.latitude, rhs.coordinate?.latitude)
            XCTAssertEqual(lhs.coordinate?.longitude, rhs.coordinate?.longitude)
        }
    }

    func testEmptySpanHasNoFrames() {
        XCTAssertTrue(Array(timeline(inputs(end: 0)).frames(fps: 60)).isEmpty)
    }
}

#if DEBUG && targetEnvironment(simulator)
extension PlaybackVideoTimelineTests {
    func testMovieTimingAndSpendingFollowDemoRecords() {
        let day = SimulatorDay(
            date: "2026-08-29", synthetic: true,
            points: [[420, 1, 2, 0], [500, 3, 4, 0], [600, 5, 6, 0]], keys: [[0, 420], [10, 500], [12, 600], [30, 780]],
            stops: [], trips: [], media: [],
            payments: [.init(minute: 450, name: "카페", amount: 4200),
                       .init(minute: 660, name: "식당", amount: 14000)],
            cues: [], memo: "시험 메모", memoMinute: 660
        )
        var cursor = 0
        XCTAssertEqual(day.movieCoordinate(at: 410, cursor: &cursor)?.latitude, 1)
        XCTAssertEqual(day.movieCoordinate(at: 460, cursor: &cursor)?.longitude, 3)
        XCTAssertEqual(day.movieCoordinate(at: 550, cursor: &cursor)?.latitude, 4)
        XCTAssertEqual(day.movieCoordinate(at: 780, cursor: &cursor)?.longitude, 6)
        XCTAssertEqual(day.movieCoordinate(at: 420, cursor: &cursor)?.latitude, 1)
        XCTAssertEqual(day.totalSpent, 18200)
        XCTAssertEqual(day.seconds(at: 550), 11, accuracy: 0.001)
        XCTAssertEqual(day.seconds(at: day.memoMinute), 18, accuracy: 0.001)
        for tick in 0...720 {
            let time = Double(tick) / 24
            XCTAssertEqual(day.seconds(at: day.minute(at: time)), time, accuracy: 0.0001)
        }
        XCTAssertEqual(day.movieSeconds, 35)
        XCTAssertEqual(day.minute(at: day.movieSeconds), 780)
    }
}
#endif
