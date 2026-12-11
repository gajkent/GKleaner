import CryptoKit
import Foundation
import Photos
import Vision

struct IndexProgress: Equatable, Sendable {
    enum Phase: String, Sendable {
        case idle, reading, measuring, analysing, duplicates, similar, done
    }

    var phase: Phase
    var done: Int
    var total: Int

    static let idle = IndexProgress(phase: .idle, done: 0, total: 0)

    var fraction: Double {
        total > 0 ? min(1, Double(done) / Double(total)) : 0
    }

    var label: String {
        let counts = total > 0 ? " · \(done.formatted()) of \(total.formatted())" : ""
        switch phase {
        case .idle, .done: return "Up to date"
        case .reading: return "Reading your library…"
        case .measuring: return "Measuring sizes" + counts
        case .analysing: return "Checking quality, people and content" + counts
        case .duplicates: return "Checking duplicates" + counts
        case .similar: return "Finding similar shots" + counts
        }
    }
}

/// Scans the photo library in five passes (PA-1, PA-2):
/// 1. read every item's details (fast)
/// 2. measure file sizes
/// 3. analyse a preview: people, quality, scene labels, text, Apple's quality score, saved images
/// 4. hash photos that might be exact duplicates
/// 5. compare photos taken close together to find similar shots
/// Only new or changed items are re-checked on later runs.
actor LibraryIndexer {
    typealias ProgressHandler = @Sendable (IndexProgress) async -> Void
    typealias CheckpointHandler = @Sendable ([String: AssetRecord]) async -> Void

    private let checkpointEvery = 1500
    /// Photos taken further apart than this are never compared for similarity.
    private let similarWindow: TimeInterval = 600
    /// How many later photos each photo is compared with.
    private let similarNeighbours = 40
    /// How many closest matches are kept per photo.
    private let similarEdgesKept = 6

    static func fetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary]
        return options
    }

    func run(existing: [String: AssetRecord],
             onProgress: ProgressHandler,
             onCheckpoint: CheckpointHandler) async -> [String: AssetRecord] {
        await onProgress(IndexProgress(phase: .reading, done: 0, total: 0))
        var records = readLibrary(existing: existing)
        await onCheckpoint(records)
        if Task.isCancelled { return records }

        await measureSizes(&records, onProgress: onProgress, onCheckpoint: onCheckpoint)
        if Task.isCancelled { return records }

        await analyse(&records, onProgress: onProgress, onCheckpoint: onCheckpoint)
        if Task.isCancelled { return records }

        await hashDuplicateCandidates(&records, onProgress: onProgress, onCheckpoint: onCheckpoint)
        if Task.isCancelled { return records }

        await findSimilar(&records, onProgress: onProgress, onCheckpoint: onCheckpoint)
        return records
    }

    // MARK: - Pass 1: read the library

    private func readLibrary(existing: [String: AssetRecord]) -> [String: AssetRecord] {
        // GKleaner's own Temporary album doesn't count as one of the user's albums.
        let userAlbumIDs = Self.memberIDs(of: .albumRegular, excludingAlbum: TemporaryAlbum.storedID)
        let sharedAlbumIDs = Self.memberIDs(of: .albumCloudShared, excludingAlbum: nil)

        let options = Self.fetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: options)

        var records = [String: AssetRecord](minimumCapacity: result.count)
        for index in 0 ..< result.count {
            let asset = result.object(at: index)
            guard asset.mediaType == .image || asset.mediaType == .video else { continue }
            let id = asset.localIdentifier
            var record = AssetRecord(asset: asset,
                                     inUserAlbum: userAlbumIDs.contains(id),
                                     inSharedAlbum: sharedAlbumIDs.contains(id))
            // Keep earlier results if the item hasn't changed.
            if let old = existing[id], old.modificationDate == record.modificationDate {
                record.fileSize = old.fileSize
                record.sizeIsEstimate = old.sizeIsEstimate
                record.hasAdjustments = old.hasAdjustments
                record.faceCount = old.faceCount
                record.contentHash = old.contentHash
                record.analysisVersion = old.analysisVersion
                record.sharpness = old.sharpness
                record.brightness = old.brightness
                record.highlightClip = old.highlightClip
                record.shadowClip = old.shadowClip
                record.aesthetics = old.aesthetics
                record.visionUtility = old.visionUtility
                record.labels = old.labels
                record.textLength = old.textLength
                record.isSavedImage = old.isSavedImage
                record.similarEdges = old.similarEdges
                record.similarityChecked = old.similarityChecked
            }
            records[id] = record
        }
        return records
    }

    private static func memberIDs(of subtype: PHAssetCollectionSubtype, excludingAlbum excluded: String?) -> Set<String> {
        var ids = Set<String>()
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: subtype, options: nil)
        for c in 0 ..< collections.count {
            let collection = collections.object(at: c)
            if collection.localIdentifier == excluded { continue }
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            for a in 0 ..< assets.count {
                ids.insert(assets.object(at: a).localIdentifier)
            }
        }
        return ids
    }

    // MARK: - Pass 2: file sizes

    private func measureSizes(_ records: inout [String: AssetRecord],
                              onProgress: ProgressHandler,
                              onCheckpoint: CheckpointHandler) async {
        let pending = records.values.filter { $0.fileSize == nil }.map(\.id)
        guard !pending.isEmpty else { return }
        var done = 0
        var sinceCheckpoint = 0
        for chunk in pending.chunked(into: 250) {
            if Task.isCancelled { return }
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: Self.fetchOptions())
            for index in 0 ..< assets.count {
                let asset = assets.object(at: index)
                let measured = Self.measure(asset)
                records[asset.localIdentifier]?.fileSize = measured.bytes
                records[asset.localIdentifier]?.sizeIsEstimate = measured.estimated
                records[asset.localIdentifier]?.hasAdjustments = measured.adjusted
            }
            done += chunk.count
            sinceCheckpoint += chunk.count
            await onProgress(IndexProgress(phase: .measuring, done: done, total: pending.count))
            if sinceCheckpoint >= checkpointEvery {
                sinceCheckpoint = 0
                await onCheckpoint(records)
            }
        }
        await onCheckpoint(records)
    }

    static func measure(_ asset: PHAsset) -> (bytes: Int64, estimated: Bool, adjusted: Bool) {
        let resources = PHAssetResource.assetResources(for: asset)
        let adjusted = resources.contains { $0.type == .adjustmentData }
        var total: Int64 = 0
        let selector = NSSelectorFromString("fileSize")
        for resource in resources where resource.responds(to: selector) {
            if let number = resource.value(forKey: "fileSize") as? NSNumber {
                total += number.int64Value
            }
        }
        if total > 0 { return (total, false, adjusted) }

        // iOS didn't report a size: estimate it.
        let estimate: Int64
        if asset.mediaType == .video {
            estimate = Int64(max(asset.duration, 1) * 1_500_000)
        } else {
            estimate = Int64(Double(asset.pixelWidth * asset.pixelHeight) * 0.3)
        }
        return (estimate, true, adjusted)
    }

    // MARK: - Pass 3: analysis

    private func analyse(_ records: inout [String: AssetRecord],
                         onProgress: ProgressHandler,
                         onCheckpoint: CheckpointHandler) async {
        // Screenshots and screen recordings need no analysis.
        for (id, record) in records where record.isUtilityCapture && record.analysisVersion != ImageAnalyzer.version {
            records[id]?.analysisVersion = ImageAnalyzer.version
            records[id]?.faceCount = 0
        }

        let pending = records.values
            .filter { $0.analysisVersion != ImageAnalyzer.version }
            .sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            .map(\.id)
        guard !pending.isEmpty else { return }

        let manager = PHImageManager.default()
        var done = 0
        var sinceCheckpoint = 0
        for chunk in pending.chunked(into: 50) {
            if Task.isCancelled { return }
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: Self.fetchOptions())
            for index in 0 ..< assets.count {
                await Self.pauseIfDeviceIsStressed()
                let asset = assets.object(at: index)
                let id = asset.localIdentifier
                guard let record = records[id] else { continue }
                let analysis = await ImageAnalyzer.analyse(asset: asset, record: record, manager: manager)
                records[id]?.faceCount = analysis.faceCount ?? -1
                records[id]?.sharpness = analysis.sharpness
                records[id]?.brightness = analysis.brightness
                records[id]?.highlightClip = analysis.highlightClip
                records[id]?.shadowClip = analysis.shadowClip
                records[id]?.aesthetics = analysis.aesthetics
                records[id]?.visionUtility = analysis.visionUtility
                records[id]?.labels = analysis.labels
                records[id]?.textLength = analysis.textLength
                records[id]?.isSavedImage = analysis.isSavedImage
                records[id]?.analysisVersion = ImageAnalyzer.version
            }
            done += chunk.count
            sinceCheckpoint += chunk.count
            await onProgress(IndexProgress(phase: .analysing, done: done, total: pending.count))
            if sinceCheckpoint >= checkpointEvery {
                sinceCheckpoint = 0
                await onCheckpoint(records)
            }
        }
        await onCheckpoint(records)
    }

    // MARK: - Pass 4: exact duplicates

    private func hashDuplicateCandidates(_ records: inout [String: AssetRecord],
                                         onProgress: ProgressHandler,
                                         onCheckpoint: CheckpointHandler) async {
        let pending = Grouping.candidateGroups(Array(records.values))
            .filter { $0.first?.kind == .photo }
            .flatMap { $0 }
            .filter { $0.contentHash == nil }
            .map(\.id)
        guard !pending.isEmpty else { return }

        var done = 0
        for chunk in pending.chunked(into: 50) {
            if Task.isCancelled { return }
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: Self.fetchOptions())
            for index in 0 ..< assets.count {
                await Self.pauseIfDeviceIsStressed()
                let asset = assets.object(at: index)
                let hash = await Self.hashOriginal(of: asset)
                records[asset.localIdentifier]?.contentHash = hash ?? Grouping.hashUnavailable
            }
            done += chunk.count
            await onProgress(IndexProgress(phase: .duplicates, done: done, total: pending.count))
        }
        await onCheckpoint(records)
    }

    /// SHA-256 of the original photo file. Only reads files already on the phone.
    static func hashOriginal(of asset: PHAsset) async -> String? {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first(where: { $0.type == .photo }) ?? resources.first else { return nil }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        let hasher = StreamingHasher()
        return await withCheckedContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: resource, options: options, dataReceivedHandler: { data in
                hasher.update(data)
            }, completionHandler: { error in
                continuation.resume(returning: error == nil ? hasher.finish() : nil)
            })
        }
    }

    // MARK: - Pass 5: similar shots

    /// Photos are split into "sessions": runs where each photo was taken within 10 minutes
    /// of the one before. Only sessions containing new or changed photos are compared again.
    private func findSimilar(_ records: inout [String: AssetRecord],
                             onProgress: ProgressHandler,
                             onCheckpoint: CheckpointHandler) async {
        let photos = records.values
            .filter { $0.kind == .photo && !$0.isUtilityCapture && $0.creationDate != nil }
            .sorted { $0.creationDate! < $1.creationDate! }
        guard photos.contains(where: { $0.similarityChecked != true }) else { return }

        var sessions: [[AssetRecord]] = []
        var current: [AssetRecord] = []
        for photo in photos {
            if let last = current.last,
               photo.creationDate!.timeIntervalSince(last.creationDate!) > similarWindow {
                sessions.append(current)
                current = []
            }
            current.append(photo)
        }
        if !current.isEmpty { sessions.append(current) }

        let dirty = sessions.filter { session in session.contains { $0.similarityChecked != true } }
        let total = dirty.reduce(0) { $0 + $1.count }
        let manager = PHImageManager.default()
        var done = 0
        var sinceCheckpoint = 0

        for session in dirty {
            if Task.isCancelled { return }
            if session.count == 1 {
                records[session[0].id]?.similarEdges = nil
                records[session[0].id]?.similarityChecked = true
                done += 1
                continue
            }

            // Feature prints for every photo in the session (kept in memory only).
            var prints: [String: VNFeaturePrintObservation] = [:]
            for chunk in session.map(\.id).chunked(into: 50) {
                if Task.isCancelled { return }
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: Self.fetchOptions())
                for index in 0 ..< assets.count {
                    await Self.pauseIfDeviceIsStressed()
                    let asset = assets.object(at: index)
                    if let print = ImageAnalyzer.featurePrint(of: asset, manager: manager) {
                        prints[asset.localIdentifier] = print
                    }
                }
                done += chunk.count
                sinceCheckpoint += chunk.count
                await onProgress(IndexProgress(phase: .similar, done: done, total: total))
            }

            // Compare each photo with the next few taken within the window.
            var distances: [String: [String: Double]] = [:]
            for (i, a) in session.enumerated() {
                guard let printA = prints[a.id] else { continue }
                var j = i + 1
                while j < session.count && j <= i + similarNeighbours {
                    let b = session[j]
                    if b.creationDate!.timeIntervalSince(a.creationDate!) > similarWindow { break }
                    if let printB = prints[b.id], let d = ImageAnalyzer.distance(printA, printB) {
                        distances[a.id, default: [:]][b.id] = d
                        distances[b.id, default: [:]][a.id] = d
                    }
                    j += 1
                }
            }

            for photo in session {
                let closest = (distances[photo.id] ?? [:])
                    .sorted { $0.value < $1.value }
                    .prefix(similarEdgesKept)
                records[photo.id]?.similarEdges = closest.isEmpty
                    ? nil
                    : Dictionary(uniqueKeysWithValues: closest.map { ($0.key, $0.value) })
                records[photo.id]?.similarityChecked = true
            }

            if sinceCheckpoint >= checkpointEvery {
                sinceCheckpoint = 0
                await onCheckpoint(records)
            }
        }
        await onCheckpoint(records)
    }

    // MARK: - Battery and heat (NF-5)

    static func pauseIfDeviceIsStressed() async {
        let info = ProcessInfo.processInfo
        switch info.thermalState {
        case .serious, .critical:
            try? await Task.sleep(for: .seconds(5))
        default:
            if info.isLowPowerModeEnabled {
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }
}

// MARK: - Helpers

extension AssetRecord {
    init(asset: PHAsset, inUserAlbum: Bool, inSharedAlbum: Bool) {
        let subtypes = asset.mediaSubtypes
        let isScreenshot = subtypes.contains(.photoScreenshot)
        let isRecording = subtypes.contains(.videoScreenRecording)
        let selection = asset.burstSelectionTypes
        self.init(
            id: asset.localIdentifier,
            kind: asset.mediaType == .video ? .video : .photo,
            creationDate: asset.creationDate,
            modificationDate: asset.modificationDate,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.duration,
            isFavorite: asset.isFavorite,
            isScreenshot: isScreenshot,
            isScreenRecording: isRecording,
            isLivePhoto: subtypes.contains(.photoLive),
            burstIdentifier: asset.burstIdentifier,
            isBurstPick: selection.contains(.userPick) || selection.contains(.autoPick),
            inUserAlbum: inUserAlbum,
            inSharedAlbum: inSharedAlbum,
            fileSize: nil,
            sizeIsEstimate: false,
            hasAdjustments: false,
            faceCount: (isScreenshot || isRecording) ? 0 : nil,
            contentHash: nil,
            hasLocation: asset.location != nil
        )
        if let coordinate = asset.location?.coordinate {
            latitude = coordinate.latitude
            longitude = coordinate.longitude
        }
    }
}

final class ResultBox<T>: @unchecked Sendable {
    var value: T?
}

final class StreamingHasher: @unchecked Sendable {
    private var hasher = SHA256()
    private let lock = NSLock()

    func update(_ data: Data) {
        lock.lock()
        hasher.update(data: data)
        lock.unlock()
    }

    func finish() -> String {
        lock.lock()
        defer { lock.unlock() }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
