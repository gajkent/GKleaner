import AVKit
import SwiftUI
import UIKit

/// Full-screen preview with zoom, video playback and item details (RV-4).
struct AssetViewer: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let record: AssetRecord

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    media
                }
                .frame(maxHeight: .infinity)
                .clipped()
                infoPanel
            }
            .navigationTitle(Fmt.date(record.creationDate))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
            .onDisappear { player?.pause() }
        }
    }

    @ViewBuilder
    private var media: some View {
        if record.kind == .video {
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView().tint(.white)
            }
        } else if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(zoom)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in zoom = max(1, min(8, baseZoom * value.magnification)) }
                        .onEnded { _ in baseZoom = zoom }
                )
                .onTapGesture(count: 2) {
                    withAnimation {
                        zoom = 1
                        baseZoom = 1
                    }
                }
                .accessibilityLabel("Photo")
        } else {
            ProgressView().tint(.white)
        }
    }

    private var infoPanel: some View {
        let reason = model.protectionReason(for: record)
        let tags = model.tags(for: record).map(\.title).sorted()
        let isKept = model.alwaysKeep.contains(record.id)
        let isLater = model.decideLater.contains(record.id)
        let score = model.score(for: record)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Fmt.bytes(record.bytes)).font(.headline)
                if record.sizeIsEstimate {
                    Text("(estimated)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(record.pixelWidth) × \(record.pixelHeight)")
                    .foregroundStyle(.secondary)
            }
            if !tags.isEmpty {
                Text(tags.joined(separator: " · ")).font(.subheadline)
            }
            if let reason {
                Label("Protected: \(reason)", systemImage: "lock.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Deletability: \(score.level.title) (\(score.score))")
                        .font(.subheadline.weight(.semibold))
                    if !score.reasons.isEmpty {
                        Text(score.reasons.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let expiry = model.temporaryExpiry(record.id) {
                Label(expiry <= .now
                      ? "Temporary photo, expired \(expiry.formatted(date: .abbreviated, time: .omitted))"
                      : "Temporary photo, expires \(expiry.formatted(date: .abbreviated, time: .omitted))",
                      systemImage: "timer")
                    .font(.subheadline)
            }
            HStack {
                Button {
                    model.toggleAlwaysKeep(record.id)
                } label: {
                    Label(isKept ? "Unpin" : "Always keep", systemImage: isKept ? "pin.slash" : "pin")
                }
                Button {
                    model.setDecideLater([record.id], !isLater)
                } label: {
                    Label(isLater ? "Not later" : "Decide later", systemImage: isLater ? "tray.and.arrow.up" : "tray.and.arrow.down")
                }
                Menu {
                    ForEach(TemporaryCameraView.dayOptions, id: \.self) { days in
                        Button(days == 1 ? "Expires tomorrow" : "Expires in \(days) days") {
                            model.setTemporary([record.id], days: days)
                        }
                    }
                    Button("Expired now") { model.setTemporary([record.id], days: 0) }
                    if model.temporaryExpiry(record.id) != nil {
                        Button("Not temporary") { model.setTemporary([record.id], days: nil) }
                    }
                } label: {
                    Label("Temporary", systemImage: "timer")
                }
            }
            .buttonStyle(.bordered)
            .labelStyle(.titleAndIcon)
            .font(.subheadline)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    private func load() async {
        if record.kind == .video {
            if let item = await ThumbnailLoader.shared.playerItem(for: record.id) {
                player = AVPlayer(playerItem: item)
            }
        } else {
            image = await ThumbnailLoader.shared.image(for: record.id, side: 2400, contentMode: .aspectFit)
        }
    }
}
