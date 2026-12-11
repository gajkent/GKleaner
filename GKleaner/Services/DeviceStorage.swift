import Foundation

/// Whole-device storage figures (SD-1).
struct DeviceStorage: Equatable {
    var total: Int64
    var available: Int64

    var used: Int64 { max(0, total - available) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DeviceStorage? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]),
            let total = values.volumeTotalCapacity
        else { return nil }
        return DeviceStorage(
            total: Int64(total),
            available: values.volumeAvailableCapacityForImportantUsage ?? 0
        )
    }
}
