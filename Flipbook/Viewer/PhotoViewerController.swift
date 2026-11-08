import UIKit

final class PhotoViewerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private let photos: [Photo]
    private let library: PhotoLibrary
    private var currentIndex: Int
    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])
    private let dateLabel = label(font: .preferredFont(forTextStyle: .subheadline), color: .white)
    private let countLabel = label(font: .preferredFont(forTextStyle: .caption1), color: UIColor.white.withAlphaComponent(0.65))
    private var back: UIButton!
    private var turning = false
    var onPhotoChanged: ((String) -> Void)?
    var currentPhoto: Photo { photos[currentIndex] }
    private var currentPage: PhotoDetailPage? { pager.viewControllers?.first as? PhotoDetailPage }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    init(photos: [Photo], selectedID: String, library: PhotoLibrary) {
        precondition(!photos.isEmpty)
        self.photos = photos; self.currentIndex = photos.firstIndex(where: { $0.id == selectedID }) ?? 0; self.library = library
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configureZoom(source: @escaping () -> UIView?) {
        guard !UIAccessibility.isReduceMotionEnabled else { modalTransitionStyle = .crossDissolve; return }
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak self] context in
            guard let self else { return context.willBegin }
            return (self.currentPage?.zoomScale ?? 1) <= 1.01 && !self.turning && context.willBegin
        }
        preferredTransition = .zoom(options: options) { _ in source() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.accessibilityIdentifier = "photoViewer"
        addChild(pager)
        view.addSubview(pager.view)
        pager.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pager.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pager.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pager.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 66),
            pager.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -40)
        ])
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self
        pager.setViewControllers([page(currentIndex)], direction: .forward, animated: false)
        back = circleButton(symbol: "chevron.left", title: "Back to photos") { [weak self] in self?.dismiss(animated: true) }
        back.configuration?.baseForegroundColor = .white
        back.configuration?.background.backgroundColor = UIColor(white: 0.12, alpha: 1)
        back.accessibilityIdentifier = "closePhoto"
        view.addSubview(back)
        dateLabel.textAlignment = .center
        dateLabel.numberOfLines = 2
        countLabel.textAlignment = .center
        countLabel.accessibilityIdentifier = "photoPosition"
        [dateLabel, countLabel].forEach { view.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            back.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            dateLabel.leadingAnchor.constraint(equalTo: back.trailingAnchor, constant: 8),
            dateLabel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -70),
            dateLabel.centerYAnchor.constraint(equalTo: back.centerYAnchor),
            countLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            countLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
        updateLabels()
    }

    private func page(_ index: Int) -> PhotoDetailPage {
        let page = PhotoDetailPage(photo: photos[index], index: index, library: library)
        page.onNext = { [weak self] in self?.step(1) ?? false }
        page.onPrevious = { [weak self] in self?.step(-1) ?? false }
        return page
    }

    private func step(_ delta: Int) -> Bool {
        let next = currentIndex + delta
        guard !turning, photos.indices.contains(next) else { return false }
        turning = true
        pager.setViewControllers([page(next)], direction: delta > 0 ? .forward : .reverse, animated: false)
        currentIndex = next
        turning = false
        updateLabels()
        return true
    }

    private func updateLabels() {
        dateLabel.text = currentPhoto.date?.formatted(date: .long, time: .omitted) ?? "A little memory"
        countLabel.text = "\(currentIndex + 1) of \(photos.count.formatted())"
        onPhotoChanged?(currentPhoto.id)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let current = viewController as? PhotoDetailPage, current.index > 0 else { return nil }
        return page(current.index - 1)
    }
    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let current = viewController as? PhotoDetailPage, current.index + 1 < photos.count else { return nil }
        return page(current.index + 1)
    }
    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) { turning = true }
    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        turning = false
        if completed, let current = currentPage { currentIndex = current.index; updateLabels() }
    }
    override func accessibilityPerformEscape() -> Bool { dismiss(animated: true); return true }
}

final class PhotoDetailPage: UIViewController, UIScrollViewDelegate {
    let index: Int
    private let photo: Photo
    private let library: PhotoLibrary
    private let scroll = UIScrollView()
    private let photoView = PhotoImageView()
    private var requestedSize = CGSize.zero
    var onNext: (() -> Bool)?
    var onPrevious: (() -> Bool)?
    var zoomScale: CGFloat { scroll.zoomScale }

    init(photo: Photo, index: Int, library: PhotoLibrary) {
        self.photo = photo; self.index = index; self.library = library
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.addSubview(photoView)
        photoView.backgroundColor = .black
        photoView.isAccessibilityElement = true
        photoView.accessibilityLabel = photo.accessibleTitle
        photoView.accessibilityTraits = .image
        photoView.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Next photo") { [weak self] _ in self?.onNext?() ?? false },
            UIAccessibilityCustomAction(name: "Previous photo") { [weak self] _ in self?.onPrevious?() ?? false }
        ]
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard requestedSize != scroll.bounds.size else { return }
        requestedSize = scroll.bounds.size
        scroll.setZoomScale(1, animated: false)
        photoView.frame = scroll.bounds
        scroll.contentSize = scroll.bounds.size
        let scale = view.window?.screen.scale ?? 3
        photoView.show(photo, library: library, size: CGSize(width: scroll.bounds.width * scale * 2, height: scroll.bounds.height * scale * 2), fullSize: true)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photoView }
    @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
        if scroll.zoomScale > 1.01 { scroll.setZoomScale(1, animated: !UIAccessibility.isReduceMotionEnabled) }
        else {
            let point = gesture.location(in: photoView)
            let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
            scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        if direction == .left { return onNext?() ?? false }
        if direction == .right { return onPrevious?() ?? false }
        return false
    }
}
