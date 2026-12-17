import Photos
import PhotosUI
import UIKit

/// What the main screen shows when there are no photos to browse: photo access is restricted, or the photos
/// Amber can see are empty. Laid out like the first-run screens. When access is undecided or declined, the
/// library's access overlay shows instead (see `PhotoAccessGate`).
final class PermissionViewController: OnboardingPage {
    private let library: PhotoLibrary
    private let illustration = PhotoFanView()
    private let heading = OnboardingPage.title("")
    private let explanation = OnboardingPage.body("")
    private let footnote = OnboardingPage.note(OnboardingPage.viewOnlyNote)
    private var action: UIButton!

    init(library: PhotoLibrary) {
        self.library = library
        super.init(nibName: nil, bundle: nil)
        centresContent = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.addArrangedSubview(illustration)
        illustration.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        content.setCustomSpacing(32, after: illustration)
        content.addArrangedSubview(heading)
        content.addArrangedSubview(explanation)
        action = Self.primaryButton("") { [weak self] in self?.act() }
        action.accessibilityIdentifier = "permissionAction"
        footer.addArrangedSubview(footnote)
        footer.addArrangedSubview(action)
        update()
    }

    func update() {
        guard isViewLoaded else { return }
        let undecided = library.authorization == .notDetermined
        for part in [content, footer] { part.isHidden = undecided }
        action.isHidden = false
        switch library.authorization {
        case .denied:
            heading.text = "Photo access is off"
            explanation.text = "To browse in Amber, open Settings, tap Photos, then choose Full Access, or Limited Access to pick just a few."
            setAction("Open Settings")
        case .restricted:
            heading.text = "Photos are restricted"
            explanation.text = "Screen Time or a device profile is blocking photo access. A parent or administrator can allow it in Settings."
            action.isHidden = true
        case .limited, .authorized:
            // Only shown once loading has finished with nothing to show: while loading, the grid itself appears.
            heading.text = "No photos yet"
            if library.hiddenScreenCaptureCount > 0 {
                // Without this, hiding screenshots in a library of only screenshots would leave an empty
                // screen with no menu to turn the option back off.
                explanation.text = "Everything here is a screenshot or screen recording, and those are hidden."
            }
            else if library.authorization == .limited { explanation.text = "No photos are available yet. Choose some photos to see them here." }
            else { explanation.text = "There are no photos in this library yet. Photos you add to your device will appear here." }
            let canShowScreenCaptures = library.hiddenScreenCaptureCount > 0
            setAction(canShowScreenCaptures ? "Show screenshots" : "Choose more photos")
            action.isHidden = library.authorization == .authorized && !canShowScreenCaptures
        default:
            // Not asked yet: the first-run screens are on top and ask.
            break
        }
    }

    private func setAction(_ title: String) {
        action.configuration?.title = title
    }

    private func act() {
        if library.canBrowse && library.hiddenScreenCaptureCount > 0 {
            library.excludeScreenCaptures(false)
            return
        }
        switch library.authorization {
        case .notDetermined: library.requestAccess()
        case .limited: PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self)
        case .denied, .authorized:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        default: break
        }
    }
}
