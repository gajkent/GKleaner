import Foundation
import UserNotifications

/// Local notifications for expired temporary photos (TC-4) and PC exports waiting (EX-5).
/// Nothing is ever deleted automatically.
enum Reminders {
    static let routeKey = "route"
    private static let expiryPrefix = "gk-expiry-"
    private static let pcExportID = "gk-pc-export"

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    /// One notification per day on which temporary photos expire.
    static func scheduleExpiry(_ temporary: [String: Date], sizes: [String: Int64]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(expiryPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let now = Date.now
        let calendar = Calendar.current
        var byDay: [DateComponents: [String]] = [:]
        var latest: [DateComponents: Date] = [:]
        for (id, expiry) in temporary where expiry > now {
            let day = calendar.dateComponents([.year, .month, .day], from: expiry)
            byDay[day, default: []].append(id)
            latest[day] = max(latest[day] ?? expiry, expiry)
        }

        for (day, ids) in byDay {
            guard let fireDate = latest[day] else { continue }
            let bytes = ids.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }
            let content = UNMutableNotificationContent()
            content.title = "Temporary photos expired"
            content.body = bytes > 0
                ? "\(ids.count) temporary \(ids.count == 1 ? "photo" : "photos") expired · \(Fmt.bytes(bytes)). Tap to review."
                : "\(ids.count) temporary \(ids.count == 1 ? "photo" : "photos") expired. Tap to review."
            content.sound = .default
            content.userInfo = [routeKey: "expired"]
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let id = "\(expiryPrefix)\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    static func schedulePCExportReminder(bytes: Int64) async {
        guard await requestPermission() else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [pcExportID])
        let content = UNMutableNotificationContent()
        content.title = "Exports waiting for your PC"
        content.body = "\(Fmt.bytes(bytes)) of exports are still on your iPhone. Copy them to your PC, then clear them in GKleaner to free the space."
        content.userInfo = [routeKey: "overview"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 7 * 86_400, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: pcExportID, content: content, trigger: trigger))
    }

    static func cancelPCExportReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [pcExportID])
    }
}
