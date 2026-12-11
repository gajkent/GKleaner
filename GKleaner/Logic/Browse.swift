import CoreLocation
import Foundation
import Photos

// Places, events and albums for the browse filters.

/// A grid of roughly 10 km squares, used to group photos by place.
enum PlaceCell {
    static func key(latitude: Double, longitude: Double) -> String {
        let lat = (latitude * 10).rounded() / 10
        let lon = (longitude * 10).rounded() / 10
        return String(format: "%.1f,%.1f", lat, lon)
    }

    static func coordinate(_ key: String) -> CLLocationCoordinate2D? {
        let parts = key.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return CLLocationCoordinate2D(latitude: parts[0], longitude: parts[1])
    }

    /// "Area near 33.9°S 151.2°E", used until a place has a name.
    static func label(_ key: String) -> String {
        guard let c = coordinate(key) else { return "Unknown place" }
        let lat = String(format: "%.1f°%@", abs(c.latitude), c.latitude < 0 ? "S" : "N")
        let lon = String(format: "%.1f°%@", abs(c.longitude), c.longitude < 0 ? "W" : "E")
        return "Area near \(lat) \(lon)"
    }
}

/// Place names already looked up, saved on the phone.
enum PlaceNames {
    private static let key = "GKleaner.placeNames.v1"

    static func load() -> [String: String] {
        JSONDefaults.load([String: String].self, key: key) ?? [:]
    }

    static func save(_ names: [String: String]) {
        JSONDefaults.save(names, key: key)
    }

    static func name(for placemark: CLPlacemark?) -> String? {
        guard let placemark else { return nil }
        let town = placemark.locality ?? placemark.subAdministrativeArea ?? placemark.name
        let region = placemark.administrativeArea ?? placemark.country
        switch (town, region) {
        case let (town?, region?) where town != region: return "\(town), \(region)"
        case let (town?, _): return town
        case let (nil, region?): return region
        default: return nil
        }
    }
}

/// Photos taken in one place (one or more grid squares with the same name).
struct PlaceSummary: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let cells: Set<String>
    let isNamed: Bool
    var summary: Summary
    var latest: Date?

    static func == (a: PlaceSummary, b: PlaceSummary) -> Bool { a.name == b.name && a.summary == b.summary }
    func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// A burst of photo-taking: items taken with no gap longer than a few hours.
struct PhotoEvent: Identifiable, Hashable {
    let id: String
    let start: Date
    let end: Date
    var summary: Summary
    var placeName: String?
    let coverID: String

    var title: String {
        let calendar = Calendar.current
        let day = start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        if calendar.isDate(start, inSameDayAs: end) { return day }
        return "\(day) – \(end.formatted(.dateTime.day().month(.abbreviated)))"
    }

    var subtitle: String {
        [placeName, summary.text].compactMap { $0 }.joined(separator: " · ")
    }
}

enum Browse {
    /// Gap that starts a new event.
    static let eventGap: TimeInterval = 4 * 3600
    /// Fewer items than this aren't listed as an event.
    static let minEventItems = 5

    static func places(_ records: [AssetRecord], names: [String: String]) -> [PlaceSummary] {
        var byName: [String: (cells: Set<String>, named: Bool, summary: Summary, latest: Date?)] = [:]
        for record in records {
            guard let cell = record.placeCell else { continue }
            let named = names[cell]
            let name = named ?? PlaceCell.label(cell)
            var entry = byName[name] ?? (cells: [], named: named != nil, summary: Summary(), latest: nil)
            entry.cells.insert(cell)
            entry.summary.add(record)
            if let date = record.creationDate { entry.latest = max(entry.latest ?? date, date) }
            byName[name] = entry
        }
        return byName
            .map { PlaceSummary(name: $0.key, cells: $0.value.cells, isNamed: $0.value.named,
                                summary: $0.value.summary, latest: $0.value.latest) }
            .sorted { $0.summary.count > $1.summary.count }
    }

    /// Grid squares by number of photos, most first. Used to choose which to name first.
    static func busiestCells(_ records: [AssetRecord]) -> [String] {
        var counts: [String: Int] = [:]
        for record in records {
            if let cell = record.placeCell { counts[cell, default: 0] += 1 }
        }
        return counts.sorted { $0.value > $1.value }.map(\.key)
    }

    static func events(_ records: [AssetRecord], names: [String: String]) -> [PhotoEvent] {
        let dated = records
            .filter { $0.creationDate != nil && !$0.isScreenshot && !$0.isScreenRecording }
            .sorted { $0.creationDate! < $1.creationDate! }
        var events: [PhotoEvent] = []
        var current: [AssetRecord] = []

        func close() {
            defer { current.removeAll() }
            guard current.count >= minEventItems,
                  let first = current.first, let last = current.last,
                  let start = first.creationDate, let end = last.creationDate else { return }
            var cellCounts: [String: Int] = [:]
            for record in current {
                if let cell = record.placeCell { cellCounts[cell, default: 0] += 1 }
            }
            let topCell = cellCounts.max { $0.value < $1.value }?.key
            events.append(PhotoEvent(id: "e|\(Int(start.timeIntervalSince1970))",
                                     start: start,
                                     end: end,
                                     summary: Summary(current),
                                     placeName: topCell.map { names[$0] ?? PlaceCell.label($0) },
                                     coverID: current[current.count / 2].id))
        }

        for record in dated {
            if let last = current.last?.creationDate, record.creationDate!.timeIntervalSince(last) > eventGap {
                close()
            }
            current.append(record)
        }
        close()
        return events.reversed()
    }

    /// First day of each month that has photos, newest first.
    static func months(_ records: [AssetRecord]) -> [Date] {
        let calendar = Calendar.current
        var starts = Set<Date>()
        for record in records {
            guard let date = record.creationDate,
                  let start = calendar.dateInterval(of: .month, for: date)?.start else { continue }
            starts.insert(start)
        }
        return starts.sorted(by: >)
    }
}

/// One of the user's albums or shared albums.
struct AlbumInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int
    let isShared: Bool

    static func all() -> [AlbumInfo] {
        var result: [AlbumInfo] = []
        for (subtype, shared) in [(PHAssetCollectionSubtype.albumRegular, false), (.albumCloudShared, true)] {
            let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: subtype, options: nil)
            collections.enumerateObjects { collection, _, _ in
                let count = PHAsset.fetchAssets(in: collection, options: nil).count
                guard count > 0 else { return }
                result.append(AlbumInfo(id: collection.localIdentifier,
                                        title: collection.localizedTitle ?? "Untitled album",
                                        count: count,
                                        isShared: shared))
            }
        }
        return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func memberIDs(_ albumID: String) -> Set<String> {
        guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
        else { return [] }
        var ids = Set<String>()
        let assets = PHAsset.fetchAssets(in: collection, options: nil)
        assets.enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }
}
