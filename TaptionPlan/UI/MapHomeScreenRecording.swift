import AVFoundation
import Photos
import os
import TaptionPlanCore
import ReplayKit
import Speech
import SwiftUI
import UIKit

/// 받아쓰기 글자 모으기. 부분 결과는 매번 그 구간의 전체 전사이므로 덧붙이지 않고 대체한다.
/// 인식기가 새 구간을 시작했거나 다시 시작되면 앞 구간을 확정해 그 뒤에 이어 붙인다.
struct MapHomeDictationTranscript: Equatable {
    private(set) var committed = ""
    private(set) var current = ""
    /// 인식 작업 안에서 구간이 바뀌었는지. 이때는 새 구간이 앞 구간 끝말을 다시 들려줄 수 있다.
    private var mayRepeatTail = false

    var text: String { Self.joined(mayRepeatTail ? Self.dropping(repeatedBy: current, from: committed) : committed, current) }

    mutating func receive(_ partial: String) {
        guard !partial.isEmpty else { return }
        if !committed.isEmpty, Self.compact(partial).hasPrefix(Self.compact(committed)) {
            // 앞 구간까지 포함한 전체가 왔다.
            committed = ""
        } else if Self.isNewSegment(previous: current, next: partial) {
            committed = text
            mayRepeatTail = true
        }
        current = partial
    }

    /// 인식 작업이 끝나 새로 시작하기 전에 지금까지 글자를 확정한다.
    mutating func commitSegment() {
        committed = text
        current = ""
        mayRepeatTail = false
    }

    /// `next`의 첫머리 낱말들과 똑같은 `previous`의 끝 낱말들(네 글자 이상)을 뗀다. 「어제 이동거리는」 뒤에
    /// 「이동거리는 얼마야」가 오면 겹친 말이 한 번만 남는다(VOI1126A01). 낱말 중간에서 끊기는 일치(「회의 자료」+
    /// 「회의 자료실」)와 숫자가 든 말(「점심 12000원」+「12000원 저녁」)은 따로 한 말로 보고 둔다.
    private static func dropping(repeatedBy next: String, from previous: String) -> String {
        let words = previous.split(whereSeparator: \.isWhitespace)
        var heads = Set<String>()
        var head = ""
        for word in next.split(whereSeparator: \.isWhitespace) {
            head += compact(String(word))
            heads.insert(head)
        }
        for index in words.indices {
            let tail = compact(words[index...].joined())
            if tail.count >= 4, !tail.contains(where: \.isNumber), heads.contains(tail) {
                return words[..<index].joined(separator: " ")
            }
        }
        return previous
    }

    /// 녹음 시작 전 메모 뒤에 전사를 이어 붙일 기준 글자.
    static func base(from memo: String) -> String {
        guard let last = memo.last, !last.isWhitespace else { return memo }
        return memo + " "
    }

    /// 인식기는 앞 단어를 자주 고쳐 쓴다. 앞부분이 비슷하면 수정이고, 전혀 다르거나 크게 줄면 새 구간이다.
    private static func isNewSegment(previous: String, next: String) -> Bool {
        let old = Array(compact(previous))
        let new = Array(compact(next))
        // 말 첫머리의 짧은 결과는 통째로 바뀌는 일이 많다.
        guard old.count >= 3, !new.isEmpty else { return false }
        let head = zip(old, new).prefix(while: { $0.0 == $0.1 }).count
        if head * 2 >= min(old.count, new.count) {
            return old.count >= 8 && new.count * 3 <= old.count
        }
        let oldWindow = Array(old.prefix(min(new.count, 64)))
        let newWindow = Array(new.prefix(64))
        return commonLength(oldWindow, newWindow) * 3 < min(oldWindow.count, newWindow.count) * 2
    }

    /// 최장 공통 부분 수열의 길이.
    private static func commonLength(_ lhs: [Character], _ rhs: [Character]) -> Int {
        var row = [Int](repeating: 0, count: rhs.count + 1)
        for left in lhs {
            var diagonal = 0
            for (index, right) in rhs.enumerated() {
                let above = row[index + 1]
                row[index + 1] = left == right ? diagonal + 1 : max(above, row[index])
                diagonal = above
            }
        }
        return row[rhs.count]
    }

    private static func compact(_ text: String) -> String {
        text.filter { !$0.isWhitespace }
    }

    private static func joined(_ left: String, _ right: String) -> String {
        if left.isEmpty { return right }
        if right.isEmpty { return left }
        return left + " " + right
    }
}

/// 마이크 탭이 지금 인식 요청으로 소리를 넘기게 한다. 인식이 다시 시작되면 요청만 바꾼다.
private final class MapHomeDictationRequestBox: Sendable {
    private let request = OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>(uncheckedState: nil)

    func set(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        request.withLockUnchecked { $0 = next }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request.withLockUnchecked { $0?.append(buffer) }
    }
}

