#if BENCH
import AVFoundation
#endif
import Foundation
import MachO
import QuartzCore
import SeasonPackKit
import UIKit

/// 손짓별 끊김 계측(대표 지시 "터치·팝업·드래그 최적화", ARC1030A07).
///
/// 팝업·시트 열기, 사이드바 드래그, 지도 팬·핀치가 진행되는 동안 화면 틱 간격을 재서 `interaction_stats`로 남긴다.
/// 화면 틱이 늦은 만큼 메인 스레드가 막힌 것이라, 어느 손짓에서 몇 ms가 막히는지 실사용 기기 로그로 볼 수 있다.
/// 표시 링크는 측정 중에만 돌고, 값은 로그 정리에 걸리는 단어를 피해 적는다.
@MainActor
final class MapHomeInteractionMonitor {
    static let shared = MapHomeInteractionMonitor()

    private struct Phase {
        let name: String
        let startedAt: TimeInterval
        var lastTick: TimeInterval?
        var frames = 0
        var over12 = 0
        var over20 = 0
        var over40 = 0
        var over50 = 0
        var maximumMs = 0.0
        var firstMs: Double?
        /// 메인 스레드가 실제로 쓴 CPU 시간. 기기가 바빠도 흔들리지 않아 전후 비교에 쓴다(SHT1102A01).
        let startedCPU: Double
        var lastCPU: Double
        var maximumFrameCPUMs = 0.0
        var lastCallback: TimeInterval?
        var longestCallbackGapMs = 0.0
        var cpuAtLongestGapMs = 0.0
        /// 고정 길이 측정(시트 열기)이면 끝나는 시각. 손짓 측정이면 nil.
        let deadline: TimeInterval?
        /// 마지막 갱신 뒤 이 시간이 지나면 끝난다(지도 손짓처럼 끝을 알려 주지 않는 것).
        let idleTimeout: TimeInterval?
        var lastTouch: TimeInterval
    }

    private final class Ticker: NSObject {
        var onTick: ((CFTimeInterval) -> Void)?
        @objc func tick(_ link: CADisplayLink) { onTick?(link.timestamp) }
    }

    private var phases: [String: Phase] = [:]
    private var link: CADisplayLink?
    private let ticker = Ticker()

    func begin(_ name: String, duration: TimeInterval? = nil, idleTimeout: TimeInterval? = nil) {
        guard phases[name] == nil else { touch(name); return }
        let now = ProcessInfo.processInfo.systemUptime
        let cpu = Self.mainThreadCPUMs()
        phases[name] = Phase(
            name: name, startedAt: now, startedCPU: cpu, lastCPU: cpu, deadline: duration.map { now + $0 },
            idleTimeout: idleTimeout, lastTouch: now
        )
        startLinkIfNeeded()
    }

    /// 진행 중인 측정을 늘린다. 측정이 없으면 아무 일도 하지 않는다.
    func touch(_ name: String) {
        guard var phase = phases[name] else { return }
        phase.lastTouch = ProcessInfo.processInfo.systemUptime
        phases[name] = phase
    }

    func end(_ name: String) {
        guard let phase = phases.removeValue(forKey: name) else { return }
        record(phase)
        stopLinkIfIdle()
    }

