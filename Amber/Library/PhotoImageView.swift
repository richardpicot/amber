import Photos
import UIKit

final class PhotoImageView: UIView {
    let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retry = UIButton(type: .system)
    private var request: PHImageRequestID = PHInvalidImageRequestID
    private weak var library: PhotoLibrary?
    /// The photo being shown, or nil.
    private(set) var representedID: String?
    /// Called with each image as it's shown, such as for the grid's coloured shadows.
    var onImage: ((UIImage) -> Void)?
    private var token = UUID()
    private var retryAction: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = Palette.placeholder
        imageView.contentMode = .scaleAspectFill
        addSubview(imageView)
        imageView.pin(to: self)
        addSubview(spinner)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: centerXAnchor), spinner.centerYAnchor.constraint(equalTo: centerYAnchor)])
        retry.setImage(UIImage(systemName: "arrow.clockwise.icloud"), for: .normal)
        retry.tintColor = .secondaryLabel
        retry.accessibilityLabel = "Photo unavailable. Try loading again"
        retry.addAction(UIAction { [weak self] _ in self?.retryAction?() }, for: .touchUpInside)
        addSubview(retry)
        retry.pin(to: self)
        retry.isHidden = true
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { library?.cancel(request) }

    private static func pixelCount(_ image: UIImage) -> CGFloat {
        image.size.width * image.scale * image.size.height * image.scale
    }

    func reset() {
        library?.cancel(request)
        token = UUID()
        representedID = nil
        imageView.image = nil
        retryAction = nil
        retry.isHidden = true
        spinner.stopAnimating()
    }

    /// `placeholder` shows straight away for a new photo, such as the grid's thumbnail when the viewer
    /// opens, and stays until something sharper arrives. `progress` reports an iCloud download from 0 to 1,
    /// then `nil` when the request finishes.
    func show(_ photo: Photo, library: PhotoLibrary, size: CGSize, fullSize: Bool = false, placeholder: UIImage? = nil,
              progress: ((Double?) -> Void)? = nil) {
        let same = representedID == photo.id
        library.cancel(request)
        self.library = library
        representedID = photo.id
        let token = UUID()
        self.token = token
        if !same { imageView.image = placeholder }
        retry.isHidden = true
        // Only over an empty frame: a new size of a photo that's already showing loads behind it.
        if fullSize && imageView.image == nil { spinner.startAnimating() }
        // A failed thumbnail must still open its viewer. Retry is interactive only in detail.
        retry.isUserInteractionEnabled = fullSize
        imageView.contentMode = fullSize ? .scaleAspectFit : .scaleAspectFill
        retryAction = { [weak self, weak library] in
            guard let self, let library else { return }
            self.show(photo, library: library, size: size, fullSize: fullSize, progress: progress)
        }
        let reportProgress: ((Double) -> Void)? = progress.map { report in
            { [weak self] value in if self?.token == token { report(value) } }
        }
        // Whether PhotoKit is answering straight away, from what it already has, while this call is still running.
        var answeringAtOnce = true
        request = library.image(for: photo, size: size, fullSize: fullSize, progress: reportProgress) { [weak self] image, final, failed in
            guard let self, self.token == token else { return }
            if final { progress?(nil) }
            // PhotoKit's quick first image can be smaller than what's already showing (a placeholder, or the
            // previous size before a zoom), so a degraded image never replaces a sharper one.
            if let image, final || self.imageView.image.map({ Self.pixelCount(image) > Self.pixelCount($0) }) ?? true {
                // A grid photo that arrives after its tile is on screen fades in over the placeholder, rather
                // than popping. One that was ready straight away just shows, so scrolling stays crisp.
                if !fullSize && !answeringAtOnce && self.imageView.image == nil {
                    UIView.transition(with: self.imageView, duration: Self.fadeIn, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                        self.imageView.image = image
                    }
                } else {
                    self.imageView.image = image
                }
                self.onImage?(image)
            }
            // The spinner covers only an empty frame. Once anything shows, the viewer's progress ring
            // reports an iCloud download instead, so there's never more than one indicator.
            if image != nil || final { self.spinner.stopAnimating() }
            self.retry.isHidden = !(failed && self.imageView.image == nil)
        }
        answeringAtOnce = false
    }

    /// How long a late-arriving grid photo takes to fade in.
    private static let fadeIn: TimeInterval = 0.15
}