/// 메모 입력용 음성 받아쓰기. 말하는 동안 실시간 글자를 보여 주고, 같은 소리를 메모 첨부 파일로도 남긴다.
@MainActor
@Observable
final class MapHomeDictation {
    /// 녹음 중인지.
    var isListening = false
    /// 녹음 끝난 뒤 마지막 글자를 기다리는 중인지.
    var isTranscribing = false
    var transcript = ""
    var errorMessage: String?
    /// 녹음 중 입력 크기(0~1). 웨이브폼 막대에 쓴다.
    private(set) var level: Double = 0
    /// 마지막으로 녹음한 파일(첨부용).
    private(set) var recordedURL: URL?
    /// 말하는 동안 중간 글자가 바뀔 때마다 넘겨준다.
    var onPartial: ((String) -> Void)?
    /// 확정된 글자를 넘겨준다.
    var onTranscribed: ((String) -> Void)?
    /// 녹음이 끝나면 파일 위치를 넘겨준다(메모 첨부용).
    var onRecorded: ((URL) -> Void)?
    /// 인식 힌트(장소 이름·카테고리·자주 쓰는 말). 기기 안 인식이 고유명사를 더 잘 알아듣는다(AIG1122A01 Step 3).
    var contextualStrings: [String] = []
    /// 말을 한 뒤 이만큼 새 글자가 없으면 스스로 멈춘다(침묵 자동 전송). nil이면 끄고, 사용자가 직접 멈춘다.
    var silenceAutoStop: TimeInterval?
    private var silenceTask: Task<Void, Never>?

    private var engine: AVAudioEngine?
    private var collected = MapHomeDictationTranscript()
    private var isStarting = false
    private var recognizer: SFSpeechRecognizer?
    private var requestBox: MapHomeDictationRequestBox?
    /// 이전 인식 작업이 늦게 보낸 결과를 버린다.
    private var taskToken = 0
    private var taskStartedAt: TimeInterval = 0
    private var receivedBuffer = false
    private var receivedSignal = false
    var onRecognitionFailure: ((String) -> Void)?
    private var interruptionObserver: NSObjectProtocol?
    private var liveRequest: SFSpeechAudioBufferRecognitionRequest?
    private var liveTask: SFSpeechRecognitionTask?
    private var file: AVAudioFile?
    /// 구간별 기기 내 인식 세션. nil이면 Apple 인식이다.
    private var localSession: LocalSession?

