import SwiftUI
import UIKit

/// Camera for photos you only need for a while (TC-1 to TC-3).
/// Photos go to the main library and the "GKleaner Temporary" album, with an expiry date.
struct TemporaryCameraView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var days = 7
    @State private var showCamera = false
    @State private var captured: [UIImage] = []
    @State private var saving = false
    @State private var errorText: String?
    @State private var didAutoOpen = false

    static let dayOptions = [1, 7, 30, 90]

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Keep for", selection: $days) {
                        ForEach(Self.dayOptions, id: \.self) { value in
                            Text(value == 1 ? "1 day" : "\(value) days").tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Keep for")
                } footer: {
                    Text("Expires \(LibraryModel.expiryDate(days: days).formatted(date: .complete, time: .omitted)). GKleaner reminds you then. Nothing is deleted automatically.")
                }

                Section {
                    Button {
                        showCamera = true
                    } label: {
                        Label(captured.isEmpty ? "Take photo" : "Take another", systemImage: "camera.fill")
                            .font(.headline)
                    }
                    .disabled(!cameraAvailable || saving)
                    if !cameraAvailable {
                        Text("This device has no camera available.")
                            .foregroundStyle(.secondary)
                    }
                    if saving {
                        ProgressView("Saving…")
                    }
                    if let errorText {
                        Text(errorText).foregroundStyle(.red)
                    }
                }

                if !captured.isEmpty {
                    Section("Taken now (\(captured.count))") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(captured.indices, id: \.self) { i in
                                    Image(uiImage: captured[i])
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 72, height: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }

                Section {
                    Text("Temporary photos are saved in your library and in the \"\(TemporaryAlbum.title)\" album. They're protected until they expire, then appear under Clean Up → Expired temporary photos.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Temporary photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(saving)
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image, metadata in
                    Task { await save(image, metadata: metadata) }
                }
                .ignoresSafeArea()
            }
            .onAppear {
                days = model.settings.temporaryDefaultDays
                if !didAutoOpen && cameraAvailable {
                    didAutoOpen = true
                    showCamera = true
                }
            }
        }
    }

    private func save(_ image: UIImage, metadata: [String: Any]?) async {
        saving = true
        errorText = nil
        defer { saving = false }
        do {
            let id = try await TemporaryPhotoSaver.save(image: image, metadata: metadata)
            model.addCapture(id: id, days: days)
            captured.append(image.preparingThumbnail(of: CGSize(width: 200, height: 200)) ?? image)
        } catch {
            errorText = "The photo couldn't be saved: \(error.localizedDescription)"
        }
    }
}

/// The system camera. Calls back once per photo taken.
private struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage, [String: Any]?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image, info[.mediaMetadata] as? [String: Any])
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
