import UIKit

/// Settings, opened from the library's menu: the two Show switches, Full Library, and About, with the review and contact
/// links and the privacy policy. The library hands it the current values and what to do on a change.
final class SettingsSheetController: UITableViewController {
    struct Model {
        var screenshotsShown: Bool
        var motionPreviews: Bool
        var isLocked: Bool
        var price: String?
        var setScreenshotsShown: (Bool) -> Void
        var setMotionPreviews: (Bool) -> Void
        var unlock: (SettingsSheetController) -> Void
    }

    private enum Section: Int, CaseIterable { case show, fullLibrary, about }
    private enum AboutRow: CaseIterable { case review, contact, privacy }
    private let aboutRows = AboutRow.allCases
    private var model: Model

    init(model: Model) {
        self.model = model
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
    }

    /// The sheet, just tall enough for its rows, and pulling up to full height. With large text it opens at full height
    /// and scrolls.
    static func sheet(model: Model) -> UIViewController {
        let settings = SettingsSheetController(model: model)
        let navigation = UINavigationController(rootViewController: settings)
        navigation.useAppTypeface()
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            let fits = UISheetPresentationController.Detent.custom(identifier: .init("fits")) { [weak settings, weak navigation] context in
                guard let settings, let navigation else { return context.maximumDetentValue }
                settings.tableView.layoutIfNeeded()
                let height = settings.tableView.contentSize.height + navigation.navigationBar.frame.height + 8
                return min(height, context.maximumDetentValue)
            }
            sheet.detents = [fits, .large()]
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    func lockChanged(isLocked: Bool) {
        model.isLocked = isLocked
        tableView.reloadSections([Section.fullLibrary.rawValue], with: .none)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .show: 2
        case .fullLibrary: 1
        case .about: aboutRows.count
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .show: "Show"
        case .fullLibrary: "Full Library"
        case .about: "About"
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = UIListContentConfiguration.subtitleCell()
        content.textProperties.font = Typeface.rounded(.body)
        content.secondaryTextProperties.font = Typeface.rounded(.footnote)
        content.secondaryTextProperties.color = .secondaryLabel
        // The orange of the main buttons, so the app has one accent.
        content.imageProperties.tintColor = Palette.accent

        switch (Section(rawValue: indexPath.section)!, indexPath.row) {
        case (.show, 0):
            content.text = "Screenshots"
            content.secondaryText = "Includes screen recordings"
            content.image = UIImage(systemName: "camera.viewfinder")
            cell.accessoryView = toggle(on: model.screenshotsShown) { [weak self] on in
                self?.model.screenshotsShown = on
                self?.model.setScreenshotsShown(on)
            }
            cell.selectionStyle = .none
        case (.show, _):
            content.text = "Motion previews"
            content.secondaryText = "Videos and Live Photos play as you scroll"
            content.image = UIImage(systemName: "livephoto")
            cell.accessoryView = toggle(on: model.motionPreviews) { [weak self] on in
                self?.model.motionPreviews = on
                self?.model.setMotionPreviews(on)
            }
            cell.selectionStyle = .none
        case (.fullLibrary, _):
            if model.isLocked {
                content.text = FreeTier.Copy.menuTitle
                content.secondaryText = FreeTier.Copy.menuSubtitle(price: model.price)
                content.image = UIImage(systemName: "lock.open")
                cell.accessoryType = .disclosureIndicator
            } else {
                content.text = "Unlocked"
                content.secondaryText = "Thank you for supporting Amber"
                content.image = UIImage(systemName: "checkmark.seal")
                cell.selectionStyle = .none
            }
        case (.about, let row):
            switch aboutRows[row] {
            case .review:
                content.text = "Leave a review"
                content.image = UIImage(systemName: "star")
                cell.accessoryView = Self.opensElsewhere()
                // VoiceOver reads it as a link, since it leaves the app; the arrow alone doesn't say it can be tapped.
                cell.accessibilityTraits = .link
            case .contact:
                content.text = "Get in touch"
                content.image = UIImage(systemName: "envelope")
                cell.accessoryView = Self.opensElsewhere()
                cell.accessibilityTraits = .link
            case .privacy:
                content.text = "Privacy Policy"
                content.image = UIImage(systemName: "checkmark.shield")
                cell.accessoryType = .disclosureIndicator
            }
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch (Section(rawValue: indexPath.section)!, indexPath.row) {
        case (.fullLibrary, _) where model.isLocked: model.unlock(self)
        case (.about, let row):
            switch aboutRows[row] {
            case .review: UIApplication.shared.open(Links.review)
            case .contact:
                UIApplication.shared.open(Links.contact) { [weak self] opened in if !opened { self?.showEmailAddress() } }
            case .privacy: navigationController?.pushViewController(PrivacyPolicyController(), animated: true)
            }
        default: break
        }
    }

    /// Without a mail app to open, as when Mail has been deleted, the address to copy instead.
    private func showEmailAddress() {
        let alert = UIAlertController(title: "Get in touch", message: Links.contactAddress, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Copy Address", style: .default) { _ in UIPasteboard.general.string = Links.contactAddress })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    /// The arrow on rows that leave the app, for the App Store or Mail, in place of the chevron of rows that open
    /// something here.
    private static func opensElsewhere() -> UIImageView {
        let arrow = UIImageView(image: UIImage(systemName: "arrow.up.right",
                                               withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)))
        arrow.tintColor = .tertiaryLabel
        return arrow
    }

    private func toggle(on: Bool, changed: @escaping (Bool) -> Void) -> UISwitch {
        let control = UISwitch()
        control.isOn = on
        control.addAction(UIAction { action in changed((action.sender as! UISwitch).isOn) }, for: .valueChanged)
        return control
    }
}
