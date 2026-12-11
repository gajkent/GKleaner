import AppIntents
import Observation
import SwiftUI
import UserNotifications

enum AppTab: Hashable {
    case overview, cleanUp, settings
}

/// Where the app should go when opened from a notification or a shortcut.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var tab: AppTab = .overview
    var showCamera = false
    /// Set when a notification asks to open the expired temporary photos.
    var openExpiredTemporary = false

    func handle(route: String) {
        switch route {
        case "camera":
            showCamera = true
        case "expired":
            tab = .cleanUp
            openExpiredTemporary = true
        default:
            tab = .overview
        }
    }

    func handle(url: URL) {
        guard url.scheme == "gkleaner" else { return }
        handle(route: url.host ?? "")
    }
}

/// Opens the right screen when a notification is tapped.
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationHandler()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let route = response.notification.request.content.userInfo[Reminders.routeKey] as? String ?? ""
        await MainActor.run { AppRouter.shared.handle(route: route) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
        return true
    }
}

// MARK: - Shortcut (TC-5): Action button, Siri, Spotlight and the Shortcuts app

struct TakeTemporaryPhotoIntent: AppIntent {
    static let title: LocalizedStringResource = "Take Temporary Photo"
    static let description = IntentDescription("Opens GKleaner's camera for a photo you only need for a while.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.handle(route: "camera")
        return .result()
    }
}

struct GKleanerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TakeTemporaryPhotoIntent(),
                    phrases: [
                        "Take a temporary photo with \(.applicationName)",
                        "\(.applicationName) temporary photo",
                    ],
                    shortTitle: "Temporary Photo",
                    systemImageName: "camera.badge.clock")
    }
}
