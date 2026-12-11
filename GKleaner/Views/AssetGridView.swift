import SwiftUI

/// Grid review with bulk selection (RV-1) and delete (DL-1, DL-2).
struct AssetGridView: View {
    @Environment(LibraryModel.self) private var model
    let title: String
    @State private var criteria: FilterCriteria
    @State private var selection: Set<String> = []
    @State private var viewing: AssetRecord?
    @State private var request: DeleteRequest?

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 2)]
    static let ageOptions: [Int?] = [nil, 30, 60, 90, 180, 365]

    init(title: String, criteria: FilterCriteria) {
        self.title = title
        _criteria = State(initialValue: criteria)
    }

    private struct GridSection: Identifiable {
        let id: String
        let title: String?
        var items: [AssetRecord]
    }

    var body: some View {
        let items = model.results(for: criteria)
        let selectedIDs = items.map(\.id).filter { selection.contains($0) }
        let selected = model.summary(ids: selectedIDs)

        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(Summary(items).text)
                    .font(.headline)
                Text("Tap to select. Touch and hold to preview. Locked items are protected.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 8)

            if items.isEmpty {
                ContentUnavailableView(
                    "Nothing here",
                    systemImage: "checkmark.circle",
                    description: Text(model.isIndexing
                        ? "GKleaner is still scanning your library. Check back soon."
                        : "No items match this filter.")
                )
                .padding(.top, 40)
            } else {
                LazyVGrid(columns: columns, spacing: 2, pinnedViews: [.sectionHeaders]) {
                    ForEach(sections(of: items)) { section in
                        Section {
                            ForEach(section.items) { record in
                                cell(for: record)
                            }
                        } header: {
                            if let heading = section.title {
                                sectionHeader(heading, items: section.items)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SwipeReviewView(title: title, criteria: criteria)
                } label: {
                    Label("Swipe review", systemImage: "rectangle.stack")
                }
                .disabled(items.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Select all") {
                        selection = Set(items.filter { model.protectionReason(for: $0) == nil }.map(\.id))
                    }
                    Button("Deselect all") { selection.removeAll() }
                    Divider()
                    Picker("Older than", selection: $criteria.olderThanDays) {
                        ForEach(Self.ageOptions, id: \.self) { days in
                            Text(days.map { "Older than \($0) days" } ?? "Any age").tag(days)
                        }
                    }
                    Picker("Sort", selection: $criteria.sort) {
                        ForEach(SortOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    Toggle("Show protected", isOn: $criteria.showProtected)
                } label: {
                    Label("Options", systemImage: "ellipsis.circle")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selected.count > 0 {
                HStack(spacing: 0) {
                    DeleteBar(label: "Delete \(selected.count.formatted()) · \(Fmt.bytes(selected.bytes))") {
                        request = DeleteRequest(ids: selectedIDs, label: title)
                    }
                    Menu {
                        selectionActions(selectedIDs)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title2)
                            .padding(.trailing)
                    }
                    .accessibilityLabel("More actions for selected items")
                }
                .background(.bar)
            }
        }
        .deleteFlow($request) { deleted in
            selection.subtract(deleted)
        }
        .sheet(item: $viewing) { record in
            AssetViewer(record: record)
        }
    }

    @ViewBuilder
    private func selectionActions(_ ids: [String]) -> some View {
        Button {
            model.setDecideLater(ids, true)
            selection.removeAll()
        } label: {
            Label("Decide later", systemImage: "tray.and.arrow.down")
        }
        if ids.contains(where: { model.decideLater.contains($0) }) {
            Button {
                model.setDecideLater(ids, false)
                selection.removeAll()
            } label: {
                Label("Remove from Decide later", systemImage: "tray.and.arrow.up")
            }
        }
        Menu {
            ForEach(TemporaryCameraView.dayOptions, id: \.self) { days in
                Button(days == 1 ? "Expires tomorrow" : "Expires in \(days) days") {
                    model.setTemporary(ids, days: days)
                    selection.removeAll()
                }
            }
            Button("Expired now") {
                model.setTemporary(ids, days: 0)
                selection.removeAll()
            }
            Button("Not temporary") {
                model.setTemporary(ids, days: nil)
                selection.removeAll()
            }
        } label: {
            Label("Mark as temporary", systemImage: "timer")
        }
    }

    private func cell(for record: AssetRecord) -> some View {
        let isProtected = model.protectionReason(for: record) != nil
        return AssetCell(record: record,
                         isSelected: selection.contains(record.id),
                         isProtected: isProtected,
                         level: model.score(for: record).level)
            .onTapGesture {
                if isProtected {
                    viewing = record
                } else if selection.contains(record.id) {
                    selection.remove(record.id)
                } else {
                    selection.insert(record.id)
                }
            }
            .contextMenu {
                Button {
                    viewing = record
                } label: {
                    Label("Preview", systemImage: "eye")
                }
                Button {
                    model.toggleAlwaysKeep(record.id)
                    selection.remove(record.id)
                } label: {
                    Label(model.alwaysKeep.contains(record.id) ? "Remove from Always keep" : "Always keep",
                          systemImage: "pin")
                }
            }
    }

    private func sectionHeader(_ heading: String, items: [AssetRecord]) -> some View {
        let selectable = items.filter { model.protectionReason(for: $0) == nil }.map(\.id)
        let allSelected = !selectable.isEmpty && selectable.allSatisfy { selection.contains($0) }
        return HStack {
            Text(heading).font(.subheadline.weight(.semibold))
            Spacer()
            if !selectable.isEmpty {
                Button(allSelected ? "Deselect" : "Select") {
                    if allSelected {
                        selection.subtract(selectable)
                    } else {
                        selection.formUnion(selectable)
                    }
                }
                .font(.subheadline)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }

    /// Group by day when sorted by date; one block when sorted by size or score.
    private func sections(of items: [AssetRecord]) -> [GridSection] {
        guard criteria.sort == .oldestFirst || criteria.sort == .newestFirst else {
            return [GridSection(id: "all", title: nil, items: items)]
        }
        var result: [GridSection] = []
        for record in items {
            let key = Fmt.day(record.creationDate)
            if let last = result.indices.last, result[last].id == key {
                result[last].items.append(record)
            } else {
                result.append(GridSection(id: key, title: key, items: [record]))
            }
        }
        return result
    }
}
