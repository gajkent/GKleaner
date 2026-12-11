import SwiftUI
import UniformTypeIdentifiers

/// Large and old files in folders the user picks from the Files app (FF-1 to FF-4).
struct FileFinderView: View {
    @Environment(LibraryModel.self) private var model

    @State private var pickFolder = false
    @State private var scanning = false
    @State private var result: FileScanResult?
    @State private var selection: Set<URL> = []
    @State private var minMB = 10
    @State private var olderThan: Int? = nil
    @State private var kind: FileKind? = nil
    @State private var hideCloudOnly = true
    @State private var confirmDelete = false
    @State private var message: DeleteResultMessage?
    @State private var addError = false

    private static let sizeOptions = [0, 1, 10, 50, 100, 500]

    var body: some View {
        let files = filtered
        let selected = files.filter { selection.contains($0.url) }
        let selectedBytes = selected.reduce(Int64(0)) { $0 + $1.onDevice }

        List {
            Section {
                ForEach(model.fileFolders) { folder in
                    Label(folder.name, systemImage: "folder")
                }
                .onDelete { model.removeFileFolders(at: $0) }
                Button {
                    pickFolder = true
                } label: {
                    Label("Add a folder", systemImage: "folder.badge.plus")
                }
            } header: {
                Text("Folders to check")
            } footer: {
                Text("Add folders from On My iPhone (for example Downloads), iCloud Drive or OneDrive. iOS only lets GKleaner see folders you choose. Swipe left to remove one from this list; that doesn't delete it.")
            }

            if !model.fileFolders.isEmpty {
                Section {
                    Button {
                        Task { await scan() }
                    } label: {
                        if scanning {
                            HStack { ProgressView(); Text("Checking files…") }
                        } else {
                            Label(result == nil ? "Find large files" : "Check again", systemImage: "magnifyingglass")
                        }
                    }
                    .disabled(scanning)
                }
            }

            if let result {
                Section("Show") {
                    Picker("At least", selection: $minMB) {
                        ForEach(Self.sizeOptions, id: \.self) { Text($0 == 0 ? "Any size" : "\($0) MB").tag($0) }
                    }
                    Picker("Older than", selection: $olderThan) {
                        ForEach(AssetGridView.ageOptions, id: \.self) { days in
                            Text(days.map { "\($0) days" } ?? "Any age").tag(days)
                        }
                    }
                    Picker("Type", selection: $kind) {
                        Text("All types").tag(FileKind?.none)
                        ForEach(FileKind.allCases) { Text($0.title).tag(FileKind?.some($0)) }
                    }
                    Toggle("Hide files only in the cloud", isOn: $hideCloudOnly)
                }

                Section {
                    if files.isEmpty {
                        Text("No files match.").foregroundStyle(.secondary)
                    }
                    ForEach(files) { file in
                        fileRow(file)
                    }
                } header: {
                    Text("\(files.count) files · \(Fmt.bytes(files.reduce(0) { $0 + $1.onDevice })) on this iPhone")
                } footer: {
                    if !result.unreadableFolders.isEmpty {
                        Text("Couldn't open: \(result.unreadableFolders.joined(separator: ", ")). Remove and add them again.")
                    }
                }
            }
        }
        .navigationTitle("File finder")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !files.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Select all") { selection = Set(files.map(\.url)) }
                        Button("Deselect all") { selection.removeAll() }
                    } label: {
                        Label("Select", systemImage: "checklist")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !selected.isEmpty {
                DeleteBar(label: "Delete \(selected.count) · \(Fmt.bytes(selectedBytes))") { confirmDelete = true }
            }
        }
        .confirmationDialog("Permanently delete \(selected.count) files?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete permanently", role: .destructive) {
                Task { await delete(selected) }
            }
        } message: {
            Text("Files deleted here don't go to Recently Deleted and can't be recovered. Files in iCloud Drive or OneDrive are also deleted from the cloud and your other devices.")
        }
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { picked in
            if case let .success(url) = picked {
                addError = !model.addFileFolder(url)
            }
        }
        .alert("Couldn't add that folder", isPresented: $addError) {
            Button("OK", role: .cancel) {}
        }
        .deleteResultAlert($message)
    }

    private var filtered: [FoundFile] {
        guard let result else { return [] }
        let minBytes = Int64(minMB) * 1_000_000
        let cutoff = olderThan.map { Date.now.addingTimeInterval(-Double($0) * 86_400) }
        return result.files
            .filter { file in
                if file.size < minBytes { return false }
                if hideCloudOnly && file.isCloudOnly { return false }
                if let kind, file.kind != kind { return false }
                if let cutoff, let modified = file.modified, modified > cutoff { return false }
                return true
            }
            .sorted { $0.size > $1.size }
    }

    private func fileRow(_ file: FoundFile) -> some View {
        let isSelected = selection.contains(file.url)
        return Button {
            if isSelected {
                selection.remove(file.url)
            } else {
                selection.insert(file.url)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .font(.title3)
                Image(systemName: file.kind.systemImage)
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.name).lineLimit(1)
                    Text("\(file.relativePath) · \(Fmt.day(file.modified))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.bytes(file.size)).font(.subheadline.weight(.semibold))
                    if file.isCloudOnly {
                        Text("in cloud").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func scan() async {
        scanning = true
        selection.removeAll()
        result = await FileFinder.scan(model.fileFolders)
        scanning = false
    }

    private func delete(_ files: [FoundFile]) async {
        let outcome = await FileFinder.delete(files, folders: model.fileFolders)
        selection.removeAll()
        model.recordStorage()
        if outcome.failed > 0 {
            message = DeleteResultMessage(title: "Some files weren't deleted",
                                          message: "\(outcome.deleted) deleted, \(outcome.failed) couldn't be deleted. They may be open in another app or read-only.")
        } else {
            message = DeleteResultMessage(title: "Freed \(Fmt.bytes(outcome.bytes))",
                                          message: "\(outcome.deleted) files deleted.")
        }
        await scan()
    }
}
