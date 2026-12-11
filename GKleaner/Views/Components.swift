import SwiftUI
import UIKit

struct StorageBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemFill))
                Capsule()
                    .fill(fraction > 0.9 ? Color.red : Color.accentColor)
                    .frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Storage used")
        .accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

struct IndexProgressRow: View {
    let progress: IndexProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if progress.total > 0 {
                ProgressView(value: progress.fraction)
            } else {
                ProgressView()
            }
            Text(progress.label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct CleanupRow: View {
    let cleanup: SmartCleanup
    let summary: Summary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: cleanup.systemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(cleanup.title)
                Text(cleanup.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.bytes(summary.bytes))
                    .font(.subheadline.weight(.semibold))
                Text("\(summary.count.formatted()) items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct CleanupDestination: View {
    let cleanup: SmartCleanup

    var body: some View {
        if let kind = cleanup.groupKind {
            GroupReviewView(kind: kind)
        } else {
            AssetGridView(title: cleanup.title, criteria: cleanup.criteria)
        }
    }
}

struct ThumbnailView: View {
    let assetID: String
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemFill)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: assetID) {
            image = await ThumbnailLoader.shared.image(for: assetID, side: 130 * displayScale, contentMode: .aspectFill)
        }
    }
}

struct ScoreBadge: View {
    let level: ScoreLevel

    var body: some View {
        Text(level == .high ? "High" : "Med")
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(level == .high ? Color.red : Color.orange, in: Capsule())
            .accessibilityLabel("\(level.title) deletability")
    }
}

struct AssetCell: View {
    let record: AssetRecord
    let isSelected: Bool
    let isProtected: Bool
    var level: ScoreLevel = .low

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { ThumbnailView(assetID: record.id) }
            .clipped()
            .overlay(alignment: .bottomLeading) { badge }
            .overlay(alignment: .topLeading) {
                if !isProtected && level != .low {
                    ScoreBadge(level: level).padding(4)
                }
            }
            .overlay {
                if isProtected {
                    ZStack {
                        Color.black.opacity(0.4)
                        Image(systemName: "lock.fill")
                            .font(.title3)
                            .foregroundStyle(Color.white)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if !isProtected {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, isSelected ? Color.accentColor : Color.black.opacity(0.3))
                        .padding(4)
                }
            }
            .overlay {
                if isSelected {
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    private var badge: some View {
        HStack(spacing: 3) {
            if record.kind == .video {
                Image(systemName: "video.fill")
                Text(Fmt.duration(record.duration))
            } else {
                Text(Fmt.bytes(record.bytes))
            }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
        .padding(4)
    }

    private var accessibilityText: String {
        var parts = [record.kind == .video ? "Video" : "Photo", Fmt.date(record.creationDate), Fmt.bytes(record.bytes)]
        if isProtected {
            parts.append("Protected")
        } else if level != .low {
            parts.append("\(level.title) deletability")
        }
        return parts.joined(separator: ", ")
    }
}

struct DeleteBar: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(label)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// Message shown after a delete.
struct DeleteResultMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    static let warning = "They'll move to Recently Deleted in Photos for 30 days. If you use iCloud Photos, they're also removed from iCloud and your other Apple devices."

    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    init?(_ outcome: DeleteOutcome) {
        switch outcome {
        case .cancelled:
            return nil
        case let .deleted(count, bytes):
            title = "Freed \(Fmt.bytes(bytes))"
            message = "\(count.formatted()) items moved to Recently Deleted. To get the space back now, open Photos → Albums → Recently Deleted and delete them there."
        case let .failed(reason):
            title = "Couldn't delete"
            message = reason
        }
    }
}

extension View {
    func deleteResultAlert(_ result: Binding<DeleteResultMessage?>) -> some View {
        alert(
            result.wrappedValue?.title ?? "",
            isPresented: Binding(
                get: { result.wrappedValue != nil },
                set: { if !$0 { result.wrappedValue = nil } }
            ),
            presenting: result.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { value in
            Text(value.message)
        }
    }
}
