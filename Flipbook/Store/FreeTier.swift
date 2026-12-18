import Foundation

/// What Amber shows without Full Library: the newest photos of the whole library, at All photos. Years and
/// Months show the whole library: cards with any of those photos open as usual, and the rest are dimmed and offer
/// the full version. Albums come with it.
enum FreeTier {
    /// How many of the newest photos are free.
    static let photoLimit = 50

    /// The newest `photoLimit` photos of `photos`, in the order the grid shows them: the first photos newest on top,
    /// the last ones oldest on top.
    static func free(_ photos: [Photo], oldestFirst: Bool) -> [Photo] {
        Array(oldestFirst ? photos.suffix(photoLimit) : photos.prefix(photoLimit))
    }

    enum Copy {
        static let name = "Unlock your library"
        /// Past the last free photo, in the overscroll (see `MorePhotosHint`).
        static let morePhotos = "Upgrade for older photos"
        static let morePhotosEmoji = "🔒"
        static let sheetBody = "Amber shows your \(photoLimit) most recent photos for free. One purchase unlocks the rest."
        static let benefits: [(symbol: String, text: String)] = [
            ("photo.on.rectangle", "All your photos"),
            ("rectangle.stack", "Every album"),
            ("calendar", "Browse by year and month"),
        ]
        static let terms = "Pay once. No subscription. Includes Family Sharing."
        static let menuTitle = "Unlock your library"
        /// Under the menu item, once the price has arrived from the App Store. A non-breaking hyphen keeps
        /// "one-time" together when the line wraps.
        static func menuSubtitle(price: String?) -> String? { price.map { "\($0) one\u{2011}time purchase" } }
        static let restore = "Restore Purchase"
        /// On the buy button, which has room for a few words; VoiceOver announces the longer `thanksSpoken`.
        static let thanks = "Unlocked. Thank you!"
        static let thanksSpoken = "Your library is unlocked. Thank you!"
        static let pending = "Waiting for approval. Your library unlocks as soon as it’s approved."
        static let nothingToRestore = "No purchase to restore for this Apple Account."
        static let paymentsOff = "Purchases are turned off in Screen Time on this device."
        static func unlock(price: String?) -> String { price.map { "Unlock for \($0)" } ?? "Unlock" }
    }
}
