import CoreGraphics
import Foundation
import Observation
import Synchronization

/// 시즌 팩의 상태 허브(앱당 하나). 팩을 읽고(시드·설치본), 시계로 지금 켜질 팩을 고르고, 다음 경계까지 타이머 하나를 건다.
/// 팩이 없거나 손상·미수신이거나 기간 밖이면 `active`가 nil이라 앱은 지금과 똑같이 보인다.
@MainActor
@Observable
public final class SeasonPackCenter {
    public static let shared = SeasonPackCenter(publishesPhrases: true)

    public struct Configuration: Sendable {
        public var storeRoot: URL
        public var urlForKey: @Sendable (String) -> URL?
        public var allowsLargeDownload: @Sendable () -> Bool
        public var defaultsSuite: String?
        /// 있으면 `.bpack`을 이 이름의 백그라운드 `URLSession`으로 이어 받는다. 없으면 예전 방식(파일 하나씩)만 쓴다.
        public var backgroundSessionID: String?
        /// 시험이 가짜 엔진을 꽂을 때만 쓴다(없으면 `backgroundSessionID`로 만든 실제 엔진).
        public var engine: (any SeasonPackDownloadEngine)?

        public init(storeRoot: URL, urlForKey: @escaping @Sendable (String) -> URL?, allowsLargeDownload: @escaping @Sendable () -> Bool = { true }, defaultsSuite: String? = nil,
                    backgroundSessionID: String? = nil, engine: (any SeasonPackDownloadEngine)? = nil) {
            self.storeRoot = storeRoot; self.urlForKey = urlForKey; self.allowsLargeDownload = allowsLargeDownload; self.defaultsSuite = defaultsSuite
            self.backgroundSessionID = backgroundSessionID; self.engine = engine
        }
    }

    public private(set) var packs: [SeasonPack] = []
    /// 시즌 팩 받기 상태(설정 화면이 보여 준다).
    public private(set) var downloadStatus: SeasonPackDownloadStatus = .idle
    public private(set) var active: SeasonPack?
    private(set) var toolbarIcons: [SeasonPackPlacedIcon] = []
    private(set) var goalPeriod: SeasonGoalPeriod?
    public var showsSeasonButton: Bool { !toolbarIcons.isEmpty && !SeasonPackOverlay.hides("icons") }
    /// 마지막 판정에 쓴 이벤트 시각(의심이면 nil).
    public private(set) var eventDate: Date?
    public var motion = SeasonPackMotionPolicy() {
        didSet { if motion != oldValue { stage.motionChanged() } }
    }

    @ObservationIgnored public let stage = SeasonPackStage()
    @ObservationIgnored public private(set) var host: (any SeasonPackHost)?
    @ObservationIgnored public private(set) var store: SeasonPackStore?
    @ObservationIgnored public private(set) var memoStore: SeasonPackMemoStore?
    @ObservationIgnored public private(set) var clock: SeasonPackClock?
    @ObservationIgnored private var fetcher: SeasonPackFetcher?
    @ObservationIgnored public private(set) var backgroundEngine: SeasonPackBackgroundEngine?
    @ObservationIgnored private(set) var defaults = SeasonPackDefaults()
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var previewID: String?
    @ObservationIgnored private var previewBase: (device: Date, event: Date)?
    @ObservationIgnored private var lastAnnounced: String?
    @ObservationIgnored private let versionBook = SeasonPackVersionBook()
    @ObservationIgnored private let phraseBook = SeasonPackPhraseBook()

    @ObservationIgnored private let publishesPhrases: Bool
    /// 서버 카탈로그의 운영 기간(마지막으로 받은 것). 들어 있는 팩은 매니페스트 기간 대신 이 기간에만 켠다.
    @ObservationIgnored public private(set) var schedules: [String: [DateInterval]] = [:]

    public init() { publishesPhrases = false }

    private init(publishesPhrases: Bool) { self.publishesPhrases = publishesPhrases }

    /// 판정에 쓰는 달력(기기 시간대). 시험이 시간대를 고정할 때 바꾼다.
    @ObservationIgnored public var calendar: Calendar = .current

    public var windows: SeasonPackWindows {
        let host = host
        let preview = previewID != nil
        return SeasonPackWindows(calendar: calendar, schedules: preview ? [:] : schedules, sun: { day in
            let events: (sunrise: Date?, sunset: Date?) = host?.sunEvents(on: day) ?? (nil, nil)
            if events.sunrise == nil, events.sunset == nil, preview {
                let cal = Calendar.current
                return SeasonPackSunTimes(sunrise: cal.date(bySettingHour: 6, minute: 0, second: 0, of: day), sunset: cal.date(bySettingHour: 18, minute: 0, second: 0, of: day))
            }
            return SeasonPackSunTimes(sunrise: events.sunrise, sunset: events.sunset)
        })
    }

