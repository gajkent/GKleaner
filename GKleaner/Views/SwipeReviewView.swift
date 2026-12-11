import SwiftUI
import UIKit

/// One card at a time: left to delete, right to keep, up to decide later (RV-2, SR-1 to SR-3).
/// Items swiped left are collected and deleted together, so iOS asks only once.
struct SwipeReviewView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String
    let criteria: FilterCriteria

    private enum Decision { case delete, keep, later }
    private struct Step {
        let id: String
        let decision: Decision
    }

    @State private var queue: [String] = []
    @State private var index = 0
    @State private var history: [Step] = []
    @State private var toDelete: [String] = []
    @State private var offset: CGSize = .zero
    @State private var loaded = false
    @State private var request: DeleteRequest?
    @State private var confirmLeave = false
    @State private var viewing: AssetRecord?

    var body: some View {
        let pending = model.summary(ids: toDelete)

        VStack(spacing: 12) {
            if !loaded {
                ProgressView().frame(maxHeight: .infinity)
            } else if let record = currentRecord {
                Text("\(index + 1) of \(queue.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                card(for: record)
                    .id(record.id)
                    .padding(.horizontal)
                controls
            } else {
                finished(pending: pending)
            }
        }
        .padding(.vertical)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!toDelete.isEmpty)
        .toolbar {
            if !toDelete.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back") { confirmLeave = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(history.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if pending.count > 0 {
                DeleteBar(label: "Delete \(pending.count.formatted()) marked · \(Fmt.bytes(pending.bytes))") {
                    request = DeleteRequest(ids: toDelete, label: title)
                }
            }
        }
        .confirmationDialog("You marked \(pending.count) items to delete.", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Delete them now") { request = DeleteRequest(ids: toDelete, label: title) }
            Button("Leave without deleting", role: .destructive) { dismiss() }
        } message: {
            Text("Nothing is deleted until you confirm.")
        }
        .deleteFlow($request) { deleted in
            toDelete.removeAll { deleted.contains($0) }
            history.removeAll { $0.decision == .delete }
        }
        .sheet(item: $viewing) { AssetViewer(record: $0) }
        .task {
            guard !loaded else { return }
            queue = model.swipeQueue(for: criteria).map(\.id)
            loaded = true
        }
    }

    private var currentRecord: AssetRecord? {
        var i = index
        while i < queue.count {
            if let record = model.record(queue[i]) { return record }
            i += 1
        }
        return nil
    }

    // MARK: - Card

    private func card(for record: AssetRecord) -> some View {
        let score = model.score(for: record)
        let tags = model.tags(for: record).map(\.title).sorted()
        let tint: Color = offset.width < -40 ? .red : (offset.width > 40 ? .green : (offset.height < -40 ? .orange : .clear))

        return VStack(spacing: 0) {
            SwipeImage(assetID: record.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .overlay(alignment: .top) { stamp }
                .onTapGesture { viewing = record }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Fmt.bytes(record.bytes)).font(.headline)
                    Spacer()
                    Text(Fmt.date(record.creationDate)).foregroundStyle(.secondary)
                }
                if !tags.isEmpty {
                    Text(tags.joined(separator: " · ")).font(.subheadline).lineLimit(2)
                }
                if !score.reasons.isEmpty {
                    Text("\(score.level.title) (\(score.score)): " + score.reasons.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(tint, lineWidth: 4))
        .shadow(radius: 4)
        .offset(offset)
        .rotationEffect(.degrees(Double(offset.width / 25)))
        .gesture(
            DragGesture()
                .onChanged { offset = $0.translation }
                .onEnded { value in
                    let t = value.translation
                    if t.width < -120 {
                        decide(.delete)
                    } else if t.width > 120 {
                        decide(.keep)
                    } else if t.height < -140 {
                        decide(.later)
                    } else {
                        withAnimation(.spring) { offset = .zero }
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityHint("Swipe left to delete, right to keep, up to decide later. Or use the buttons below.")
    }

    @ViewBuilder
    private var stamp: some View {
        if offset.width < -40 {
            stampLabel("DELETE", .red)
        } else if offset.width > 40 {
            stampLabel("KEEP", .green)
        } else if offset.height < -40 {
            stampLabel("LATER", .orange)
        }
    }

    private func stampLabel(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.title.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, 16)
    }

    private var controls: some View {
        HStack(spacing: 28) {
            roundButton("Delete", "trash.fill", .red) { decide(.delete) }
            roundButton("Decide later", "tray.fill", .orange) { decide(.later) }
            roundButton("Keep", "checkmark", .green) { decide(.keep) }
        }
    }

    private func roundButton(_ label: String, _ image: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: image)
                    .font(.title2.weight(.semibold))
                    .frame(width: 60, height: 60)
                    .background(color.opacity(0.15), in: Circle())
                    .foregroundStyle(color)
                Text(label).font(.caption)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func finished(pending: Summary) -> some View {
        ContentUnavailableView {
            Label(queue.isEmpty ? "Nothing to review" : "All done", systemImage: "checkmark.circle")
        } description: {
            if queue.isEmpty {
                Text(model.isIndexing ? "GKleaner is still scanning. Check back soon." : "No unreviewed items match.")
            } else if pending.count > 0 {
                Text("Delete the \(pending.count) items you marked using the button below.")
            } else {
                Text("You've been through every item.")
            }
        }
    }

    // MARK: - Decisions

    private func decide(_ decision: Decision) {
        guard let record = currentRecord, let position = queue.firstIndex(of: record.id) else { return }
        let fling: CGSize
        switch decision {
        case .delete:
            toDelete.append(record.id)
            fling = CGSize(width: -600, height: 0)
        case .keep:
            model.markKept(record.id)
            fling = CGSize(width: 600, height: 0)
        case .later:
            model.setDecideLater([record.id], true)
            fling = CGSize(width: 0, height: -900)
        }
        history.append(Step(id: record.id, decision: decision))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeIn(duration: 0.18)) { offset = fling }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            index = position + 1
            offset = .zero
        }
    }

    private func undo() {
        guard let last = history.popLast(), let position = queue.firstIndex(of: last.id) else { return }
        switch last.decision {
        case .delete: toDelete.removeAll { $0 == last.id }
        case .keep: model.unmarkKept(last.id)
        case .later: model.setDecideLater([last.id], false)
        }
        offset = .zero
        index = position
    }
}

/// Large preview for the swipe card, filling the space available.
private struct SwipeImage: View {
    let assetID: String
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: assetID) {
            image = await ThumbnailLoader.shared.image(for: assetID, side: 500 * displayScale, contentMode: .aspectFit)
        }
    }
}
