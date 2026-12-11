import CoreLocation
import Foundation
import Observation
import Photos
import UIKit

enum LibraryAccess: Equatable {
    case unknown, notDetermined, denied, limited, full

    var canRead: Bool { self == .limited || self == .full }
}

enum DeleteOutcome: Equatable {
    case deleted(count: Int, bytes: Int64)
    case cancelled
    case failed(String)
}

struct BreakdownRow: Identifiable, Equatable {
    let id: String
    let title: String
    let systemImage: String
    var summary: Summary
}

/// The app's single source of truth: scan results, settings and everything worked out from them.
@MainActor
@Observable
final class LibraryModel {
    var access: LibraryAccess = .unknown
    private(set) var records: [String: AssetRecord] = [:]
    private(set) var progress: IndexProgress = .idle
    private(set) var isIndexing = false {
        didSet { updateIdleTimer() }
    }

    var settings: AppSettings = AppSettings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            updateIdleTimer()
            rebuildDerived()
            if settings.namePlaces && !oldValue.namePlaces {
                Task { await namePlaces() }
            }
        }
    }

    private(set) var alwaysKeep: Set<String> = KeepList.load()
    private(set) var savedCleanups: [SavedCleanup] = SavedCleanupStore.load()

    // Phase 3: decisions made while reviewing, and temporary photos.
    private(set) var decideLater: Set<String> = JSONDefaults.load(Set<String>.self, key: JSONDefaults.Keys.decideLater) ?? []
    private(set) var temporary: [String: Date] = JSONDefaults.load([String: Date].self, key: JSONDefaults.Keys.temporary) ?? [:]
    /// Items kept in swipe review, so they aren't shown again in swipe mode.
    private(set) var keptReviews: Set<String> = JSONDefaults.load(Set<String>.self, key: JSONDefaults.Keys.keptReviews) ?? []
    private(set) var pcExports = PCExportsInfo()

    // Phase 4.
    private(set) var storageHistory: [StorageSample] = StorageHistory.load()
    private(set) var guideRecords: [String: GuideRecord] = GuideStore.load()
    private(set) var fileFolders: [WatchedFolder] = FileFinder.loadFolders()

    // Browse filters.
    private(set) var places: [PlaceSummary] = []
    private(set) var events: [PhotoEvent] = []
    /// First day of each month that has photos, newest first.
    private(set) var months: [Date] = []
    private(set) var placeNames: [String: String] = PlaceNames.load()
    private(set) var isNamingPlaces = false
    @ObservationIgnored private var albumMemberCache: [String: Set<String>] = [:]

    private(set) var duplicateGroups: [DuplicateGroup] = []
    private(set) var similarGroups: [DuplicateGroup] = []
    private(set) var duplicateExtraIDs: Set<String> = []
    private(set) var similarExtraIDs: Set<String> = []
    private(set) var burstExtras: Set<String> = []
    private(set) var tagCache: [String: Set<CleanupTag>] = [:]
    private(set) var scoreCache: [String: ScoreResult] = [:]
    private(set) var protectionCache: [String: String] = [:]

    private(set) var breakdown: [BreakdownRow] = []
    private(set) var librarySummary = Summary()
    private(set) var cleanups: [SmartCleanup] = []
    private(set) var cleanupSummaries: [String: Summary] = [:]
    private(set) var reclaimable = Summary()
    private(set) var device: DeviceStorage? = DeviceStorage.current()
    private(set) var deletionLog: [DeletionEntry] = DeletionLog.load()

    @ObservationIgnored private var keeperOverrides: [String: String] = [:]
    @ObservationIgnored private var deletedIDs: Set<String> = []
    @ObservationIgnored private var hasLoadedCache = false
    @ObservationIgnored private var indexTask: Task<Void, Never>?
    @ObservationIgnored private var recentCaptures: Set<String> = []
    @ObservationIgnored private var rescanWhenDone = false
    private let indexer = LibraryIndexer()

    // MARK: - Lifecycle

    func start() async {
        refreshAccess()
        refreshPCExports()
        if !hasLoadedCache {
            hasLoadedCache = true
            let cached = await Task.detached(priority: .userInitiated) { IndexStore.load() }.value
            if records.isEmpty { records = cached }
            rebuildDerived()
        }
        if access.canRead { startIndexing() }
    }

    func appBecameActive() {
        device = DeviceStorage.current()
        refreshPCExports()
        recordStorage()
        rebuildDerived() // temporary photos may have expired while the app was closed
        refreshAccess()
        if access.canRead && hasLoadedCache && !isIndexing { startIndexing() }
    }

    func refreshAccess() {
        access = Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func requestAccess() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        access = Self.map(status)
        if access.canRead { await start() }
    }

    private static func map(_ status: PHAuthorizationStatus) -> LibraryAccess {
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .notDetermined
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isIndexing && settings.keepAwakeWhileScanning
    }

    // MARK: - Scanning

    func startIndexing(rebuild: Bool = false) {
        if isIndexing && !rebuild { return }
        indexTask?.cancel()
        if rebuild {
            records = [:]
            keeperOverrides = [:]
            rebuildDerived()
        }
        let existing = records
        isIndexing = true
        progress = IndexProgress(phase: .reading, done: 0, total: 0)

        indexTask = Task {
            let result = await indexer.run(
                existing: existing,
                onProgress: { [weak self] value in await self?.apply(progress: value) },
                onCheckpoint: { [weak self] value in await self?.apply(checkpoint: value) }
            )
            if Task.isCancelled { return }
            self.records = result.filter { !self.deletedIDs.contains($0.key) }
            self.forgetMissingDecisions()
            self.isIndexing = false
            self.progress = IndexProgress(phase: .done, done: result.count, total: result.count)
            self.device = DeviceStorage.current()
            self.recentCaptures.subtract(result.keys)
            self.rebuildDerived()
            self.persist()
            self.recordStorage()
            self.albumMemberCache.removeAll()
            Task { await self.namePlaces() }
            if self.rescanWhenDone {
                self.rescanWhenDone = false
                self.startIndexing()
            }
        }
    }

    private func apply(progress value: IndexProgress) {
        progress = value
    }

    private func apply(checkpoint value: [String: AssetRecord]) {
        records = value.filter { !deletedIDs.contains($0.key) }
        rebuildDerived()
        persist()
    }

    private func persist() {
        let snapshot = records
        Task.detached(priority: .utility) { IndexStore.save(snapshot) }
    }

    // MARK: - Derived data

    @ObservationIgnored private var scoreValues: [String: Int] = [:]

    var filterContext: FilterContext {
        FilterContext(tags: tagCache, scores: scoreValues)
    }

    private struct Bucket {
        let id: String
        let title: String
        let systemImage: String
    }

    private static let buckets: [Bucket] = [
        Bucket(id: "photos", title: "Photos", systemImage: "photo"),
        Bucket(id: "live", title: "Live Photos", systemImage: "livephoto"),
        Bucket(id: "bursts", title: "Burst frames", systemImage: "square.stack.3d.down.right"),
        Bucket(id: "saved", title: "Saved from other apps", systemImage: "square.and.arrow.down"),
        Bucket(id: "screenshots", title: "Screenshots", systemImage: "camera.viewfinder"),
        Bucket(id: "videos", title: "Videos", systemImage: "video"),
        Bucket(id: "recordings", title: "Screen recordings", systemImage: "record.circle"),
    ]

    private static func bucketID(for record: AssetRecord) -> String {
        if record.isScreenshot { return "screenshots" }
        if record.isScreenRecording { return "recordings" }
        if record.kind == .video { return "videos" }
        if record.burstIdentifier != nil { return "bursts" }
        if record.isSavedImage == true { return "saved" }
        if record.isLivePhoto { return "live" }
        return "photos"
    }

    private func rebuildDerived() {
        let all = Array(records.values)
        let now = Date.now

        // Repeats.
        burstExtras = Grouping.burstExtras(all)
        let exact = Grouping.duplicateGroups(all, keeperOverrides: keeperOverrides)
        duplicateExtraIDs = Set(exact.flatMap(\.extraIDs))
        let similar = Grouping.similarGroups(records,
                                             excluding: duplicateExtraIDs,
                                             maxDistance: settings.similarSensitivity.maxDistance,
                                             keeperOverrides: keeperOverrides)
        similarExtraIDs = Set(similar.flatMap(\.extraIDs))

        // Tags, protection and scores for every item.
        let policy = ProtectionPolicy(settings: settings, alwaysKeep: alwaysKeep, now: now)
        var tags: [String: Set<CleanupTag>] = [:]
        var protections: [String: String] = [:]
        var scores: [String: ScoreResult] = [:]
        tags.reserveCapacity(all.count)
        scores.reserveCapacity(all.count)
        for record in all {
            let expiry = temporary[record.id]
            let recordTags = record.computeTags(settings: settings,
                                                duplicateExtras: duplicateExtraIDs,
                                                similarExtras: similarExtraIDs,
                                                burstExtras: burstExtras,
                                                temporaryExpiry: expiry,
                                                isDecideLater: decideLater.contains(record.id),
                                                now: now)
            tags[record.id] = recordTags
            if let reason = policy.reason(for: record,
                                          isDuplicateCopy: duplicateExtraIDs.contains(record.id),
                                          temporaryExpiry: expiry) {
                protections[record.id] = reason
                scores[record.id] = .zero
            } else {
                scores[record.id] = Scorer.score(record, tags: recordTags, now: now)
            }
        }
        tagCache = tags
        protectionCache = protections
        scoreCache = scores
        scoreValues = scores.mapValues(\.score)

        duplicateGroups = sortedByReclaim(exact)
        similarGroups = sortedByReclaim(similar)

        // Library breakdown.
        var bucketSummaries: [String: Summary] = [:]
        for record in all {
            bucketSummaries[Self.bucketID(for: record), default: Summary()].add(record)
        }
        librarySummary = Summary(all)
        breakdown = Self.buckets.compactMap { bucket in
            guard let summary = bucketSummaries[bucket.id], summary.count > 0 else { return nil }
            return BreakdownRow(id: bucket.id, title: bucket.title, systemImage: bucket.systemImage, summary: summary)
        }

        // Browse lists.
        places = Browse.places(all, names: placeNames)
        events = Browse.events(all, names: placeNames)
        months = Browse.months(all)

        // Smart cleanups.
        cleanups = SmartCleanup.builtIns(settings)
        var summaries: [String: Summary] = [:]
        var reclaimIDs = Set<String>()
        for cleanup in cleanups {
            let ids: [String]
            switch cleanup.groupKind {
            case .exact?:
                ids = duplicateGroups.flatMap { deletableExtras(in: $0, kind: .exact) }
            case .similar?:
                ids = similarGroups.flatMap { deletableExtras(in: $0, kind: .similar) }
            case nil:
                ids = filtered(cleanup.criteria, now: now).map(\.id)
            }
            summaries[cleanup.id] = summary(ids: ids)
            // "Decide later" is a to-do list, not space you could free yet.
            if cleanup.id != "decide-later" { reclaimIDs.formUnion(ids) }
        }
        cleanupSummaries = summaries
        reclaimable = summary(ids: Array(reclaimIDs))
    }

    private func sortedByReclaim(_ groups: [DuplicateGroup]) -> [DuplicateGroup] {
        let sizes = Dictionary(uniqueKeysWithValues: groups.map { group in
            (group.id, group.extraIDs.reduce(Int64(0)) { $0 + (records[$1]?.bytes ?? 0) })
        })
        return groups.sorted { (sizes[$0.id] ?? 0) > (sizes[$1.id] ?? 0) }
    }

    // MARK: - Queries used by the screens

    func record(_ id: String) -> AssetRecord? { records[id] }

    func tags(for record: AssetRecord) -> Set<CleanupTag> {
        tagCache[record.id] ?? []
    }

    func score(for record: AssetRecord) -> ScoreResult {
        scoreCache[record.id] ?? .zero
    }

    func protectionReason(for record: AssetRecord) -> String? {
        protectionCache[record.id]
    }

    func summary(ids: [String]) -> Summary {
        Summary(ids.compactMap { records[$0] })
    }

    func summary(for criteria: FilterCriteria) -> Summary {
        Summary(filtered(criteria, now: .now))
    }

    func results(for criteria: FilterCriteria) -> [AssetRecord] {
        var items = filtered(criteria, now: .now)
        switch criteria.sort {
        case .highestScore:
            let scores = scoreCache
            items.sort {
                let a = scores[$0.id]?.score ?? 0
                let b = scores[$1.id]?.score ?? 0
                return a != b ? a > b : $0.bytes > $1.bytes
            }
        case .largestFirst:
            items.sort { $0.bytes > $1.bytes }
        case .oldestFirst:
            items.sort { ($0.creationDate ?? .distantFuture) < ($1.creationDate ?? .distantFuture) }
        case .newestFirst:
            items.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        }
        return items
    }

    func groups(of kind: GroupKind) -> [DuplicateGroup] {
        kind == .exact ? duplicateGroups : similarGroups
    }

    /// Copies in a group that can be deleted. Exact copies skip the people and recent
    /// rules because an identical copy stays; similar shots follow every rule.
    func deletableExtras(in group: DuplicateGroup, kind: GroupKind) -> [String] {
        group.extraIDs.filter { id in
            guard records[id] != nil else { return false }
            return protectionCache[id] == nil
        }
    }

    private func filtered(_ criteria: FilterCriteria, now: Date) -> [AssetRecord] {
        var ctx = filterContext
        if let albumID = criteria.albumID {
            ctx.albumMembers = albumMembers(albumID)
        }
        return records.values.filter { record in
            guard criteria.matches(record, ctx: ctx, now: now) else { return false }
            return criteria.showProtected || protectionCache[record.id] == nil
        }
    }

    var freedTotal: Int64 {
        deletionLog.reduce(0) { $0 + $1.bytes }
    }

    /// Space from GKleaner deletes that may still be in Recently Deleted (SD-4).
    var recentlyDeletedEstimate: Int64 {
        let cutoff = Date.now.addingTimeInterval(-30 * 86_400)
        return deletionLog.filter { $0.date > cutoff }.reduce(0) { $0 + $1.bytes }
    }

    // MARK: - Actions

    func setKeeper(groupID: String, assetID: String) {
        keeperOverrides[groupID] = assetID
        rebuildDerived()
    }

    func toggleAlwaysKeep(_ id: String) {
        if alwaysKeep.contains(id) {
            alwaysKeep.remove(id)
        } else {
            alwaysKeep.insert(id)
        }
        KeepList.save(alwaysKeep)
        rebuildDerived()
    }

    func clearAlwaysKeep() {
        alwaysKeep.removeAll()
        KeepList.save(alwaysKeep)
        rebuildDerived()
    }

    // MARK: - Review decisions (SR-2, SR-3)

    /// Items for swipe review: unprotected, not already decided, highest score first.
    func swipeQueue(for criteria: FilterCriteria) -> [AssetRecord] {
        results(for: criteria).filter { record in
            if criteria.requiredTags.contains(.decideLater) { return true }
            return !keptReviews.contains(record.id) && !decideLater.contains(record.id)
        }
    }

    func setDecideLater(_ ids: [String], _ on: Bool) {
        if on {
            decideLater.formUnion(ids)
        } else {
            decideLater.subtract(ids)
        }
        JSONDefaults.save(decideLater, key: JSONDefaults.Keys.decideLater)
        rebuildDerived()
    }

    func markKept(_ id: String) {
        keptReviews.insert(id)
        if decideLater.remove(id) != nil {
            JSONDefaults.save(decideLater, key: JSONDefaults.Keys.decideLater)
            rebuildDerived()
        }
        JSONDefaults.save(keptReviews, key: JSONDefaults.Keys.keptReviews)
    }

    func unmarkKept(_ id: String) {
        keptReviews.remove(id)
        JSONDefaults.save(keptReviews, key: JSONDefaults.Keys.keptReviews)
    }

    func resetSwipeHistory() {
        keptReviews.removeAll()
        JSONDefaults.save(keptReviews, key: JSONDefaults.Keys.keptReviews)
    }

    // MARK: - Temporary photos (TC-1 to TC-4)

    func temporaryExpiry(_ id: String) -> Date? { temporary[id] }

    var temporaryCount: Int { temporary.count }

    var expiredTemporaryCount: Int {
        let now = Date.now
        return temporary.values.filter { $0 <= now }.count
    }

    func setTemporary(_ ids: [String], days: Int?) {
        if let days {
            let expiry = Self.expiryDate(days: days)
            for id in ids { temporary[id] = expiry }
        } else {
            for id in ids { temporary.removeValue(forKey: id) }
        }
        temporaryChanged()
    }

    /// Called by the camera after saving a new temporary photo.
    func addCapture(id: String, days: Int) {
        temporary[id] = Self.expiryDate(days: days)
        recentCaptures.insert(id)
        temporaryChanged()
        if isIndexing {
            rescanWhenDone = true
        } else {
            startIndexing()
        }
    }

    /// Expiry at 9 am, `days` days from today, so reminders don't arrive at night.
    static func expiryDate(days: Int) -> Date {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: max(days, 0), to: .now) ?? .now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    private func temporaryChanged() {
        JSONDefaults.save(temporary, key: JSONDefaults.Keys.temporary)
        rebuildDerived()
        let snapshot = temporary
        let sizes = Dictionary(uniqueKeysWithValues: snapshot.keys.map { ($0, records[$0]?.bytes ?? 0) })
        Task {
            guard await Reminders.requestPermission() else { return }
            await Reminders.scheduleExpiry(snapshot, sizes: sizes)
        }
    }

    /// Drops decisions about items that no longer exist.
    private func forgetMissingDecisions() {
        guard !records.isEmpty else { return }
        let laterBefore = decideLater.count
        let tempBefore = temporary.count
        let keptBefore = keptReviews.count
        decideLater = decideLater.filter { records[$0] != nil }
        keptReviews = keptReviews.filter { records[$0] != nil }
        // A temporary photo taken during this scan isn't in the results yet.
        temporary = temporary.filter { records[$0.key] != nil || recentCaptures.contains($0.key) }
        if decideLater.count != laterBefore { JSONDefaults.save(decideLater, key: JSONDefaults.Keys.decideLater) }
        if keptReviews.count != keptBefore { JSONDefaults.save(keptReviews, key: JSONDefaults.Keys.keptReviews) }
        if temporary.count != tempBefore { JSONDefaults.save(temporary, key: JSONDefaults.Keys.temporary) }
    }

    // MARK: - Browse: albums and place names

    func albums() -> [AlbumInfo] { AlbumInfo.all() }

    private func albumMembers(_ albumID: String) -> Set<String> {
        if let cached = albumMemberCache[albumID] { return cached }
        let ids = AlbumInfo.memberIDs(albumID)
        albumMemberCache[albumID] = ids
        return ids
    }

    var years: [Int] {
        let calendar = Calendar.current
        return Array(Set(months.map { calendar.component(.year, from: $0) })).sorted(by: >)
    }

    var unnamedPlaceCount: Int { places.filter { !$0.isNamed }.count }

    /// Looks up names for the busiest unnamed areas with Apple Maps, if the user allowed it.
    /// Only the centre of each ~10 km square is sent; never photos.
    func namePlaces(limit: Int = 40) async {
        guard settings.namePlaces, !isNamingPlaces else { return }
        let cells = Browse.busiestCells(Array(records.values)).filter { placeNames[$0] == nil }.prefix(limit)
        guard !cells.isEmpty else { return }
        isNamingPlaces = true
        defer { isNamingPlaces = false }
        let geocoder = CLGeocoder()
        var named = 0
        for cell in cells {
            guard let c = PlaceCell.coordinate(cell) else { continue }
            do {
                let marks = try await geocoder.reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude))
                placeNames[cell] = PlaceNames.name(for: marks.first) ?? PlaceCell.label(cell)
                named += 1
            } catch {
                if let clError = error as? CLError, clError.code == .network { break }
            }
            // Apple limits how fast names can be looked up.
            try? await Task.sleep(for: .milliseconds(1300))
            if named > 0 && named % 10 == 0 {
                PlaceNames.save(placeNames)
                rebuildDerived()
            }
        }
        PlaceNames.save(placeNames)
        rebuildDerived()
    }

    func clearPlaceNames() {
        placeNames = [:]
        PlaceNames.save(placeNames)
        rebuildDerived()
    }

    // MARK: - Storage history (SH-1 to SH-3)

    func recordStorage() {
        guard let device = DeviceStorage.current() else { return }
        self.device = device
        // Only record the library size once a full scan has finished.
        let libraryBytes: Int64? = (isIndexing || records.isEmpty) ? nil : librarySummary.bytes
        storageHistory = StorageHistory.record(device, libraryBytes: libraryBytes, into: storageHistory)
    }

    // MARK: - App cleanup guide (AC-3)

    /// Remembers free space before the user follows a guide, to show what was freed.
    func startGuide(_ id: String) {
        guard let device = DeviceStorage.current() else { return }
        var record = guideRecords[id] ?? GuideRecord()
        record.startedAt = .now
        record.availableAtStart = device.available
        guideRecords[id] = record
        GuideStore.save(guideRecords)
    }

    /// Space freed since `startGuide`, or nil if not started.
    func freedSinceStart(_ id: String) -> Int64? {
        guard let start = guideRecords[id]?.availableAtStart, let device = DeviceStorage.current() else { return nil }
        return device.available - start
    }

    func finishGuide(_ id: String) {
        var record = guideRecords[id] ?? GuideRecord()
        if let freed = freedSinceStart(id) { record.freedBytes = max(0, freed) }
        record.lastDone = .now
        record.startedAt = nil
        record.availableAtStart = nil
        guideRecords[id] = record
        GuideStore.save(guideRecords)
        recordStorage()
    }

    var guideFreedTotal: Int64 {
        guideRecords.values.reduce(0) { $0 + ($1.freedBytes ?? 0) }
    }

    // MARK: - File finder (FF-1 to FF-4)

    func addFileFolder(_ url: URL) -> Bool {
        guard let folder = FileFinder.makeFolder(url) else { return false }
        fileFolders.removeAll { $0.name == folder.name && $0.bookmark == folder.bookmark }
        fileFolders.append(folder)
        FileFinder.saveFolders(fileFolders)
        return true
    }

    func removeFileFolders(at offsets: IndexSet) {
        fileFolders.remove(atOffsets: offsets)
        FileFinder.saveFolders(fileFolders)
    }

    // MARK: - Exports (EX-1 to EX-6)

    func refreshPCExports() {
        pcExports = ExportService.pcExportsInfo()
    }

    func clearPCExports() {
        ExportService.clearPCExports()
        Reminders.cancelPCExportReminder()
        refreshPCExports()
        device = DeviceStorage.current()
    }

    /// Exports, then deletes only if every item exported (EX-4).
    func exportThenDelete(ids: [String],
                          label: String,
                          destination: ExportDestination,
                          progress: @escaping @Sendable (Int, Int) async -> Void) async -> (ExportOutcome?, DeleteOutcome) {
        let deletable = ids.filter { records[$0] != nil && protectionCache[$0] == nil }
        guard !deletable.isEmpty else { return (nil, .cancelled) }
        let outcome: ExportOutcome
        do {
            outcome = try await ExportService.export(ids: deletable,
                                                     label: label,
                                                     destination: destination,
                                                     monthFolders: settings.exportMonthFolders,
                                                     progress: progress)
        } catch {
            return (nil, .failed("Export failed, so nothing was deleted. \(error.localizedDescription)"))
        }
        if destination == .pc {
            refreshPCExports()
            await Reminders.schedulePCExportReminder(bytes: pcExports.bytes)
        }
        let result = await delete(ids: deletable, label: label)
        return (outcome, result)
    }

    func saveCleanup(name: String, criteria: FilterCriteria) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        savedCleanups.append(SavedCleanup(name: trimmed, criteria: criteria))
        SavedCleanupStore.save(savedCleanups)
    }

    func deleteSavedCleanups(at offsets: IndexSet) {
        savedCleanups.remove(atOffsets: offsets)
        SavedCleanupStore.save(savedCleanups)
    }

    /// Deletes items after the user has confirmed in GKleaner. iOS then shows its own
    /// confirmation. Protected items are always skipped, as a final safety check.
    func delete(ids: [String], label: String) async -> DeleteOutcome {
        let deletable = ids.filter { id in
            records[id] != nil && protectionCache[id] == nil
        }
        guard !deletable.isEmpty else { return .cancelled }
        let bytes = summary(ids: deletable).bytes
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: deletable, options: LibraryIndexer.fetchOptions())

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            if let photosError = error as? PHPhotosError, photosError.code == .userCancelled {
                return .cancelled
            }
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain && nsError.code == 3072 {
                return .cancelled
            }
            return .failed(error.localizedDescription)
        }

        deletedIDs.formUnion(deletable)
        for id in deletable { records.removeValue(forKey: id) }
        if !decideLater.isDisjoint(with: deletable) {
            decideLater.subtract(deletable)
            JSONDefaults.save(decideLater, key: JSONDefaults.Keys.decideLater)
        }
        if deletable.contains(where: { temporary[$0] != nil }) {
            for id in deletable { temporary.removeValue(forKey: id) }
            JSONDefaults.save(temporary, key: JSONDefaults.Keys.temporary)
            let snapshot = temporary
            let sizes = Dictionary(uniqueKeysWithValues: snapshot.keys.map { ($0, records[$0]?.bytes ?? 0) })
            Task { await Reminders.scheduleExpiry(snapshot, sizes: sizes) }
        }
        deletionLog.append(DeletionEntry(date: .now, count: deletable.count, bytes: bytes, label: label))
        DeletionLog.save(deletionLog)
        recordStorage()
        rebuildDerived()
        persist()
        return .deleted(count: deletable.count, bytes: bytes)
    }
}
