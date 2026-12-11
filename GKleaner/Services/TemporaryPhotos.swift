import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// The "GKleaner Temporary" album that temporary photos are added to (TC-2).
/// GKleaner's own album doesn't count as "one of your albums" for protection.
enum TemporaryAlbum {
    static let title = "GKleaner Temporary"
    private static let key = "GKleaner.temporaryAlbumID.v1"

    static var storedID: String? {
        UserDefaults.standard.string(forKey: key)
    }

    static func ensure() async throws -> PHAssetCollection {
        if let id = storedID,
           let existing = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject {
            return existing
        }
        let box = ResultBox<String>()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            box.value = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = box.value,
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        else { throw CocoaError(.fileWriteUnknown) }
        UserDefaults.standard.set(id, forKey: key)
        return album
    }
}

enum TemporaryPhotoSaver {
    /// Saves a photo from the camera into the main library and the Temporary album.
    /// Returns the new item's identifier.
    static func save(image: UIImage, metadata: [String: Any]?) async throws -> String {
        guard let data = encode(image, metadata: metadata) else { throw CocoaError(.fileWriteUnknown) }
        let album = try? await TemporaryAlbum.ensure()
        let box = ResultBox<String>()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
            request.creationDate = Date()
            if let placeholder = request.placeholderForCreatedAsset {
                box.value = placeholder.localIdentifier
                if let album, let albumRequest = PHAssetCollectionChangeRequest(for: album) {
                    albumRequest.addAssets([placeholder] as NSArray)
                }
            }
        }
        guard let id = box.value else { throw CocoaError(.fileWriteUnknown) }
        return id
    }

    /// HEIC with the camera's details kept; JPEG if HEIC isn't available.
    private static func encode(_ image: UIImage, metadata: [String: Any]?) -> Data? {
        guard let cgImage = image.cgImage else { return image.jpegData(compressionQuality: 0.9) }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.heic.identifier as CFString, 1, nil) else {
            return image.jpegData(compressionQuality: 0.9)
        }
        var properties = metadata ?? [:]
        properties[kCGImageDestinationLossyCompressionQuality as String] = 0.85
        properties[kCGImagePropertyOrientation as String] = ImageAnalyzer.visionOrientation(image.imageOrientation).rawValue
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return image.jpegData(compressionQuality: 0.9)
        }
        return output as Data
    }
}