    /// 앱이 한 번 부른다. 이미 설정돼 있으면 아무것도 하지 않는다.
    public func configure(host: any SeasonPackHost, configuration: Configuration) {
        guard self.host == nil else { return }
        self.host = host
        defaults = SeasonPackDefaults(suiteName: configuration.defaultsSuite)
        let store = SeasonPackStore(root: configuration.storeRoot)
        self.store = store
        memoStore = SeasonPackMemoStore(directory: configuration.storeRoot.appendingPathComponent(SeasonPackStore.memosFolder, isDirectory: true))
        let clock = SeasonPackClock(
            storage: SeasonPackDefaultsClockStorage(suiteName: configuration.defaultsSuite),
            deviceNow: { [host] in host.now() }
        )
        self.clock = clock
        let report: @Sendable (SeasonPackDownloadStatus) -> Void = { [weak self] status in Task { @MainActor in self?.downloadStatus = status } }
        let engine = configuration.engine ?? configuration.backgroundSessionID.map { SeasonPackBackgroundEngine(identifier: $0) }
        backgroundEngine = engine as? SeasonPackBackgroundEngine
        let downloader = engine.map {
            SeasonPackDownloader(directory: configuration.storeRoot.appendingPathComponent(".downloads", isDirectory: true), engine: $0,
                                 urlForKey: configuration.urlForKey, allowsLargeDownload: configuration.allowsLargeDownload, onStatus: report)
        }
        fetcher = SeasonPackFetcher(
            store: store,
            transport: SeasonPackURLSessionTransport(urlForKey: configuration.urlForKey),
            defaults: defaults,
            appBuild: { [host] in host.buildNumber },
            now: { [host] in host.now() },
            windows: { SeasonPackWindows() },
            allowsLargeDownload: configuration.allowsLargeDownload,
            knownVersion: { [book = versionBook] id in book.version(of: id) },
            onServerDate: { clock.recordServerDate($0) },
            downloader: downloader,
            onStatus: report
        )
#if DEBUG || BENCH
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-seasonPackPreview"), arguments.indices.contains(index + 1) { previewID = arguments[index + 1] }
        if let date = SeasonPackClock.debugDateFromLaunchArguments() { clock.setDebugDate({ date }) }
#endif
        schedules = SeasonPackFetcher.savedSchedules(defaults)
        stage.attach(center: self)
        startLoading()
    }

    /// 홈과 위젯이 처음 읽는 작업을 함께 기다린다. 이미 읽은 팩은 그대로 쓴다.
    public func loadIfNeeded() async {
        if loading == nil, packs.isEmpty { startLoading() }
        while let loading { await loading.value }
    }

    /// 시드와 디스크의 설치본을 읽어 합친다(디스크 읽기는 메인을 막지 않게 다른 큐에서).
    public func reload() async {
        loading?.cancel()
        startLoading()
        while let loading { await loading.value }
    }