    private func startLinkIfNeeded() {
        guard link == nil else { return }
        ticker.onTick = { [weak self] timestamp in self?.tick(timestamp) }
        let link = CADisplayLink(target: ticker, selector: #selector(Ticker.tick(_:)))
        // 시트가 움직이는 동안만 화면을 ProMotion 120Hz로 유지한다. 재는 동안 끝나면 다시 내려간다(SHT1102A01).
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopLinkIfIdle() {
        guard phases.isEmpty else { return }
        link?.invalidate()
        link = nil
    }

    private static func mainThreadCPUMs() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000
    }

    private func tick(_ timestamp: CFTimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        let cpu = Self.mainThreadCPUMs()
        var finished: [String] = []
        for name in phases.keys {
            guard var phase = phases[name] else { continue }
            if let last = phase.lastTick {
                let gap = (timestamp - last) * 1_000
                phase.frames += 1
                if gap > 12 { phase.over12 += 1 }
                if gap > 20 { phase.over20 += 1 }
                if gap > 40 { phase.over40 += 1 }
                if gap > 50 { phase.over50 += 1 }
                phase.maximumMs = max(phase.maximumMs, gap)
            } else {
                phase.firstMs = (now - phase.startedAt) * 1_000
            }
            // 표시 링크의 프레임 시각과 실제 콜백 도착 시각은 밀릴 때 달라질 수 있다.
            let elapsed = (now - (phase.lastCallback ?? phase.startedAt)) * 1_000
            if elapsed > phase.longestCallbackGapMs {
                phase.longestCallbackGapMs = elapsed
                phase.cpuAtLongestGapMs = cpu - phase.lastCPU
            }
            phase.lastCallback = now
            phase.lastTick = timestamp
            phase.maximumFrameCPUMs = max(phase.maximumFrameCPUMs, cpu - phase.lastCPU)
            phase.lastCPU = cpu
            phases[name] = phase
            let expired = phase.deadline.map { now >= $0 } ?? false
            let idle = phase.idleTimeout.map { now - phase.lastTouch >= $0 } ?? false
            if expired || idle { finished.append(name) }
        }
        for name in finished { end(name) }
    }

    private func record(_ phase: Phase) {
        guard phase.frames > 0 || phase.firstMs != nil else { return }
        #if DEBUG || BENCH
        if MapHomePerfBench.isRequested {
            MapHomePerfBench.emit(phase.name, [
                "frames": Double(phase.frames), "over20": Double(phase.over20), "over40": Double(phase.over40),
                "max_ms": phase.maximumMs, "first_ms": phase.firstMs ?? -1,
                "wall_ms": (ProcessInfo.processInfo.systemUptime - phase.startedAt) * 1_000,
                "cpu_ms": phase.lastCPU - phase.startedCPU, "max_frame_cpu_ms": phase.maximumFrameCPUMs,
            ])
        }
        #endif
        // RVQ1208A02: 끊긴 손짓·팝업(가장 긴 틱 50ms 이상)은 PostHog에도 보낸다. 값은 가장 긴 틱, 구간은 50ms 넘은 틱 수.
        if PlanAnalytics.reportsInteraction(name: phase.name, maximumMs: phase.maximumMs) {
            PlanAnalytics.perf("ui_" + phase.name, milliseconds: Int(phase.maximumMs.rounded()), valueBucket: PlanAnalytics.bucket(phase.over50))
        }
        TaptionDiagnosticsLog.record(
            "interaction_stats",
            fields: ["name": phase.name],
            metrics: [
                "frames": Double(phase.frames), "over12": Double(phase.over12), "over20": Double(phase.over20),
                "over40": Double(phase.over40), "over50": Double(phase.over50),
                "max_ms": phase.maximumMs.rounded(), "first_ms": (phase.firstMs ?? -1).rounded(),
                "wall_ms": ((ProcessInfo.processInfo.systemUptime - phase.startedAt) * 1_000).rounded(),
                "cpu_ms": (phase.lastCPU - phase.startedCPU).rounded(),
                "max_frame_cpu_ms": phase.maximumFrameCPUMs.rounded(),
                "callback_gap_ms": phase.longestCallbackGapMs.rounded(),
                "callback_gap_cpu_ms": phase.cpuAtLongestGapMs.rounded(),
            ]
        )
    }
}

#if DEBUG || BENCH
/// 측정용: `-autoBenchSheets`면 지도가 뜬 뒤 하단 시트를 차례로 여닫아 상태를 바꾼 순간부터의 프레임 간격을 남긴다(SHT1102A01).
/// 첫 회(cold)는 시트를 처음 만드는 비용, 이후(warm)는 다시 여는 비용이다.
@MainActor
enum MapHomeSheetBench {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-autoBenchSheets") }

    static func run(selectDate: (Date) -> Void, sheets: [(name: String, set: (Bool) -> Void)]) async {
        // `-benchDaysAgo=4`면 그날을 고른 상태로 잰다(넣어 둔 원본이 있는 날).
        if let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-benchDaysAgo=") })?
            .dropFirst("-benchDaysAgo=".count), let days = Int(value),
           let date = Calendar.autoupdatingCurrent.date(byAdding: .day, value: -days, to: .now) {
            try? await Task.sleep(for: .seconds(3))
            selectDate(date)
        }
        try? await Task.sleep(for: .seconds(25))
        // `-benchSheets=recording`이면 그 시트만 연다(표본 분석을 시트별로 나눈다).
        let only = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("-benchSheets=") }
        for round in 0..<6 {
            for sheet in sheets where only?.contains(sheet.name) ?? true {
                MapHomeInteractionMonitor.shared.begin(
                    "bench_sheet_\(sheet.name)_\(round == 0 ? "cold" : "warm")", duration: 1.2
                )
                sheet.set(true)
                try? await Task.sleep(for: .seconds(1.6))
                sheet.set(false)
                try? await Task.sleep(for: .seconds(1.2))
            }
        }
        TaptionDiagnosticsLog.record("bench_sheets_done")
    }
}
/// 측정용: `-autoBenchLedgerScroll`이면 가계부를 열고 목록을 일정한 속도로 굴리며 프레임 간격을 남긴다(LGS1115A01).
/// 기록이 적으면 보기 기록을 넣었다가 끝나면 지운다. 시뮬레이터 Debug에서만 쓴다.
@MainActor
enum LedgerScrollBench {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-autoBenchLedgerScroll") }
    private static let marker = "bench-LGS1115A01"

    private static var started = false