    /// 음성 스레드에서 도는 결과 블록은 메인 액터 밖에서 만든다(메인 액터로 만들면 충돌한다).
    private nonisolated static func resultBlock(
        _ deliver: @escaping @Sendable (String?, Bool, Int?) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            deliver(result?.bestTranscription.formattedString, result?.isFinal == true, error.map { ($0 as NSError).code })
        }
    }

    /// 앱에서 고른 언어로 받아 적는다. 자동이면 기기 언어를 그대로 쓴다(앱에 없는 일본어 등도 음성 인식은 된다).
    static func speechLocaleIdentifier() -> String {
        switch AppLanguagePreference.current {
        case .korean: return "ko-KR"
        case .english: return "en-US"
        case let preference:
            return matchedSpeechLocale(
                preferred: preference.translatedCode ?? Locale.preferredLanguages.first ?? "en-US",
                supported: SFSpeechRecognizer.supportedLocales().map(\.identifier)
            )
        }
    }

    nonisolated static func matchedSpeechLocale(preferred: String, supported: [String]) -> String {
        let normalized = preferred.replacingOccurrences(of: "_", with: "-")
        if supported.contains(normalized) { return normalized }
        let language = Locale(identifier: normalized).language.languageCode?.identifier
        return supported.sorted().first { Locale(identifier: $0).language.languageCode?.identifier == language } ?? "en-US"
    }

    static func languageName(forLocale identifier: String) -> String {
        let locale = Locale(identifier: identifier)
        return locale.language.languageCode.flatMap { locale.localizedString(forLanguageCode: $0.identifier) }?.capitalized(with: locale) ?? identifier
    }

    /// 자동 듣기는 이미 필요한 권한을 받은 경우에만 시작한다.
    static func canAutoListen(
        microphone: AVAudioApplication.recordPermission = AVAudioApplication.shared.recordPermission,
        speech: SFSpeechRecognizerAuthorizationStatus = SFSpeechRecognizer.authorizationStatus()
    ) -> Bool {
        microphone == .granted && speech == .authorized
    }

    static var isPermissionDenied: Bool {
        SFSpeechRecognizer.authorizationStatus() == .denied
            || SFSpeechRecognizer.authorizationStatus() == .restricted
            || AVAudioApplication.shared.recordPermission == .denied
    }

    /// 권한 콜백은 시스템 백그라운드 큐에서 온다. 메인 액터 클로저로 두면 격리 검사에서 SIGTRAP으로 죽으므로 nonisolated로 받는다.
    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    nonisolated private static func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    /// 마이크 입력을 받아 실시간 인식과 파일 저장을 함께 한다. 음성 스레드에서 돈다.
    private nonisolated static func tapBlock(
        requestBox: MapHomeDictationRequestBox,
        file: AVAudioFile,
        samples: DictationSampleBox? = nil,
        level: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            defer {
                requestBox.append(buffer)
                try? file.write(from: buffer)
            }
            guard let data = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            samples?.append(UnsafeBufferPointer(start: data, count: count))
            var sum: Float = 0
            for index in 0..<count { sum += data[index] * data[index] }
            let db = 10 * log10(max(sum / Float(count), 1e-10))
            level(Double(min(max((db + 50) / 50, 0), 1)))
        }
    }

    /// 녹음을 시작한다. 말하는 동안 중간 글자를 onPartial로 보낸다.
    func start(localeIdentifier: String) async {
        // 권한을 기다리는 사이 또 불리면 인식이 둘 돌아 글자가 뒤섞인다.
        guard !isListening, !isTranscribing, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        TaptionDiagnosticsLog.record("voice_memo_start_requested")
        errorMessage = nil
        transcript = ""
        let preference = DictationEnginePreference.current
        let language = DictationCohere.languageCode(forLocale: localeIdentifier)
        let ready = preference == .tinyASR ? TinyDictationModel.ready()
            : preference == .cohereNano && DictationModelStore.isReady()
        let selected = DictationCohere.engine(preference: preference, modelsReady: ready, languageCode: language)
        var recognizer: SFSpeechRecognizer?
        if selected == .apple {
            let speechStatus = await Self.requestSpeechAuthorization()
            guard speechStatus == .authorized else {
                errorMessage = "음성 인식 권한이 필요합니다. 설정에서 허용해 주세요."
                return
            }
        }
        guard await Self.requestMicrophonePermission() else {
            errorMessage = "마이크 권한이 필요합니다. 설정에서 허용해 주세요."
            return
        }
        if selected == .apple {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
            guard let recognizer, recognizer.isAvailable else {
                errorMessage = "지금은 음성 인식을 쓸 수 없습니다."
                return
            }
            // 음성은 항상 기기 안에서만 인식한다(서버로 보내지 않는다).
            guard recognizer.supportsOnDeviceRecognition else {
                errorMessage = "이 기기에서는 기기 내 음성 인식을 쓸 수 없습니다."
                return
            }
        }
        do {
            try await Self.activateRecordingSession()
            try Task.checkCancellation()
            let session = AVAudioSession.sharedInstance()
            guard !AVAudioApplication.shared.isInputMuted else {
                deactivateRecordingSession()
                errorMessage = "앱의 마이크 입력이 음소거되어 있습니다. 음소거를 해제하고 다시 말해 주세요."
                return
            }
            #if DEBUG
            TaptionDiagnosticsLog.record(session.currentRoute.inputs.contains { $0.portType == .builtInMic }
                ? "voice_builtin_input" : "voice_other_input")
            #endif
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("memo-voice-\(UUID().uuidString).m4a")
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                deactivateRecordingSession()
                errorMessage = "마이크 입력 장치가 없습니다. 미러링을 끄고 다시 시도해 주세요."
                return
            }
            receivedBuffer = false
            receivedSignal = false
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            let requestBox = MapHomeDictationRequestBox()
            let sampleBox = selected != .apple ? DictationSampleBox() : nil
            input.installTap(onBus: 0, bufferSize: 1_024, format: format, block: Self.tapBlock(
                requestBox: requestBox,
                file: file,
                samples: sampleBox,
                level: { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self, self.isListening else { return }
                        #if DEBUG
                        if !self.receivedBuffer {
                            self.receivedBuffer = true
                            TaptionDiagnosticsLog.record("voice_first_buffer")
                        }
                        #endif
                        self.level = value
                        if !self.receivedSignal, value > 0.05 {
                            self.receivedSignal = true
                            #if DEBUG
                            TaptionDiagnosticsLog.record("voice_signal_detected")
                            #endif
                        }
                    }
                }
            ))
            engine.prepare()
            try engine.start()
            self.engine = engine
            self.file = file
            self.requestBox = requestBox
            self.recognizer = recognizer
            recordedURL = url
            isListening = true
            collected = MapHomeDictationTranscript()
            if let sampleBox, let language {
                startLocalSession(box: sampleBox, sampleRate: format.sampleRate, languageCode: language, tiny: selected == .tinyASR)
            } else {
                startRecognitionTask()
            }
            // 전화 등으로 오디오가 끊기면 녹음을 바로 멈춘다(자동으로 다시 시작하지 않는다).
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                guard type == .began else { return }
                Task { @MainActor [weak self] in self?.stop() }
            }
            TaptionDiagnosticsLog.record("voice_memo_recording_started")
        } catch {
            errorMessage = "마이크를 시작하지 못했습니다."
            // 시작에 실패하면 탭과 엔진을 바로 정리한다(stop은 녹음 중일 때만 동작).
            engine?.inputNode.removeTap(onBus: 0)
            engine?.stop()
            engine = nil
            file = nil
            liveRequest = nil
            deactivateRecordingSession()
        }
    }

    // 종료 직후 다시 녹음해도 비활성화가 다음 활성화보다 늦게 실행되지 않도록 직렬화한다.
    private static let sessionQueue = DispatchQueue(label: "plan.dictation.session", qos: .userInitiated)

    private static func activateRecordingSession() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record, mode: .measurement)
                    try session.setActive(true)
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func deactivateRecordingSession() {
        Self.sessionQueue.async {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                TaptionDiagnosticsLog.record("voice_session_deactivation_failed")
            }
        }
    }

    private func startRecognitionTask() {
        guard let recognizer, let requestBox else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        if !contextualStrings.isEmpty { request.contextualStrings = Self.hints(contextualStrings) }
        requestBox.set(request)
        liveRequest = request
        taskToken &+= 1
        let token = taskToken
        taskStartedAt = ProcessInfo.processInfo.systemUptime
        liveTask = recognizer.recognitionTask(with: request, resultHandler: Self.resultBlock { [weak self] text, finished, failed in
            Task { @MainActor [weak self] in
                guard let self, token == self.taskToken else { return }
                if let failed, !finished {
                    #if DEBUG
                    TaptionDiagnosticsLog.record("voice_recognizer_code_\(failed)")
                    #endif
                    self.handleRecognitionFailure()
                    return
                }
                self.receive(text ?? "", finished: finished)
            }
        })
    }

    // 인식기가 종료된 뒤 녹음만 남지 않게 한다. 미완성 문장은 자동 전송하지 않는다.
    func handleRecognitionFailure() {
        taskToken &+= 1
        liveTask = nil
        isTranscribing = false
        let partial = collected.text
        collected = MapHomeDictationTranscript()
        stop()
        let message = receivedSignal
            ? "소리는 들어왔지만 음성을 인식하지 못했습니다. 마이크를 눌러 다시 말해 주세요."
            : "마이크에서 소리가 감지되지 않았습니다. 미러링을 끄고 iPhone에서 다시 말해 주세요."
        errorMessage = message
        if !partial.isEmpty { onPartial?(partial) }
        onRecognitionFailure?(message)
        #if DEBUG
        TaptionDiagnosticsLog.record("voice_recognition_failed")
        #endif
    }

    func receive(_ text: String, finished: Bool) {
        collected.receive(text)
        let full = collected.text
        guard finished else {
            if !full.isEmpty {
                onPartial?(full)
                armSilenceStop()
            }
            return
        }
        liveTask = nil
        if full.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            handleRecognitionFailure()
            return
        }
        if isListening {
            // 녹음 중에 인식만 끝났다(긴 침묵 등). 확정한 글자 뒤로 이어서 다시 인식한다. 바로 또 끝나면 되풀이하지 않는다.
            collected.commitSegment()
            if !full.isEmpty { onPartial?(full) }
            if ProcessInfo.processInfo.systemUptime - taskStartedAt >= 1 {
                startRecognitionTask()
            } else {
                stop()
                transcript = full
                collected = MapHomeDictationTranscript()
                onTranscribed?(full)
            }
            return
        }
        isTranscribing = false
        transcript = full
        collected = MapHomeDictationTranscript()
        if !full.isEmpty { onTranscribed?(full) }
    }

    /// 새 글자가 올 때마다 침묵 시계를 다시 건다. 시계가 다 가면 녹음을 끝내 확정 글자가 onTranscribed로 간다.
    private func armSilenceStop() {
        silenceTask?.cancel()
        guard let seconds = silenceAutoStop, seconds > 0, isListening else { return }
        silenceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.isListening else { return }
            TaptionDiagnosticsLog.record("voice_silence_auto_stop")
            self.stop()
        }
    }

    /// 힌트는 짧고 겹치지 않게 100개까지만 넘긴다.
    nonisolated static func hints(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.compactMap { word -> String? in
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (2...40).contains(trimmed.count), seen.insert(trimmed).inserted else { return nil }
            return trimmed
        }.prefix(100).map { $0 }
    }

    /// 녹음을 끝낸다. 마지막 글자는 인식이 확정되면 onTranscribed로 간다.
    func stop() {
        silenceTask?.cancel()
        silenceTask = nil
        guard isListening else { return }
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        TaptionDiagnosticsLog.record("voice_memo_recording_stopped")
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        liveRequest?.endAudio()
        isListening = false
        isTranscribing = liveTask != nil || localSession != nil
        level = 0
        engine = nil
        file = nil
        liveRequest = nil
        requestBox = nil
        deactivateRecordingSession()
        if let url = recordedURL { onRecorded?(url) }
        finishLocalSession()
    }

    // MARK: 기기 내 구간별 받아쓰기

    /// Cohere는 한 번에 한 구간(최대 35초)을 통째로 받아 적는다. 말하는 동안 조금씩 다시 돌려 중간 글자를 보여 주고,
    /// 구간이 길어지면 그때까지 글자를 확정하고 새 구간으로 넘어간다.
    private struct LocalSession {
        let box: DictationSampleBox
        let sampleRate: Double
        let languageCode: String
        let tiny: TinyDictationRuntime?
        var plan = DictationCohereWindow()
        var loop: Task<Void, Never>?
        var token: Int
    }

    private func startLocalSession(box: DictationSampleBox, sampleRate: Double, languageCode: String, tiny: Bool) {
        taskToken &+= 1
        localSession = LocalSession(box: box, sampleRate: sampleRate, languageCode: languageCode, tiny: tiny ? TinyDictationRuntime() : nil, token: taskToken)
        TaptionDiagnosticsLog.record(tiny ? "voice_engine_tinyasr" : "voice_engine_cohere_nano")
        localSession?.loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(DictationCohere.partialInterval))
                guard !Task.isCancelled, let self, self.isListening else { return }
                await self.decodeLocalSession(final: false)
            }
        }
    }

    /// 지금 구간을 한 번 받아 적는다. 늦게 온 결과(멈춘 뒤·새 녹음 뒤)는 버린다.
    private func decodeLocalSession(final: Bool) async {
        guard let session = localSession else { return }
        let audio = session.box.snapshot()
        guard final || session.plan.shouldDecode(sampleCount: audio.count, sampleRate: session.sampleRate) else { return }
        let text: String
        if audio.count < Int(session.sampleRate * DictationCohere.minimumSeconds) {
            text = ""
        } else if let runtime = session.tiny {
            do {
                text = try await runtime.transcribe(audio, sampleRate: session.sampleRate, final: final)
            } catch {
                guard !Task.isCancelled, localSession?.token == session.token else { return }
                failTinyDictation()
                return
            }
        } else {
            let resampled = DictationCohere.resampled(audio, from: session.sampleRate)
            text = (try? await CohereDictationRuntime.shared.transcribe(resampled, languageCode: session.languageCode)) ?? ""
        }
        guard final || !Task.isCancelled, var live = localSession, live.token == session.token else { return }
        let changed = live.plan.receive(text, sampleCount: audio.count, sampleRate: live.sampleRate)
        // 멈춘 뒤에는 확정하지 않는다(마지막 받아 적기가 남은 소리를 통째로 다시 읽는다).
        if isListening, !final, live.plan.shouldCommit(sampleCount: audio.count, sampleRate: live.sampleRate) {
            live.plan.commit()
            live.box.dropFirst(audio.count)
        }
        localSession = live
        guard !final, isListening else { return }
        if changed, !live.plan.text.isEmpty {
            onPartial?(live.plan.text)
            armSilenceStop()
        }
    }

    func failTinyDictation() {
        localSession?.loop?.cancel()
        localSession = nil
        stop()
        isTranscribing = false
        let message = "한국어 받아쓰기에 실패했어요. 설정에서 모델을 지우고 다시 받아 주세요."
        errorMessage = message
        onRecognitionFailure?(message)
    }

    /// 녹음이 끝나면 남은 소리를 마지막으로 받아 적어 확정 글자를 넘긴다.
    private func finishLocalSession() {
        guard let session = localSession else { return }
        session.loop?.cancel()
        Task { @MainActor [weak self] in
            await self?.decodeLocalSession(final: true)
            guard let self, let live = self.localSession, live.token == session.token else { return }
            let full = live.plan.text
            self.localSession = nil
            self.isTranscribing = false
            self.transcript = full
            if !full.isEmpty { self.onTranscribed?(full) }
            else if live.tiny != nil { self.handleRecognitionFailure() }
        }
    }
}

