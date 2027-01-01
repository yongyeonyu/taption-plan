import Observation
import CryptoKit
import Foundation
import TinyASR
import zlib

enum TinyDictationModel {
    static let revision = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
    static let root = DictationModelStore.root.deletingLastPathComponent()
        .appendingPathComponent("TinyASR-ko-\(revision)", isDirectory: true)
    struct File {
        let name: String
        let count: Int
        let sha256: String

        func validate(_ data: Data) throws {
            guard data.count == count,
                  SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == sha256
            else { throw Failure.invalidModel }
        }

        func unpack(_ url: URL) throws -> Data {
            guard let file = gzopen(url.path, "rb") else { throw Failure.invalidModel }
            defer { gzclose(file) }
            var data = Data(count: count)
            let read = data.withUnsafeMutableBytes { gzread(file, $0.baseAddress, UInt32(count)) }
            guard read == count else { throw Failure.invalidModel }
            try validate(data)
            return data
        }
    }

    enum Failure: Error { case invalidModel, recognition }
    static let korean = File(name: "ko.tzf", count: 42_241_406,
        sha256: "e35c44fd5da9f41daed7a7a2f18ef5cf3c00946a828de698258a28dce367dc4b")
    static let vad = File(name: "silero_vad.onnx", count: 2_204_103,
        sha256: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31")
    static let files = [korean, vad]

    static func ready(at directory: URL = root) -> Bool {
        files.allSatisfy {
            (try? directory.appendingPathComponent($0.name).resourceValues(forKeys: [.fileSizeKey]).fileSize) == $0.count
        }
    }

    static func install(at root: URL = root) async throws {
        let manager = FileManager.default
        var directory = root
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        for file in files {
            let url = URL(string: "https://raw.githubusercontent.com/dkaraush/tinyasr/\(revision)/models/\(file.name).gz")!
            let (local, response) = try await session.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.invalidModel }
            let data = try file.unpack(local)
            try Task.checkCancellation()
            try data.write(to: directory.appendingPathComponent(file.name), options: .atomic)
        }
    }
}

/// 녹음 한 건 동안만 모델을 보유한다. C 세션과 출력 포인터는 액터 밖으로 내보내지 않는다.
actor TinyDictationRuntime {
    private final class Model {
        let pointer: OpaquePointer
        init(directory: URL) throws {
            for file in TinyDictationModel.files {
                try file.validate(Data(contentsOf: directory.appendingPathComponent(file.name), options: .mappedIfSafe))
            }
            guard let value = tinyasr_load_file(
                directory.appendingPathComponent(TinyDictationModel.korean.name).path,
                directory.appendingPathComponent(TinyDictationModel.vad.name).path, nil, 0)
            else { throw TinyDictationModel.Failure.invalidModel }
            pointer = value
            tinyasr_set_threads(value, 2)
        }
        deinit { tinyasr_free(pointer) }
    }

    private struct Word: Decodable { let text: String; let join: Bool? }
    private var model: Model?
    private let directory: URL
    init(directory: URL = TinyDictationModel.root) { self.directory = directory }

    func transcribe(_ audio: [Float], sampleRate: Double, final: Bool) throws -> String {
        try Task.checkCancellation()
        if model == nil { model = try Model(directory: directory) }
        guard let model, let file = tinyasr_file_new(model.pointer, "ko", final ? 4 : 1, nil, 0)
        else { throw TinyDictationModel.Failure.recognition }
        defer { tinyasr_file_free(file) }
        var result = ""
        func drain() throws {
            while let json = tinyasr_file_next(file) {
                try Task.checkCancellation()
                let words = try JSONDecoder().decode([Word].self, from: Data(bytes: json, count: strlen(json)))
                for word in words {
                    if !result.isEmpty && word.join != true { result.append(" ") }
                    result.append(word.text)
                }
            }
        }
        let pcm = DictationCohere.resampled(audio, from: sampleRate)
        for i in stride(from: 0, to: pcm.count, by: 16_000) {
            try Task.checkCancellation()
            pcm.withUnsafeBufferPointer { samples in
                tinyasr_file_push(file, samples.baseAddress?.advanced(by: i), min(16_000, samples.count - i))
            }
            try drain()
        }
        tinyasr_file_finish(file)
        try drain()
        return result
    }
}

@MainActor @Observable
final class TinyDictationStore {
    static let shared = TinyDictationStore()
    private(set) var ready = false
    private(set) var downloading = false
    private(set) var failed = false

    func refresh() { ready = TinyDictationModel.ready() }

    func download() {
        guard !downloading else { return }
        downloading = true
        failed = false
        Task {
            defer { downloading = false }
            do {
                try await TinyDictationModel.install()
                refresh()
            } catch { failed = true }
        }
    }

    func remove() {
        guard !downloading else { return }
        do {
            try FileManager.default.removeItem(at: TinyDictationModel.root)
            failed = false
            refresh()
            DictationEnginePreference.resetIfSelected(.tinyASR)
        } catch { failed = true }
    }
}
