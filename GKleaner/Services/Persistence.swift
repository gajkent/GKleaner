import Foundation

/// Saves the scan results so the next launch only has to check new or changed items.
enum IndexStore {
    private struct Payload: Codable {
        var version: Int
        var records: [AssetRecord]
    }

    private static let version = 1

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("GKleaner", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("index.json")
    }

    static func load() -> [String: AssetRecord] {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.version == version
        else { return [:] }
        return Dictionary(payload.records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func save(_ records: [String: AssetRecord]) {
        let payload = Payload(version: version, records: Array(records.values))
        guard let data = try? JSONEncoder().encode(payload) else { return }
        var url = fileURL
        try? data.write(to: url, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static func erase() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Items the user marked "Always keep" (PR-6).
enum KeepList {
    private static let key = "GKleaner.alwaysKeep.v1"

    static func load() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    static func save(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids), forKey: key)
    }
}

/// Small JSON values kept in UserDefaults.
enum JSONDefaults {
    enum Keys {
        static let decideLater = "GKleaner.decideLater.v1"
        static let temporary = "GKleaner.temporary.v1"
        static let keptReviews = "GKleaner.keptReviews.v1"
    }

    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// Filter stacks saved by the user (FL-5).
enum SavedCleanupStore {
    private static let key = "GKleaner.savedCleanups.v1"

    static func load() -> [SavedCleanup] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([SavedCleanup].self, from: data)
        else { return [] }
        return items
    }

    static func save(_ items: [SavedCleanup]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// One delete action. Images themselves are never kept (DL-3).
struct DeletionEntry: Codable, Identifiable, Sendable {
    var id = UUID()
    var date: Date
    var count: Int
    var bytes: Int64
    var label: String
}

enum DeletionLog {
    private static let key = "GKleaner.deletionLog.v1"

    static func load() -> [DeletionEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([DeletionEntry].self, from: data)
        else { return [] }
        return entries
    }

    static func save(_ entries: [DeletionEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
