import SwiftUI

/// Clean Up tab: ready-made Smart Cleanups, the user's saved ones, and the filter builder.
struct CleanupsView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(AppRouter.self) private var router

    private static let swipeCriteria = FilterCriteria(minScore: Scorer.mediumFrom, sort: .highestScore)

    var body: some View {
        @Bindable var router = router
        List {
            if model.isIndexing {
                Section { IndexProgressRow(progress: model.progress) }
            }

            Section {
                NavigationLink {
                    SwipeReviewView(title: "Swipe review", criteria: Self.swipeCriteria)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Swipe review")
                            Text("Left to delete, right to keep, up to decide later")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "rectangle.stack")
                    }
                }
                Button {
                    router.showCamera = true
                } label: {
                    Label("Take a temporary photo", systemImage: "camera.badge.clock")
                }
            } footer: {
                Text("Swipe review starts with the items most likely to be junk. Every Smart Cleanup also has a swipe button at the top.")
            }

            Section("Smart cleanups") {
                ForEach(model.cleanups) { cleanup in
                    NavigationLink {
                        CleanupDestination(cleanup: cleanup)
                    } label: {
                        CleanupRow(cleanup: cleanup, summary: model.cleanupSummaries[cleanup.id] ?? Summary())
                    }
                }
            }

            if !model.savedCleanups.isEmpty {
                Section {
                    ForEach(model.savedCleanups) { saved in
                        NavigationLink {
                            AssetGridView(title: saved.name, criteria: saved.criteria)
                        } label: {
                            HStack {
                                Label(saved.name, systemImage: "line.3.horizontal.decrease.circle")
                                Spacer()
                                Text(Fmt.bytes(model.summary(for: saved.criteria).bytes))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { model.deleteSavedCleanups(at: $0) }
                } header: {
                    Text("Your cleanups")
                } footer: {
                    Text("Swipe left to remove one.")
                }
            }

            Section {
                NavigationLink {
                    EventListView()
                } label: {
                    Label("Events", systemImage: "calendar")
                }
                NavigationLink {
                    PlaceListView()
                } label: {
                    Label("Places", systemImage: "map")
                }
            } header: {
                Text("Browse")
            } footer: {
                Text("For date ranges, people and albums, use Build your own filter below.")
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

            Section {
                NavigationLink {
                    FilterBuilderView()
                } label: {
                    Label("Build your own filter", systemImage: "slider.horizontal.3")
                }
            } footer: {
                Text("Protected items (favourites, people, your albums and recent photos) are left out. You can change this in Settings.")
            }
        }
        .navigationTitle("Clean Up")
        .navigationDestination(isPresented: $router.openExpiredTemporary) {
            if let cleanup = model.cleanups.first(where: { $0.id == SmartCleanup.expiredTemporaryID }) {
                CleanupDestination(cleanup: cleanup)
            }
        }
    }
}

/// Stack filters together (FL-1, FL-2). All conditions must match.
struct FilterBuilderView: View {
    @Environment(LibraryModel.self) private var model
    @State private var criteria = FilterCriteria()
    @State private var askName = false
    @State private var name = ""

    private let ageOptions: [Int?] = [nil, 30, 60, 90, 180, 365]
    private let sizeOptionsMB: [Int?] = [nil, 1, 5, 10, 50, 100, 500]
    private let scoreOptions: [Int?] = [nil, Scorer.mediumFrom, Scorer.highFrom]

    var body: some View {
        let summary = model.summary(for: criteria)

        Form {
            Section("Type") {
                Picker("Type", selection: $criteria.kind) {
                    Text("All").tag(MediaKind?.none)
                    Text("Photos").tag(MediaKind?.some(.photo))
                    Text("Videos").tag(MediaKind?.some(.video))
                }
                .pickerStyle(.segmented)
            }

            BrowseFilterSections(criteria: $criteria)

            ForEach(TagGroup.allCases) { group in
                Section {
                    ForEach(CleanupTag.allCases.filter { $0.group == group }) { tag in
                        Toggle(isOn: binding(for: tag)) {
                            Label(tag.title, systemImage: tag.systemImage)
                        }
                    }
                } header: {
                    Text(group.title)
                } footer: {
                    if group == TagGroup.allCases.last {
                        Text("Every tag you switch on must match. For example, Technical + Older than 90 days shows only technical photos more than 90 days old.")
                    }
                }
            }

            Section("Age, size and score") {
                Picker("Older than", selection: $criteria.olderThanDays) {
                    ForEach(ageOptions, id: \.self) { days in
                        Text(days.map { "\($0) days" } ?? "Any age").tag(days)
                    }
                }
                Picker("At least", selection: minMBBinding) {
                    ForEach(sizeOptionsMB, id: \.self) { mb in
                        Text(mb.map { "\($0) MB" } ?? "Any size").tag(mb)
                    }
                }
                Picker("Deletability", selection: $criteria.minScore) {
                    ForEach(scoreOptions, id: \.self) { score in
                        Text(scoreTitle(score)).tag(score)
                    }
                }
            }

            Section {
                Picker("Sort", selection: $criteria.sort) {
                    ForEach(SortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                Toggle("Include protected items", isOn: $criteria.showProtected)
            }

            Section {
                NavigationLink {
                    AssetGridView(title: criteria.browseDescription ?? "Custom filter", criteria: criteria)
                } label: {
                    HStack {
                        Text("Show results")
                        Spacer()
                        Text(summary.text).foregroundStyle(.secondary)
                    }
                }
                Button("Save as a Smart Cleanup") {
                    name = ""
                    askName = true
                }
            }
        }
        .navigationTitle("Custom filter")
        .alert("Name this cleanup", isPresented: $askName) {
            TextField("For example, Old job-site photos", text: $name)
            Button("Save") { model.saveCleanup(name: name, criteria: criteria) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It will appear under Your cleanups.")
        }
    }

    private func scoreTitle(_ score: Int?) -> String {
        guard let score else { return "Any" }
        return score >= Scorer.highFrom ? "High only" : "Medium or high"
    }

    private func binding(for tag: CleanupTag) -> Binding<Bool> {
        Binding(
            get: { criteria.requiredTags.contains(tag) },
            set: { isOn in
                if isOn {
                    criteria.requiredTags.insert(tag)
                } else {
                    criteria.requiredTags.remove(tag)
                }
            }
        )
    }

    private var minMBBinding: Binding<Int?> {
        Binding(
            get: { criteria.minBytes.map { Int($0 / 1_000_000) } },
            set: { criteria.minBytes = $0.map { Int64($0) * 1_000_000 } }
        )
    }
}
