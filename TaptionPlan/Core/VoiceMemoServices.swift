#if canImport(FluidAudio)
@preconcurrency import FluidAudio
#endif
import SwiftUI
import os
import AVFoundation
import Foundation
import TaptionPlanCore

// MARK: - Voice memo and notifications

/// 음성 메모 파일은 시스템이 지우지 않는 앱 지원 폴더(`TaptionPlan/VoiceMemos`)에 둔다.
/// 기록에는 절대 경로가 남으므로, 임시 폴더 녹음이나 앱 컨테이너가 바뀐 옛 경로는 파일 이름으로 다시 찾는다.
enum VoiceMemoStorage {
    static func liveDirectory(fileManager: FileManager = .default) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("TaptionPlan/VoiceMemos", isDirectory: true)
    }

    /// 앱 폴더에 같은 이름이 있으면 그 경로, 저장된 경로나 임시 폴더에 있으면 앱 폴더로 옮긴 경로를 돌려준다.
    /// 어디에도 없으면(지워졌거나 다른 기기의 녹음) 저장된 경로를 그대로 둔다.
    static func kept(
        _ path: String, directory: URL,
        temporary: URL = FileManager.default.temporaryDirectory, fileManager: FileManager = .default
    ) -> String {
        let name = (path as NSString).lastPathComponent
        guard !name.isEmpty else { return path }
        let target = directory.appendingPathComponent(name)
        if fileManager.fileExists(atPath: target.path) { return target.path }
        for source in [URL(fileURLWithPath: path), temporary.appendingPathComponent(name)]
        where fileManager.fileExists(atPath: source.path) {
            do {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                try fileManager.moveItem(at: source, to: target)
                return target.path
            } catch {
                return source.path
            }
        }
        return path
    }
}

@MainActor
final class VoiceMemoRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var activeURL: URL?

    func requestPermission() async -> Bool {
        await Self.requestRecordPermission()
    }

    /// 시스템 콜백은 백그라운드 큐에서 온다. 메인 액터 격리를 피하려고 nonisolated로 받는다.
    nonisolated private static func requestRecordPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func start(in directory: URL) throws -> URL {
        _ = stop()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let url = directory.appendingPathComponent(
            "memo-\(UUID().uuidString).m4a"
        )
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .spokenAudio,
                options: [.defaultToSpeaker, .allowBluetoothHFP]
            )
            try session.setActive(
                true,
                options: .notifyOthersOnDeactivation
            )
            guard session.isInputAvailable,
                  !session.currentRoute.inputs.isEmpty else {
                throw VoiceMemoRecordingError.inputUnavailable
            }

            let sampleRate = session.sampleRate
            let channelCount = session.inputNumberOfChannels
            guard sampleRate > 0, channelCount > 0 else {
                throw VoiceMemoRecordingError.invalidInputFormat
            }

            let recorder = try AVAudioRecorder(
                url: url,
                settings: [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: Int(channelCount),
                    AVEncoderBitRateKey: 128_000,
                    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
                ]
            )
            recorder.delegate = self
            guard recorder.prepareToRecord(), recorder.record() else {
                throw VoiceMemoRecordingError.couldNotStart
            }
            self.recorder = recorder
            activeURL = url
            return url
        } catch {
            TaptionDiagnosticsLog.removeItemIfPresent("voice_memo_failed_start_cleanup", at: url)
            try? session.setActive(
                false,
                options: .notifyOthersOnDeactivation
            )
            throw error
        }
    }

    func stop() -> URL? {
        recorder?.stop()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
        defer { activeURL = nil }
        return activeURL
    }
}

enum VoiceMemoRecordingError: LocalizedError {
    case inputUnavailable
    case invalidInputFormat
    case couldNotStart

    var errorDescription: String? {
        message()
    }

    func message(preference: AppLanguagePreference = .current) -> String {
        switch self {
        case .inputUnavailable:
            AppLanguagePreference.text(
                korean: "마이크 입력 장치를 사용할 수 없습니다.",
                english: "The microphone input device is unavailable.",
                preference: preference
            )
        case .invalidInputFormat:
            AppLanguagePreference.text(
                korean: "현재 오디오 입력 형식을 확인할 수 없습니다.",
                english: "The current audio input format could not be determined.",
                preference: preference
            )
        case .couldNotStart:
            AppLanguagePreference.text(
                korean: "녹음 준비를 완료하지 못했습니다.",
                english: "Recording could not be prepared.",
                preference: preference
            )
        }
    }
}