    static func run() async {
        guard !started else { return }
        started = true
        try? await Task.sleep(for: .seconds(8))
        let book = LedgerBook.shared
        await book.load()
        let monthStart = Calendar.autoupdatingCurrent.dateInterval(of: .month, for: .now)?.start ?? .now
        let titles = ["점심 식당", "모퉁이 카페 라떼", "가상고속도로 통행료", "마트 장보기", "택시", "서점", "약국", "주유소"]
        var seeded: [UUID] = []
        for index in 0..<300 {
            var entry = LedgerEntry(occurredAt: min(.now, monthStart.addingTimeInterval(Double(index) * 2.3 * 3_600)), amount: Double(1_000 + index * 37), title: titles[index % titles.count])
            entry.category = LedgerCategory.allCases[index % LedgerCategory.allCases.count]
            entry.note = marker
            if index % 3 == 0 { entry.source = .message }
            seeded.append(await book.save(entry).id)
        }
        print("LGSBENCH opening")
        try? await Task.sleep(for: .seconds(1))
        LedgerPresenter.shared.isPresented = true
        try? await Task.sleep(for: .seconds(4))
        MapHomeInteractionMonitor.shared.begin("bench_ledger_scroll_idle")
        try? await Task.sleep(for: .seconds(4))
        MapHomeInteractionMonitor.shared.end("bench_ledger_scroll_idle")
        let speed = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("-ledgerBenchSpeed=") }.flatMap { Double($0.dropFirst("-ledgerBenchSpeed=".count)) } ?? 1_800
        for round in ["cold", "warm", "warm2"] {
            guard let scroll = listScrollView() else { print("LGSBENCH no scroll view"); break }
            let top = -scroll.adjustedContentInset.top
            scroll.setContentOffset(CGPoint(x: 0, y: top), animated: false)
            try? await Task.sleep(for: .seconds(1))
            let limit = scroll.contentSize.height - scroll.bounds.height
            MapHomeInteractionMonitor.shared.begin("bench_ledger_scroll_\(round)")
            let began = CACurrentMediaTime()
            // 초당 1,800pt로 4초: 손가락으로 빠르게 굴리는 정도.
            while CACurrentMediaTime() - began < 4 {
                let y = min(limit, top + (CACurrentMediaTime() - began) * speed)
                scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(4))
            }
            MapHomeInteractionMonitor.shared.end("bench_ledger_scroll_\(round)")
            try? await Task.sleep(for: .seconds(1))
        }
        LedgerPresenter.shared.isPresented = false
        // 닫은 뒤 홈이 따라잡는 구간도 잰다. 바깥 스크립트가 이 줄을 보고 화면을 찍는다.
        print("LGSBENCH closed")
        MapHomeInteractionMonitor.shared.begin("bench_ledger_after_close")
        try? await Task.sleep(for: .seconds(5))
        MapHomeInteractionMonitor.shared.end("bench_ledger_after_close")
        for id in seeded { await book.delete(id) }
        print("LGSBENCH done")
    }

    private static func listScrollView() -> UIScrollView? {
        func find(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height * 2 { return scroll }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows {
            var controller = window.rootViewController
            while let presented = controller?.presentedViewController { controller = presented }
            if let view = controller?.view, let found = find(view) { return found }
        }
        return nil
    }
}

/// 측정용: `-autoBenchPerf`면 첫 화면 → 대기 → 날짜 바꾸기 → 시간 끌기 → 지도 밀기 → 가계부·여행 열기를 차례로 돌리고
/// 숫자만 `PRFBENCH` 줄로 찍는다(PRF1116A01). 기록 내용·좌표는 찍지 않는다.
@MainActor
enum MapHomePerfBench {
    static func dateAnchor() -> Date? {
        guard let argument = ProcessInfo.processInfo.arguments
            .first(where: { $0.hasPrefix("-benchDateAnchorEpoch=") }) else { return .now }
        let text = argument.dropFirst("-benchDateAnchorEpoch=".count)
        guard let epoch = TimeInterval(text), epoch.isFinite else { return nil }
        return Date(timeIntervalSince1970: epoch)
    }

    #if BENCH || (DEBUG && targetEnvironment(simulator))
    // SwiftUI에 최종 시간표가 전달된 시각과 그 이후 첫 화면 주사 시각을 분리한다.
    @MainActor
    final class RailProbe: NSObject {
        static let shared = RailProbe()
        private var start: CFTimeInterval?
        private var updated: CFTimeInterval = 0
        private var link: CADisplayLink?

        func begin() {
            link?.invalidate()
            link = nil
            start = CACurrentMediaTime()
        }

        func updatedRail(segments: Int) {
            guard let start, link == nil else { return }
            updated = CACurrentMediaTime()
            MapHomePerfBench.emit("rail_update", ["ms": (updated - start) * 1000, "segments": Double(segments)])
            let next = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link = next
            next.add(to: .main, forMode: .common)
        }

        @objc private func tick(_ sender: CADisplayLink) {
            guard sender === link, let start, sender.timestamp >= updated else { return }
            sender.invalidate()
            link = nil
            self.start = nil
            MapHomePerfBench.emit("rail_refresh", ["ms": (sender.timestamp - start) * 1000])
        }
    }
    #endif

