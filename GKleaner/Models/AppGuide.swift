import Foundation

/// Whether following a guide keeps the user signed in (AC-2).
enum LoginImpact: String, Codable, Sendable {
    case keeps, partly, signsOut

    var title: String {
        switch self {
        case .keeps: "Keeps you signed in"
        case .partly: "May sign you out of some things"
        case .signsOut: "Signs you out"
        }
    }

    var systemImage: String {
        switch self {
        case .keeps: "checkmark.shield"
        case .partly: "exclamationmark.shield"
        case .signsOut: "xmark.shield"
        }
    }
}

struct GuideStep: Identifiable, Sendable {
    let id: Int
    let text: String
    var caution: String? = nil
}

/// Step-by-step instructions for clearing space in another app (AC-1 to AC-4).
/// iOS doesn't let one app clear another app's cache, so GKleaner guides the user instead.
struct AppGuide: Identifiable, Sendable {
    enum Category: String, CaseIterable, Identifiable, Sendable {
        case iphone, messaging, social, media, browsers, work

        var id: String { rawValue }

        var title: String {
            switch self {
            case .iphone: "iPhone"
            case .messaging: "Messaging"
            case .social: "Social"
            case .media: "Music and video"
            case .browsers: "Browsers"
            case .work: "Work"
            }
        }
    }

    let id: String
    let name: String
    let category: Category
    let systemImage: String
    let summary: String
    let impact: LoginImpact
    let steps: [GuideStep]
    /// Opens the app, if it's installed. Settings can't be opened at a specific page.
    var openURL: String? = nil

    private static func steps(_ items: [String], cautions: [Int: String] = [:]) -> [GuideStep] {
        items.enumerated().map { GuideStep(id: $0.offset, text: $0.element, caution: cautions[$0.offset]) }
    }

    static let note = "Menus change between app versions. If a step doesn't match, look for Storage, Data or Cache in the app's settings."