/// 녹화 영상에 넣을 표시 레이어. 지도는 항상 보인다.
struct MapHomeRecordingLayers: Codable, Equatable {
    var timeSidebar = true
    var weatherSidebar = true
    var sidebarMemos = true
    var mapMemos = false
    var routes = true
    var footprints = true
    /// 재생 시각에 맞춰 사진이 차례로 나타난다.
    var photos = false
    /// 꺼 두면 화랑이 대신 화살표만 보인다.
    var cat = false
    /// 화랑이 위 카운터 창 전체.
    var counterWidget = true
    /// 집·회사 같은 등록 지점 아이콘.
    var placeIcons = true

    static let storageKey = "mapHomeRecordingLayers"

    private enum CodingKeys: String, CodingKey {
        case timeSidebar, weatherSidebar, sidebarMemos, mapMemos, routes, footprints, photos, cat, placeIcons
        /// 예전 「연봉 카운터」 저장값을 그대로 읽는다.
        case counterWidget = "salary"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timeSidebar = try c.decodeIfPresent(Bool.self, forKey: .timeSidebar) ?? timeSidebar
        weatherSidebar = try c.decodeIfPresent(Bool.self, forKey: .weatherSidebar) ?? weatherSidebar
        sidebarMemos = try c.decodeIfPresent(Bool.self, forKey: .sidebarMemos) ?? sidebarMemos
        mapMemos = try c.decodeIfPresent(Bool.self, forKey: .mapMemos) ?? mapMemos
        routes = try c.decodeIfPresent(Bool.self, forKey: .routes) ?? routes
        footprints = try c.decodeIfPresent(Bool.self, forKey: .footprints) ?? footprints
        photos = try c.decodeIfPresent(Bool.self, forKey: .photos) ?? photos
        cat = try c.decodeIfPresent(Bool.self, forKey: .cat) ?? cat
        counterWidget = try c.decodeIfPresent(Bool.self, forKey: .counterWidget) ?? counterWidget
        placeIcons = try c.decodeIfPresent(Bool.self, forKey: .placeIcons) ?? placeIcons
    }