    struct Actions {
        let measureSearch: () async -> Void
        let isReady: () -> Bool
        let isLocked: () -> Bool
        let selectDaysAgo: (Int, Date) -> Void
        let isDayLoaded: () -> Bool
        let dayRowCount: () -> Int
        let setMinute: (Int?) -> Void
        let setScrubbing: (Bool) -> Void
        let setLedger: (Bool) -> Void
        let setTravel: (Bool) -> Void
        var setCalendar: (Bool) -> Void = { _ in }
        var setMenu: (Bool) -> Void = { _ in }
        let startPlayback: () -> Void
        let isPlaybackRunning: () -> Bool
        var makeVideo: () -> MapHomePlaybackVideoRenderer? = { nil }
    }

    /// `-benchOnly=idle,date,playback`처럼 고른 항목만 잰다(PRF1117A02). 없으면 예전 순서(재생 빼고) 그대로다.
    static func runs(_ phase: String) -> Bool {
        guard let only = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-benchOnly=") }) else {
            return phase != "playback"
        }
        return only.dropFirst("-benchOnly=".count).split(separator: ",").contains { $0 == phase }
    }

    static func playbackDaysAgo(arguments: [String] = ProcessInfo.processInfo.arguments) -> Int {
        guard let argument = arguments.first(where: { $0.hasPrefix("-benchPlaybackDaysAgo=") }),
              let days = Int(argument.dropFirst("-benchPlaybackDaysAgo=".count)),
              (0...3_650).contains(days) else { return 1 }
        return days
    }

    /// `-benchSample`이면 항목마다 메인 스레드 표본을 뜬다(측정값이 조금 늘어 전후 비교와 섞지 않는다).
    static let samples = ProcessInfo.processInfo.arguments.contains("-benchSample")

    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-autoBenchPerf") }

    #if BENCH
    /// 측정 전용. 앱 임시 폴더에 준비한 합성 경로와 번호가 붙은 그림만 읽는다.
    private static func renderRangeFixture(_ folder: URL) async throws {
        struct Fixture: Decodable {
            let synthetic: Bool
            let samples: [MapHomeRangeTripPlan.Sample]
            let photos: [Double]
            let videoIndex: Int?
        }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: folder.appendingPathComponent("fixture.json")))
        guard fixture.synthetic, let first = fixture.samples.first, let last = fixture.samples.last,
              let style = MapDisplayStyle.mapLibreRPG.runtimeStyle.mapHomeVectorStyle,
              let plan = MapHomeRangeTripPlan.make(samples: fixture.samples,
                  span: TimeSpan(start: Date(timeIntervalSinceReferenceDate: first.time),
                                 end: Date(timeIntervalSinceReferenceDate: last.time)),
                  durationSeconds: 30) else { throw MapHomePlaybackVideoError.empty }
        let overlay = MapHomeRangeVideoOverlay(plan: plan, language: .korean, accessoryID: nil, samples: fixture.samples)
        let renderer = MapHomePlaybackVideoRenderer(style: style, frames: { plan.frames(fps: $0) }, overlay: overlay)
        renderer.fps = MapHomePlaybackVideoRenderer.rangeFPS
        renderer.capturesAtPlaybackSpeed = true
        let photos = fixture.photos.enumerated().map { index, time in
            MapHomeVideoPhotoInserts.Photo(id: String(index), takenAt: Date(timeIntervalSinceReferenceDate: time),
                                           caption: "여행 기록 \(index + 1)", isVideo: index == fixture.videoIndex)
        }
        renderer.photoInserts = MapHomeVideoPhotoInserts(photos: photos, dateOfFrame: { index, _, fps in
            plan.position(atSecond: Double(index) / Double(fps)).map { Date(timeIntervalSinceReferenceDate: $0.time) }
        }, videoSource: { _ in AVURLAsset(url: folder.appendingPathComponent("clip.mp4")) }, loadImage: { id in UIImage(contentsOfFile: folder.appendingPathComponent(id + ".png").path) })
        let start = CACurrentMediaTime()
        var progress = -1
        let url = try await renderer.render { value in
            let step = Int(value * 10)
            if step > progress {
                progress = step
                print("PRFBENCH range step=\(step) timeouts=\(renderer.timeoutCount)")
            }
        }
        try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent("result.mp4"))
        emit("range", ["ms": (CACurrentMediaTime() - start) * 1000, "timeouts": Double(renderer.timeoutCount),
                       "photos": Double(photos.count), "days": Double(plan.dayCount)])
    }
    #endif

    static func run(_ actions: Actions) async {
        guard let dateAnchor = dateAnchor() else {
            report("failed invalid_date_anchor")
            return
        }
        let previousIdle = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = previousIdle }
        func reportState() -> Bool {
            let active = UIApplication.shared.applicationState == .active
            let live = MapHomeCoverSet.isHomeLive(isSceneActive: active, isCovered: MapHomeLiveGate.shared.isCovered)
            let locked = actions.isLocked()
            emit("state", ["active": active ? 1 : 0, "live": live ? 1 : 0, "locked": locked ? 1 : 0])
            return live && !locked
        }
        await waitUntil(timeout: 60, actions.isReady)
        guard actions.isReady() else {
            _ = reportState()
            report("failed shell_timeout")
            return
        }
        // 열 상태(0 보통 · 1 약간 · 2 심함 · 3 위험)를 같이 남긴다. 앞 측정의 열기로 CPU가 느려진 회차를 가린다(PRF1117A01).
        emit("launch", [
            "ready_ms": sinceProcessStartMs(), "thermal": Double(ProcessInfo.processInfo.thermalState.rawValue),
            "main_cpu_ms": mainCPUMs(), "all_cpu_ms": processCPUMs(),
        ])
        await waitUntil(timeout: 30, actions.isDayLoaded)
        guard actions.isDayLoaded() else {
            _ = reportState()
            report("failed initial_day_timeout")
            return
        }
        emit("launch", ["day_loaded_ms": sinceProcessStartMs(), "rows": Double(actions.dayRowCount())])
        #if BENCH
        if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-benchRange=") }),
           let key = UUID(uuidString: String(arg.dropFirst("-benchRange=".count))) {
            do { try await renderRangeFixture(FileManager.default.temporaryDirectory.appendingPathComponent(key.uuidString)) }
            catch { print("PRFBENCH range failed \(type(of: error))") }
            report("done")
            return
        }
        #endif
        // `-benchLaunchOnly`: 콜드 실행만 잰다(PRF1117A01). 늦게 닫히는 시작 게이트까지 받으려고 잠깐 기다린다.
        if ProcessInfo.processInfo.arguments.contains("-benchLaunchOnly") {
            try? await Task.sleep(for: .seconds(3))
            // 시즌 팩이 켜져 있었는지(LAG1120A01). 팩은 시작 뒤에 읽히므로 3초 뒤에 본다. 켬/끔 비교가 맞는지 확인하는 숫자만 남긴다.
            emit("season", ["active": SeasonPackCenter.shared.active == nil ? 0 : 1, "version": Double(SeasonPackCenter.shared.active?.version ?? 0)])
            report("done")
            return
        }
        try? await Task.sleep(for: .seconds(25))
        if ProcessInfo.processInfo.arguments.contains("-benchRecordSearch") { await actions.measureSearch() }
        if runs("idle") {
            for round in 0..<3 {
                let main = mainCPUMs(), all = processCPUMs()
                if samples, round == 0 { MapHomeBenchSampler.shared.start() }
                try? await Task.sleep(for: .seconds(10))
                if samples, round == 0 { MapHomeBenchSampler.shared.stop("idle") }
                emit("idle", ["round": Double(round), "main_cpu_ms": mainCPUMs() - main, "all_cpu_ms": processCPUMs() - all, "footprint_mb": footprintMB().now])
            }
        }
        // 날짜 바꾸기: 처음 여는 날 셋(-1·-2·-3), 다시 여는 날 셋.
        if runs("date") {
            // `-benchDateDays=10,20,40`이면 그 날들을 연다(옛 날짜 측정).
            let chosen = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("-benchDateDays=") }
                .map { $0.dropFirst("-benchDateDays=".count).split(separator: ",").compactMap { Int($0) } } ?? [1, 2, 3]
            let sampleLoad = ProcessInfo.processInfo.arguments.contains("-benchDateLoadSample")
            for (index, days) in (chosen + chosen).enumerated() {
                guard reportState() else {
                    report("failed home_unavailable")
                    return
                }
                let name = "date_\(index < chosen.count ? "cold" : "warm")"
                let began = ProcessInfo.processInfo.systemUptime, main = mainCPUMs()
                MapHomeInteractionMonitor.shared.begin("bench_\(name)", duration: 3)
                if samples || sampleLoad { MapHomeBenchSampler.shared.start() }
                #if BENCH || (DEBUG && targetEnvironment(simulator))
                RailProbe.shared.begin()
                #endif
                stage("date_selected")
                actions.selectDaysAgo(days, dateAnchor)
                stage("date_selection_returned")
                await Task.yield()
                await waitUntil(timeout: 20, actions.isDayLoaded)
                guard actions.isDayLoaded() else {
                    if samples || sampleLoad { MapHomeBenchSampler.shared.stop("date_timeout") }
                    report("failed date_timeout")
                    return
                }
                let loaded = (ProcessInfo.processInfo.systemUptime - began) * 1_000
                if sampleLoad {
                    MapHomeBenchSampler.shared.stop(name + "_load")
                    try? await Task.sleep(for: .seconds(4))
                } else if samples {
                    try? await Task.sleep(for: .seconds(max(0, 3 - loaded / 1_000)))
                    MapHomeBenchSampler.shared.stop("date")
                    try? await Task.sleep(for: .seconds(1))
                } else {
                    try? await Task.sleep(for: .seconds(4))
                }
                emit(name, ["days_ago": Double(days), "loaded_ms": loaded, "main_cpu_4s_ms": mainCPUMs() - main, "rows": Double(actions.dayRowCount())])
            }
        }
        // 시간 끌기: 손가락으로 끌 때처럼 「끄는 중」을 켜고 화면 틱(16ms)마다 고른 분을 옮긴다(3초에 하루 왕복).
        // 사이드바의 손짓 판정만 거치지 않는다.
        if runs("scrub") {
            actions.selectDaysAgo(1, dateAnchor)
            await waitUntil(timeout: 20, actions.isDayLoaded)
            try? await Task.sleep(for: .seconds(4))
            for _ in 0..<3 {
                MapHomeInteractionMonitor.shared.begin("bench_scrub")
                actions.setScrubbing(true)
                let began = CACurrentMediaTime()
                var last: Int?
                while CACurrentMediaTime() - began < 6 {
                    let phase = (CACurrentMediaTime() - began).truncatingRemainder(dividingBy: 3) / 3
                    let minute = Int((1 - abs(phase * 2 - 1)) * 1_439)
                    if minute != last { actions.setMinute(minute); last = minute }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                actions.setScrubbing(false)
                MapHomeInteractionMonitor.shared.end("bench_scrub")
                try? await Task.sleep(for: .seconds(2))
            }
            actions.setMinute(nil)
        }
        if runs("pan"), ProcessInfo.processInfo.arguments.contains("-autoBenchMapPan") {
            for _ in 0..<3 {
                MapHomeInteractionMonitor.shared.begin("bench_pan")
                NotificationCenter.default.post(name: MapHomeVectorBenchPan.notification, object: nil)
                try? await Task.sleep(for: .seconds(MapHomeVectorBenchPan.seconds))
                MapHomeInteractionMonitor.shared.end("bench_pan")
                try? await Task.sleep(for: .seconds(3))
            }
        }
        let opened: [(String, (Bool) -> Void)] = runs("open") ? [("ledger", actions.setLedger), ("travel", actions.setTravel)] : []
        // `-benchOnly=panels`: 달력·메뉴 열기(PRF1210A09).
        let panels: [(String, (Bool) -> Void)] = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-benchOnly=") && $0.contains("panels") }
            ? [("calendar", actions.setCalendar), ("menu", actions.setMenu)] : []
        if !opened.isEmpty || !panels.isEmpty {
            for (name, set) in opened + panels {
                for round in 0..<4 {
                    MapHomeInteractionMonitor.shared.begin("bench_open_\(name)_\(round == 0 ? "cold" : "warm")", duration: 1.5)
                    if samples, round > 0 { MapHomeBenchSampler.shared.start() }
                    set(true)
                    if samples, round > 0 {
                        try? await Task.sleep(for: .seconds(1.5))
                        MapHomeBenchSampler.shared.stop("open_\(name)_warm")
                        try? await Task.sleep(for: .seconds(1.5))
                    } else {
                        try? await Task.sleep(for: .seconds(3))
                    }
                    set(false)
                    try? await Task.sleep(for: .seconds(2.5))
                }
            }
        }
        // 하루 재생: 고른 날을 처음부터 끝까지(`playback` 줄은 재생이 끝날 때 구동기가 찍는다).
        if runs("playback") {
            let daysAgo = playbackDaysAgo()
            for _ in 0..<(samples ? 1 : 3) {
                actions.selectDaysAgo(daysAgo, dateAnchor)
                await waitUntil(timeout: 20, actions.isDayLoaded)
                guard actions.isDayLoaded() else {
                    report("failed playback_date_timeout")
                    return
                }
                emit("playback_source", ["days_ago": Double(daysAgo), "rows": Double(actions.dayRowCount())])
                try? await Task.sleep(for: .seconds(8))
                if samples { MapHomeBenchSampler.shared.start() }
                actions.startPlayback()
                try? await Task.sleep(for: .seconds(2))
                await waitUntil(timeout: 240) { !actions.isPlaybackRunning() }
                if samples { MapHomeBenchSampler.shared.stop("playback") }
                try? await Task.sleep(for: .seconds(3))
            }
        }
        #if BENCH
        if let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-benchDayVideo=") }),
           let key = UUID(uuidString: String(arg.dropFirst("-benchDayVideo=".count))) {
            actions.selectDaysAgo(playbackDaysAgo(), dateAnchor)
            await waitUntil(timeout: 20, actions.isDayLoaded)
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return report("failed video_cancelled") }
            // 처음 로드된 뒤에도 센서 갱신으로 같은 날의 자료를 다시 읽을 수 있다.
            await waitUntil(timeout: 20) { actions.isDayLoaded() && actions.dayRowCount() > 0 }
            let sourceRows = actions.dayRowCount()
            guard !Task.isCancelled, reportState(), actions.isDayLoaded(), sourceRows > 0,
                  let renderer = actions.makeVideo() else { return report("failed video_source") }
            let start = CACurrentMediaTime()
            do {
                let url = try await renderer.render { _ in }
                let target = FileManager.default.temporaryDirectory.appendingPathComponent(key.uuidString + ".mp4")
                try FileManager.default.moveItem(at: url, to: target)
                emit("video", ["ms": (CACurrentMediaTime() - start) * 1000,
                               "timeouts": Double(renderer.timeoutCount), "rows": Double(sourceRows)])
            } catch { return report("failed video_render") }
        }
        #endif
        actions.selectDaysAgo(0, dateAnchor)
        try? await Task.sleep(for: .seconds(3))
        let memory = footprintMB()
        emit("memory", ["footprint_mb": memory.now, "peak_mb": memory.peak])
        report("done")
    }

    static func emit(_ name: String, _ values: [String: Double]) {
        let body = values.sorted { $0.key < $1.key }.map { "\($0.key)=\(($0.value * 10).rounded() / 10)" }.joined(separator: " ")
        report("\(name) \(body)")
    }

    nonisolated private static func report(_ line: String) {
        FileHandle.standardOutput.write(Data("PRFBENCH \(line)\n".utf8))
    }

    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) async {
        let began = ProcessInfo.processInfo.systemUptime
        while !condition(), ProcessInfo.processInfo.systemUptime - began < timeout {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private static func mainCPUMs() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000 }

    private static func processCPUMs() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1_000_000 }

    /// 시작 단계별 시각(PRF1117A01). 프로세스 시작부터 잰 ms만 찍는다.
    nonisolated static func stage(_ name: String) {
        guard ProcessInfo.processInfo.arguments.contains("-autoBenchPerf") else { return }
        report("stage \(name)=\(Int(sinceProcessStartMs().rounded()))")
    }

    nonisolated static func sinceProcessStartMs() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_starttime
        return (Date().timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000) * 1_000
    }

    private static func footprintMB() -> (now: Double, peak: Double) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return (-1, -1) }
        return (Double(info.phys_footprint) / 1_048_576, Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }
}

