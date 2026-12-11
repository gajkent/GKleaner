import SwiftUI

/// Review of exact duplicates or similar shots, with the suggested copy to keep (DU-1 to DU-4).
struct GroupReviewView: View {
    @Environment(LibraryModel.self) private var model
    let kind: GroupKind

    @State private var skipped: Set<String> = []
    @State private var viewing: AssetRecord?
    @State private var request: DeleteRequest?

    private var title: String { kind == .exact ? "Duplicates" : "Similar shots" }
    private var itemWord: String { kind == .exact ? "copies" : "shots" }

    var body: some View {
        let groups = model.groups(of: kind)
        let toDelete = groups
            .filter { !skipped.contains($0.id) }
            .flatMap { model.deletableExtras(in: $0, kind: kind) }
        let summary = model.summary(ids: toDelete)

        List {
            if groups.isEmpty {
                ContentUnavailableView(
                    model.isIndexing ? "Still checking" : (kind == .exact ? "No duplicates found" : "No similar shots found"),
                    systemImage: kind == .exact ? "square.on.square" : "square.stack",
                    description: Text(emptyText)
                )
            } else {
                Section {
                    Text(kind == .exact
                        ? "The copy marked Keep stays in your library. Tap another copy to keep that one instead."
                        : "GKleaner suggests the best shot to keep (sharpest, best exposed, highest quality). Tap another shot to keep that one instead. Touch and hold to preview.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(groups) { group in
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(group.memberIDs, id: \.self) { id in
                                if let record = model.record(id) {
                                    let isKeeper = id == group.keeperID
                                    let isProtected = !isKeeper && model.protectionReason(for: record) != nil
                                    DuplicateTile(record: record, isKeeper: isKeeper, isProtected: isProtected)
                                        .onTapGesture {
                                            model.setKeeper(groupID: group.id, assetID: id)
                                        }
                                        .contextMenu {
                                            Button {
                                                viewing = record
                                            } label: {
                                                Label("Preview", systemImage: "eye")
                                            }
                                        }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Toggle("Include this group", isOn: Binding(
                        get: { !skipped.contains(group.id) },
                        set: { include in
                            if include {
                                skipped.remove(group.id)
                            } else {
                                skipped.insert(group.id)
                            }
                        }
                    ))
                } header: {
                    groupHeader(group)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if summary.count > 0 {
                DeleteBar(label: "Delete \(summary.count.formatted()) \(itemWord) · \(Fmt.bytes(summary.bytes))") {
                    request = DeleteRequest(ids: toDelete,
                                            label: title,
                                            note: "The \(kind == .exact ? "copy" : "shot") marked Keep in each group stays.")
                }
            }
        }
        .deleteFlow($request)
        .sheet(item: $viewing) { record in
            AssetViewer(record: record)
        }
    }

    private var emptyText: String {
        if model.isIndexing {
            return "Groups appear as GKleaner finishes checking your library."
        }
        return kind == .exact
            ? "There are no exact copies in your library."
            : "No near-identical photos were found. You can loosen the match in Settings."
    }

    private func groupHeader(_ group: DuplicateGroup) -> some View {
        let keeper = model.record(group.keeperID)
        if kind == .exact {
            return Text("\(group.memberIDs.count) copies · \(Fmt.bytes(keeper?.bytes ?? 0)) each · \(Fmt.day(keeper?.creationDate))")
        }
        return Text("\(group.memberIDs.count) similar shots · \(Fmt.day(keeper?.creationDate))")
    }
}

struct DuplicateTile: View {
    let record: AssetRecord
    let isKeeper: Bool
    let isProtected: Bool

    var body: some View {
        VStack(spacing: 4) {
            ThumbnailView(assetID: record.id)
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isKeeper ? Color.green : Color.clear, lineWidth: 3)
                }
            Text(statusText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusColor)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(statusText), \(Fmt.date(record.creationDate))")
        .accessibilityHint(isKeeper ? "" : "Double-tap to keep this one instead")
    }

    private var statusText: String {
        if isKeeper { return "Keep" }
        return isProtected ? "Protected" : "Delete"
    }

    private var statusColor: Color {
        if isKeeper { return .green }
        return isProtected ? .secondary : .red
    }
}
