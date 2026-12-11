import Foundation

enum TagGroup: String, CaseIterable, Identifiable, Sendable {
    case workflow, repeats, quality, reference, type

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workflow: "Your decisions"
        case .repeats: "Duplicates and repeats"
        case .quality: "Quality"
        case .reference: "Utility and temporary"
        case .type: "Type and size"
        }
    }
}

/// Tags an item can carry. One item can have several, so filters can cross categories.
enum CleanupTag: String, CaseIterable, Codable, Identifiable, Sendable {
    case expiredTemporary
    case temporary
    case decideLater
    case exactDuplicate
    case similarExtra
    case burstExtra
    case blurry
    case tooDark
    case overexposed
    case accidental
    case documentOrReceipt
    case whiteboardOrNotes
    case technical
    case vehicleOrTraffic
    case propertyDamage
    case referenceShot
    case savedImage
    case screenshot
    case screenRecording
    case livePhoto
    case largePhoto
    case largeVideo

    var id: String { rawValue }

    var group: TagGroup {
        switch self {
        case .expiredTemporary, .temporary, .decideLater: .workflow
        case .exactDuplicate, .similarExtra, .burstExtra: .repeats
        case .blurry, .tooDark, .overexposed, .accidental: .quality
        case .documentOrReceipt, .whiteboardOrNotes, .technical, .vehicleOrTraffic,
             .propertyDamage, .referenceShot, .savedImage: .reference
        case .screenshot, .screenRecording, .livePhoto, .largePhoto, .largeVideo: .type
        }
    }

    var title: String {
        switch self {
        case .expiredTemporary: "Temporary, expired"
        case .temporary: "Temporary, not yet expired"
        case .decideLater: "Decide later"
        case .exactDuplicate: "Duplicate copy"
        case .similarExtra: "Similar shot"
        case .burstExtra: "Extra burst frame"
        case .blurry: "Blurry"
        case .tooDark: "Too dark"
        case .overexposed: "Overexposed"
        case .accidental: "Accidental"
        case .documentOrReceipt: "Document or receipt"
        case .whiteboardOrNotes: "Whiteboard or notes"
        case .technical: "Technical (wiring, panels, meters)"
        case .vehicleOrTraffic: "Vehicle or traffic"
        case .propertyDamage: "Property damage"
        case .referenceShot: "Other reference shot"
        case .savedImage: "Saved from another app"
        case .screenshot: "Screenshot"
        case .screenRecording: "Screen recording"
        case .livePhoto: "Live Photo"
        case .largePhoto: "Large photo"
        case .largeVideo: "Large video"
        }
    }

    var systemImage: String {
        switch self {
        case .expiredTemporary: "alarm.fill"
        case .temporary: "timer"
        case .decideLater: "tray.fill"
        case .exactDuplicate: "square.on.square"
        case .similarExtra: "square.stack"
        case .burstExtra: "square.stack.3d.down.right"
        case .blurry: "aqi.medium"
        case .tooDark: "moon.fill"
        case .overexposed: "sun.max.fill"
        case .accidental: "hand.raised.slash"
        case .documentOrReceipt: "doc.text"
        case .whiteboardOrNotes: "rectangle.and.pencil.and.ellipsis"
        case .technical: "bolt.fill"
        case .vehicleOrTraffic: "car.fill"
        case .propertyDamage: "house.and.flag"
        case .referenceShot: "info.circle"
        case .savedImage: "square.and.arrow.down"
        case .screenshot: "camera.viewfinder"
        case .screenRecording: "record.circle"
        case .livePhoto: "livephoto"
        case .largePhoto: "photo"
        case .largeVideo: "film"
        }
    }
}

/// Pre-computed tags and scores, so filtering a large library stays fast.
struct FilterContext: Sendable {
    var tags: [String: Set<CleanupTag>]
    var scores: [String: Int]
    /// Items in the album the filter asks for, if it asks for one.
    var albumMembers: Set<String>? = nil
}

/// Where a photo was taken.
enum LocationFilter: Codable, Hashable, Sendable {
    case withLocation
    case withoutLocation
    /// One named place: the ~10 km squares that share the name.
    case place(name: String, cells: Set<String>)

