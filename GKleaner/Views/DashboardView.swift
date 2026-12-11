import SwiftUI

/// Overview tab: device storage, what could be freed, and the photo library breakdown.
struct DashboardView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var confirmClearExports = false

    var body: some View {
        let summaries = model.cleanupSummaries
        let top: [SmartCleanup] = Array(
            model.cleanups
                .filter { $0.id != "decide-later" && (summaries[$0.id]?.count ?? 0) > 0 }
                .sorted { (summaries[$0.id]?.bytes ?? 0) > (summaries[$1.id]?.bytes ?? 0) }
                .prefix(5)
        )

        List {
            if model.access == .limited {
                Section { LimitedAccessBanner() }
            }

            Section("iPhone storage") {
                if let device = model.device {
                    VStack(alignment: .leading, spacing: 8) {
                        StorageBar(fraction: device.usedFraction)
                        Text("\(Fmt.bytes(device.used)) used of \(Fmt.bytes(device.total)) · \(Fmt.bytes(device.available)) free")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else {
                    Text("Storage information isn't available.")
                }
                LabeledContent("You could free about", value: Fmt.bytes(model.reclaimable.bytes))
                    .font(.headline)
                NavigationLink {
                    StorageHistoryView()
                } label: {
                    LabeledContent("Storage history") {
                        if let days = StorageHistory.daysUntilFull(model.storageHistory), days <= 365 {
                            Text("full in ~\(days) days")
                                .foregroundStyle(days < 60 ? Color.red : Color.secondary)
                        }
                    }
                }
            }

            Section("Beyond photos") {
                NavigationLink {
                    AppGuideListView()
                } label: {
                    Label("App cleanup guide", systemImage: "app.badge.checkmark")
                }
                NavigationLink {
                    FileFinderView()
                } label: {
                    Label("Large files in Files", systemImage: "folder.badge.gearshape")
                }
            }

            if model.isIndexing {
                Section("Scanning your library") {
                    IndexProgressRow(progress: model.progress)
                }
            }

            if model.pcExports.bytes > 0 {
                Section {
                    Label("\(Fmt.bytes(model.pcExports.bytes)) of exports waiting for your PC", systemImage: "externaldrive.badge.exclamationmark")
                        .font(.subheadline.weight(.semibold))
                    Text("Connect your iPhone to your PC, open Apple Devices (or iTunes) → your iPhone → Files → GKleaner, and drag the Exports folder to your PC. Then clear it here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("I've copied them, clear exports", role: .destructive) { confirmClearExports = true }
                }
            }

            Section("Temporary photos") {
                Button {
                    router.showCamera = true
                } label: {
                    Label("Take a temporary photo", systemImage: "camera.badge.clock")
                }
                if model.expiredTemporaryCount > 0,
                   let cleanup = model.cleanups.first(where: { $0.id == SmartCleanup.expiredTemporaryID }) {
                    NavigationLink {
                        CleanupDestination(cleanup: cleanup)
                    } label: {
                        CleanupRow(cleanup: cleanup, summary: summaries[cleanup.id] ?? Summary())
                    }
                } else if model.temporaryCount > 0 {
                    Text("\(model.temporaryCount) temporary \(model.temporaryCount == 1 ? "photo" : "photos"), none expired yet.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Biggest wins") {
                if top.isEmpty {
                    Text(model.isIndexing ? "Results appear as the scan runs." : "Nothing to clean up right now.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(top) { cleanup in
                        NavigationLink {
                            CleanupDestination(cleanup: cleanup)
                        } label: {
                            CleanupRow(cleanup: cleanup, summary: summaries[cleanup.id] ?? Summary())
                        }
                    }
                }
            }

            Section {
                ForEach(model.breakdown) { row in
                    LabeledContent {
                        Text(row.summary.text)
                    } label: {
                        Label(row.title, systemImage: row.systemImage)
                    }
                }
                LabeledContent("Total", value: model.librarySummary.text)
                    .font(.subheadline.weight(.semibold))
            } header: {
                Text("Photo library")
            } footer: {
                Text("Sizes are for the original files. If Optimise iPhone Storage is on, photos may take less space on this iPhone.")
            }

            Section("Freed by GKleaner") {
                LabeledContent("Total freed", value: Fmt.bytes(model.freedTotal))
                if model.recentlyDeletedEstimate > 0 {
                    Text("Up to \(Fmt.bytes(model.recentlyDeletedEstimate)) may still be in Recently Deleted. Empty it in Photos → Albums → Recently Deleted to get the space back now.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("GKleaner")
        .refreshable { model.appBecameActive() }
        .confirmationDialog("Clear \(Fmt.bytes(model.pcExports.bytes)) of exports from this iPhone?",
                            isPresented: $confirmClearExports,
                            titleVisibility: .visible) {
            Button("Clear exports", role: .destructive) { model.clearPCExports() }
        } message: {
            Text("Only do this after copying the Exports folder to your PC. The exported copies can't be recovered once cleared.")
        }
    }
}
