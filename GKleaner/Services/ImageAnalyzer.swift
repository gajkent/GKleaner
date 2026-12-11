import CoreGraphics
import Foundation
import ImageIO
import Photos
import UIKit
import Vision

/// What the on-device analysis found in one photo or video poster frame.
struct ImageAnalysis: Sendable {
    var faceCount: Int?
    var sharpness: Double?
    var brightness: Double?
    var highlightClip: Double?
    var shadowClip: Double?
    var aesthetics: Double?
    var visionUtility: Bool?
    var labels: [String] = []
    var textLength: Int?
    var isSavedImage: Bool?
}

/// Runs Apple's on-device Vision checks on a small preview of each item.
/// Nothing leaves the phone.
enum ImageAnalyzer {
    /// Bump this when the analysis changes, so every item is analysed again.
    static let version = 2

    // MARK: - Full analysis (pass 3)

    static func analyse(asset: PHAsset, record: AssetRecord, manager: PHImageManager) async -> ImageAnalysis {
        var result = ImageAnalysis()
        guard let image = preview(of: asset, side: 640, manager: manager),
              let cgImage = image.cgImage
        else { return result }

        let orientation = visionOrientation(image.imageOrientation)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])

        // Each request runs on its own, so one failing doesn't lose the others.
        let faces = VNDetectFaceRectanglesRequest()
        if (try? handler.perform([faces])) != nil {
            result.faceCount = faces.results?.count ?? 0
        }

        let classify = VNClassifyImageRequest()
        if (try? handler.perform([classify])) != nil {
            result.labels = (classify.results ?? [])
                .filter { $0.confidence >= 0.3 }
                .prefix(10)
                .map(\.identifier)
        }

        guard record.kind == .photo else { return result }

        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .fast
        text.usesLanguageCorrection = false
        if (try? handler.perform([text])) != nil {
            result.textLength = (text.results ?? []).reduce(0) { total, observation in
                total + (observation.topCandidates(1).first?.string.count ?? 0)
            }
        }

        if let stats = PixelStats.measure(cgImage) {
            result.sharpness = stats.sharpness
            result.brightness = stats.brightness
            result.highlightClip = stats.highlightClip
            result.shadowClip = stats.shadowClip
        }

        let aestheticsRequest = CalculateImageAestheticsScoresRequest()
        if let observation = try? await aestheticsRequest.perform(on: cgImage, orientation: orientation) {
            result.aesthetics = Double(observation.overallScore)
            result.visionUtility = observation.isUtility
        }

        result.isSavedImage = looksSaved(asset: asset, record: record)
        return result
    }

    // MARK: - Similar shots (pass 5)

    static func featurePrint(of asset: PHAsset, manager: PHImageManager) -> VNFeaturePrintObservation? {
        guard let image = preview(of: asset, side: 360, manager: manager),
              let cgImage = image.cgImage
        else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage,
                                            orientation: visionOrientation(image.imageOrientation),
                                            options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.first
    }

    static func distance(_ a: VNFeaturePrintObservation, _ b: VNFeaturePrintObservation) -> Double? {
        var value: Float = 0
        do {
            try a.computeDistance(&value, to: b)
            return Double(value)
        } catch {
            return nil
        }
    }

    // MARK: - Saved images

    /// Images saved from Messages, WhatsApp, websites and other apps usually are JPEG or PNG,
    /// smaller than the camera's resolution, and have no camera make or lens in their details.
    static func looksSaved(asset: PHAsset, record: AssetRecord) -> Bool {
        guard record.kind == .photo, !record.isScreenshot, !record.hasAdjustments, !record.isLivePhoto else { return false }
        let resources = PHAssetResource.assetResources(for: asset)
        let primary = resources.first(where: { $0.type == .photo }) ?? resources.first
        let type = primary?.uniformTypeIdentifier.lowercased() ?? ""
        if type.contains("heic") || type.contains("heif") { return false }
        if max(record.pixelWidth, record.pixelHeight) >= 3000 { return false }

        if let hasCamera = cameraDetailsPresent(asset) {
            return !hasCamera
        }
        // File not on the phone: fall back to "no location".
        return !(record.hasLocation ?? false)
    }

    /// true if the file records a camera make or lens. nil if the file couldn't be read.
    private static func cameraDetailsPresent(_ asset: PHAsset) -> Bool? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.version = .original
        let box = ResultBox<Data>()
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
            box.value = data
        }
        guard let data = box.value,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return nil }
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let make = tiff?[kCGImagePropertyTIFFMake as String] as? String ?? ""
        let lens = exif?[kCGImagePropertyExifLensModel as String] as? String ?? ""
        return !make.isEmpty || !lens.isEmpty
    }

    // MARK: - Helpers

    static func preview(of asset: PHAsset, side: CGFloat, manager: PHImageManager) -> UIImage? {
        request(asset, side: side, mode: .highQualityFormat, manager: manager)
            ?? request(asset, side: side, mode: .fastFormat, manager: manager)
    }

    private static func request(_ asset: PHAsset,
                                side: CGFloat,
                                mode: PHImageRequestOptionsDeliveryMode,
                                manager: PHImageManager) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = mode
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        let box = ResultBox<UIImage>()
        manager.requestImage(for: asset,
                             targetSize: CGSize(width: side, height: side),
                             contentMode: .aspectFit,
                             options: options) { image, _ in
            box.value = image
        }
        return box.value
    }

    static func visionOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .upMirrored: return .upMirrored
        case .down: return .down
        case .downMirrored: return .downMirrored
        case .left: return .left
        case .leftMirrored: return .leftMirrored
        case .right: return .right
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

/// Sharpness and exposure measured on a small greyscale copy of the image.
enum PixelStats {
    struct Result {
        var sharpness: Double
        var brightness: Double
        var highlightClip: Double
        var shadowClip: Double
    }

    static func measure(_ image: CGImage, maxSide: Int = 512) -> Result? {
        let longest = max(image.width, image.height)
        guard longest > 0 else { return nil }
        let scale = min(1, Double(maxSide) / Double(longest))
        let width = max(8, Int(Double(image.width) * scale))
        let height = max(8, Int(Double(image.height) * scale))

        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: width,
                                          height: height,
                                          bitsPerComponent: 8,
                                          bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        var sum = 0.0
        var highs = 0
        var lows = 0
        var lapSum = 0.0
        var lapSquares = 0.0
        var lapCount = 0.0

        pixels.withUnsafeBufferPointer { px in
            for value in px {
                sum += Double(value)
                if value >= 250 { highs += 1 } else if value <= 5 { lows += 1 }
            }
            // Laplacian: how sharply each pixel differs from its neighbours.
            for y in 1 ..< (height - 1) {
                let row = y * width
                for x in 1 ..< (width - 1) {
                    let i = row + x
                    let centre = 4 * Int(px[i])
                    let around = Int(px[i - 1]) + Int(px[i + 1]) + Int(px[i - width]) + Int(px[i + width])
                    let laplacian = Double(centre - around)
                    lapSum += laplacian
                    lapSquares += laplacian * laplacian
                    lapCount += 1
                }
            }
        }

        let total = Double(width * height)
        let mean = lapSum / lapCount
        return Result(
            sharpness: lapSquares / lapCount - mean * mean,
            brightness: sum / total / 255,
            highlightClip: Double(highs) / total,
            shadowClip: Double(lows) / total
        )
    }
}
