import Foundation

/// One reading of storage, kept once per day (SH-1).
struct StorageSample: Codable, Equatable, Identifiable, Sendable {
    var date: Date
    var used: Int64
    var total: Int64
    var libraryBytes: Int64?

    var id: Date { date }
    var free: Int64 { max(0, total - used) }
}

/// Daily storage readings for the last two years, saved in UserDefaults.
enum StorageHistory {
    private static let key = "GKleaner.storageHistory.v1"
    private static let maxDays = 730

    static func load() -> [StorageSample] {
        JSONDefaults.load([StorageSample].self, key: key) ?? []
    }

    /// Adds today's reading, replacing an earlier one from the same day.
    static func record(_ device: DeviceStorage, libraryBytes: Int64?, into history: [StorageSample]) -> [StorageSample] {
        var samples = history
        let now = Date.now
        let sample = StorageSample(date: now, used: device.used, total: device.total, libraryBytes: libraryBytes)
        if let last = samples.last, Calendar.current.isDate(last.date, inSameDayAs: now) {
            var updated = sample
            if updated.libraryBytes == nil { updated.libraryBytes = last.libraryBytes }
            samples[samples.count - 1] = updated
        } else {
            samples.append(sample)
        }
        if samples.count > maxDays {
            samples.removeFirst(samples.count - maxDays)
        }
        JSONDefaults.save(samples, key: key)
        return samples
    }

    /// Average change in used space per day over the last `days` days (positive = filling up).
    static func dailyGrowth(_ samples: [StorageSample], days: Int = 30) -> Int64? {
        guard let last = samples.last else { return nil }
        let cutoff = last.date.addingTimeInterval(-Double(days) * 86_400)
        guard let first = samples.first(where: { $0.date >= cutoff }), first.date < last.date else { return nil }
        let span = last.date.timeIntervalSince(first.date) / 86_400
        guard span >= 3 else { return nil }
        return Int64(Double(last.used - first.used) / span)
    }

    /// Days until the iPhone is full at the current growth rate, if it is growing.
    static func daysUntilFull(_ samples: [StorageSample]) -> Int? {
        guard let last = samples.last, let growth = dailyGrowth(samples), growth > 0 else { return nil }
        return Int(last.free / growth)
    }
}
