import Foundation

enum ScoreLevel: Int, Comparable, Sendable {
    case low, medium, high

    init(score: Int) {
        if score >= Scorer.highFrom {
            self = .high
        } else if score >= Scorer.mediumFrom {
            self = .medium
        } else {
            self = .low
        }
    }

    var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    static func < (a: ScoreLevel, b: ScoreLevel) -> Bool { a.rawValue < b.rawValue }
}

struct ScoreResult: Equatable, Sendable {
    var score: Int
    var reasons: [String]

    var level: ScoreLevel { ScoreLevel(score: score) }

    static let zero = ScoreResult(score: 0, reasons: [])
}

/// Deletability score, 0 (keep) to 100 (very likely safe to delete) (SC-1, SC-2).
/// Protected items are scored 0 by the app before this is called (SC-4).
enum Scorer {
    static let mediumFrom = 35
    static let highFrom = 65

    static func score(_ record: AssetRecord, tags: Set<CleanupTag>, now: Date) -> ScoreResult {
        var points = 0
        var reasons: [String] = []
        func add(_ value: Int, _ reason: String) {
            points += value
            reasons.append(reason)
        }

        if tags.contains(.expiredTemporary) { add(50, "Temporary photo expired") }
        if tags.contains(.exactDuplicate) { add(60, "Duplicate copy") }
        if tags.contains(.burstExtra) { add(45, "Extra burst frame") }
        if tags.contains(.similarExtra) { add(35, "Similar shot") }
        if tags.contains(.accidental) { add(45, "Looks accidental") }
        if tags.contains(.blurry) { add(30, "Blurry") }
        if tags.contains(.tooDark) { add(25, "Too dark") }
        if tags.contains(.overexposed) { add(25, "Overexposed") }
        if tags.contains(.screenshot) { add(25, "Screenshot") }
        if tags.contains(.screenRecording) { add(20, "Screen recording") }

        let referenceOrder: [CleanupTag] = [
            .technical, .documentOrReceipt, .whiteboardOrNotes, .propertyDamage, .vehicleOrTraffic, .referenceShot,
        ]
        if let reference = referenceOrder.first(where: { tags.contains($0) }) {
            add(20, reference.title)
        }
        if tags.contains(.savedImage) { add(15, "Saved from another app") }

        if !tags.contains(.blurry), !tags.contains(.accidental),
           let aesthetics = record.aesthetics, aesthetics < Calibration.lowAesthetics {
            add(10, "Low quality score")
        }

        if let age = record.ageInDays(now: now) {
            switch age {
            case 365...: add(20, "Over a year old")
            case 180...: add(15, "Over 6 months old")
            case 90...: add(10, "Over 3 months old")
            case 30...: add(5, "Over a month old")
            default: break
            }
        }

        return ScoreResult(score: min(100, points), reasons: reasons)
    }
}
