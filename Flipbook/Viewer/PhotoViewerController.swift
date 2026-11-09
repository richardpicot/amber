import UIKit

final class PhotoViewerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private let photos: [Photo]
    private let library: PhotoLibrary
    private var currentIndex: Int
    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])
    private var back: UIButton!
    /// Turns sound on or off for videos. Shown only while a video is on screen.
    private var sound: UIButton!
    /// Shows how far an iCloud download for the current photo or video has got.
    private let downloadProgress = DownloadProgressView()
    private var turning = false
    var onPhotoChanged: ((String) -> Void)?
    var currentPhoto: Photo { photos[currentIndex] }
    private var currentPage: PhotoDetailPage? { pager.viewControllers?.first as? PhotoDetailPage }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    /// The opened photo's grid thumbnail, shown until the full image arrives. Used once.
    private var placeholder: UIImage?

    init(photos: [Photo], selectedID: String, library: PhotoLibrary, placeholder: UIImage? = nil) {
        precondition(!photos.isEmpty)
        self.photos = photos; self.currentIndex = photos.firstIndex(where: { $0.id == selectedID }) ?? 0; self.library = library
        self.placeholder = placeholder
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configureZoom(source: @escaping () -> UIView?) {
        guard !UIAccessibility.isReduceMotionEnabled else { modalTransitionStyle = .crossDissolve; return }
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak self] context in
            guard let self, context.willBegin else { return false }
            guard (self.currentPage?.zoomScale ?? 1) <= 1.01, !self.turning else { return false }
            return self.isDismissGesture(context)
        }
        preferredTransition = .zoom(options: options) { _ in source() }
    }

    /// The zoom transition offers to dismiss on a drag in any direction, which would steal horizontal swipes
    /// from the pager. As in Photos, only a downward drag or a swipe in from the leading edge dismisses.
    private func isDismissGesture(_ context: UIViewController.Transition.ZoomOptions.InteractionContext) -> Bool {
        let isDownward = context.velocity.dy > abs(context.velocity.dx)
        // `location` is where the drag is recognised, roughly 20 points after it started. So a drag that began
        // in the system's 20–24 point edge zone is still within 44 points of that edge at this moment.
        let edgeZone: CGFloat = 44
        let isRightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let fromLeadingEdge = isRightToLeft
            ? context.location.x >= view.bounds.width - edgeZone && context.velocity.dx < 0
            : context.location.x <= edgeZone && context.velocity.dx > 0
        return isDownward || fromLeadingEdge
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.accessibilityIdentifier = "photoViewer"
        // The photo uses the whole screen; the Back button floats over it, as in Photos.
        addChild(pager)
        view.addSubview(pager.view)
        pager.view.pin(to: view)
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self
        pager.setViewControllers([page(currentIndex)], direction: .forward, animated: false)
        back = circleButton(symbol: "chevron.left", title: "Back to photos") { [weak self] in self?.dismiss(animated: true) }
        back.configuration?.baseForegroundColor = .white
        back.configuration?.background.backgroundColor = UIColor(white: 0.12, alpha: 1)
        back.accessibilityIdentifier = "closePhoto"
        view.addSubview(back)
        sound = circleButton(symbol: "speaker.slash.fill", title: "Unmute") { [weak self] in self?.toggleSound() }
        sound.configuration?.baseForegroundColor = .white
        sound.configuration?.background.backgroundColor = UIColor(white: 0.12, alpha: 1)
        sound.accessibilityIdentifier = "videoSound"
        view.addSubview(sound)
        view.addSubview(downloadProgress)
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            back.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            sound.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            sound.topAnchor.constraint(equalTo: back.topAnchor),
            downloadProgress.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            downloadProgress.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
        photoChanged()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Also covers a swipe-to-close that was started and then cancelled.
        updateSound()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Back to the grid, where previews are always muted.
        VideoSound.route(audible: false)
        library.stopPreheatingViewer()
    }

    /// Videos open muted. The choice carries across videos for as long as the app keeps running.
    private func toggleSound() {
        VideoSound.isOn.toggle()
        currentPage?.setMuted(!VideoSound.isOn)
        updateSound()
    }

    private func updateSound() {
        sound.isHidden = !currentPhoto.isVideo
        sound.configuration?.image = UIImage(systemName: VideoSound.isOn ? "speaker.3.fill" : "speaker.slash.fill")
        sound.accessibilityLabel = VideoSound.isOn ? "Mute" : "Unmute"
        VideoSound.route(audible: currentPhoto.isVideo && VideoSound.isOn)
    }

    private func page(_ index: Int) -> PhotoDetailPage {
        let page = PhotoDetailPage(photo: photos[index], index: index, count: photos.count, library: library)
        if index == currentIndex { page.placeholder = placeholder; placeholder = nil }
        page.onNext = { [weak self] in self?.step(1) ?? false }
        page.onPrevious = { [weak self] in self?.step(-1) ?? false }
        page.onDownloadProgress = { [weak self, weak page] progress in
            // Pages either side can be loading too; only the one on screen drives the ring.
            guard let self, let page, page === self.currentPage else { return }
            self.downloadProgress.show(progress)
        }
        return page
    }

    private func step(_ delta: Int) -> Bool {
        let next = currentIndex + delta
        guard !turning, photos.indices.contains(next) else { return false }
        turning = true
        pager.setViewControllers([page(next)], direction: delta > 0 ? .forward : .reverse, animated: false)
        currentIndex = next
        turning = false
        photoChanged()
        return true
    }

    private func photoChanged() {
        updateSound()
        downloadProgress.show(currentPage?.downloadProgress)
        preheatNeighbours()
        onPhotoChanged?(currentPhoto.id)
    }

    /// Prepares the two photos either side at the size the pages ask for, so swiping lands on a sharp one.
    private func preheatNeighbours() {
        // On mobile data, only what's opened downloads; neighbours load when swiped to.
        guard AutomaticDownloads.allowed else { library.stopPreheatingViewer(); return }
        guard view.bounds.width > 0 else { return }
        let scale = traitCollection.displayScale
        let size = CGSize(width: view.bounds.width * scale, height: view.bounds.height * scale)
        let nearby = (currentIndex - 2...currentIndex + 2).filter { $0 != currentIndex && photos.indices.contains($0) }
        library.preheatViewer(nearby.map { photos[$0] }, size: size)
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
        if completed, let current = currentPage { currentIndex = current.index; photoChanged() }
    }
    override func accessibilityPerformEscape() -> Bool { dismiss(animated: true); return true }
}

