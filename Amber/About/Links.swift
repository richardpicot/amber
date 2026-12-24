import UIKit

/// Places outside the app that Settings links to.
enum Links {
    /// Amber's Apple ID in App Store Connect (App Information › Apple ID).
    static let appStoreID = "6850409133"

    /// Opens the App Store on Amber's page with the review sheet showing. Only works once Amber is live on the store.
    static let review = URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")!

    /// A new email to the developer in the person's mail app.
    static let contact = URL(string: "mailto:\(contactAddress)")!
    static let contactAddress = "hello@richardp.co"
}
