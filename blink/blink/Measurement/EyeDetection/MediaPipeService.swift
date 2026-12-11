#if os(macOS)
import Foundation

@MainActor
final class MediaPipeService {
    private var process: Process?
    private var lifetime: Pipe?
    private var endpoint: URL?
    private var startup: Task<URL, Error>?

    func start() async throws -> URL {
        if let startup { return try await startup.value }
        if let endpoint, process?.isRunning == true { return endpoint }

        let task = Task { try await launch() }
        startup = task
        defer { startup = nil }
        return try await task.value
    }

    private func launch() async throws -> URL {
        stop()

        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #endif
        guard let resources = Bundle.main.resourceURL else { throw ServiceError.missingRuntime }
        let bundle = resources.appendingPathComponent("MediaPipe/\(architecture)", isDirectory: true)
        let python = bundle.appendingPathComponent("python/bin/python3")
        let script = bundle.appendingPathComponent("blink_service.py")
        let model = bundle.appendingPathComponent("face_landmarker.task")
        let files = FileManager.default
        guard files.isExecutableFile(atPath: python.path),
              files.isReadableFile(atPath: script.path),
              files.isReadableFile(atPath: model.path) else { throw ServiceError.missingRuntime }

        let startup = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: startup, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: startup) }
        let ready = startup.appendingPathComponent("port")
        let child = Process()
        let pipe = Pipe()
        child.executableURL = python
        child.arguments = ["-I", "-B", script.path, "--model", model.path,
                           "--packages", bundle.appendingPathComponent("packages").path,
                           "--ready-file", ready.path]
        child.environment = ["MPLCONFIGDIR": startup.appendingPathComponent("matplotlib").path]
        child.standardInput = pipe
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        try? pipe.fileHandleForReading.close()
        process = child
        lifetime = pipe

        do {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(15))
            while child.isRunning && clock.now < deadline {
                try Task.checkCancellation()
                if let value = try? String(contentsOf: ready, encoding: .utf8),
                   let port = UInt16(value), port > 0,
                   let url = URL(string: "http://127.0.0.1:\(port)/analyze") {
                    endpoint = url
                    return url
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw ServiceError.startupFailed
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        // EOF ends the Python process even when the app is force-quit.
        try? lifetime?.fileHandleForWriting.close()
        lifetime = nil
        process = nil
        endpoint = nil
    }

    private enum ServiceError: LocalizedError {
        case missingRuntime
        case startupFailed

        var errorDescription: String? {
            switch self {
            case .missingRuntime: "計測エンジンがアプリに含まれていません"
            case .startupFailed: "計測エンジンを起動できませんでした"
            }
        }
    }
}
#endif