    init(rawValue: String) {
        self = (try? JSONDecoder().decode(Self.self, from: Data(rawValue.utf8))) ?? Self()
    }

    var rawValue: String {
        (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? "{}"
    }
}

/// 앱 화면을 ReplayKit으로 녹화해 임시 mp4 파일로 만든다.
@MainActor
final class MapHomeScreenRecorder {
    private(set) var isRecording = false
    private var transitioning = false
    /// 시작하지 못했을 때 사용자에게 보여줄 이유.
    private(set) var lastFailureMessage: String?

    var isAvailable: Bool { RPScreenRecorder.shared().isAvailable }

    func start() async -> Bool {
        guard !transitioning, !isRecording else { return false }
        transitioning = true
        defer { transitioning = false }
        let recorder = RPScreenRecorder.shared()
        lastFailureMessage = nil
        // 앱이 남긴 녹화가 아직 돌고 있으면(이전 시도가 멈추지 못한 경우) 먼저 정리하고 새로 시작한다.
        if recorder.isRecording, !isRecording {
            let leftover = Self.outputURL()
            try? await recorder.stopRecording(withOutput: leftover)
            try? FileManager.default.removeItem(at: leftover)
        }
        guard recorder.isAvailable else {
            lastFailureMessage = "이 기기·상태에서는 화면 녹화를 사용할 수 없습니다(다른 앱이 화면을 녹화·미러링 중인지 확인해 주세요)."
            return false
        }
        guard !recorder.isRecording else {
            lastFailureMessage = "이미 화면 녹화 중입니다. 제어 센터에서 녹화를 끄고 다시 시도해 주세요."
            return false
        }
        recorder.isMicrophoneEnabled = false
        if let error = await Self.startRecording(recorder) {
            lastFailureMessage = "화면 녹화를 시작하지 못했습니다: \(error.localizedDescription)"
            TaptionDiagnosticsLog.record(
                "screen_recording_start_failed",
                level: .error,
                fields: Self.failureFields(error)
            )
            return false
        }
        isRecording = true
        TaptionDiagnosticsLog.record("screen_recording_started")
        return true
    }

