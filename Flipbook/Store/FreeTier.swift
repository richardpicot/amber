import Foundation

/// What Amber shows without Amber Full Version: the newest photos of the whole library, at All photos. Albums,
/// Months and Years come with the full version.
enum FreeTier {
    /// How many of the newest photos are free.
    static let photoLimit = 40

    /// The newest `photoLimit` photos of `photos`, in the order the grid shows them: the first photos newest on top,
    /// the last ones oldest on top.
    static func free(_ photos: [Photo], oldestFirst: Bool) -> [Photo] {
        Array(oldestFirst ? photos.suffix(photoLimit) : photos.prefix(photoLimit))
    }

    enum Copy {
        static let name = "Amber Full Version"
        /// Past the last free photo, in the overscroll (see `MorePhotosHint`).
        static let morePhotos = "Upgrade for more photos"
        static let morePhotosEmoji = "🔒"
        static let sheetBody = "Unlock everything Amber can show, with one purchase."
        static let benefits: [(symbol: String, text: String)] = [
            ("photo.on.rectangle", "All your photos"),
            ("rectangle.stack", "Every album"),
            ("calendar", "Browse by month and year"),
        ]
        static let terms = "One-time purchase. No subscription. Shared with your family."
        static let menuTitle = "Unlock Full Version"
        static let restore = "Restore Purchase"
        static let thanks = "Unlocked. Thank you!"
        static let pending = "Waiting for approval. Amber unlocks as soon as it’s approved."
        static let nothingToRestore = "No earlier purchase was found for this Apple Account."
        static let paymentsOff = "Purchases are turned off on this device, in Screen Time."
        static func unlock(price: String?) -> String { price.map { "Unlock for \($0)" } ?? "Unlock" }
    }
}
