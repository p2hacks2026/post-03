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

actor NotificationEventStore {
    static let shared = NotificationEventStore()

    private let fileURL = URL.applicationSupportDirectory
        .appending(path: "Me-yasume/Notifications/notification-events.json")

    func append(_ newRecord: NotificationEventRecord) throws {
        var records = try loadRecords()
        var record = newRecord
        if let previous = records.max(by: { $0.shownAt < $1.shownAt }) {
            record.context.secondsSinceLastNotification = max(0, Int(record.shownAt.timeIntervalSince(previous.shownAt)))
        }
        if let lastSnoozeAt = records.compactMap({ event -> Date? in
            guard event.outcome?.kind == .snoozed else { return nil }
            return event.outcome?.occurredAt
        }).max() {
            record.context.secondsSinceLastSnooze = max(0, Int(record.shownAt.timeIntervalSince(lastSnoozeAt)))
        }
        records.append(record)
        try save(records)
    }

    func recordOutcome(_ outcome: NotificationEventOutcome, for id: UUID) throws {
        var records = try loadRecords()
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        records[index].outcome = outcome
        try save(records)
    }

    func recordFeedback(_ feedback: NotificationTimingFeedback, for id: UUID) throws {
        var records = try loadRecords()
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        records[index].feedback = feedback
        try save(records)
    }

    private func loadRecords() throws -> [NotificationEventRecord] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([NotificationEventRecord].self, from: Data(contentsOf: fileURL))
    }

    private func save(_ records: [NotificationEventRecord]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(records).write(to: fileURL, options: .atomic)
    }
}
