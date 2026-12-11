import Foundation
import UniformTypeIdentifiers

/// A Files folder the user allowed GKleaner to look in (FF-1).
struct WatchedFolder: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var bookmark: Data
}

enum FileKind: String, CaseIterable, Identifiable, Sendable {
    case video, image, audio, archive, document, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .video: "Videos"
        case .image: "Images"
        case .audio: "Audio"
        case .archive: "Archives and installers"
        case .document: "Documents"
        case .other: "Other"
        }
    }

    var systemImage: String {
        switch self {
        case .video: "film"
        case .image: "photo"
        case .audio: "waveform"
        case .archive: "doc.zipper"
        case .document: "doc.text"
        case .other: "doc"
        }
    }

    static func of(_ url: URL) -> FileKind {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .archive) || type.conforms(to: .diskImage) { return .archive }
        if type.conforms(to: .pdf) || type.conforms(to: .text) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet) || type.conforms(to: .content) { return .document }
        return .other
    }
}

/// One file found in a watched folder (FF-2).
struct FoundFile: Identifiable, Hashable, Sendable {
    let url: URL
    let folderID: UUID
    let name: String
    let relativePath: String
    let size: Int64
    /// Space actually used on this iPhone (0 for files only stored in the cloud).
    let onDevice: Int64
    let modified: Date?
    let kind: FileKind

    var id: URL { url }
    var isCloudOnly: Bool { onDevice == 0 && size > 0 }
}

struct FileScanResult: Sendable {
    var files: [FoundFile] = []
    var unreadableFolders: [String] = []
}

/// Finds large and old files in Files folders the user chose (FF-1 to FF-4).
/// GKleaner can only see folders the user picks; iOS keeps other apps' files private.
enum FileFinder {
    private static let key = "GKleaner.fileFolders.v1"

    static func loadFolders() -> [WatchedFolder] {
        JSONDefaults.load([WatchedFolder].self, key: key) ?? []
    }

    static func saveFolders(_ folders: [WatchedFolder]) {
        JSONDefaults.save(folders, key: key)
    }

    static func makeFolder(_ url: URL) -> WatchedFolder? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return nil
        }
        return WatchedFolder(name: url.lastPathComponent, bookmark: data)
    }

    static func resolve(_ folder: WatchedFolder) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: folder.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private static let keys: [URLResourceKey] = [
        .isRegularFileKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey,
        .contentModificationDateKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
    ]

    /// Lists every file in the folders. Runs off the main thread.
    static func scan(_ folders: [WatchedFolder]) async -> FileScanResult {
        await Task.detached(priority: .userInitiated) {
            var result = FileScanResult()
            for folder in folders {
                guard let root = resolve(folder) else {
                    result.unreadableFolders.append(folder.name)
                    continue
                }
                let access = root.startAccessingSecurityScopedResource()
                defer { if access { root.stopAccessingSecurityScopedResource() } }
                guard let walker = FileManager.default.enumerator(at: root,
                                                                  includingPropertiesForKeys: keys,
                                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants])
                else {
                    result.unreadableFolders.append(folder.name)
                    continue
                }
                let rootPath = root.standardizedFileURL.path
                for case let url as URL in walker {
                    if Task.isCancelled { return result }
                    guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
                    let isFile = values.isRegularFile == true || values.isPackage == true
                    guard isFile else { continue }
                    let size = Int64(values.fileSize ?? values.totalFileAllocatedSize ?? 0)
                    var onDevice = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                    if values.isUbiquitousItem == true,
                       values.ubiquitousItemDownloadingStatus != .current,
                       values.ubiquitousItemDownloadingStatus != .downloaded {
                        onDevice = 0
                    }
                    var relative = url.standardizedFileURL.deletingLastPathComponent().path
                    if relative.hasPrefix(rootPath) { relative.removeFirst(rootPath.count) }
                    result.files.append(FoundFile(
                        url: url,
                        folderID: folder.id,
                        name: url.lastPathComponent,
                        relativePath: folder.name + relative,
                        size: size,
                        onDevice: onDevice,
                        modified: values.contentModificationDate,
                        kind: FileKind.of(url)
                    ))
                }
            }
            return result
        }.value
    }

    /// Permanently deletes files. Returns the number deleted and any failures.
    static func delete(_ files: [FoundFile], folders: [WatchedFolder]) async -> (deleted: Int, bytes: Int64, failed: Int) {
        await Task.detached(priority: .userInitiated) {
            var deleted = 0
            var bytes: Int64 = 0
            var failed = 0
            let byFolder = Dictionary(grouping: files, by: \.folderID)
            for (folderID, items) in byFolder {
                guard let folder = folders.first(where: { $0.id == folderID }), let root = resolve(folder) else {
                    failed += items.count
                    continue
                }
                let access = root.startAccessingSecurityScopedResource()
                defer { if access { root.stopAccessingSecurityScopedResource() } }
                for file in items {
                    var coordinatorError: NSError?
                    var removed = false
                    NSFileCoordinator().coordinate(writingItemAt: file.url, options: .forDeleting, error: &coordinatorError) { url in
                        removed = (try? FileManager.default.removeItem(at: url)) != nil
                    }
                    if removed {
                        deleted += 1
                        bytes += file.onDevice
                    } else {
                        failed += 1
                    }
                }
            }
            return (deleted, bytes, failed)
        }.value
    }
}
