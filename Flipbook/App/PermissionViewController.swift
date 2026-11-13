import Photos
import PhotosUI
import UIKit

final class PermissionViewController: UIViewController {
    private let library: PhotoLibrary
    private let heading = label(font: Typeface.rounded(34, weight: .bold, scalingLike: .largeTitle, maximum: 48))
    private let explanation = label(font: Typeface.rounded(.body), color: Palette.secondary)
    private let action = UIButton(type: .system)
    private let footnote = label(font: Typeface.rounded(.footnote), color: Palette.secondary)
    private var requested = false

    init(library: PhotoLibrary) { self.library = library; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.paper
        let icon = UIImageView(image: UIImage(systemName: "photo.stack"))
        icon.preferredSymbolConfiguration = .init(pointSize: 54, weight: .light)
        icon.tintColor = Palette.ink
        icon.contentMode = .scaleAspectFit
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true
        heading.textAlignment = .center
        explanation.textAlignment = .center
        footnote.textAlignment = .center
        var configuration = UIButton.Configuration.filled()
        configuration.title = "Choose photos"
        configuration.baseBackgroundColor = Palette.ink
        configuration.baseForegroundColor = Palette.paper
        configuration.cornerStyle = .capsule
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Typeface.rounded(.headline, weight: .semibold)
            return attributes
        }
        configuration.contentInsets = .init(top: 18, leading: 28, bottom: 18, trailing: 28)
        action.configuration = configuration
        action.accessibilityIdentifier = "permissionAction"
        action.addAction(UIAction { [weak self] _ in self?.act() }, for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [icon, heading, explanation, action, footnote])
        stack.axis = .vertical
        stack.spacing = 24
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let centering = stack.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor, constant: -24)
        centering.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -32),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -64),
            stack.topAnchor.constraint(greaterThanOrEqualTo: scroll.contentLayoutGuide.topAnchor, constant: 32),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32), centering
        ])
        update()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if library.authorization == .notDetermined && !requested {
            requested = true
            library.requestAccess()
        }
    }

    func update() {
        guard isViewLoaded else { return }
        action.isHidden = false
        footnote.text = "Flipbook has no delete, edit, favourite or share actions."
        switch library.authorization {
        case .denied:
            heading.text = "Let your memories in."
            explanation.text = "Allow photo access in Settings to start browsing. You can choose just a few photos or your whole library."
            action.configuration?.title = "Open Settings"
        case .restricted:
            heading.text = "Photos are restricted."
            explanation.text = "A parent can check Screen Time or device restrictions to allow access to photos."
            action.isHidden = true
        case .limited, .authorized:
            // Only shown once loading has finished with nothing to show: while loading, the grid itself appears.
            heading.text = "A little room for memories."
            if library.hiddenScreenCaptureCount > 0 {
                // Without this, hiding screenshots in a library of only screenshots would leave an empty
                // screen with no menu to turn the option back off.
                explanation.text = "Everything here is a screenshot or screen recording, and those are hidden."
            }
            else if library.authorization == .limited { explanation.text = "No photos are available yet. Choose some photos to see them here." }
            else { explanation.text = "There are no photos in this library yet. Photos you add to your device will appear here." }
            let canShowScreenCaptures = library.hiddenScreenCaptureCount > 0
            action.configuration?.title = canShowScreenCaptures ? "Show screenshots" : "Choose more photos"
            action.isHidden = library.authorization == .authorized && !canShowScreenCaptures
        default:
            heading.text = "Little hands.\nBig memories."
            explanation.text = "A place to explore your photos, safely. Choose the memories you’d like to put in little hands."
            action.configuration?.title = "Choose photos"
            footnote.text = "iOS asks for photo-library access. Flipbook only uses it to display photos."
        }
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
