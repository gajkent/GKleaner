import Foundation

enum BlurSensitivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case low, normal, high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: "Only very blurry"
        case .normal: "Normal"
        case .high: "Include slightly soft"
        }
    }

    /// Edge-strength level below which a photo counts as blurry. Needs checking against real photos.
    var threshold: Double {
        switch self {
        case .low: 30
        case .normal: 60
        case .high: 100
        }
    }
}

enum SimilarSensitivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case strict, normal, loose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict: "Almost identical only"
        case .normal: "Normal"
        case .loose: "Include looser matches"
        }
    }

    /// Largest Vision feature-print distance treated as "similar". Needs checking against real photos.
    var maxDistance: Double {
        switch self {
        case .strict: 0.3
        case .normal: 0.45
        case .loose: 0.6
        }
    }
}

enum ExportMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case ask, always, never

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: "Ask each time"
        case .always: "Always export first"
        case .never: "Never export"
        }
    }
}

enum ExportDestination: String, Codable, CaseIterable, Identifiable, Sendable {
    case pc, folder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pc: "PC by cable"
        case .folder: "A Files folder (OneDrive, iCloud Drive…)"
        }
    }
}

/// User settings, saved in UserDefaults.
struct AppSettings: Codable, Equatable, Sendable {
    // Protection rules (PR-1 to PR-5). All on by default.
    var protectFavorites = true
    var protectPeople = true
    var protectUserAlbums = true
    var protectSharedAlbums = true
    var protectRecentDays = 7

    // Thresholds.
    var largePhotoMB = 10
    var largeVideoMB = 100
    var screenshotAgeDays = 30

    // Phase 2.
    var blurSensitivity: BlurSensitivity = .normal
    var similarSensitivity: SimilarSensitivity = .normal
    var keepAwakeWhileScanning = true

    // Phase 3.
    var exportMode: ExportMode = .ask
    var exportDestination: ExportDestination = .pc
    var exportMonthFolders = false
    var temporaryDefaultDays = 7

    /// Look up place names with Apple Maps (sends approximate areas, never photos).
    var namePlaces = false

    var largePhotoBytes: Int64 { Int64(largePhotoMB) * 1_000_000 }
    var largeVideoBytes: Int64 { Int64(largeVideoMB) * 1_000_000 }

    init() {}

    /// Reads settings saved by any earlier version; missing values get their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        protectFavorites = try c.decodeIfPresent(Bool.self, forKey: .protectFavorites) ?? d.protectFavorites
        protectPeople = try c.decodeIfPresent(Bool.self, forKey: .protectPeople) ?? d.protectPeople
        protectUserAlbums = try c.decodeIfPresent(Bool.self, forKey: .protectUserAlbums) ?? d.protectUserAlbums
        protectSharedAlbums = try c.decodeIfPresent(Bool.self, forKey: .protectSharedAlbums) ?? d.protectSharedAlbums
        protectRecentDays = try c.decodeIfPresent(Int.self, forKey: .protectRecentDays) ?? d.protectRecentDays
        largePhotoMB = try c.decodeIfPresent(Int.self, forKey: .largePhotoMB) ?? d.largePhotoMB
        largeVideoMB = try c.decodeIfPresent(Int.self, forKey: .largeVideoMB) ?? d.largeVideoMB
        screenshotAgeDays = try c.decodeIfPresent(Int.self, forKey: .screenshotAgeDays) ?? d.screenshotAgeDays
        blurSensitivity = try c.decodeIfPresent(BlurSensitivity.self, forKey: .blurSensitivity) ?? d.blurSensitivity
        similarSensitivity = try c.decodeIfPresent(SimilarSensitivity.self, forKey: .similarSensitivity) ?? d.similarSensitivity
        keepAwakeWhileScanning = try c.decodeIfPresent(Bool.self, forKey: .keepAwakeWhileScanning) ?? d.keepAwakeWhileScanning
        exportMode = try c.decodeIfPresent(ExportMode.self, forKey: .exportMode) ?? d.exportMode
        exportDestination = try c.decodeIfPresent(ExportDestination.self, forKey: .exportDestination) ?? d.exportDestination
        exportMonthFolders = try c.decodeIfPresent(Bool.self, forKey: .exportMonthFolders) ?? d.exportMonthFolders
        temporaryDefaultDays = try c.decodeIfPresent(Int.self, forKey: .temporaryDefaultDays) ?? d.temporaryDefaultDays
        namePlaces = try c.decodeIfPresent(Bool.self, forKey: .namePlaces) ?? d.namePlaces
    }

    private static let key = "GKleaner.settings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else { return AppSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