@MainActor
final class VoiceMemoPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    var onFinish: (() -> Void)?

    var isPlaying: Bool {
        player?.isPlaying == true
    }

    func play(filePath: String) throws {
        stop()
        let url = URL(fileURLWithPath: filePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VoiceMemoPlaybackError.fileMissing
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        let player = try AVAudioPlayer(contentsOf: url)
        player.delegate = self
        player.prepareToPlay()
        guard player.play() else {
            throw VoiceMemoPlaybackError.couldNotStart
        }
        self.player = player
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    /// 대리자는 메인 액터 밖에서 불릴 수 있어(옛 Xcode는 준수를 막음) 같은 플레이어일 때만 메인에서 마무리한다.
    nonisolated func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer,
        successfully flag: Bool
    ) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            self?.finishPlayback(of: finished)
        }
    }

    private func finishPlayback(of finished: ObjectIdentifier) {
        guard let player, ObjectIdentifier(player) == finished else { return }
        self.player = nil
        try? AVAudioSession.sharedInstance().setActive(false)
        onFinish?()
    }
}

enum VoiceMemoPlaybackError: LocalizedError {
    case fileMissing
    case couldNotStart

    var errorDescription: String? {
        message()
    }

    func message(preference: AppLanguagePreference = .current) -> String {
        switch self {
        case .fileMissing:
            AppLanguagePreference.text(
                korean: "음성 메모 파일을 찾지 못했습니다.",
                english: "The voice memo file could not be found.",
                preference: preference
            )
        case .couldNotStart:
            AppLanguagePreference.text(
                korean: "음성 메모 재생을 시작하지 못했습니다.",
                english: "Voice memo playback could not be started.",
                preference: preference
            )
        }
    }
}

// MARK: - 받아쓰기 엔진 고르기 · Cohere Nano (CTR1208A02)

/// 설정에서 고르는 받아쓰기 엔진. 기본은 Apple 인식(내려받기 없음)이다.
enum DictationEnginePreference: String, CaseIterable, Sendable {
    case apple
    case cohereNano
    case tinyASR

    static let key = "dictation.engine.v1"
    static func resetIfSelected(_ engine: Self, in defaults: UserDefaults = .standard) {
        if stored(in: defaults) == engine { defaults.set(Self.apple.rawValue, forKey: key) }
    }

    static var current: DictationEnginePreference { stored() }

    static func stored(in defaults: UserDefaults = .standard) -> DictationEnginePreference {
        DictationEnginePreference(rawValue: defaults.string(forKey: key) ?? "") ?? .apple
    }
}

/// 마이크 탭(음성 스레드)이 모으는 소리. 받아 적을 때 메인 쪽이 한 번에 읽는다.
final class DictationSampleBox: Sendable {
    private let samples = OSAllocatedUnfairLock<[Float]>(initialState: [])

    func append(_ buffer: UnsafeBufferPointer<Float>) {
        let chunk = Array(buffer) // 포인터는 잠금 안으로 넘기지 못한다(Sendable 아님)
        samples.withLock { $0.append(contentsOf: chunk) }
    }

    func snapshot() -> [Float] { samples.withLock { $0 } }

    /// 확정한 구간의 소리를 버린다(그 사이 새로 들어온 소리는 남는다).
    func dropFirst(_ count: Int) {
        samples.withLock { $0.removeFirst(min(count, $0.count)) }
    }
}

