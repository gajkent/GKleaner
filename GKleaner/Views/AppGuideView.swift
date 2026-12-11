import SwiftUI
import UIKit

/// List of app cleanup guides (AC-1).
struct AppGuideListView: View {
    @Environment(LibraryModel.self) private var model

    var body: some View {
        List {
            Section {
                Text("iOS doesn't let one app clear another app's cache. These guides show the quickest safe way to do it in each app, and say whether you'll stay signed in.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if model.guideFreedTotal > 0 {
                    LabeledContent("Freed with these guides", value: "about \(Fmt.bytes(model.guideFreedTotal))")
                }
            }

            ForEach(AppGuide.Category.allCases) { category in
                Section(category.title) {
                    ForEach(AppGuide.all.filter { $0.category == category }) { guide in
                        NavigationLink {
                            AppGuideDetailView(guide: guide)
                        } label: {
                            row(guide)
                        }
                    }
                }
            }

            Section {
                Text(AppGuide.note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("App cleanup guide")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ guide: AppGuide) -> some View {
        let record = model.guideRecords[guide.id]
        return HStack(spacing: 12) {
            Image(systemName: guide.systemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(guide.name)
                if let done = record?.lastDone {
                    Text("Done \(Fmt.day(done))" + (record?.freedBytes.map { $0 > 0 ? " · freed about \(Fmt.bytes($0))" : "" } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(guide.impact.title)
                        .font(.caption)
                        .foregroundStyle(guide.impact == .keeps ? Color.secondary : Color.orange)
                }
            }
        }
    }
}

/// One guide, with steps, a link to the app and before/after measurement (AC-2, AC-3).
struct AppGuideDetailView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    let guide: AppGuide

    @State private var freed: Int64?
    @State private var openFailed = false

    var body: some View {
        let started = model.guideRecords[guide.id]?.availableAtStart != nil

        List {
            Section {
                Text(guide.summary)
                Label(guide.impact.title, systemImage: guide.impact.systemImage)
                    .foregroundStyle(guide.impact == .keeps ? Color.green : Color.orange)
            }

            Section("Steps") {
                ForEach(guide.steps) { step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(step.id + 1)")
                            .font(.subheadline.weight(.bold))
                            .frame(width: 24, height: 24)
                            .background(Color.accentColor.opacity(0.15), in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.text)
                            if let caution = step.caution {
                                Label(caution, systemImage: "exclamationmark.triangle")
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                if !started {
                    Button {
                        model.startGuide(guide.id)
                        freed = 0
                        openApp()
                    } label: {
                        Label(guide.openURL == nil ? "Start (measure free space)" : "Start and open \(guide.name)",
                              systemImage: "play.circle")
                    }
                } else {
                    if let freed {
                        LabeledContent("Freed so far", value: freed > 0 ? "about \(Fmt.bytes(freed))" : "nothing yet")
                    }
                    if guide.openURL != nil {
                        Button("Open \(guide.name)") { openApp() }
                    }
                    Button("I've finished") {
                        model.finishGuide(guide.id)
                        dismiss()
                    }
                    .font(.headline)
                }
            } footer: {
                Text(started
                     ? "Follow the steps, then come back to GKleaner. Free space reported by iOS can take a minute to update."
                     : "GKleaner notes your free space now, so it can show how much the steps freed.")
            }
        }
        .navigationTitle(guide.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { freed = model.freedSinceStart(guide.id) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { freed = model.freedSinceStart(guide.id) }
        }
        .alert("Couldn't open \(guide.name)", isPresented: $openFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It may not be installed. You can still follow the steps from the Home Screen.")
        }
    }

    private func openApp() {
        guard let string = guide.openURL, let url = URL(string: string) else { return }
        UIApplication.shared.open(url) { success in
            if !success { openFailed = true }
        }
    }
}