final class PhotoDetailPage: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let index: Int
    private let count: Int
    private let photo: Photo
    private let library: PhotoLibrary
    private let scroll = UIScrollView()
    private let photoView = PhotoImageView()
    /// Plays a video on a loop over its first frame while this page is on screen, or a Live Photo's
    /// motion once each time the page appears.
    private var video: MotionPreviewView?
    /// A tap felt when a press and hold replays a Live Photo, as in the grid.
    private lazy var holdFeedback = UIImpactFeedbackGenerator(style: .medium, view: view)
    private var requestedSize = CGSize.zero
    /// Whether the extra-detail image for zooming in has been asked for.
    private var requestedZoomDetail = false
    /// The grid thumbnail to show until the full image arrives.
    var placeholder: UIImage?
    /// Reports this page's iCloud download progress, from 0 to 1, or `nil` when nothing is downloading.
    var onDownloadProgress: ((Double?) -> Void)?
    /// The photo's and the video's downloads can overlap; the ring shows the one furthest behind.
    private var imageProgress: Double? { didSet { reportProgress() } }
    private var motionProgress: Double? { didSet { reportProgress() } }
    var downloadProgress: Double? { [imageProgress, motionProgress].compactMap { $0 }.min() }
    private func reportProgress() { onDownloadProgress?(downloadProgress) }
    var onNext: (() -> Bool)?
    var onPrevious: (() -> Bool)?
    var zoomScale: CGFloat { scroll.zoomScale }

    init(photo: Photo, index: Int, count: Int, library: PhotoLibrary) {
        self.photo = photo; self.index = index; self.count = count; self.library = library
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
        // Nothing but the Back button is drawn over the photo. VoiceOver still hears the date and position.
        photoView.accessibilityLabel = photo.accessibleTitle
        photoView.accessibilityValue = "\((index + 1).formatted()) of \(count.formatted())"
        photoView.accessibilityIdentifier = "photoDetail"
        photoView.accessibilityTraits = .image
        photoView.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Next photo") { [weak self] _ in self?.onNext?() ?? false },
            UIAccessibilityCustomAction(name: "Previous photo") { [weak self] _ in self?.onPrevious?() ?? false }
        ]
        if photo.hasMotion {
            let video = MotionPreviewView()
            video.videoGravity = .resizeAspect
            video.loops = photo.isVideo
            video.isFullScreen = true
            video.onProgress = { [weak self] progress in self?.motionProgress = progress }
            // Inside the zoomable photo, so the video zooms with it.
            photoView.addSubview(video)
            video.pin(to: photoView)
            self.video = video
        }
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        if photo.isLive {
            // As in Photos: press and hold a Live Photo to play its motion again.
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
            hold.minimumPressDuration = 0.3
            hold.delegate = self
            scroll.addGestureRecognizer(hold)
            photoView.accessibilityCustomActions?.append(UIAccessibilityCustomAction(name: "Play Live Photo") { [weak self] _ in
                guard let self else { return false }
                self.replayLivePhoto()
                return true
            })
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard requestedSize != scroll.bounds.size else { return }
        requestedSize = scroll.bounds.size
        scroll.setZoomScale(1, animated: false)
        photoView.frame = scroll.bounds
        scroll.contentSize = scroll.bounds.size
        // Exactly the screen's pixels: smaller to download from iCloud than the extra detail zooming needs,
        // which is fetched only when someone zooms in. The viewer preheats neighbours at this same size.
        let scale = traitCollection.displayScale
        requestedZoomDetail = false
        photoView.show(photo, library: library, size: CGSize(width: scroll.bounds.width * scale, height: scroll.bounds.height * scale),
                       fullSize: true, placeholder: placeholder, progress: { [weak self] progress in self?.imageProgress = progress })
        placeholder = nil
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard scale > 1.05, !requestedZoomDetail else { return }
        requestedZoomDetail = true
        let pixels = traitCollection.displayScale * 3
        photoView.show(photo, library: library, size: CGSize(width: scroll.bounds.width * pixels, height: scroll.bounds.height * pixels),
                       fullSize: true, progress: { [weak self] progress in self?.imageProgress = progress })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Live Photos always play silently; only videos have the sound button.
        video?.isMuted = !(photo.isVideo && VideoSound.isOn)
        video?.play(photo, library: library)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        video?.stop()
    }

    func setMuted(_ muted: Bool) {
        guard photo.isVideo else { return }
        video?.isMuted = muted
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photoView }
    /// Warms up the haptic engine as the finger lands, so the tap is felt the moment the hold registers.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer { holdFeedback.prepare() }
        return true
    }

    /// Plays the Live Photo from the start while the finger is down. Letting go early fades back to the
    /// photo; holding past the end of the motion settles on the photo by itself.
    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            holdFeedback.impactOccurred(at: gesture.location(in: view))
            replayLivePhoto()
        case .ended, .cancelled, .failed:
            video?.fadeOut()
        default:
            break
        }
    }

    private func replayLivePhoto() {
        guard let video else { return }
        video.stop()
        video.play(photo, library: library)
    }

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