    static let all: [AppGuide] = [
        // iPhone
        AppGuide(id: "iphone-storage", name: "Find the biggest apps", category: .iphone, systemImage: "iphone",
                 summary: "See which apps use the most space, including their documents and data.",
                 impact: .keeps,
                 steps: steps([
                     "Open Settings → General → iPhone Storage.",
                     "Wait for the list to load. Apps are sorted by size.",
                     "Tap an app. \"App Size\" is the app itself; \"Documents & Data\" is its cache, downloads and files.",
                     "If Documents & Data is large, look for that app in this guide.",
                 ])),
        AppGuide(id: "offload", name: "Offload apps you rarely use", category: .iphone, systemImage: "icloud.and.arrow.down",
                 summary: "Removes the app but keeps its documents, data and sign-in. Tap its icon to reinstall.",
                 impact: .keeps,
                 steps: steps([
                     "Open Settings → General → iPhone Storage.",
                     "Tap an app you rarely use, then tap Offload App.",
                     "Its icon stays on the Home Screen with a cloud symbol. Tap it to reinstall. Your data comes back.",
                     "Optional: turn on Offload Unused Apps at the top of iPhone Storage to do this automatically.",
                 ], cautions: [1: "Offload removes the app's own size, not its Documents & Data. Use \"Delete App\" only if you don't need its data."])),
        AppGuide(id: "photos-optimise", name: "Optimise photo storage", category: .iphone, systemImage: "photo.on.rectangle",
                 summary: "If you use iCloud Photos, keeps full-size originals in iCloud and smaller versions on the iPhone.",
                 impact: .keeps,
                 steps: steps([
                     "Open Settings → Apps → Photos.",
                     "Check iCloud Photos is on.",
                     "Choose Optimise iPhone Storage.",
                 ], cautions: [2: "Needs enough iCloud storage for your whole library."]),
                 openURL: nil),
        AppGuide(id: "recently-deleted", name: "Empty Recently Deleted", category: .iphone, systemImage: "trash",
                 summary: "Photos deleted with GKleaner stay in Recently Deleted for 30 days and still use space.",
                 impact: .keeps,
                 steps: steps([
                     "Open Photos → Albums (or Collections) → Recently Deleted.",
                     "Unlock with Face ID or your passcode.",
                     "Tap Select → Delete All.",
                 ], cautions: [2: "Items deleted here can't be recovered."]),
                 openURL: "photos-redirect://"),
        AppGuide(id: "messages", name: "Messages", category: .messaging, systemImage: "message",
                 summary: "Review large photos, videos and files in conversations.",
                 impact: .keeps,
                 steps: steps([
                     "Open Settings → General → iPhone Storage → Messages.",
                     "Tap Review Large Attachments, or one of Photos, Videos, GIFs and Stickers.",
                     "Tap Edit, select what you don't need, then tap Delete.",
                     "Optional: Settings → Apps → Messages → Keep Messages → 1 Year.",
                 ], cautions: [3: "This permanently deletes messages older than a year from this iPhone and iCloud."])),
        AppGuide(id: "whatsapp", name: "WhatsApp", category: .messaging, systemImage: "bubble.left.and.bubble.right",
                 summary: "Delete large and forwarded media without deleting chats.",
                 impact: .keeps,
                 steps: steps([
                     "In WhatsApp, tap Settings → Storage and Data → Manage Storage.",
                     "Tap \"Larger than 5 MB\" or \"Forwarded many times\", select items and delete.",
                     "Tap a chat in the list to clear media from just that chat.",
                     "To stop filling Photos: Settings → Chats → turn off Save to Photos.",
                 ]),
                 openURL: "whatsapp://"),
        AppGuide(id: "teams", name: "Microsoft Teams", category: .work, systemImage: "person.3",
                 summary: "Clear cached files and images.",
                 impact: .partly,
                 steps: steps([
                     "In Teams, tap your profile picture → Settings → Data and storage.",
                     "Tap Clear app data, then choose the cache option.",
                 ], cautions: [1: "Some versions sign you out after clearing. Check you know your password first."]),
                 openURL: "msteams://"),
        AppGuide(id: "facebook", name: "Facebook", category: .social, systemImage: "person.2",
                 summary: "Clear the in-app browser cache.",
                 impact: .keeps,
                 steps: steps([
                     "In Facebook, tap Menu → Settings & privacy → Settings.",
                     "Scroll to Permissions → Browser.",
                     "Tap Clear next to Browsing data.",
                 ]),
                 openURL: "fb://"),
        AppGuide(id: "instagram", name: "Instagram", category: .social, systemImage: "camera",
                 summary: "Instagram has no cache button. Offloading resets its cache and keeps your account.",
                 impact: .partly,
                 steps: steps([
                     "Open Settings → General → iPhone Storage → Instagram.",
                     "Tap Offload App, then Reinstall App.",
                 ], cautions: [1: "Usually keeps you signed in, but have your password ready."]),
                 openURL: "instagram://"),
        AppGuide(id: "tiktok", name: "TikTok", category: .social, systemImage: "music.note",
                 summary: "Clear cached videos.",
                 impact: .keeps,
                 steps: steps([
                     "In TikTok, tap Profile → menu (☰) → Settings and privacy.",
                     "Tap Free up space.",
                     "Tap Clear next to Cache.",
                 ])),
        AppGuide(id: "snapchat", name: "Snapchat", category: .social, systemImage: "bolt.horizontal.circle",
                 summary: "Clear cached snaps and stories. Memories and chats stay.",
                 impact: .keeps,
                 steps: steps([
                     "In Snapchat, tap your profile → Settings (gear).",
                     "Scroll to Account Actions → Clear Cache.",
                 ]),
                 openURL: "snapchat://"),
        AppGuide(id: "spotify", name: "Spotify", category: .media, systemImage: "music.note.list",
                 summary: "Clear the cache, and remove downloads you no longer play.",
                 impact: .keeps,
                 steps: steps([
                     "In Spotify, tap your profile picture → Settings and privacy → Storage.",
                     "Tap Clear cache.",
                     "To remove downloads, tap Remove all downloads, or remove them playlist by playlist.",
                 ]),
                 openURL: "spotify://"),
        AppGuide(id: "netflix", name: "Netflix", category: .media, systemImage: "tv",
                 summary: "Remove downloaded shows and films.",
                 impact: .keeps,
                 steps: steps([
                     "In Netflix, tap My Netflix → Downloads.",
                     "Tap Edit and delete what you've watched.",
                     "Or: My Netflix → menu → App Settings → Delete All Downloads.",
                 ]),
                 openURL: "nflx://"),
        AppGuide(id: "youtube", name: "YouTube", category: .media, systemImage: "play.rectangle",
                 summary: "Remove downloaded videos.",
                 impact: .keeps,
                 steps: steps([
                     "In YouTube, tap You → Downloads.",
                     "Tap the menu next to a video → Delete from downloads.",
                 ]),
                 openURL: "youtube://"),
        AppGuide(id: "music", name: "Apple Music", category: .media, systemImage: "music.note",
                 summary: "Remove downloaded songs, or let iOS remove ones you don't play.",
                 impact: .keeps,
                 steps: steps([
                     "Open Settings → Apps → Music → Optimise Storage, and choose a minimum.",
                     "Or: Settings → General → iPhone Storage → Music, then swipe left on artists to delete downloads.",
                 ]),
                 openURL: "music://"),
        AppGuide(id: "podcasts", name: "Podcasts", category: .media, systemImage: "antenna.radiowaves.left.and.right",
                 summary: "Remove played episodes automatically.",
                 impact: .keeps,
                 steps: steps([
                     "Open Settings → Apps → Podcasts.",
                     "Turn on Remove Played Downloads.",
                     "Settings → General → iPhone Storage → Podcasts shows downloads to swipe away.",
                 ]),
                 openURL: "podcasts://"),
        AppGuide(id: "safari", name: "Safari", category: .browsers, systemImage: "safari",
                 summary: "Remove stored data for websites you don't use, without clearing everything.",
                 impact: .partly,
                 steps: steps([
                     "Open Settings → Apps → Safari → Advanced → Website Data.",
                     "Wait for the list to load. Sites are sorted by size.",
                     "Swipe left on large sites you don't need and tap Delete.",
                 ], cautions: [2: "You'll be signed out of the sites you remove. Avoid \"Remove All Website Data\" unless you're happy to sign in again everywhere."])),
        AppGuide(id: "chrome", name: "Google Chrome", category: .browsers, systemImage: "globe",
                 summary: "Clear only cached images and files, keeping saved sign-ins.",
                 impact: .keeps,
                 steps: steps([
                     "In Chrome, tap ••• → Settings → Privacy and security → Delete browsing data.",
                     "Choose Time range: All time.",
                     "Tick only Cached images and files. Untick Cookies and Saved passwords.",
                     "Tap Delete browsing data.",
                 ]),
                 openURL: "googlechrome://"),
    ]
}

/// What the user has done with each guide, with the space freed (AC-3).
struct GuideRecord: Codable, Equatable, Sendable {
    var lastDone: Date?
    var freedBytes: Int64?
    var startedAt: Date?
    var availableAtStart: Int64?
}

enum GuideStore {
    private static let key = "GKleaner.guides.v1"

    static func load() -> [String: GuideRecord] {
        JSONDefaults.load([String: GuideRecord].self, key: key) ?? [:]
    }

    static func save(_ records: [String: GuideRecord]) {
        JSONDefaults.save(records, key: key)
    }
}
