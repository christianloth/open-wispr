import Foundation
import FluidAudio

/// NVIDIA Parakeet TDT 0.6B running on CoreML via FluidAudio.
/// Model names: "parakeet-v3" (multilingual, 25 European languages) and "parakeet-v2" (English only).
public enum ParakeetEngine {
    public static let v3 = "parakeet-v3"
    public static let v2 = "parakeet-v2"

    public static func isParakeet(_ name: String) -> Bool {
        return name == v3 || name == v2
    }

    static func version(for name: String) -> AsrModelVersion {
        return name == v2 ? .v2 : .v3
    }

    public static func modelExists(_ name: String) -> Bool {
        let version = version(for: name)
        return AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }

    public static func download(_ name: String) throws {
        let version = version(for: name)
        try runBlocking {
            _ = try await AsrModels.downloadAndLoad(version: version)
        }
    }

    public static func transcribe(modelName: String, audioURL: URL) throws -> String {
        let version = version(for: modelName)
        return try runBlocking {
            let manager = try await Cache.shared.manager(for: version)
            var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
            let result = try await manager.transcribe(audioURL, decoderState: &state)
            return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Keeps the loaded CoreML models in memory so only the first dictation pays the load cost.
    private actor Cache {
        static let shared = Cache()
        private var managers: [String: AsrManager] = [:]

        func manager(for version: AsrModelVersion) async throws -> AsrManager {
            let key = "\(version)"
            if let m = managers[key] { return m }
            let models = try await AsrModels.downloadAndLoad(version: version)
            let m = AsrManager()
            try await m.loadModels(models)
            managers[key] = m
            return m
        }
    }

    private final class Box<T>: @unchecked Sendable {
        var value: Result<T, Error>?
    }

    private static func runBlocking<T>(_ work: @escaping @Sendable () async throws -> T) throws -> T {
        let box = Box<T>()
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            do { box.value = .success(try await work()) } catch { box.value = .failure(error) }
            sem.signal()
        }
        sem.wait()
        return try box.value!.get()
    }
}