    /// `startRecording`에는 async 변형이 없어서 `try await recorder.startRecording()`은
    /// 완료 핸들러 기본값(nil) 오버로드를 고른다. 그러면 `await`·`try`가 아무 일도 하지 않고
    /// 오류는 핸들러가 없어 조용히 사라지며, `catch`는 도달 불가가 된다.
    /// continuation으로 감싸 실패를 반드시 돌려받는다.
    private static func startRecording(_ recorder: RPScreenRecorder) async -> Error? {
        await withCheckedContinuation { continuation in
            recorder.startRecording { error in
                continuation.resume(returning: error)
            }
        }
    }

    /// 화면 기록 허용 알림은 녹화를 시작할 때만 뜨므로, 잠깐 시작했다 바로 멈추고 파일은 버린다. 허용되면 true.
    func probePermission() async -> Bool {
        // 이미 녹화 중이면 권한은 있는 것이다. 다시 시작하지 않는다.
        if isRecording || RPScreenRecorder.shared().isRecording { return true }
        guard await start() else { return false }
        if let url = await stop() {
            try? FileManager.default.removeItem(at: url)
        } else {
            // 멈추지 못했으면 상태를 실제 녹화 상태에 맞춘다(다음 녹화가 막히지 않게).
            isRecording = RPScreenRecorder.shared().isRecording
        }
        return true
    }

    static func outputURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("BOKKI-Plan-\(UUID().uuidString).mp4")
    }

    private static func failureFields(_ error: Error) -> [String: String] {
        let failure = error as NSError
        return ["error_domain": failure.domain, "error_code": String(failure.code)]
    }

    func stop() async -> URL? {
        guard isRecording, !transitioning else { return nil }
        transitioning = true
        defer { transitioning = false }
        let url = Self.outputURL()
        do {
            try await RPScreenRecorder.shared().stopRecording(withOutput: url)
            isRecording = false
            let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            TaptionDiagnosticsLog.record("screen_recording_stopped", metrics: ["bytes": Double(bytes)])
            return url
        } catch {
            isRecording = RPScreenRecorder.shared().isRecording
            TaptionDiagnosticsLog.record(
                "screen_recording_stop_failed",
                level: .error,
                fields: Self.failureFields(error)
            )
            return nil
        }
    }
}

/// 사진 앱 권한·저장. PhotoKit 완료 핸들러는 백그라운드 큐에서 불리므로 메인 액터와 분리한다.
enum MapHomeScreenRecordingStore {
    static func photoAddStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .addOnly)
    }

    static func requestPhotoAddAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    static func saveToPhotos(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }, completionHandler: { success, _ in
                continuation.resume(returning: success)
            })
        }
    }
}

