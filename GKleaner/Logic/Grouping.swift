import Foundation

/// A set of identical items. One is kept; the others can be deleted.
struct DuplicateGroup: Identifiable, Hashable {
    let id: String
    let memberIDs: [String]
    let keeperID: String

    var extraIDs: [String] { memberIDs.filter { $0 != keeperID } }
}

enum Grouping {
    /// Marker stored in contentHash when the original file couldn't be read (for example, only in iCloud).
    static let hashUnavailable = "unavailable"

    /// Items with the same key might be identical. Photos are then confirmed by file hash.
    /// Videos are treated as identical when type, resolution, exact byte size and length all match.
    static func candidateKey(_ record: AssetRecord) -> String? {
        guard let size = record.fileSize, size > 0, !record.sizeIsEstimate else { return nil }
        switch record.kind {
        case .photo:
            return "p|\(record.pixelWidth)x\(record.pixelHeight)|\(size)"
        case .video:
            return "v|\(record.pixelWidth)x\(record.pixelHeight)|\(size)|\(Int((record.duration * 100).rounded()))"
        }
    }

    static func candidateGroups(_ records: [AssetRecord]) -> [[AssetRecord]] {
        var buckets: [String: [AssetRecord]] = [:]
        for record in records {
            if let key = candidateKey(record) {
                buckets[key, default: []].append(record)
            }
        }
        return buckets.values.filter { $0.count > 1 }
    }

    static func duplicateGroups(_ records: [AssetRecord], keeperOverrides: [String: String]) -> [DuplicateGroup] {
        var groups: [DuplicateGroup] = []
        for candidates in candidateGroups(records) {
            var confirmed: [[AssetRecord]] = []
            if candidates.first?.kind == .photo {
                var byHash: [String: [AssetRecord]] = [:]
                for record in candidates {
                    if let hash = record.contentHash, hash != hashUnavailable {
                        byHash[hash, default: []].append(record)
                    }
                }
                confirmed = byHash.values.filter { $0.count > 1 }
            } else {
                confirmed = [candidates]
            }

            for members in confirmed {
                let sorted = members.sorted { $0.id < $1.id }
                let groupID = sorted[0].id + "|" + String(sorted.count)
                let best = bestKeeper(members).id
                var keeper = best
                if let override = keeperOverrides[groupID], sorted.contains(where: { $0.id == override }) {
                    keeper = override
                }
                groups.append(DuplicateGroup(id: groupID, memberIDs: sorted.map(\.id), keeperID: keeper))
            }
        }
        return groups
    }

    /// DU-2: favourite, then in an album, then edited, then earliest.
    /// (Sharpness and exposure ranking arrive with the quality checks in Phase 2;
    /// exact copies have identical quality anyway.)
    static func bestKeeper(_ members: [AssetRecord]) -> AssetRecord {
        members.min(by: isBetterKeeper)!
    }

    static func isBetterKeeper(_ a: AssetRecord, _ b: AssetRecord) -> Bool {
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        if a.inUserAlbum != b.inUserAlbum { return a.inUserAlbum }
        if a.hasAdjustments != b.hasAdjustments { return a.hasAdjustments }
        let dateA = a.creationDate ?? .distantFuture
        let dateB = b.creationDate ?? .distantFuture
        if dateA != dateB { return dateA < dateB }
        return a.id < b.id
    }

    // MARK: - Similar shots (DU-1, DU-2)

    /// Groups photos linked by similarity edges at or under `maxDistance`.
    /// `excluding` removes items that are already handled as exact duplicate copies.
    static func similarGroups(_ records: [String: AssetRecord],
                              excluding: Set<String>,
                              maxDistance: Double,
                              keeperOverrides: [String: String]) -> [DuplicateGroup] {
        var parent: [String: String] = [:]
        var nodes = Set<String>()

        func find(_ id: String) -> String {
            var root = id
            while let next = parent[root], next != root { root = next }
            var current = id
            while let next = parent[current], next != root {
                parent[current] = root
                current = next
            }
            return root
        }

        func union(_ a: String, _ b: String) {
            nodes.insert(a)
            nodes.insert(b)
            let rootA = find(a)
            let rootB = find(b)
            if rootA != rootB { parent[rootA] = rootB }
        }

        for record in records.values where record.kind == .photo && !excluding.contains(record.id) {
            guard let edges = record.similarEdges else { continue }
            for (other, distance) in edges where distance <= maxDistance {
                guard !excluding.contains(other), records[other] != nil else { continue }
                union(record.id, other)
            }
        }

        var components: [String: [AssetRecord]] = [:]
        for id in nodes {
            if let record = records[id] {
                components[find(id), default: []].append(record)
            }
        }

        var groups: [DuplicateGroup] = []
        for members in components.values where members.count > 1 {
            let sorted = members.sorted { $0.id < $1.id }
            let groupID = "s|" + sorted[0].id + "|" + String(sorted.count)
            var keeper = members.min(by: isBetterSimilarKeeper)!.id
            if let override = keeperOverrides[groupID], sorted.contains(where: { $0.id == override }) {
                keeper = override
            }
            groups.append(DuplicateGroup(id: groupID, memberIDs: sorted.map(\.id), keeperID: keeper))
        }
        return groups
    }

    /// DU-2 for similar shots: favourite, then in an album, then best quality
    /// (Apple's score, sharpness, exposure), then highest resolution, then edited, then earliest.
    static func isBetterSimilarKeeper(_ a: AssetRecord, _ b: AssetRecord) -> Bool {
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        if a.inUserAlbum != b.inUserAlbum { return a.inUserAlbum }
        let qualityA = qualityRank(a)
        let qualityB = qualityRank(b)
        if abs(qualityA - qualityB) > 0.0001 { return qualityA > qualityB }
        let pixelsA = a.pixelWidth * a.pixelHeight
        let pixelsB = b.pixelWidth * b.pixelHeight
        if pixelsA != pixelsB { return pixelsA > pixelsB }
        if a.hasAdjustments != b.hasAdjustments { return a.hasAdjustments }
        let dateA = a.creationDate ?? .distantFuture
        let dateB = b.creationDate ?? .distantFuture
        if dateA != dateB { return dateA < dateB }
        return a.id < b.id
    }

    static func qualityRank(_ record: AssetRecord) -> Double {
        let aesthetics = record.aesthetics ?? 0
        let sharpness = min(record.sharpness ?? 0, 1000) / 1000
        let exposure = abs((record.brightness ?? 0.5) - 0.5)
        return aesthetics + sharpness * 0.5 - exposure * 0.5
    }

    // MARK: - Bursts

    /// Burst frames that weren't picked. If nobody picked a frame, the first one is kept.
    static func burstExtras(_ records: [AssetRecord]) -> Set<String> {
        var bursts: [String: [AssetRecord]] = [:]
        for record in records {
            if let burst = record.burstIdentifier {
                bursts[burst, default: []].append(record)
            }
        }
        var extras = Set<String>()
        for frames in bursts.values where frames.count > 1 {
            var keepers = Set(frames.filter(\.isBurstPick).map(\.id))
            if keepers.isEmpty,
               let first = frames.min(by: { ($0.creationDate ?? .distantFuture) < ($1.creationDate ?? .distantFuture) }) {
                keepers.insert(first.id)
            }
            for frame in frames where !keepers.contains(frame.id) {
                extras.insert(frame.id)
            }
        }
        return extras
    }
}
