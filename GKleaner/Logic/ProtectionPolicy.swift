import Foundation

/// Decides whether an item must never be suggested for deletion (PR-1 to PR-6).
struct ProtectionPolicy {
    let settings: AppSettings
    let alwaysKeep: Set<String>
    let now: Date

    /// Returns why the item is protected, or nil if it may be deleted.
    ///
    /// - `isDuplicateCopy`: the item is an exact copy of another item that is being kept.
    /// - `temporaryExpiry`: the user marked the item as temporary until this date.
    ///
    /// Duplicate copies and expired temporary photos are still protected by Always keep,
    /// Favourites and albums, but not by the people, recent or not-yet-checked rules:
    /// an identical copy stays, or the user already said the photo was temporary.
    func reason(for record: AssetRecord,
                isDuplicateCopy: Bool = false,
                temporaryExpiry: Date? = nil) -> String? {
        if alwaysKeep.contains(record.id) { return "Marked Always keep" }
        if settings.protectFavorites && record.isFavorite { return "Favourite" }
        if settings.protectUserAlbums && record.inUserAlbum { return "In one of your albums" }
        if settings.protectSharedAlbums && record.inSharedAlbum { return "In a shared album" }

        if let temporaryExpiry {
            if temporaryExpiry > now {
                return "Temporary until \(temporaryExpiry.formatted(date: .abbreviated, time: .omitted))"
            }
            return nil
        }
        if isDuplicateCopy { return nil }

        if settings.protectRecentDays > 0,
           let age = record.ageInDays(now: now),
           age < settings.protectRecentDays {
            return "Taken in the last \(settings.protectRecentDays) days"
        }

        if settings.protectPeople && !record.isUtilityCapture {
            guard let faces = record.faceCount else { return "Not checked for people yet" }
            if faces < 0 { return "Couldn't check for people" }
            if faces > 0 { return "Has people in it" }
        }
        return nil
    }
}
