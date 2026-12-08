// 計測セッションをアプリ専用領域にJSONで保存し、直近の1件を読み出す。
import Foundation

actor MeasurementStore {
    private let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Me-yasume/Measurements")) {
        self.directory = directory
    }

    func save(_ record: MeasurementSession) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: record.id.uuidString).appendingPathExtension("json")
        let data = try JSONEncoder().encode(record)
        // 書き込み途中で終了しても、前回のJSONを壊さないように入れ替える。
        try data.write(to: file, options: .atomic)
    }

    func latest() throws -> MeasurementSession? {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey],
                options: .skipsHiddenFiles
            )
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }

        let candidates = try files.filter { $0.pathExtension == "json" }.map { file in
            let modified = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return (file, modified ?? .distantPast)
        }
        guard let latest = candidates.max(by: { $0.1 < $1.1 })?.0 else { return nil }
        return try JSONDecoder().decode(MeasurementSession.self, from: Data(contentsOf: latest))
    }
}