    var title: String {
        switch self {
        case .withLocation: "Has a location"
        case .withoutLocation: "No location"
        case let .place(name, _): name
        }
    }
}

/// How many people are in the photo (from face detection).
enum PeopleFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case nobody, anyone, one, two, group

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nobody: "No people"
        case .anyone: "With people"
        case .one: "One person"
        case .two: "Two people"
        case .group: "Three or more"
        }
    }

    func matches(faces: Int) -> Bool {
        switch self {
        case .nobody: faces == 0
        case .anyone: faces > 0
        case .one: faces == 1
        case .two: faces == 2
        case .group: faces >= 3
        }
    }
}

enum SortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case highestScore
    case largestFirst
    case oldestFirst
    case newestFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highestScore: "Most deletable first"
        case .largestFirst: "Largest first"
        case .oldestFirst: "Oldest first"
        case .newestFirst: "Newest first"
        }
    }
}

/// A stack of filters (FL-1, FL-2). Every condition must match.
struct FilterCriteria: Codable, Hashable, Sendable {
    var kind: MediaKind? = nil
    /// Item must have all of these tags.
    var requiredTags: Set<CleanupTag> = []
    /// Item must have at least one of these tags (used by built-in cleanups).
    var anyOfTags: Set<CleanupTag> = []
    var olderThanDays: Int? = nil
    var minBytes: Int64? = nil
    var minScore: Int? = nil
    var sort: SortOrder = .highestScore
    var showProtected = false

    // Browse filters. Optional so saved cleanups from earlier versions still load.

    /// Taken on or after this moment.
    var dateFrom: Date? = nil
    /// Taken before this moment.
    var dateTo: Date? = nil
    /// How the date range is described, for example "March 2026" or an event title.
    var dateLabel: String? = nil
    var location: LocationFilter? = nil
    var people: PeopleFilter? = nil
    var albumID: String? = nil
    var albumTitle: String? = nil

    func matches(_ record: AssetRecord, ctx: FilterContext, now: Date) -> Bool {
        if let kind, record.kind != kind { return false }
        if let olderThanDays {
            guard let age = record.ageInDays(now: now), age >= olderThanDays else { return false }
        }
        if let minBytes, record.bytes < minBytes { return false }
        let tags = ctx.tags[record.id] ?? []
        if !requiredTags.isEmpty, !requiredTags.isSubset(of: tags) { return false }
        if !anyOfTags.isEmpty, anyOfTags.isDisjoint(with: tags) { return false }
        if let minScore, (ctx.scores[record.id] ?? 0) < minScore { return false }
        if dateFrom != nil || dateTo != nil {
            guard let date = record.creationDate else { return false }
            if let dateFrom, date < dateFrom { return false }
            if let dateTo, date >= dateTo { return false }
        }
        if let location {
            switch location {
            case .withLocation:
                if !(record.hasCoordinates || record.hasLocation == true) { return false }
            case .withoutLocation:
                if record.hasCoordinates || record.hasLocation == true { return false }
            case let .place(_, cells):
                guard let cell = record.placeCell, cells.contains(cell) else { return false }
            }
        }
        if let people {
            guard let faces = record.faceCount, faces >= 0, people.matches(faces: faces) else { return false }
        }
        if albumID != nil {
            guard let members = ctx.albumMembers, members.contains(record.id) else { return false }
        }
        return true
    }