struct MapHomeShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// 녹화 메뉴의 지도 선택 항목.
struct MapHomeRecordingMapStyleChoice: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let select: () -> Void
}

struct MapHomeRecordingOptionsSheet: View {
    @Binding var layers: MapHomeRecordingLayers
    let language: MapHomeLanguage
    let onStart: () -> Void
    var canPreviewMusic = true
    /// 있으면 「끊김 없는 영상 만들기」를 보여 준다(벡터 지도에서만, VID1029A01).
    var onRenderVideo: (() -> Void)? = nil
    @Binding var adaptiveZoom: Bool
    let mapStyleTitle: String
    let mapStyles: [MapHomeRecordingMapStyleChoice]
    /// 고른 날을 품은 여행. 있으면 구간 고르기에 「이 여행 전체」 단추를 함께 보인다(TRR1204A01).
    var trip: TravelTrip? = nil
    /// 부모 본문이 다시 계산될 때마다 권한을 묻지 않게 마지막 값으로 시작하고, 화면에 들어온 뒤 다시 읽는다(SHT1102A01).
    @MainActor private static var lastPhotoStatus: PHAuthorizationStatus?
    @AppStorage(MapHomePlaybackRangePicker.presetKey) private var rangePresetRaw = MapHomeRangePreset.day.rawValue
    @State private var photoStatus = Self.lastPhotoStatus ?? {
        let status = MapHomeScreenRecordingStore.photoAddStatus()
        Self.lastPhotoStatus = status
        return status
    }()

    private var photoAllowed: Bool { photoStatus == .authorized || photoStatus == .limited }