    private func startLoading() {
        guard let store, let host else { return }
        let build = host.buildNumber
        loading = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let loaded: [SeasonPack] = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let merged = SeasonPackSeed.merge(installed: store.installedPacks(appBuild: build), seeds: SeasonPackSeed.bundledPacks(appBuild: build))
                    for pack in merged { SeasonPackImageCache.shared.preload(pack: pack) }
                    continuation.resume(returning: merged)
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.loading = nil
            self.packs = loaded
            self.versionBook.set(Dictionary(loaded.map { ($0.id, $0.version) }, uniquingKeysWith: max))
            self.recompute()
        }
    }

    /// 앱 진입·`scenePhase == .active`에서 부른다(30분 쿨다운은 받기 쪽이 지킨다).
    public func refresh() async {
        guard let fetcher else { return }
        let result = await fetcher.refresh()
        schedules = SeasonPackFetcher.savedSchedules(defaults)
        if !result.installed.isEmpty { await reload() } else { recompute() }
    }

    /// 지금 켜질 팩을 다시 판정한다.
    public func recompute() {
        guard let clock else { return }
        var date = clock.eventDate
        var chosen: SeasonPack?
        if let date {
            chosen = windows.activePack(in: packs.map(\.manifest), at: date).flatMap { manifest in packs.first { $0.id == manifest.id && $0.version == manifest.version } }
        }
#if DEBUG || BENCH
        if let previewID, let pack = packs.first(where: { $0.id == previewID }), let host {
            if previewBase == nil { previewBase = (host.now(), previewDate(for: pack, fallback: date ?? host.now())) }
            if let base = previewBase { date = base.event.addingTimeInterval(host.now().timeIntervalSince(base.device)) }
            chosen = pack
        }
#endif
        eventDate = date
        let changed = chosen?.id != active?.id || chosen?.version != active?.version
        active = chosen
        goalPeriod = date.map { SeasonGoalPeriod(at: $0, windows: windows, packs: packs) }
        let icons = makeToolbarIcons()
        if toolbarIcons != icons { toolbarIcons = icons }
        phraseBook.set(chosen?.manifest.slots?.bubbles?.pool ?? [])
        if publishesPhrases { SeasonPackPhraseBook.shared.set(chosen?.manifest.slots?.bubbles?.pool ?? []) }
        if changed { stage.activePackChanged() }
        if let chosen { store?.touch(id: chosen.id, version: chosen.version, now: host?.now() ?? Date()) }
        announceIfNeeded()
        armTimer()
    }

    /// 팩이 처음 활성화됐을 때 그 팩의 공지를 기존 공지 시트로 한 번 보여 준다(공지를 아직 못 받았으면 다음 판정 때 다시 시도).
    private func announceIfNeeded() {
        guard let pack = active, let id = pack.manifest.event.announcementId, let host else { return }
        let key = "seasonPack.announced.\(id)"
        guard !defaults.bool(key), lastAnnounced != id else { return }
        if host.presentAnnouncement(id: id) {
            defaults.set(true, key)
            lastAnnounced = id
        }
    }

    private func armTimer() {
        timer?.cancel()
        guard let date = eventDate else {
            timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(300))
                if !Task.isCancelled { self?.recompute() }
            }
            return
        }
        // 기존 타이머가 매일 자정에도 갱신하므로 목표 전용 타이머는 필요 없다.
        guard let next = SeasonPackTriggers.nextTransition(packs: packs.map(\.manifest), after: date, windows: windows) else { return }
        let wait = max(1, next.timeIntervalSince(date))
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.recompute() }
        }
    }

#if DEBUG || BENCH
    private func previewDate(for pack: SeasonPack, fallback: Date) -> Date {
        let year = calendar.component(.year, from: fallback)
        for window in pack.manifest.event.windows {
            for startYear in [year, year + 1, year - 1] {
                if let span = windows.interval(of: window, startYear: startYear) {
                    let middle = span.start.addingTimeInterval(span.duration / 2)
                    return calendar.date(bySettingHour: 21, minute: 0, second: 0, of: middle) ?? middle
                }
            }
        }
        return fallback
    }
