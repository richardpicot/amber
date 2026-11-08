import Photos
import UIKit

final class PhotoImageView: UIView {
    let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retry = UIButton(type: .system)
    private var request: PHImageRequestID = PHInvalidImageRequestID
    private weak var library: PhotoLibrary?
    private var representedID: String?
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

    func reset() {
        library?.cancel(request)
        token = UUID()
        representedID = nil
        imageView.image = nil
        retryAction = nil
        retry.isHidden = true
        spinner.stopAnimating()
    }

    func show(_ photo: Photo, library: PhotoLibrary, size: CGSize, fullSize: Bool = false) {
        let same = representedID == photo.id
        library.cancel(request)
        self.library = library
        representedID = photo.id
        let token = UUID()
        self.token = token
        if !same { imageView.image = nil }
        retry.isHidden = true
        if fullSize { spinner.startAnimating() }
        // A failed thumbnail must still open its viewer. Retry is interactive only in detail.
        retry.isUserInteractionEnabled = fullSize
        imageView.contentMode = fullSize ? .scaleAspectFit : .scaleAspectFill
        retryAction = { [weak self, weak library] in
            guard let self, let library else { return }
            self.show(photo, library: library, size: size, fullSize: fullSize)
        }
        request = library.image(for: photo, size: size, fullSize: fullSize) { [weak self] image, final, failed in
            guard let self, self.token == token else { return }
            if let image { self.imageView.image = image; self.spinner.stopAnimating() }
            if final { self.spinner.stopAnimating() }
            self.retry.isHidden = !(failed && self.imageView.image == nil)
        }
    }
}