    var body: some View {
        ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: 14) {
            Text(language.text("재생 화면 녹화", "Record playback"))
                .font(.tp(20, TaptionWeight.heading))
                .foregroundStyle(Color.tpInk)
            Text(language.text("지도는 항상 보입니다. 영상에 넣을 항목을 고르세요.", "The map is always shown. Choose what to include."))
                .font(.tp(13, .medium))
                .foregroundStyle(Color.tpSecondary)
            permissionRow
            MapHomePlaybackRangePicker(language: language, trip: trip)
            MapHomePlaybackMusicPicker(language: language, canUseAudio: canPreviewMusic)
            Text(language.text(
                "기간은 영상 만들기에 들어갑니다. 화면 녹화는 하루만 담고, 고른 음악은 저장할 때 넣습니다.",
                "Period applies to Render video. Screen recording captures one day, and your music is added when it saves."
            ))
            .font(.tp(11, .medium))
            .foregroundStyle(Color.tpSecondary)
            .fixedSize(horizontal: false, vertical: true)
            Menu {
                ForEach(mapStyles) { choice in
                    Button(action: choice.select) { Label(choice.title, systemImage: choice.systemImage) }
                }
            } label: {
                HStack {
                    Text(language.text("지도", "Map"))
                        .font(.tp(14, .semibold))
                        .foregroundStyle(Color.tpInk)
                    Spacer()
                    Text(mapStyleTitle)
                        .font(.tp(13, .medium))
                        .foregroundStyle(Color.tpSecondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .semibold))
                        .foregroundStyle(Color.tpSecondary)
                }
                .taptionMenuHitFrame(visualHeight: 18)
            }
            .taptionMenuHitLayout(visualHeight: 18)
            .accessibilityLabel(language.text("지도", "Map"))
            .accessibilityValue(mapStyleTitle)
            toggle(language.text("시간 사이드바", "Time sidebar"), $layers.timeSidebar)
            toggle(language.text("날씨 사이드바", "Weather sidebar"), $layers.weatherSidebar)
            toggle(language.text("사이드바 메모", "Sidebar memos"), $layers.sidebarMemos)
            toggle(language.text("지도 메모", "Map memos"), $layers.mapMemos)
            toggle(language.text("사진 (시간에 맞춰 나타남)", "Photos (appear with time)"), $layers.photos)
            toggle(language.text("경로", "Route"), $layers.routes)
            toggle(language.text("발자국", "Footprints"), $layers.footprints)
            toggle(language.text("화랑이 (끄면 화살표)", "Character (arrow when off)"), $layers.cat)
            toggle(language.text("카운터 위젯", "Counter widget"), $layers.counterWidget)
            toggle(language.text("등록 지점 아이콘", "Saved place icons"), $layers.placeIcons)
            toggle(language.text("속도에 따라 가변", "Vary zoom with speed"), $adaptiveZoom)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) { actionButtons }
        .background(Color.tpBackground)
        .task {
            // 시트가 다 올라온 뒤에 읽는다. 권한 조회는 메인 스레드를 잠시 막는다.
            try? await Task.sleep(for: .milliseconds(450))
            // 화면에 들어올 때 권한이 없으면 바로 묻는다(결정 전일 때만 시스템 창이 뜬다).
            if photoStatus == .notDetermined {
                _ = await MapHomeScreenRecordingStore.requestPhotoAddAccess()
            }
            photoStatus = MapHomeScreenRecordingStore.photoAddStatus()
            Self.lastPhotoStatus = photoStatus
        }
    }

    /// 항목이 많아도 버튼이 늘 보이게 아래에 붙인다.
    private var actionButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            if MapHomeRangePreset.stored(rangePresetRaw) == .day {
            Button(action: onStart) {
                Label(language.text("녹화하며 재생", "Record and play"), systemImage: "record.circle")
                    .font(.tp(16, TaptionWeight.heading))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(.white)
                    .background(Color.tpAccent, in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            }
            .buttonStyle(.plain)
            }
            if let onRenderVideo {
                Button(action: onRenderVideo) {
                    Label(language.text("끊김 없는 영상 만들기", "Render smooth video"), systemImage: "film")
                        .font(.tp(16, TaptionWeight.heading))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Color.tpAccent)
                        .background(Color.tpAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
                }
                .buttonStyle(.plain)
                Text(MapHomeRangePreset.stored(rangePresetRaw) == .day ? language.text(
                    "프레임을 한 장씩 그려 60fps 영상으로 만듭니다. 화면 녹화와 달리 끊기지 않지만 만드는 데 몇 분 걸립니다.",
                    "Draws every frame into a 60 fps video. Unlike screen recording it never stutters, but takes a few minutes."
                ) : language.text(
                    "여러 날의 이동 경로를 최대 30초 영상으로 만듭니다.",
                    "Shows your route across multiple days in up to 30 seconds."
                ))
                .font(.tp(11, .medium))
                .foregroundStyle(Color.tpSecondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(Color.tpBackground)
    }

    @ViewBuilder
    private var permissionRow: some View {
        HStack(spacing: 8) {
            Image(systemName: photoAllowed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(photoAllowed ? Color.green : Color.tpWarning)
                .accessibilityHidden(true)
            Text(photoAllowed
                 ? language.text("사진 저장 권한 허용됨 · 화면 녹화 권한은 녹화 시작 때 시스템이 묻습니다", "Photo saving allowed · The system asks for screen recording when it starts")
                 : language.text("사진 저장 권한이 필요합니다", "Photo saving permission is needed"))
                .font(.tp(12, .medium))
                .foregroundStyle(Color.tpSecondary)
            Spacer(minLength: 0)
            if !photoAllowed, photoStatus != .notDetermined,
               let url = URL(string: UIApplication.openSettingsURLString) {
                Button { UIApplication.shared.open(url) } label: {
                    Text(language.text("설정 열기", "Open Settings"))
                        .font(.tp(12, TaptionWeight.heading))
                        .frame(minWidth: TaptionMenuMetrics.minimumHitSize, minHeight: TaptionMenuMetrics.minimumHitSize)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(.tp(15, .semibold))
            .tint(Color.tpAccent)
    }
}

/// 메모 입력 칸(UITextView). 녹음 중에는 소프트 키보드 대신 높이 0짜리 입력뷰를 써서 커서만 남긴다.
struct MapHomeMemoTextView: UIViewRepresentable {
    @Binding var text: String
    var suppressesKeyboard: Bool
    /// 값이 바뀌면 입력칸에 포커스를 준다(녹음 버튼을 누르면 자동으로 커서가 간다).
    var focusToken: Int

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .systemFont(ofSize: 17)
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.inputAccessoryView = context.coordinator.keyboardBar(for: view)
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        let height = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: max(120, height))
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text {
            view.text = text
            // 글자를 넣은 뒤 크기를 다시 재고 그려야 포커스 전까지 안 보이던 문제가 없다.
            view.invalidateIntrinsicContentSize()
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
        if context.coordinator.suppresses != suppressesKeyboard {
            context.coordinator.suppresses = suppressesKeyboard
            // 녹음이 끝나도 키보드를 다시 올리지 않는다. 타자는 입력칸을 눌러 시작한다.
            if !suppressesKeyboard { view.resignFirstResponder() }
            view.inputView = suppressesKeyboard ? UIView(frame: .zero) : nil
            if view.isFirstResponder { view.reloadInputViews() }
        }
        if context.coordinator.focusToken != focusToken {
            context.coordinator.focusToken = focusToken
            view.becomeFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MapHomeMemoTextView
        var suppresses = false
        var focusToken = 0
        private weak var textView: UITextView?

        init(parent: MapHomeMemoTextView) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
        }

        /// 키보드 위 막대의 숨기기 단추.
        func keyboardBar(for view: UITextView) -> UIToolbar {
            textView = view
            let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
            let hide = UIBarButtonItem(
                image: UIImage(systemName: "keyboard.chevron.compact.down"),
                style: .plain,
                target: self,
                action: #selector(hideKeyboard)
            )
            hide.accessibilityLabel = AppLanguagePreference.text("키보드 숨기기", "Hide keyboard")
            hide.accessibilityIdentifier = "memoHideKeyboard"
            bar.items = [UIBarButtonItem(systemItem: .flexibleSpace), hide]
            return bar
        }

        @objc private func hideKeyboard() {
            textView?.resignFirstResponder()
        }
    }
}
