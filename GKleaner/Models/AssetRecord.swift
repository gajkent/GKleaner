import Foundation

/// Photo or video. Audio and other asset types are ignored.
enum MediaKind: String, Codable, CaseIterable, Sendable {
    case photo
    case video
}

/// Everything GKleaner knows about one item in the photo library.
/// Stored on the phone in the app's index file; never uploaded.
struct AssetRecord: Codable, Identifiable, Hashable, Sendable {
    /// PHAsset.localIdentifier
    let id: String
    var kind: MediaKind
    var creationDate: Date?
    var modificationDate: Date?
    var pixelWidth: Int
    var pixelHeight: Int
    var duration: Double
    var isFavorite: Bool
    var isScreenshot: Bool
    var isScreenRecording: Bool
    var isLivePhoto: Bool
    var burstIdentifier: String?
    var isBurstPick: Bool
    var inUserAlbum: Bool
    var inSharedAlbum: Bool

    // Filled in by the later scan passes.

    /// Total bytes of all the item's files (original, edits, Live Photo video). nil until measured.
    var fileSize: Int64?
    /// true when iOS didn't report a size and it was estimated from resolution or length.
    var sizeIsEstimate: Bool
    var hasAdjustments: Bool
    /// Number of faces found. nil = not checked yet, -1 = couldn't be checked.
    var faceCount: Int?
    /// SHA-256 of the original photo file, only computed for possible duplicates.
    var contentHash: String?

    // Phase 2. All optional so index files saved by Phase 1 still load.

    var hasLocation: Bool?
    /// Which version of the image analysis produced the fields below. nil = not analysed.
    var analysisVersion: Int?
    /// Edge strength of a 512-pixel preview. Low = blurry.
    var sharpness: Double?
    /// Average brightness, 0 (black) to 1 (white).
    var brightness: Double?
    /// Share of pixels that are pure white / pure black.
    var highlightClip: Double?
    var shadowClip: Double?
    /// Apple's overall photo quality score, -1 (poor) to 1 (great).
    var aesthetics: Double?
    /// Apple's "utility" flag: receipts, screenshots, documents and other non-memorable shots.
    var visionUtility: Bool?
    /// Scene labels from Apple's on-device classifier, for example "document" or "car".
    var labels: [String]?
    /// Number of characters of text found in the image.
    var textLength: Int?
    /// Probably saved from Messages, WhatsApp, a website or another app (no camera details).
    var isSavedImage: Bool?
    /// Nearby photos (taken within 10 minutes) and how different they look. Smaller = more alike.
    var similarEdges: [String: Double]?
    var similarityChecked: Bool?

    // Browse filters. Filled in from Photos on every scan.

    var latitude: Double?
    var longitude: Double?

    var bytes: Int64 { fileSize ?? 0 }

    var hasCoordinates: Bool { latitude != nil && longitude != nil }

    /// Area of about 10 km that the photo was taken in, for grouping by place. nil without a location.
    var placeCell: String? {
        guard let latitude, let longitude else { return nil }
        return PlaceCell.key(latitude: latitude, longitude: longitude)
    }

    var isUtilityCapture: Bool { isScreenshot || isScreenRecording }

    func ageInDays(now: Date = .now) -> Int? {
        guard let creationDate else { return nil }
        return Int(now.timeIntervalSince(creationDate) / 86_400)
    }
}

/// A count and total size of a set of items.
struct Summary: Equatable, Sendable {
    var count = 0
    var bytes: Int64 = 0

    mutating func add(_ record: AssetRecord) {
        count += 1
        bytes += record.bytes
    }

    var text: String {
        "\(count.formatted()) \(count == 1 ? "item" : "items") · \(Fmt.bytes(bytes))"
    }
}

extension Summary {
    init<S: Sequence>(_ records: S) where S.Element == AssetRecord {
        self.init()
        for record in records { add(record) }
    }
}