    /// Short description of the browse filters, for titles.
    var browseDescription: String? {
        let parts = [dateLabel, location?.title, people?.title, albumTitle].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum GroupKind: String, Hashable, Sendable {
    case exact, similar
}

/// A ready-made filter shown on the Clean Up screen (FL-6).
struct SmartCleanup: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    let criteria: FilterCriteria
    var groupKind: GroupKind? = nil

    static let expiredTemporaryID = "expired-temporary"

    static let referenceTags: Set<CleanupTag> = [
        .documentOrReceipt, .whiteboardOrNotes, .technical, .vehicleOrTraffic, .propertyDamage, .referenceShot,
    ]

    static func builtIns(_ s: AppSettings) -> [SmartCleanup] {
        [
            SmartCleanup(id: expiredTemporaryID, title: "Expired temporary photos",
                         subtitle: "Temporary photos past their expiry date",
                         systemImage: "alarm.fill",
                         criteria: FilterCriteria(requiredTags: [.expiredTemporary], sort: .oldestFirst)),
            SmartCleanup(id: "likely-junk", title: "Likely junk",
                         subtitle: "Highest deletability score",
                         systemImage: "trash",
                         criteria: FilterCriteria(minScore: Scorer.highFrom, sort: .highestScore)),
            SmartCleanup(id: "decide-later", title: "Decide later",
                         subtitle: "Items you set aside",
                         systemImage: "tray.fill",
                         criteria: FilterCriteria(requiredTags: [.decideLater], sort: .newestFirst)),
            SmartCleanup(id: "duplicates", title: "Duplicates",
                         subtitle: "Exact copies. One copy of each is kept.",
                         systemImage: "square.on.square",
                         criteria: FilterCriteria(requiredTags: [.exactDuplicate]),
                         groupKind: .exact),
            SmartCleanup(id: "similar", title: "Similar shots",
                         subtitle: "Near-identical photos. The best one is kept.",
                         systemImage: "square.stack",
                         criteria: FilterCriteria(requiredTags: [.similarExtra]),
                         groupKind: .similar),
            SmartCleanup(id: "poor-quality", title: "Blurry, dark and accidental",
                         subtitle: "Poor-quality shots",
                         systemImage: "aqi.medium",
                         criteria: FilterCriteria(anyOfTags: [.blurry, .tooDark, .overexposed, .accidental])),
            SmartCleanup(id: "old-reference", title: "Old reference photos",
                         subtitle: "Wiring, documents, damage, traffic and similar, older than 30 days",
                         systemImage: "bolt.fill",
                         criteria: FilterCriteria(anyOfTags: referenceTags, olderThanDays: 30, sort: .oldestFirst)),
            SmartCleanup(id: "saved-images", title: "Saved images",
                         subtitle: "From Messages, WhatsApp and other apps, older than 30 days",
                         systemImage: "square.and.arrow.down",
                         criteria: FilterCriteria(requiredTags: [.savedImage], olderThanDays: 30, sort: .oldestFirst)),
            SmartCleanup(id: "old-screenshots", title: "Old screenshots",
                         subtitle: "Older than \(s.screenshotAgeDays) days",
                         systemImage: "camera.viewfinder",
                         criteria: FilterCriteria(requiredTags: [.screenshot], olderThanDays: s.screenshotAgeDays, sort: .oldestFirst)),
            SmartCleanup(id: "screen-recordings", title: "Screen recordings",
                         subtitle: "Videos recorded from the screen",
                         systemImage: "record.circle",
                         criteria: FilterCriteria(requiredTags: [.screenRecording], sort: .largestFirst)),
            SmartCleanup(id: "large-videos", title: "Large videos",
                         subtitle: "\(s.largeVideoMB) MB or more",
                         systemImage: "film",
                         criteria: FilterCriteria(requiredTags: [.largeVideo], sort: .largestFirst)),
            SmartCleanup(id: "large-photos", title: "Large photos",
                         subtitle: "\(s.largePhotoMB) MB or more",
                         systemImage: "photo",
                         criteria: FilterCriteria(requiredTags: [.largePhoto], sort: .largestFirst)),
            SmartCleanup(id: "burst-extras", title: "Extra burst frames",
                         subtitle: "Burst shots that weren't picked",
                         systemImage: "square.stack.3d.down.right",
                         criteria: FilterCriteria(requiredTags: [.burstExtra], sort: .oldestFirst)),
            SmartCleanup(id: "old-videos", title: "Videos older than a year",
                         subtitle: "Largest first",
                         systemImage: "clock.arrow.circlepath",
                         criteria: FilterCriteria(kind: .video, olderThanDays: 365, sort: .largestFirst)),
        ]
    }
}

/// A filter stack the user saved under a name (FL-5).
struct SavedCleanup: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var criteria: FilterCriteria
}