/// 측정용 메인 스레드 표본기(PRF1117A02). Time Profiler가 기기를 못 볼 때 쓴다.
/// 1ms마다 메인 스레드를 잠깐 세우고 프레임 포인터를 따라 스택을 뜬다. 앱 코드는 이미지 안 주소(숫자)만 찍고 맥에서 `atos`로 풀며,
/// 시스템 코드는 라이브러리 이름과 내보낸 기호 이름만 찍는다. 기록 내용·좌표는 다루지 않는다.
final class MapHomeBenchSampler: @unchecked Sendable {
    @MainActor static let shared = MapHomeBenchSampler()

    private let thread: thread_act_t
    private let stackTop: UInt
    private let stackBottom: UInt
    private let lock = NSLock()
    private var running = false
    private var stacks: [(time: UInt64, stack: [UInt])] = []

    @MainActor private init() {
        thread = pthread_mach_thread_np(pthread_self())
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        stackTop = top
        stackBottom = top - UInt(pthread_get_stacksize_np(pthread_self()))
    }

    @MainActor func start() {
        lock.lock(); stacks = []; running = true; lock.unlock()
        let worker = Thread { [self] in loop() }
        worker.qualityOfService = .userInteractive
        worker.start()
    }

    @MainActor func stop(_ label: String) {
        lock.lock(); running = false; let taken = stacks; stacks = []; lock.unlock()
        Self.report(label, taken)
    }