enum DictationCohere {
    /// Cohere Transcribe 2.0 Nano가 아는 언어(14개). 그 밖의 언어는 Apple 인식으로 받아 적는다.
    static let languageCodes: Set<String> = ["ar", "de", "el", "en", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt", "vi", "zh"]
    static let sampleRate: Double = 16_000
    /// 말하는 동안 이 간격으로 다시 받아 적어 중간 글자를 보여 준다.
    static let partialInterval: Double = 1.2
    /// 이보다 짧은 소리는 받아 적지 않는다.
    static let minimumSeconds: Double = 0.6
    /// 구간이 이만큼 길어지면 글자를 확정하고 새 구간으로 넘어간다(모델 한 구간은 최대 35초).
    static let commitSeconds: Double = 28

    static func languageCode(forLocale identifier: String) -> String? {
        let code = Locale(identifier: identifier.replacingOccurrences(of: "_", with: "-")).language.languageCode?.identifier
        return code.flatMap { languageCodes.contains($0) ? $0 : nil }
    }

    /// 실제로 쓸 엔진. Cohere를 골랐어도 모델이 없거나 모르는 언어면 Apple 인식으로 돌아간다.
    static func engine(preference: DictationEnginePreference, modelsReady: Bool, languageCode: String?) -> DictationEnginePreference {
        if preference == .tinyASR, modelsReady, languageCode == "ko" { return .tinyASR }
        return preference == .cohereNano && modelsReady && languageCode != nil ? .cohereNano : .apple
    }

    /// 마이크 소리(보통 48kHz)를 16kHz로 줄인다. 한 칸에 들어가는 원래 표본들을 평균 내 높은 소리가 접혀 들어오지 않게 한다.
    static func resampled(_ samples: [Float], from rate: Double) -> [Float] {
        guard rate > 0, !samples.isEmpty else { return [] }
        if abs(rate - sampleRate) < 1 { return samples }
        let step = rate / sampleRate
        let count = Int(Double(samples.count) / step)
        guard count > 0 else { return [] }
        var out = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let start = Int(Double(index) * step)
            let end = min(samples.count, max(start + 1, Int(Double(index + 1) * step)))
            var sum: Float = 0
            for position in start..<end { sum += samples[position] }
            out[index] = sum / Float(end - start)
        }
        return out
    }
}

/// Cohere 구간 진행: 확정한 글자와 지금 구간의 글자를 들고, 언제 다시 받아 적고 언제 확정할지 정한다.
struct DictationCohereWindow: Equatable {
    private(set) var committed = ""
    private(set) var current = ""
    private var decodedCount = 0

    var text: String {
        if committed.isEmpty { return current }
        return current.isEmpty ? committed : committed + " " + current
    }

    /// 지난번 뒤로 새 소리가 0.3초 넘게 쌓였을 때만 다시 받아 적는다.
    func shouldDecode(sampleCount: Int, sampleRate: Double) -> Bool {
        Double(sampleCount) >= sampleRate * DictationCohere.minimumSeconds
            && Double(sampleCount - decodedCount) >= sampleRate * 0.3
    }

    /// 받아 적은 글자를 지금 구간에 넣는다. 글자가 바뀌었으면 true(침묵 시계를 다시 거는 데 쓴다).
    mutating func receive(_ text: String, sampleCount: Int, sampleRate: Double) -> Bool {
        decodedCount = sampleCount
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != current else { return false }
        current = trimmed
        return true
    }

    func shouldCommit(sampleCount: Int, sampleRate: Double) -> Bool {
        Double(sampleCount) >= sampleRate * DictationCohere.commitSeconds
    }

    /// 지금까지 글자를 확정하고 새 구간을 연다. 부르는 쪽이 그 구간의 소리를 버린다.
    mutating func commit() {
        committed = text
        current = ""
        decodedCount = 0
    }
}

/// Cohere Nano 모델 파일. 앱에 넣지 않고 사용자가 설정에서 내려받는다(약 505MB). 소리와 글자는 기기를 떠나지 않는다.
@MainActor
@Observable
final class DictationModelStore {
    static let shared = DictationModelStore()

    enum State: Equatable {
        case unavailable // 이 빌드에 Cohere 엔진이 없다
        case missing
        case downloading(Double)
        case ready
        case failed
        case noSpace
    }

    /// 내려받는 크기(인코더 345MB + 디코더 160MB)와 시작 전에 필요한 여유 공간.
    nonisolated static let downloadBytes: Int64 = 505_000_000
    nonisolated static let requiredFreeBytes: Int64 = 1_200_000_000
    nonisolated static let requiredFiles = ["cohere_encoder.mlmodelc", "cohere_decoder_cache_external_v3.mlmodelc", "vocab.json"]
    nonisolated static let folderName = "cohere-transcribe-2.0-nano/q8"

    private(set) var state: State = .missing
    private var task: Task<Void, Never>?
    /// DBG1212A02: 받기 세대. 지금 세대의 작업만 `task`·`state`를 바꾼다(지우기·다시 받기 뒤 옛 작업이 덮지 않게).
    @ObservationIgnored private var generation = 0