/// A small ring showing how far an iCloud download has got, like the one Photos shows when opening
/// something that isn't on the device yet. Hidden unless a download is under way.
final class DownloadProgressView: UIView {
    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()
    private static let size: CGFloat = 32

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.12, alpha: 0.9)
        for (shape, opacity) in [(track, 0.25), (fill, 1.0)] {
            shape.fillColor = nil
            shape.strokeColor = UIColor.white.withAlphaComponent(opacity).cgColor
            shape.lineWidth = 2.5
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        fill.strokeEnd = 0
        alpha = 0
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "Downloading from iCloud"
        accessibilityTraits = .updatesFrequently
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.size),
            heightAnchor.constraint(equalToConstant: Self.size)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        // Starts at twelve o'clock and fills clockwise.
        let ring = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: 9,
                                startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        track.path = ring
        fill.path = ring
    }

    /// Shows a download's progress from 0 to 1, or fades out with `nil`.
    func show(_ progress: Double?) {
        guard let progress else {
            accessibilityElementsHidden = true
            UIView.animate(withDuration: 0.25, animations: { self.alpha = 0 }) { _ in
                guard self.alpha == 0 else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.fill.strokeEnd = 0
                CATransaction.commit()
            }
            return
        }
        accessibilityElementsHidden = false
        // A sliver from the start, so a download that has only just begun still reads as a ring.
        fill.strokeEnd = max(0.04, min(progress, 1))
        accessibilityValue = progress.formatted(.percent.precision(.fractionLength(0)))
        if alpha < 1 { UIView.animate(withDuration: 0.2) { self.alpha = 1 } }
    }
}