#endif

    // MARK: 화면이 읽는 값

    public var activeYear: Int? { eventDate.map { calendar.component(.year, from: $0) } }

    public func houseState() -> SeasonPackHouseState? {
        guard let active, let eventDate else { return nil }
        return SeasonPackRenderer.houseState(pack: active, now: eventDate, windows: windows, motion: motion, fastUntil: stage.fastBlinkUntil)
    }

    /// 기본 대사 풀 앞에 둘 이벤트 대사(기간 밖이면 빈 목록). 어느 스레드에서든 부를 수 있다.
    public nonisolated func bubblePhrases(language: String) -> [String] {
        phraseBook.texts().map { $0.resolve(language: language) }.filter { !$0.isEmpty }
    }

    /// 배포 기간이 먼저 끝나도 1월 3일 밤까지 편지를 쓸 수 있다. 지도 효과는 연장하지 않는다.
    private func makeToolbarIcons() -> [SeasonPackPlacedIcon] {
        var icons = placedIcons()
        guard let eventDate, let goalPeriod, let host else { return icons }
        let id: String
        if goalPeriod.writing.start <= eventDate, eventDate < goalPeriod.writing.end {
            id = "newyear"
        } else if let holiday = goalPeriod.seollal, holiday.start <= eventDate, eventDate < holiday.end {
            id = "seollal"
        } else {
            return icons
        }
        if active?.id != id, let pack = packs.first(where: { $0.id == id }) {
            let extra = SeasonPackIconRegistry.visibleIcons(packs: [pack], now: eventDate, language: host.languageCode, calendar: calendar)
            icons += extra.filter { $0.icon.id == id + ".wish" }
        }
        return icons
    }

    public func placedIcons(origin: CGPoint = .zero, bounds: CGRect? = nil) -> [SeasonPackPlacedIcon] {
        guard let active, let eventDate, let host else { return [] }
        return SeasonPackIconRegistry.visibleIcons(packs: [active], now: eventDate, language: host.languageCode, calendar: calendar, origin: origin, bounds: bounds)
    }

    /// 하루 공유 카드가 쓸 그림. 이벤트가 없으면 nil이라 카드는 지금과 완전히 같다. 그림은 이미 읽어 둔 것이라 디스크를 기다리지 않는다.
    public func shareCardHouseImage() -> CGImage? {
        guard let active, let id = active.manifest.slots?.shareCard?.house else { return nil }
        return SeasonPackImageCache.shared.image(pack: active, asset: id)
    }

    /// 카드·지도에서 캐릭터 위에 얹을 팩 레이어(의상 → 악세사리, z 순).
    public func characterLayers(characterID: String? = nil, includeOutfit: Bool = true, includeHat: Bool = true) -> [(image: CGImage, layer: SeasonPackManifest.Layer)] {
        guard let active, let slots = active.manifest.slots else { return [] }
        let character = characterID ?? host?.characterID ?? "white"
        var layers = includeOutfit && (slots.shareCard?.outfit ?? true) ? (slots.outfit?[character] ?? []) : []
        if let accessory = slots.accessory { layers += [includeHat ? accessory.hat : nil, accessory.scarf, accessory.ribbon].compactMap { $0 } }
        return layers.sorted { $0.z < $1.z }.compactMap { layer in
            SeasonPackImageCache.shared.image(pack: active, asset: layer.asset).map { ($0, layer) }
        }
    }

    /// 활성 팩의 복장(빨간 코·귀마개·목도리·리본 색). 팩이 없거나 기간 밖이면 nil.
    public var costume: SeasonPackManifest.Slots.Costume? { active?.manifest.slots?.costume }

    /// 집 그림(트리)이 나와 있을 때만 눈꽃송이 설정을 돌려준다(날씨와 무관).
    public var activeSnow: SeasonPackManifest.Slots.Effects.Snow? {
        guard houseState() != nil else { return nil }
        return active?.manifest.slots?.effects?.snow
    }

    public var shareCardUsesOutfit: Bool { active?.manifest.slots?.shareCard?.outfit ?? false }

    /// 모자·목도리·리본 칸의 팩 그림(읽어 둔 것, 디스크를 다시 읽지 않는다). 앱의 `HwarangSceneView`가 모자를 이 그림으로 얹는다.
    public func accessoryImage(_ slot: String, characterID: String? = nil) -> CGImage? {
        guard let active, let accessory = active.manifest.slots?.accessory else { return nil }
        return accessory.asset(slot, character: characterID ?? host?.characterID ?? "white")
            .flatMap { SeasonPackImageCache.shared.image(pack: active, asset: $0) }
    }

    /// 모자 칸의 팩 그림 바이트(앱의 `HwarangSceneView`가 `hatImage`로 얹는다).
    public func accessoryImageData(_ slot: String) -> Data? {
        guard let active, let accessory = active.manifest.slots?.accessory else { return nil }
        return accessory.asset(slot, character: host?.characterID ?? "white").flatMap { active.assetData($0) }
    }

    /// 「모든 데이터 삭제」: 팩·메모·시계·시연 기록을 지운다.
    public func deleteAll() {
        loading?.cancel()
        loading = nil
        timer?.cancel()
        stage.stopAll()
        store?.removeAll()
        let storeRoot = store?.root
        defaults.removeAll(withPrefix: "seasonPack.")
        SeasonPackImageCache.shared.removeAll()
        packs = []
        active = nil
        goalPeriod = nil
        toolbarIcons = []
        if let storeRoot { try? FileManager.default.removeItem(at: storeRoot) }
    }

    /// 지도 어디든 눌렀을 때(그 회차의 비행을 멈춘다).
    public func noteUserTouch() { stage.stopRound() }
}

/// 받기 쪽(메인 밖)이 지금 알고 있는 팩 버전을 묻는 자리.
final class SeasonPackVersionBook: Sendable {
    private let versions = Mutex<[String: Int]>([:])
    func version(of id: String) -> Int { versions.withLock { $0[id] ?? 0 } }
    func set(_ new: [String: Int]) { versions.withLock { $0 = new } }
}

final class SeasonPackPhraseBook: Sendable {
    static let shared = SeasonPackPhraseBook()
    private let pool = Mutex<[SeasonPackText]>([])
    func texts() -> [SeasonPackText] { pool.withLock { $0 } }
    func set(_ new: [SeasonPackText]) { pool.withLock { $0 = new } }
}

/// 앱의 대사 풀이 어느 스레드에서든 읽는 이벤트 대사(`SeasonPackCenter.shared`가 켜진 팩 기준으로 채운다).
public enum SeasonPackPhrases {
    public static func current(language: String) -> [String] {
        SeasonPackPhraseBook.shared.texts().map { $0.resolve(language: language) }.filter { !$0.isEmpty }
    }
}