    nonisolated static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("TaptionPlan/DictationModels", isDirectory: true)
    }

    /// 세 파일이 모두 있는 폴더. 받는 쪽이 `q8` 아래에 한 번 더 둘 수 있어 두 자리를 본다. 없으면 nil.
    nonisolated static func modelDirectory(root: URL = DictationModelStore.root) -> URL? {
        let base = root.appendingPathComponent(folderName, isDirectory: true)
        return [base, base.appendingPathComponent("q8", isDirectory: true)].first { directory in
            requiredFiles.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
        }
    }

    nonisolated static func isReady(root: URL = DictationModelStore.root) -> Bool {
        #if canImport(FluidAudio)
        return modelDirectory(root: root) != nil
        #else
        return false
        #endif
    }

    nonisolated static func hasRoom(freeBytes: Int64?) -> Bool { (freeBytes ?? .max) >= requiredFreeBytes }

    init() { refresh() }

    func refresh() {
        if case .downloading = state { return }
        #if canImport(FluidAudio)
        state = Self.isReady() ? .ready : .missing
        #else
        state = .unavailable
        #endif
    }

    func download() {
        #if canImport(FluidAudio)
        guard task == nil, state != .ready else { return }
        let root = Self.root
        let free = try? root.deletingLastPathComponent().deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        guard Self.hasRoom(freeBytes: free) else { state = .noSpace; return }
        state = .downloading(0)
        TaptionDiagnosticsLog.record("voice_model_download_started")
        generation += 1
        let current = generation
        task = Task { @MainActor [weak self] in
            let ok = await Self.fetch(to: root) { [weak self] fraction in
                Task { @MainActor [weak self] in self?.advance(fraction, generation: current) }
            }
            guard let self else { return }
            // DBG1212A02: 취소됐거나 더 새 세대가 있으면 상태를 건드리지 않는다. 취소 뒤 새 받기도 없고
            // 준비된 모델도 없으면, 취소 뒤에 마저 쓰인 파일을 지운다.
            guard !Task.isCancelled, self.generation == current else {
                if self.task == nil, self.state != .ready {
                    TaptionDiagnosticsLog.removeItemIfPresent("voice_model_cancelled_cleanup", at: root)
                }
                TaptionDiagnosticsLog.record("voice_model_download_discarded")
                return
            }
            self.task = nil
            self.state = ok && Self.isReady() ? .ready : .failed
            TaptionDiagnosticsLog.record(ok ? "voice_model_download_finished" : "voice_model_download_failed")
        }
        #endif
    }

    private func advance(_ fraction: Double, generation: Int) {
        guard generation == self.generation else { return }
        if case .downloading = state { state = .downloading(min(max(fraction, 0), 1)) }
    }

    func delete() {
        generation += 1
        task?.cancel()
        task = nil
        TaptionDiagnosticsLog.removeItemIfPresent("voice_model_delete", at: Self.root)
        Task { await CohereDictationRuntime.shared.unload() }
        DictationEnginePreference.resetIfSelected(.cohereNano)
        state = .missing
        refresh()
    }

    #if canImport(FluidAudio)
    /// 모델 저장소에서 파일을 받는다. 백업에는 넣지 않는다(다시 받을 수 있는 파일).
    private nonisolated static func fetch(to root: URL, progress: @escaping @Sendable (Double) -> Void) async -> Bool {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var folder = root
            try? folder.setResourceValues(values)
            try await ModelHub.download(.cohereTranscribe2NanoCoreml, to: root) { update in
                progress(update.fractionCompleted)
            }
            return true
        } catch {
            return false
        }
    }
    #endif
}

/// 읽어 둔 Cohere 모델로 한 구간을 받아 적는다. 모델은 처음 쓸 때 한 번 읽는다.
actor CohereDictationRuntime {
    static let shared = CohereDictationRuntime()

    enum Failure: Error { case unavailable }

    #if canImport(FluidAudio)
    private var models: CoherePipeline.LoadedModels?
    private let pipeline = CoherePipeline()

    func transcribe(_ audio: [Float], languageCode: String) async throws -> String {
        guard let language = CohereAsrConfig.Language(rawValue: languageCode) else { throw Failure.unavailable }
        let models = try await loaded()
        let clipped = audio.count > CohereAsrConfig.maxSamples ? Array(audio.suffix(CohereAsrConfig.maxSamples)) : audio
        return try await pipeline.transcribe(audio: clipped, models: models, language: language, transcriptMode: .clean).text
    }

    private func loaded() async throws -> CoherePipeline.LoadedModels {
        if let models { return models }
        guard let directory = DictationModelStore.modelDirectory() else { throw Failure.unavailable }
        let fresh = try await CoherePipeline.loadModels(
            encoderDir: directory, decoderDir: directory, vocabDir: directory, model: .transcribe2Nano)
        models = fresh
        return fresh
    }

    func unload() { models = nil }
    #else
    func transcribe(_ audio: [Float], languageCode: String) async throws -> String { throw Failure.unavailable }
    func unload() {}
    #endif
}

