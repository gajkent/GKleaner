import AVFoundation
import Photos
import UIKit

/// Loads previews and videos for display.
@MainActor
final class ThumbnailLoader {
    static let shared = ThumbnailLoader()

    private let manager = PHCachingImageManager()
    private let assetCache = NSCache<NSString, PHAsset>()

    func asset(for id: String) -> PHAsset? {
        if let cached = assetCache.object(forKey: id as NSString) { return cached }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id],
                                              options: LibraryIndexer.fetchOptions()).firstObject
        else { return nil }
        assetCache.setObject(asset, forKey: id as NSString)
        return asset
    }

    func image(for id: String, side: CGFloat, contentMode: PHImageContentMode) async -> UIImage? {
        guard let asset = asset(for: id) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat // one callback only
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let manager = self.manager
        return await withCheckedContinuation { continuation in
            manager.requestImage(for: asset,
                                 targetSize: CGSize(width: side, height: side),
                                 contentMode: contentMode,
                                 options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    func playerItem(for id: String) async -> AVPlayerItem? {
        guard let asset = asset(for: id) else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }
}