    private func loop() {
        while true {
            lock.lock(); let isRunning = running; lock.unlock()
            guard isRunning else { return }
            if let stack = capture() {
                let time = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                lock.lock(); if running { stacks.append((time, stack)) }; lock.unlock()
            }
            usleep(1_000)
        }
    }

    private static let addressMask: UInt = 0x0000_000F_FFFF_FFFF

    /// 메인을 세운 동안에는 메모리를 잡지 않는다(메인이 malloc 잠금을 쥐고 있으면 멈춘다). 미리 잡은 칸에만 쓴다.
    private let buffer = UnsafeMutablePointer<UInt>.allocate(capacity: 160)

    private func capture() -> [UInt]? {
        #if !arch(arm64)
        // 표본기는 arm64(기기·Apple 실리콘 시뮬레이터)에서만 쓴다. 범용 시뮬레이터 빌드의 x86_64 조각을 위해 비워 둔다.
        return nil
        #else
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        guard thread_suspend(thread) == KERN_SUCCESS else { return nil }
        let result = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) { thread_get_state(thread, thread_state_flavor_t(6), $0, &count) }
        }
        var depth = 0
        if result == KERN_SUCCESS {
            buffer[0] = UInt(state.__pc) & Self.addressMask
            depth = 1
            var frame = UInt(state.__fp)
            while depth < 160, frame >= stackBottom, frame + 16 <= stackTop, frame % 8 == 0 {
                guard let pointer = UnsafePointer<UInt>(bitPattern: frame) else { break }
                let next = pointer[0], returnAddress = pointer[1] & Self.addressMask
                guard returnAddress > 0 else { break }
                buffer[depth] = returnAddress
                depth += 1
                guard next > frame else { break }
                frame = next
            }
        }
        thread_resume(thread)
        return depth > 0 ? Array(UnsafeBufferPointer(start: buffer, count: depth)) : nil
        #endif
    }

    /// `PRFSAMPLE <이름> total=<표본 수>`, 앱 주소마다 `app <오프셋> <포함> <맨 위>`, 시스템 기호마다 `sys <라이브러리> <기호> <포함> <맨 위>`,
    /// 표본마다 맨 위에서 가장 가까운 앱 주소 `near <오프셋> <수> 0`. `<이름>_long`은 메인이 30ms 넘게 쉬지 않은 덩어리 안의 표본만 모은 것이다.
    private static func report(_ label: String, _ samples: [(time: UInt64, stack: [UInt])]) {
        var imageOf: [UInt: (image: String, key: String, isApp: Bool)] = [:]
        let appBase = UInt(bitPattern: _dyld_get_image_header(0))
        func resolve(_ address: UInt) -> (image: String, key: String, isApp: Bool) {
            if let known = imageOf[address] { return known }
            var info = Dl_info()
            var value = (image: "?", key: String(address, radix: 16), isApp: false)
            if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
                let base = UInt(bitPattern: info.dli_fbase)
                if base == appBase {
                    value = ("app", String(address - base, radix: 16), true)
                } else {
                    let image = info.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "?" } ?? "?"
                    let symbol = info.dli_sname.map { String(cString: $0) } ?? "?"
                    value = (image, symbol, false)
                }
            }
            imageOf[address] = value
            return value
        }
        // 맨 위가 실행 고리 기다림이면 쉬는 표본이다. 5ms 넘게 비면 덩어리를 끊는다.
        let busy = samples.map { sample in sample.stack.first.map { resolve($0).key != "mach_msg2_trap" } ?? false }
        var inLong = [Bool](repeating: false, count: samples.count)
        var runs: [Double] = []
        var start = 0
        while start < samples.count {
            guard busy[start] else { start += 1; continue }
            var end = start
            while end + 1 < samples.count, busy[end + 1], samples[end + 1].time - samples[end].time < 5_000_000 { end += 1 }
            let ms = Double(samples[end].time - samples[start].time) / 1_000_000
            if ms >= 30 { runs.append(ms); for index in start...end { inLong[index] = true } }
            start = end + 1
        }
        func emit(_ name: String, _ picked: [[UInt]]) {
            var inclusive: [String: Int] = [:], leaf: [String: Int] = [:], near: [String: Int] = [:], pairs: [String: Int] = [:]
            for stack in picked {
                var seen = Set<String>()
                var foundApp = false
                for (index, address) in stack.enumerated() {
                    let resolved = resolve(address)
                    let key = (resolved.isApp ? "app " : "sys \(resolved.image) ") + resolved.key
                    if index == 0 { leaf[key, default: 0] += 1 }
                    if seen.insert(key).inserted { inclusive[key, default: 0] += 1 }
                    if resolved.isApp, !foundApp {
                        foundApp = true
                        near["near " + resolved.key, default: 0] += 1
                        // 가장 가까운 앱 코드가 컴파일러가 만든 도우미일 때 누가 불렀는지 알 수 있게 한 단계 위도 남긴다.
                        if let caller = stack[(index + 1)...].lazy.map(resolve).first(where: { $0.isApp && $0.key != resolved.key }) {
                            pairs["pair " + resolved.key + ">" + caller.key, default: 0] += 1
                        }
                    }
                }
            }
            print("PRFSAMPLE \(name) total=\(picked.count)")
            var systemRows = 0
            for (key, count) in inclusive.sorted(by: { $0.value > $1.value }) where count >= 2 {
                if key.hasPrefix("sys ") { systemRows += 1; if systemRows > 200 { continue } }
                print("PRFSAMPLE \(name) \(key) \(count) \(leaf[key] ?? 0)")
            }
            for (key, count) in (near.sorted(by: { $0.value > $1.value }).prefix(300) + pairs.sorted(by: { $0.value > $1.value }).prefix(60)) where count >= 2 {
                print("PRFSAMPLE \(name) \(key) \(count) 0")
            }
        }
        emit(label, samples.map(\.stack))
        let sorted = runs.sorted()
        print("PRFSAMPLE \(label)_runs count=\(runs.count) max_ms=\(Int(sorted.last ?? 0)) median_ms=\(Int(sorted.isEmpty ? 0 : sorted[sorted.count / 2]))")
        emit(label + "_long", samples.indices.filter { inLong[$0] }.map { samples[$0].stack })
    }
}
#endif
