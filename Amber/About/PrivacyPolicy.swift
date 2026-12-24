import UIKit

/// The privacy policy, in the app. The same words as the web page, so the two need updating together.
enum PrivacyPolicy {
    static let lastUpdated = "23 December 2026"
    static let webURL = URL(string: "https://richardpicot.github.io/amber-privacy/")!

    enum Block {
        case paragraph(String)
        case heading(String)
    }

    /// Paragraphs are Markdown, for their links.
    static let blocks: [Block] = [
        .paragraph("I’m Richard Picot, the developer of Amber. Your family photos are yours. Amber doesn’t send your photos, videos or albums to me or share them with advertisers or analytics services. There’s no Amber account, advertising or tracking."),
        .heading("Your photo library"),
        .paragraph("Amber uses Apple’s Photos framework to show the photos, videos and albums you allow it to access. It reads information such as dates to organise your library by month and year. This happens on your device. If you use iCloud Photos, Apple may download items to your device so Amber can display them."),
        .paragraph("You can change or turn off access at any time in Settings → Apps → Amber → Photos. To show just a few favourites, choose Limited Access. Anyone browsing in Amber can switch albums, so choosing an album alone doesn’t restrict access."),
        .heading("What stays on your device"),
        .paragraph("Amber remembers your viewing preferences, the identifier of your selected album and whether you’ve unlocked Full Library. It also saves temporary video files to play Live Photos. Amber clears these previews at launch and when it detects that photo access has been turned off. It also removes older previews as the cache fills."),
        .paragraph("Deleting Amber removes its local settings and temporary files from your device. Your original photos and videos stay in your Photos library."),
        .heading("Purchases"),
        .paragraph("Apple handles purchases and restores. Amber uses Apple’s StoreKit to check whether you have access to Full Library, including through Family Sharing. I don’t receive your payment details. Deleting Amber doesn’t remove your purchase from your Apple Account. You can read more in [Apple’s privacy policy](https://www.apple.com/legal/privacy/)."),
        .heading("Contact and deletion requests"),
        .paragraph("If you email me, I receive your email address and whatever you include. I use this information to respond. Your message may remain in my mailbox after I reply. Please leave private photos and payment details out of support messages."),
        .paragraph("For privacy questions or to request deletion of support correspondence, email [hello@richardp.co](mailto:hello@richardp.co)."),
    ]
}

/// Reads the privacy policy as rich text: a large title, section headings and tappable links. Presented in its own
/// navigation controller with a Close button, or pushed inside another sheet.
final class PrivacyPolicyController: UIViewController {
    private let text = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Privacy Policy"
        navigationItem.largeTitleDisplayMode = .always
        view.backgroundColor = .systemBackground
        // Only when this is the first screen of its sheet; pushed, the back button does the job.
        if navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
                self?.dismiss(animated: true)
            })
        }
        text.isEditable = false
        // Selectable, so links can be tapped and text copied.
        text.isSelectable = true
        text.backgroundColor = .clear
        // No extra padding inside the text container, so the text starts exactly at the inset below.
        text.textContainer.lineFragmentPadding = 0
        text.adjustsFontForContentSizeCategory = true
        text.linkTextAttributes = [.foregroundColor: Palette.accentForeground]
        text.attributedText = Self.render()
        view.addSubview(text)
        text.pin(to: view)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.text.attributedText = Self.render()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Keeps lines a readable length on iPad, the way the readable content guide does for other views.
        let readable = view.readableContentGuide.layoutFrame
        // Lines up with the large title, which sits on the layout margin.
        let side = max(16, readable.minX - view.safeAreaInsets.left)
        text.textContainerInset = UIEdgeInsets(top: 4, left: side, bottom: 32, right: side)
    }

    private static func render() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let body = Typeface.rounded(.body)
        let heading = Typeface.rounded(.title3, weight: .semibold)

        func style(spacingBefore: CGFloat, after: CGFloat, lineHeight: CGFloat = 1) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacingBefore = spacingBefore
            style.paragraphSpacing = after
            style.lineHeightMultiple = lineHeight
            return style
        }

        result.append(NSAttributedString(string: "Last updated \(PrivacyPolicy.lastUpdated)\n", attributes: [
            .font: Typeface.rounded(.subheadline), .foregroundColor: UIColor.secondaryLabel,
            .paragraphStyle: style(spacingBefore: 0, after: 14),
        ]))
        for block in PrivacyPolicy.blocks {
            switch block {
            case .heading(let string):
                result.append(NSAttributedString(string: string + "\n", attributes: [
                    .font: heading, .foregroundColor: UIColor.label,
                    .paragraphStyle: style(spacingBefore: 14, after: 6),
                    .accessibilityTextHeadingLevel: 2,
                ]))
            case .paragraph(let markdown):
                let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                let parsed = (try? NSMutableAttributedString(markdown: markdown, options: options)) ?? NSMutableAttributedString(string: markdown)
                parsed.addAttributes([.font: body, .foregroundColor: UIColor.label,
                                      .paragraphStyle: style(spacingBefore: 0, after: 12, lineHeight: 1.1)],
                                     range: NSRange(location: 0, length: parsed.length))
                parsed.append(NSAttributedString(string: "\n"))
                result.append(parsed)
            }
        }
        // Where to find the same words outside the app.
        let footer = NSMutableAttributedString(string: "This policy is also on the web at ", attributes: [
            .font: Typeface.rounded(.footnote), .foregroundColor: UIColor.secondaryLabel,
            .paragraphStyle: style(spacingBefore: 12, after: 0),
        ])
        footer.append(NSAttributedString(string: "richardpicot.github.io/amber-privacy", attributes: [
            .font: Typeface.rounded(.footnote), .link: PrivacyPolicy.webURL,
        ]))
        footer.append(NSAttributedString(string: ".", attributes: [.font: Typeface.rounded(.footnote), .foregroundColor: UIColor.secondaryLabel]))
        result.append(footer)
        return result
    }

    /// The policy in a sheet of its own, with Close.
    static func sheet() -> UIViewController {
        let navigation = UINavigationController(rootViewController: PrivacyPolicyController())
        navigation.navigationBar.prefersLargeTitles = true
        navigation.useAppTypeface()
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }
}

extension UINavigationController {
    /// Titles in SF Rounded, as on the library's bar. Each navigation controller has its own bar appearance, so a
    /// sheet's needs setting too.
    func useAppTypeface() {
        let appearance = UINavigationBarAppearance()
        appearance.titleTextAttributes = [.foregroundColor: UIColor.label, .font: Typeface.rounded(17, weight: .semibold)]
        appearance.largeTitleTextAttributes = [.foregroundColor: UIColor.label, .font: Typeface.rounded(34, weight: .bold)]
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
    }
}
