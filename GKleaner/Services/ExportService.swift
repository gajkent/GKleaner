import Foundation
import Photos

/// Exports waiting in GKleaner's own folder to be copied to a PC (EX-5).
struct PCExportsInfo: Equatable, Sendable {
    var bytes: Int64 = 0
    var batches = 0
    var oldest: Date?
}

struct ExportOutcome: Sendable {
    var exportedItems: Int
    var destinationName: String
    var destination: ExportDestination
}

enum ExportError: LocalizedError {
    case noFolder
    case nothingExported
    case partial(failed: Int)
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .noFolder:
            return "No export folder is chosen. Choose one in Settings → Export before delete."
        case .nothingExported:
            return "No files could be exported."
        case let .partial(failed):
            return "\(failed) items couldn't be exported (they may be in iCloud with no connection)."
        case let .copyFailed(reason):
            return "The files couldn't be copied to the chosen folder: \(reason)"
        }
    }
}

/// Saves original files before deletion (EX-1 to EX-6).
/// Originals are written as they are, so date, location and camera details stay in the files.
enum ExportService {
    // MARK: - PC folder (shared with the Apple Devices app / iTunes File Sharing)

    static var pcExportsRoot: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    static func pcExportsInfo() -> PCExportsInfo {
        let fm = FileManager.default
        let root = pcExportsRoot
        guard let batches = try? fm.contentsOfDirectory(at: root,
                                                        includingPropertiesForKeys: [.creationDateKey],
                                                        options: [.skipsHiddenFiles])
        else { return PCExportsInfo() }

        var info = PCExportsInfo()
        info.batches = batches.count
        for batch in batches {
            if let date = try? batch.resourceValues(forKeys: [.creationDateKey]).creationDate {
                info.oldest = min(info.oldest ?? date, date)
            }
        }
        if let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) {
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if values?.isRegularFile == true {
                    info.bytes += Int64(values?.fileSize ?? 0)
                }
            }
        }
        return info
    }

    static func clearPCExports() {
        let fm = FileManager.default
        let root = pcExportsRoot
        for item in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: item)
        }
    }

    // MARK: - Chosen Files folder (OneDrive, iCloud Drive, …)

    private static let folderKey = "GKleaner.exportFolderBookmark.v1"

    static var chosenFolderName: String? { resolveFolder()?.lastPathComponent }

    @discardableResult
    static func setFolder(_ url: URL) -> Bool {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return false
        }
        UserDefaults.standard.set(data, forKey: folderKey)
        return true
    }

    static func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: folderKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale { setFolder(url) }
        return url
    }

    // MARK: - Export

    static func export(ids: [String],
                       label: String,
                       destination: ExportDestination,
                       monthFolders: Bool,
                       progress: @Sendable (Int, Int) async -> Void) async throws -> ExportOutcome {
        let fm = FileManager.default
        let batchName = batchFolderName(label)
        let batchFolder: URL
        var tempRoot: URL?

        switch destination {
        case .pc:
            batchFolder = uniqueURL(pcExportsRoot.appendingPathComponent(batchName, isDirectory: true))
        case .folder:
            guard resolveFolder() != nil else { throw ExportError.noFolder }
            let root = fm.temporaryDirectory.appendingPathComponent("GKleanerExport-\(UUID().uuidString)", isDirectory: true)
            tempRoot = root
            batchFolder = root.appendingPathComponent(batchName, isDirectory: true)
        }
        try fm.createDirectory(at: batchFolder, withIntermediateDirectories: true)

        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: LibraryIndexer.fetchOptions())
        var exported = 0
        var failed = 0
        for index in 0 ..< assets.count {
            let asset = assets.object(at: index)
            let folder = monthFolders
                ? batchFolder.appendingPathComponent(monthName(asset.creationDate), isDirectory: true)
                : batchFolder
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if await exportAsset(asset, to: folder) {
                exported += 1
            } else {
                failed += 1
            }
            await progress(index + 1, assets.count)
        }

        // EX-4: if anything failed, remove what was written and stop. Nothing gets deleted.
        if failed > 0 || exported == 0 {
            try? fm.removeItem(at: tempRoot ?? batchFolder)
            throw failed > 0 ? ExportError.partial(failed: failed) : ExportError.nothingExported
        }

        if destination == .folder {
            defer { if let tempRoot { try? fm.removeItem(at: tempRoot) } }
            let name = try copyToChosenFolder(batchFolder)
            return ExportOutcome(exportedItems: exported, destinationName: name, destination: .folder)
        }
        return ExportOutcome(exportedItems: exported,
                             destinationName: "Exports/\(batchFolder.lastPathComponent)",
                             destination: .pc)
    }

    private static let exportTypes: Set<PHAssetResourceType> = [
        .photo, .video, .pairedVideo, .fullSizePhoto, .fullSizeVideo, .fullSizePairedVideo, .alternatePhoto,
    ]
    private static let editedTypes: Set<PHAssetResourceType> = [
        .fullSizePhoto, .fullSizeVideo, .fullSizePairedVideo,
    ]

    /// Writes the original files (and edited versions, and Live Photo videos) of one item.
    private static func exportAsset(_ asset: PHAsset, to folder: URL) async -> Bool {
        let resources = PHAssetResource.assetResources(for: asset).filter { exportTypes.contains($0.type) }
        guard !resources.isEmpty else { return false }

        let stamp = timestamp(asset.creationDate)
        let primaryName = resources.first(where: { $0.type == .photo || $0.type == .video })?.originalFilename
            ?? resources[0].originalFilename
        let baseName = (primaryName as NSString).deletingPathExtension

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true // download from iCloud if needed

        for resource in resources {
            let ext = (resource.originalFilename as NSString).pathExtension
            var name = "\(stamp) \(baseName)"
            if editedTypes.contains(resource.type) { name += " (edited)" }
            if resource.type == .pairedVideo || resource.type == .fullSizePairedVideo { name += " (live)" }
            let url = uniqueURL(folder.appendingPathComponent(ext.isEmpty ? name : "\(name).\(ext)"))

            let ok = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                    continuation.resume(returning: error == nil)
                }
            }
            guard ok else { return false }
            if let date = asset.creationDate {
                try? FileManager.default.setAttributes([.creationDate: date, .modificationDate: date],
                                                       ofItemAtPath: url.path)
            }
        }
        return true
    }

    private static func copyToChosenFolder(_ batchFolder: URL) throws -> String {
        guard let folder = resolveFolder() else { throw ExportError.noFolder }
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }

        let target = uniqueURL(folder.appendingPathComponent(batchFolder.lastPathComponent, isDirectory: true))
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinatorError) { url in
            do {
                try FileManager.default.copyItem(at: batchFolder, to: url)
            } catch {
                copyError = error
            }
        }
        if let coordinatorError { throw ExportError.copyFailed(coordinatorError.localizedDescription) }
        if let copyError { throw ExportError.copyFailed(copyError.localizedDescription) }
        return "\(folder.lastPathComponent)/\(target.lastPathComponent)"
    }

    // MARK: - Names

    private static func batchFolderName(_ label: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_AU_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        let safeLabel = label.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        return "\(formatter.string(from: .now)) \(safeLabel)"
    }

    private static func timestamp(_ date: Date?) -> String {
        guard let date else { return "Undated" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_AU_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        return formatter.string(from: date)
    }

    private static func monthName(_ date: Date?) -> String {
        guard let date else { return "Undated" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_AU_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: date)
    }

    /// Adds " 2", " 3"… before the extension until the name is free.
    private static func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            let candidate = folder.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }
}
