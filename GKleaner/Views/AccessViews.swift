import SwiftUI
import UIKit

struct PermissionView: View {
    @Environment(LibraryModel.self) private var model

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "photo.stack")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Find what's filling your iPhone")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("GKleaner needs access to your photos to find duplicates, old screenshots and large videos. Everything is checked on this iPhone. Nothing is uploaded.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                Task { await model.requestAccess() }
            } label: {
                Text("Allow photo access").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
    }
}

struct AccessDeniedView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Photo access is off", systemImage: "lock.shield")
        } description: {
            Text("GKleaner can't see your photos. Turn on access in Settings → Apps → GKleaner → Photos, and choose Full Access.")
        } actions: {
            Button("Open Settings") { openSettings(openURL) }
                .buttonStyle(.borderedProminent)
        }
    }
}

struct LimitedAccessBanner: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("GKleaner can only see the photos you chose", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
            Text("To find everything that's using space, allow access to all photos.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Open Settings") { openSettings(openURL) }
                .font(.footnote.weight(.semibold))
        }
        .padding(.vertical, 4)
    }
}

@MainActor
func openSettings(_ openURL: OpenURLAction) {
    if let url = URL(string: UIApplication.openSettingsURLString) {
        openURL(url)
    }
}
