import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LibraryModel.self) private var model
    @State private var confirmRescan = false
    @State private var pickFolder = false
    @State private var folderName = ExportService.chosenFolderName
    @State private var folderError: String?
    @State private var confirmClearExports = false

    var body: some View {
        @Bindable var model = model

        Form {
            Section {
                Toggle("Favourites", isOn: $model.settings.protectFavorites)
                Toggle("Photos with people", isOn: $model.settings.protectPeople)
                Toggle("Photos in your albums", isOn: $model.settings.protectUserAlbums)
                Toggle("Shared albums", isOn: $model.settings.protectSharedAlbums)
                Stepper(value: $model.settings.protectRecentDays, in: 0 ... 90) {
                    Text(model.settings.protectRecentDays == 0
                        ? "Recent photos: off"
                        : "Newer than \(model.settings.protectRecentDays) days")
                }
            } header: {
                Text("Never suggest")
            } footer: {
                Text("Protected items are never pre-selected or deleted in bulk. Exact duplicate copies are only protected by Favourites, albums and Always keep, because one copy is always kept.")
            }

            Section("Limits") {
                Picker("Large photo", selection: $model.settings.largePhotoMB) {
                    ForEach([5, 10, 20, 50], id: \.self) { Text("\($0) MB or more").tag($0) }
                }
                Picker("Large video", selection: $model.settings.largeVideoMB) {
                    ForEach([50, 100, 250, 500, 1000], id: \.self) { Text("\($0) MB or more").tag($0) }
                }
                Picker("Old screenshots", selection: $model.settings.screenshotAgeDays) {
                    ForEach([7, 14, 30, 60, 90], id: \.self) { Text("Older than \($0) days").tag($0) }
                }
            }

            Section {
                Picker("Blurry photos", selection: $model.settings.blurSensitivity) {
                    ForEach(BlurSensitivity.allCases) { Text($0.title).tag($0) }
                }
                Picker("Similar shots", selection: $model.settings.similarSensitivity) {
                    ForEach(SimilarSensitivity.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Matching")
            } footer: {
                Text("If good photos are marked blurry, choose Only very blurry. If different photos are grouped as similar, choose Almost identical only.")
            }

            Section {
                Picker("Before deleting", selection: $model.settings.exportMode) {
                    ForEach(ExportMode.allCases) { Text($0.title).tag($0) }
                }
                Picker("Export to", selection: $model.settings.exportDestination) {
                    ForEach(ExportDestination.allCases) { Text($0.title).tag($0) }
                }
                if model.settings.exportDestination == .folder {
                    Button {
                        pickFolder = true
                    } label: {
                        LabeledContent("Folder", value: folderName ?? "Choose…")
                    }
                    if let folderError {
                        Text(folderError).font(.footnote).foregroundStyle(.red)
                    }
                } else {
                    LabeledContent("Waiting on iPhone", value: Fmt.bytes(model.pcExports.bytes))
                    Button("Clear exports", role: .destructive) { confirmClearExports = true }
                        .disabled(model.pcExports.bytes == 0)
                }
                Toggle("Sort into month folders", isOn: $model.settings.exportMonthFolders)
            } header: {
                Text("Export before delete")
            } footer: {
                Text(model.settings.exportDestination == .pc
                     ? "Exports are kept in GKleaner on this iPhone until you copy them. On your PC, open Apple Devices (or iTunes) → your iPhone → Files → GKleaner and drag the Exports folder across. Exports use iPhone space until cleared."
                     : "Pick a folder in OneDrive, iCloud Drive or another Files location. The OneDrive app must be installed and signed in to appear. Original files are copied with their dates and locations.")
            }

            Section {
                Picker("Default expiry", selection: $model.settings.temporaryDefaultDays) {
                    ForEach(TemporaryCameraView.dayOptions, id: \.self) { days in
                        Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                    }
                }
            } header: {
                Text("Temporary photos")
            } footer: {
                Text("Add a quick way in: Settings → Action Button → Shortcut → GKleaner → Take Temporary Photo, or say \"GKleaner temporary photo\" to Siri.")
            }

            Section("Review") {
                LabeledContent("Always keep", value: model.alwaysKeep.count.formatted())
                Button("Clear Always keep", role: .destructive) { model.clearAlwaysKeep() }
                    .disabled(model.alwaysKeep.isEmpty)
                LabeledContent("Kept in swipe review", value: model.keptReviews.count.formatted())
                Button("Show kept items in swipe review again") { model.resetSwipeHistory() }
                    .disabled(model.keptReviews.isEmpty)
            }

            Section {
                if model.isIndexing {
                    IndexProgressRow(progress: model.progress)
                }
                Toggle("Keep screen on while scanning", isOn: $model.settings.keepAwakeWhileScanning)
                Button("Rescan library from scratch") { confirmRescan = true }
            } header: {
                Text("Library scan")
            } footer: {
                Text("The first full scan can take 30 minutes or more on a large library. Keep GKleaner open, ideally while charging. Later scans only check new photos.")
            }

            Section {
                Toggle("Show place names", isOn: $model.settings.namePlaces)
                if !model.placeNames.isEmpty {
                    Button("Forget place names", role: .destructive) { model.clearPlaceNames() }
                }
            } header: {
                Text("Places")
            } footer: {
                Text("When on, GKleaner asks Apple Maps for the town name of each area (about 10 km) your photos were taken in. Only those approximate points are sent, never photos. Everything else stays on this iPhone.")
            }

            Section("Privacy") {
                Text("GKleaner checks your photos on this iPhone only. No photos are uploaded, and there's no account or tracking. If you turn on place names, approximate areas are sent to Apple Maps to look up town names.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Rescan the whole library?", isPresented: $confirmRescan, titleVisibility: .visible) {
            Button("Rescan") { model.startIndexing(rebuild: true) }
        }
        .confirmationDialog("Clear \(Fmt.bytes(model.pcExports.bytes)) of exports from this iPhone?",
                            isPresented: $confirmClearExports,
                            titleVisibility: .visible) {
            Button("Clear exports", role: .destructive) { model.clearPCExports() }
        } message: {
            Text("Only do this after copying the Exports folder to your PC.")
        }
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case let .success(url):
                if ExportService.setFolder(url) {
                    folderName = ExportService.chosenFolderName
                    folderError = nil
                } else {
                    folderError = "GKleaner couldn't keep access to that folder. Try another one."
                }
            case let .failure(error):
                folderError = error.localizedDescription
            }
        }
    }
}