/// 받아쓰기 엔진 선택과 기기 내 모델 관리.
struct DictationEngineSettingSection: View {
    let language: MapHomeLanguage
    @AppStorage(DictationEnginePreference.key) private var engine = DictationEnginePreference.apple.rawValue
    @State private var store = DictationModelStore.shared
    @State private var isConfirmingDelete = false
    @State private var tiny = TinyDictationStore.shared

    var body: some View {
        TPSection(language.text("음성 받아쓰기", "Voice dictation")) {
            Picker(language.text("받아쓰기 엔진", "Dictation engine"), selection: $engine) {
                Text(language.text("기본(Apple)", "Default (Apple)")).tag(DictationEnginePreference.apple.rawValue)
                Text("TinyASR · 한국어").tag(DictationEnginePreference.tinyASR.rawValue)
                if store.state != .unavailable {
                    Text("Cohere Nano").tag(DictationEnginePreference.cohereNano.rawValue)
                }
            }
            if engine == DictationEnginePreference.cohereNano.rawValue { modelRows }
            if engine == DictationEnginePreference.tinyASR.rawValue {
                if tiny.downloading {
                    ProgressView(language.text("한국어 모델 받는 중", "Downloading Korean model"))
                } else if tiny.ready {
                    Text(language.text("한국어는 TinyASR, 다른 언어는 Apple로 받아씁니다.", "TinyASR for Korean, Apple for other languages."))
                    Button(language.text("한국어 모델 지우기", "Remove Korean model"), role: .destructive) {
                        tiny.remove()
                    }.disabled(tiny.downloading)
                } else {
                    Button(language.text("한국어 모델 받기 (약 40MB)", "Download Korean model (40 MB)")) {
                        tiny.download()
                    }
                    Text(language.text("다운로드 전에는 Apple로 받아씁니다.", "Apple dictation is used until downloaded."))
                }
                if tiny.failed { Text(language.text("모델을 확인할 수 없어요. 다시 시도해 주세요.", "Could not verify the model. Try again.")) }
            }
            Text(language.text("말소리와 받아 적은 글은 이 기기 안에서만 처리합니다.",
                               "Your voice and the transcribed text are processed on this device only."))
                .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
        }
        .onAppear { store.refresh(); tiny.refresh() }
    }

    @ViewBuilder private var modelRows: some View {
        switch store.state {
        case .ready:
            Button(language.text("Cohere 모델 지우기", "Delete the Cohere model"), role: .destructive) { isConfirmingDelete = true }
                .confirmationDialog(language.text("모델을 지울까요?", "Delete the model?"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button(language.text("지우기", "Delete"), role: .destructive) { store.delete(); engine = DictationEnginePreference.apple.rawValue }
                    Button(language.text("취소", "Cancel"), role: .cancel) {}
                }
        case let .downloading(fraction):
            ProgressView(value: fraction) {
                Text(language.text("모델을 받는 중…", "Downloading the model…"))
            }
        default:
            Button(language.text("Cohere 모델 받기(약 505MB)", "Download the Cohere model (about 505 MB)")) { store.download() }
            if store.state == .noSpace {
                Text(language.text("저장 공간이 부족해요. 1.2GB 이상 비워 주세요.", "Not enough storage. Free up at least 1.2 GB."))
                    .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            } else if store.state == .failed {
                Text(language.text("받지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.", "Download failed. Check your connection and try again."))
                    .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            } else {
                Text(language.text("모델을 받기 전에는 기본 엔진으로 받아 적습니다. Wi-Fi에서 받는 것을 권합니다.",
                                   "Until the model is downloaded, the default engine is used. Wi-Fi is recommended."))
                    .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            }
        }
    }
}
