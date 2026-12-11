import Foundation

/// Tuning values for the quality checks. These are first guesses and should be
/// checked against real photos on the phone.
enum Calibration {
    static let darkBrightness = 0.12
    static let darkShadowShare = 0.4
    static let veryDarkBrightness = 0.06
    static let brightBrightness = 0.88
    static let highlightShare = 0.45
    static let lowAesthetics = -0.3
    static let accidentalAesthetics = -0.4
    static let documentTextLength = 200
}

/// Words in Apple's scene labels that point to each category.
/// Labels like "traffic_light" are split into words before matching.
enum LabelVocabulary {
    static let document: Set<String> = [
        "document", "paper", "receipt", "invoice", "menu", "letter", "envelope", "form",
        "newspaper", "magazine", "printout", "ticket", "card", "text",
    ]
    static let whiteboard: Set<String> = [
        "whiteboard", "blackboard", "chalkboard", "handwriting", "notebook", "notepad", "sticky",
    ]
    static let technical: Set<String> = [
        "wire", "wires", "wiring", "cable", "cables", "circuit", "electrical", "electronics", "electricity",
        "fuse", "switchboard", "breaker", "outlet", "socket", "meter", "gauge", "pipe", "pipes", "plumbing",
        "machine", "machinery", "engine", "tool", "tools", "battery", "transformer", "valve", "panel",
    ]
    static let vehicle: Set<String> = [
        "car", "cars", "vehicle", "truck", "van", "bus", "motorcycle", "traffic", "road", "street",
        "highway", "intersection", "parking", "crosswalk", "roadway",
    ]
    static let damage: Set<String> = [
        "crack", "cracked", "damage", "damaged", "rubble", "debris", "rust", "rusty", "mold", "mould",
        "flood", "flooding", "leak", "broken", "wreck", "wreckage", "dent", "graffiti", "fire", "smoke",
        "collapse", "ruins",
    ]
}

extension AssetRecord {
    var labelTokens: Set<String> {
        var tokens = Set<String>()
        for label in labels ?? [] {
            for part in label.lowercased().split(whereSeparator: { $0 == "_" || $0 == " " || $0 == "-" }) {
                tokens.insert(String(part))
            }
        }
        return tokens
    }

    /// All tags for this item. Called once per item when the app's data changes.
    func computeTags(settings: AppSettings,
                     duplicateExtras: Set<String>,
                     similarExtras: Set<String>,
                     burstExtras: Set<String>,
                     temporaryExpiry: Date?,
                     isDecideLater: Bool,
                     now: Date) -> Set<CleanupTag> {
        var tags = Set<CleanupTag>()
        if isDecideLater { tags.insert(.decideLater) }
        if let temporaryExpiry {
            tags.insert(temporaryExpiry <= now ? .expiredTemporary : .temporary)
        }
        if duplicateExtras.contains(id) { tags.insert(.exactDuplicate) }
        if similarExtras.contains(id) { tags.insert(.similarExtra) }
        if burstExtras.contains(id) { tags.insert(.burstExtra) }
        if isScreenshot { tags.insert(.screenshot) }
        if isScreenRecording { tags.insert(.screenRecording) }
        if isLivePhoto { tags.insert(.livePhoto) }
        if kind == .photo, fileSize != nil, bytes >= settings.largePhotoBytes { tags.insert(.largePhoto) }
        if kind == .video, fileSize != nil, bytes >= settings.largeVideoBytes { tags.insert(.largeVideo) }
        if isSavedImage == true { tags.insert(.savedImage) }

        guard kind == .photo, !isUtilityCapture else { return tags }

        // What the photo shows.
        let tokens = labelTokens
        let text = textLength ?? 0
        let isDocument = !tokens.isDisjoint(with: LabelVocabulary.document) || text >= Calibration.documentTextLength
        let isWhiteboard = !tokens.isDisjoint(with: LabelVocabulary.whiteboard)
        if isDocument { tags.insert(.documentOrReceipt) }
        if isWhiteboard { tags.insert(.whiteboardOrNotes) }
        if !tokens.isDisjoint(with: LabelVocabulary.technical) { tags.insert(.technical) }
        if !tokens.isDisjoint(with: LabelVocabulary.vehicle) { tags.insert(.vehicleOrTraffic) }
        if !tokens.isDisjoint(with: LabelVocabulary.damage) { tags.insert(.propertyDamage) }
        if visionUtility == true && tags.isDisjoint(with: SmartCleanup.referenceTags) {
            tags.insert(.referenceShot)
        }

        // Quality.
        let threshold = settings.blurSensitivity.threshold
        if let sharpness, sharpness < threshold {
            // Flat scenes (sky, walls) also score low, so also require Apple's quality score to be poor.
            let confirmed = aesthetics.map { $0 < 0 } ?? (sharpness < threshold * 0.5)
            if confirmed { tags.insert(.blurry) }
        }
        if let brightness {
            if brightness < Calibration.darkBrightness && (shadowClip ?? 0) > Calibration.darkShadowShare {
                tags.insert(.tooDark)
            }
            // White paper and whiteboards are meant to be bright.
            if !isDocument && !isWhiteboard,
               brightness > Calibration.brightBrightness || (highlightClip ?? 0) > Calibration.highlightShare {
                tags.insert(.overexposed)
            }
        }
        if faceCount == 0, let aesthetics, aesthetics < Calibration.accidentalAesthetics {
            let veryDark = (brightness ?? 1) < Calibration.veryDarkBrightness
            let veryBlurry = (sharpness ?? .infinity) < threshold * 0.4
            if veryDark || veryBlurry { tags.insert(.accidental) }
        }
        return tags
    }
}
