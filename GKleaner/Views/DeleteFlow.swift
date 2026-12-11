import Observation
import SwiftUI

/// A delete the user has asked for, waiting for confirmation.
struct DeleteRequest: Identifiable {
    let id = UUID()
    let ids: [String]
    let label: String
    var note: String? = nil
}

@MainActor
@Observable
final class ExportProgress {
    var done = 0
    var total = 0

    func set(_ done: Int, _ total: Int) {
        self.done = done
        self.total = total
    }
}

/// Confirm → optional export → delete → result, for every delete in the app (DL-1, EX-1 to EX-4).
private struct DeleteFlowModifier: ViewModifier {
    @Environment(LibraryModel.self) private var model
    @Binding var request: DeleteRequest?
    let onDeleted: ([String]) -> Void

    @State private var progress = ExportProgress()
    @State private var isExporting = false
    @State private var result: DeleteResultMessage?

    func body(content: Content) -> some View {
        let summary = model.summary(ids: request?.ids ?? [])
        let mode = model.settings.exportMode
        let destination = model.settings.exportDestination

        content
            .confirmationDialog(
                "Delete \(summary.count.formatted()) items (\(Fmt.bytes(summary.bytes)))?",
                isPresented: Binding(
                    get: { request != nil && !isExporting },
                    set: { if !$0 && !isExporting { request = nil } }
                ),
                titleVisibility: .visible,
                presenting: request
            ) { pending in
                if mode != .never {
                    Button("Export to \(destinationShortName(destination)), then delete") {
                        Task { await run(pending, export: destination) }
                    }
                }
                if mode != .always {
                    Button(mode == .never ? "Delete" : "Delete without exporting", role: .destructive) {
                        Task { await run(pending, export: nil) }
                    }
                }
                Button("Cancel", role: .cancel) { request = nil }
            } message: { pending in
                Text([pending.note, DeleteResultMessage.warning].compactMap { $0 }.joined(separator: " "))
            }
            .fullScreenCover(isPresented: $isExporting) {
                ExportProgressView(progress: progress)
            }
            .deleteResultAlert($result)
    }

    private func destinationShortName(_ destination: ExportDestination) -> String {
        switch destination {
        case .pc: return "PC folder"
        case .folder: return ExportService.chosenFolderName ?? "Files"
        }
    }

    private func run(_ pending: DeleteRequest, export destination: ExportDestination?) async {
        request = nil
        guard let destination else {
            let outcome = await model.delete(ids: pending.ids, label: pending.label)
            if case .deleted = outcome { onDeleted(pending.ids) }
            result = DeleteResultMessage(outcome)
            return
        }

        progress.set(0, pending.ids.count)
        isExporting = true
        let box = progress
        let (exported, outcome) = await model.exportThenDelete(
            ids: pending.ids,
            label: pending.label,
            destination: destination,
            progress: { done, total in await box.set(done, total) }
        )
        isExporting = false
        if case .deleted = outcome { onDeleted(pending.ids) }
        if case .cancelled = outcome, let exported {
            // Exported, but the user cancelled iOS's delete prompt.
            result = DeleteResultMessage(title: "Exported, not deleted",
                                         message: "\(exported.exportedItems) items were saved to \(exported.destinationName), but nothing was deleted.")
        } else {
            result = DeleteResultMessage(outcome, export: exported)
        }
    }
}

private struct ExportProgressView: View {
    let progress: ExportProgress

    var body: some View {
        VStack(spacing: 16) {
            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                .padding(.horizontal, 40)
            Text("Exporting \(progress.done) of \(progress.total)")
                .font(.headline)
            Text("Keep GKleaner open. Photos stored in iCloud are downloaded first, which can take a while. Nothing is deleted until every item is saved.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .interactiveDismissDisabled()
    }
}

extension View {
    func deleteFlow(_ request: Binding<DeleteRequest?>, onDeleted: @escaping ([String]) -> Void = { _ in }) -> some View {
        modifier(DeleteFlowModifier(request: request, onDeleted: onDeleted))
    }
}

extension DeleteResultMessage {
    init?(_ outcome: DeleteOutcome, export: ExportOutcome?) {
        guard let base = DeleteResultMessage(outcome) else { return nil }
        guard let export, case .deleted = outcome else {
            self = base
            return
        }
        let whereText: String
        switch export.destination {
        case .pc:
            whereText = "Copies were saved in GKleaner's \(export.destinationName) folder. Connect to your PC, open Apple Devices (or iTunes) → your iPhone → Files → GKleaner, and drag the Exports folder to your PC. Then clear it in GKleaner to free that space too."
        case .folder:
            whereText = "Copies were saved to \(export.destinationName)."
        }
        self.init(title: base.title, message: whereText + "\n\n" + base.message)
    }
}
