import AVFoundation
import UIKit

final class PhotoViewerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    private let photos: [Photo]
    private let library: PhotoLibrary
    private var currentIndex: Int
    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])
    /// The Back and sound buttons sit in the navigation bar of the controller the viewer is presented in (see
    /// `presentable()`). Bar buttons get the system's Liquid Glass treatment, which adapts to light and dark mode and
    /// to the photo behind it, and the system places them: across the top on most iPhones, or in the vertical bar
    /// beside the status bar on iPhone Duo, as in Photos.
    private var back: UIBarButtonItem!
    /// Turns sound on or off for videos. Shown only while a video is on screen.
    private var sound: UIBarButtonItem!
    /// Shows how far an iCloud download for the current photo or video has got.
    private let downloadProgress = DownloadProgressView()
    private var turning = false
    var onPhotoChanged: ((String) -> Void)?
    var currentPhoto: Photo { photos[currentIndex] }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    /// Tapping the photo hides the bar buttons and status bar for an uncluttered view, and tapping again brings
    /// them back, as in Photos.
    private var controlsHidden = false
    override var prefersStatusBarHidden: Bool { controlsHidden }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    private var currentPage: PhotoDetailPage? { pager.viewControllers?.first as? PhotoDetailPage }
    /// Runs once the viewer has gone, such as to restart the grid's motion previews.
    var onClose: (() -> Void)?

    /// The opened photo's grid thumbnail, shown until the full image arrives. Used once.
    private var placeholder: UIImage?

    // The viewer opens over the grid without a system transition and draws its own: the photo grows out of
    // its tile, follows the finger when dragged, and shrinks back into its tile on close.
    /// The plain background behind the photos. It fades as a photo is dragged, showing the grid underneath.
    private let backdrop = UIView()
    /// The download ring. It fades out as soon as a drag starts, and the bar buttons with it.
    private let chrome = PassthroughView()
    /// How much the download ring shows, from 0 while opening, dragging or closing to 1. The bar buttons show
    /// only at 1, and not while tapped away.
    private var chromeAlpha: CGFloat = 0 {
        didSet { applyChromeAlpha() }
    }
    /// Finds the grid tile that the current photo opens from and closes back into: the view showing its photo,
    /// hidden while the photo is away, and its shadow, which fades back in under the photo as it lands.
    private var source: (() -> (photo: UIView, shadow: UIView?)?)?
    /// A copy of the photo that moves between its tile and the screen while opening or closing.
    private var flight: UIImageView?
    private var openingImage: UIImage?
    private var hasOpened = false
    private var isClosing = false
    private var drag: UIPanGestureRecognizer!
    private var dragFromEdge = false
    /// Hidden during a drag, leaving a gap in the grid for the photo to return to.
    private weak var draggedSource: UIView?
    private weak var draggedShadow: UIView?

    /// Opens on the photo at `index` of `photos`.
    init(photos: [Photo], index: Int, library: PhotoLibrary, placeholder: UIImage? = nil) {
        precondition(!photos.isEmpty)
        self.photos = photos; self.currentIndex = min(max(index, 0), photos.count - 1); self.library = library
        self.placeholder = placeholder
        self.openingImage = placeholder
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The viewer in a navigation controller, ready to present. A system navigation bar holds Back and sound, so
    /// the system can move them into iPhone Duo's vertical bar. The viewer animates its own opening and closing.
    func presentable() -> UIViewController {
        let container = ViewerNavigationController(rootViewController: self)
        // Keeps the grid in place underneath, so it shows through as a photo is dragged down.
        container.modalPresentationStyle = .overFullScreen
        // Photos are shown on black in both system appearances, so the glass buttons, download ring and
        // status bar take their dark treatment too. The grid underneath keeps following the system.
        container.overrideUserInterfaceStyle = .dark
        // Over-full-screen presentations leave the status bar to the screen underneath unless they ask for it.
        container.modalPresentationCapturesStatusBarAppearance = true
        return container
    }

    /// `source` returns the view the current photo opens from and closes into, and the shadow under it, or `nil`
    /// to fade instead.
    func configureTransition(source: @escaping () -> (photo: UIView, shadow: UIView?)?) { self.source = source }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "photoViewer"
        backdrop.backgroundColor = .black
        view.addSubview(backdrop)
        backdrop.pin(to: view)
        // The photo uses the whole screen; the Back button floats over it, as in Photos.
        addChild(pager)
        view.addSubview(pager.view)
        pager.view.pin(to: view)
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self
        pager.setViewControllers([page(currentIndex)], direction: .forward, animated: false)
        view.addSubview(chrome)
        chrome.pin(to: view)
        back = UIBarButtonItem(image: UIImage(systemName: "chevron.left"),
                               primaryAction: UIAction { [weak self] _ in self?.close() })
        back.accessibilityLabel = "Back to photos"
        back.accessibilityIdentifier = "closePhoto"
        sound = UIBarButtonItem(image: UIImage(systemName: "speaker.slash.fill"),
                                primaryAction: UIAction { [weak self] _ in self?.toggleSound() })
        sound.accessibilityIdentifier = "videoSound"
        // Hidden until the photo has opened.
        back.isHidden = true
        sound.isHidden = true
        navigationItem.leftBarButtonItem = back
        navigationItem.rightBarButtonItem = sound
        // No bar background: only the glass buttons show over the photo.
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationController?.navigationBar.tintColor = .label
        chrome.addSubview(downloadProgress)
        NSLayoutConstraint.activate([
            downloadProgress.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            downloadProgress.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
        // Drag down anywhere, or in from the leading edge, to close.
        drag = UIPanGestureRecognizer(target: self, action: #selector(dragged))
        drag.maximumNumberOfTouches = 1
        drag.delegate = self
        view.addGestureRecognizer(drag)
        // Hidden until the opening animation brings them in.
        [backdrop, pager.view].forEach { $0.alpha = 0 }
        applyChromeAlpha()
        VideoSound.onVolumeUp = { [weak self] in self?.volumeWentUp() }
        photoChanged()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard laidOutSize != view.bounds.size else { return }
        let isFirst = laidOutSize == .zero
        laidOutSize = view.bounds.size
        // The neighbours are prepared at the size the pages ask for, so a new size prepares them again: once the
        // size has settled, since dragging an iPad window's edge passes through a new size on every frame.
        resizePreheat?.cancel()
        if isFirst { preheatNeighbours(); return }
        let preheat = DispatchWorkItem { [weak self] in self?.preheatNeighbours() }
        resizePreheat = preheat
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.resizeSettle, execute: preheat)
    }
    /// The size the viewer was last laid out at, or zero before its first layout.
    private var laidOutSize = CGSize.zero
    private var resizePreheat: DispatchWorkItem?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updateSound()
        if !hasOpened { hasOpened = true; open() }
        // So a hardware keyboard's keys reach `keyCommands`.
        becomeFirstResponder()
    }

    /// Shows or hides the bar buttons and status bar. A tap is a deliberate choice, so it also cancels any
    /// countdown: controls brought back over a video stay until tapped away again.
    private func toggleControls() {
        setControls(hidden: !controlsHidden)
    }

    /// The download ring stays either way, so loading is always visible.
    private func setControls(hidden: Bool) {
        autoHide?.cancel()
        autoHide = nil
        guard hidden != controlsHidden else { return }
        controlsHidden = hidden
        UIView.animate(withDuration: Motion.fade) {
            self.applyChromeAlpha()
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    /// The bar buttons are hidden one by one rather than with the bar, which
    /// `setNavigationBarHidden(_:animated:)` slides in and out of the top of the screen. The system fades a
    /// button in place as it's hidden or shown, wherever it draws it: the navigation bar, or iPhone Duo's
    /// vertical bar. The bar's own `alpha` can't be used for this, as UIKit sets it back.
    private func applyChromeAlpha() {
        chrome.alpha = chromeAlpha
        guard isViewLoaded else { return }
        if back.isHidden != barButtonsHidden { back.isHidden = barButtonsHidden }
        let soundHidden = barButtonsHidden || !currentPhoto.isVideo
        if sound.isHidden != soundHidden { sound.isHidden = soundHidden }
    }

    /// The bar buttons show only with the photo settled in place, and not while tapped away.
    private var barButtonsHidden: Bool { controlsHidden || chromeAlpha < 1 }

    /// Hides the bar buttons once, after a video has played for a few seconds, so it doesn't sit over the
    /// picture. Cancelled by tapping, moving to another photo or closing; changing the sound restarts it.
    /// Left alone under VoiceOver, where hidden buttons would be hard to find again.
    private func scheduleAutoHide() {
        autoHide?.cancel()
        guard !controlsHidden, !UIAccessibility.isVoiceOverRunning else { return }
        let hide = DispatchWorkItem { [weak self] in
            guard let self, !self.isClosing, self.currentPhoto.isVideo else { return }
            self.setControls(hidden: true)
        }
        autoHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoHideDelay, execute: hide)
    }
    private var autoHide: DispatchWorkItem?
    private static let autoHideDelay: TimeInterval = 3

    // MARK: Opening, dragging and closing

    /// Grows the photo out of its tile while the background fades in, then hands over to the pager.
    private func open() {
        let tile = source?()
        let sourceView = tile?.photo
        let image = openingImage ?? sourceView.flatMap(Self.image(in:))
        openingImage = nil
        guard !UIAccessibility.isReduceMotionEnabled, let sourceView, let image else {
            UIView.animate(withDuration: Motion.fade) { [self] in
                [backdrop, pager.view].forEach { $0.alpha = 1 }
                chromeAlpha = 1
            }
            return
        }
        view.isUserInteractionEnabled = false
        let flight = fly(image, from: sourceView.convert(sourceView.bounds, to: view), cornerRadius: sourceView.layer.cornerRadius)
        sourceView.alpha = 0
        let shadow = tile?.shadow
        shadow?.alpha = 0
        UIView.animate(springDuration: Motion.open, bounce: 0) { [self] in
            flight.frame = fittedFrame(for: image)
            flight.layer.cornerRadius = 0
            backdrop.alpha = 1
            chromeAlpha = 1
        } completion: { [self] _ in
            pager.view.alpha = 1
            flight.removeFromSuperview()
            self.flight = nil
            sourceView.alpha = 1
            shadow?.alpha = 1
            view.isUserInteractionEnabled = true
        }
    }

    /// Shrinks the photo back into its tile from wherever it is on screen, including mid-drag or zoomed in.
    private func close() {
        // Not while the photo is still flying out of its tile: Back and Escape work during that fraction of a
        // second, and closing then would run both animations at once.
        guard !isClosing, flight == nil else { return }
        isClosing = true
        view.isUserInteractionEnabled = false
        let page = currentPage
        let image = page?.displayedImage
        let tile = source?()
        let sourceView = tile?.photo
        guard !UIAccessibility.isReduceMotionEnabled, let page, let image, let sourceView else {
            UIView.animate(withDuration: Motion.fade, animations: {
                self.view.alpha = 0
                // The bar buttons belong to the navigation controller, not this view, so they're hidden with it.
                self.chromeAlpha = 0
            }) { _ in
                self.draggedSource?.alpha = 1
                self.draggedShadow?.alpha = 1
                self.finishClosing()
            }
            return
        }
        let flight = fly(image, from: page.imageFrame(in: view), cornerRadius: 0)
        pager.view.alpha = 0
        sourceView.alpha = 0
        let shadow = tile?.shadow
        shadow?.alpha = 0
        let target = sourceView.convert(sourceView.bounds, to: view)
        UIView.animate(springDuration: Motion.close, bounce: 0) { [self] in
            flight.frame = target
            flight.layer.cornerRadius = sourceView.layer.cornerRadius
            backdrop.alpha = 0
            chromeAlpha = 0
        } completion: { _ in
            // The copy now sits exactly over the tile, so showing the tile again is seamless.
            sourceView.alpha = 1
            shadow?.alpha = 1
            self.draggedSource?.alpha = 1
            self.draggedShadow?.alpha = 1
            self.finishClosing()
        }
        // The tile's shadow gathers under the photo over the second half of its flight, so it's there as the photo
        // lands, rather than appearing all at once afterwards.
        if let shadow {
            UIView.animate(withDuration: Motion.close / 2, delay: Motion.close / 2, options: [.curveEaseOut]) {
                shadow.alpha = 1
            }
        }
    }

    private func finishClosing() {
        let onClose = onClose
        dismiss(animated: false) { onClose?() }
    }

    /// Adds a copy of `image` at `frame`, cropped to fill it, to animate in place of the real photo.
    private func fly(_ image: UIImage, from frame: CGRect, cornerRadius: CGFloat) -> UIImageView {
        let flight = UIImageView(image: image)
        flight.contentMode = .scaleAspectFill
        flight.clipsToBounds = true
        flight.layer.cornerCurve = .continuous
        flight.layer.cornerRadius = cornerRadius
        flight.frame = frame
        view.insertSubview(flight, belowSubview: chrome)
        self.flight = flight
        return flight
    }

    /// Where the current photo sits once it fills the screen without cropping, as the pager shows it.
    private func fittedFrame(for image: UIImage) -> CGRect {
        let photo = currentPhoto
        let shape = photo.width > 0 && photo.height > 0 ? CGSize(width: photo.width, height: photo.height) : image.size
        return AVMakeRect(aspectRatio: shape, insideRect: view.bounds)
    }

    /// The image a source view is showing: a photo view's own, or the first one inside it, such as in a grid cell.
    private static func image(in view: UIView) -> UIImage? {
        if let photo = view as? PhotoImageView { return photo.imageView.image }
        return view.subviews.lazy.compactMap { image(in: $0) }.first
    }

    /// The photo follows the finger directly. The background fades over the first third of the screen's
    /// height, and the buttons over the first 30 points, so they're gone almost as soon as a drag starts.
    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        // Escape can close the viewer in the middle of a drag; the drag then leaves the closing animation alone.
        guard !isClosing else { return }
        let translation = gesture.translation(in: view)
        let distance = dragFromEdge ? abs(translation.x) : abs(translation.y)
        switch gesture.state {
        case .began, .changed:
            if gesture.state == .began {
                let tile = source?()
                draggedSource = tile?.photo
                draggedShadow = tile?.shadow
                draggedSource?.alpha = 0
                draggedShadow?.alpha = 0
            }
            pager.view.transform = CGAffineTransform(translationX: translation.x, y: translation.y)
            backdrop.alpha = 1 - min(distance / (view.bounds.height * 0.3), 1)
            chromeAlpha = 1 - min(distance / 30, 1)
        default:
            // Past 50 points down (or across, from the edge), letting go closes. Otherwise it settles back.
            let progress = dragFromEdge ? distance : translation.y
            if gesture.state == .ended && progress > 50 { close(); return }
            UIView.animate(springDuration: Motion.close, bounce: 0) { [self] in
                pager.view.transform = .identity
                backdrop.alpha = 1
                chromeAlpha = 1
            } completion: { [weak self] _ in
                guard let self, !self.isClosing, self.drag.state == .possible else { return }
                self.draggedSource?.alpha = 1
                self.draggedShadow?.alpha = 1
            }
        }
    }

    /// Only a downward drag, or a swipe in from the leading edge, starts closing. Sideways swipes turn
    /// the page, and nothing closes while the photo is zoomed in.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === drag else { return true }
        guard flight == nil, !isClosing, !turning, (currentPage?.zoomScale ?? 1) <= 1.01 else { return false }
        let velocity = drag.velocity(in: view)
        let location = drag.location(in: view)
        let startX = location.x - drag.translation(in: view).x
        let edgeZone: CGFloat = 30
        let isSideways = abs(velocity.x) > abs(velocity.y)
        dragFromEdge = isSideways && (view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? startX >= view.bounds.width - edgeZone && velocity.x < 0
            : startX <= edgeZone && velocity.x > 0)
        return dragFromEdge || velocity.y > abs(velocity.x)
    }

    /// The pager and the zoomable photo wait to see whether a drag is closing the viewer before they move.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === drag && otherGestureRecognizer is UIPanGestureRecognizer
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Back to the grid, where previews are always muted.
        VideoSound.route(.muted)
        library.stopPreheatingViewer()
    }

    /// Videos open muted. The choice carries across videos for as long as the app keeps running.
    private func toggleSound() {
        VideoSound.isOn.toggle()
        currentPage?.setMuted(!VideoSound.isOn)
        updateSound()
        // Using a bar button restarts a running countdown rather than hiding it from under the finger.
        if autoHide != nil { scheduleAutoHide() }
    }

    private func updateSound() {
        sound.isHidden = barButtonsHidden || !currentPhoto.isVideo
        sound.image = UIImage(systemName: VideoSound.isOn ? "speaker.3.fill" : "speaker.slash.fill")
        sound.accessibilityLabel = VideoSound.isOn ? "Mute" : "Unmute"
        VideoSound.route(!currentPhoto.isVideo ? .muted : VideoSound.isOn ? .audible : .mutedVideo)
    }

    /// Turning the volume up on a muted video unmutes it, as in Instagram. Only the sound button mutes it again,
    /// so the buttons come back for a moment if they were hidden: they show the sound is on, with mute in reach.
    private func volumeWentUp() {
        guard currentPhoto.isVideo, !VideoSound.isOn, !isClosing else { return }
        toggleSound()
        if controlsHidden {
            setControls(hidden: false)
            scheduleAutoHide()
        }
    }

    private func page(_ index: Int) -> PhotoDetailPage {
        let page = PhotoDetailPage(photo: photos[index], index: index, count: photos.count, library: library)
        if index == currentIndex { page.placeholder = placeholder; placeholder = nil }
        page.onNext = { [weak self] in self?.step(1) ?? false }
        page.onTap = { [weak self] in self?.toggleControls() }
        page.onVideoStarted = { [weak self, weak page] in
            guard let self, let page, page === self.currentPage else { return }
            self.scheduleAutoHide()
        }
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
        guard !turning, !isClosing, flight == nil, photos.indices.contains(next) else { return false }
        turning = true
        pager.setViewControllers([page(next)], direction: delta > 0 ? .forward : .reverse, animated: false)
        currentIndex = next
        turning = false
        photoChanged()
        return true
    }

    private func photoChanged() {
        autoHide?.cancel()
        autoHide = nil
        updateSound()
        downloadProgress.show(currentPage?.downloadProgress)
        preheatNeighbours()
        onPhotoChanged?(currentPhoto.id)
    }

    /// Prepares the two photos either side at the size the pages ask for, so swiping lands on a sharp one.
    private func preheatNeighbours() {
        // On mobile data, only what's opened downloads; neighbours load when swiped to.
        guard AutomaticDownloads.allowed else { library.stopPreheatingViewer(); return }
        // Before the first layout the size isn't known; `viewDidLayoutSubviews` asks again once it is.
        guard laidOutSize != .zero else { return }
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
    override func accessibilityPerformEscape() -> Bool { close(); return true }

    // With a hardware keyboard on iPad, the arrow keys move between photos and Escape closes the viewer, as in
    // Photos. Left and right swap in right-to-left languages, where the photos run the other way.
    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let commands = [
            UIKeyCommand(title: "Previous Photo", action: #selector(previousPhotoKey), input: UIKeyCommand.inputLeftArrow),
            UIKeyCommand(title: "Next Photo", action: #selector(nextPhotoKey), input: UIKeyCommand.inputRightArrow),
            UIKeyCommand(title: "Close", action: #selector(closeKey), input: UIKeyCommand.inputEscape),
        ]
        // Otherwise the system can take the arrow keys for moving keyboard focus.
        for command in commands { command.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    @objc private func previousPhotoKey() { _ = step(view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 1 : -1) }
    @objc private func nextPhotoKey() { _ = step(view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1) }
    @objc private func closeKey() { close() }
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
    /// A new image request waiting for a changing size to settle.
    private var resizeRequest: DispatchWorkItem?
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
    /// A single tap on the photo, which shows or hides the viewer's controls.
    var onTap: (() -> Void)?
    /// A video on this page has started playing on screen.
    var onVideoStarted: (() -> Void)?
    var onPrevious: (() -> Bool)?
    var zoomScale: CGFloat { scroll.zoomScale }

    init(photo: Photo, index: Int, count: Int, library: PhotoLibrary) {
        self.photo = photo; self.index = index; self.count = count; self.library = library
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Clear, so the grid shows around the photo while it's dragged. The viewer draws the background.
        view.backgroundColor = .clear
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.addSubview(photoView)
        photoView.backgroundColor = .clear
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
            if photo.isVideo { video.onStarted = { [weak self] in self?.onVideoStarted?() } }
            // Inside the zoomable photo, so the video zooms with it.
            photoView.addSubview(video)
            video.pin(to: photoView)
            self.video = video
        }
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(singleTapped))
        scroll.addGestureRecognizer(singleTap)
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
        let isFirst = requestedSize == .zero
        requestedSize = scroll.bounds.size
        scroll.setZoomScale(1, animated: false)
        // The zoomable view is exactly the photo's fitted size, not the whole screen, so pinching and panning
        // stay within the photo rather than reaching into the black bars around it. Insets centre it.
        let shape = photo.width > 0 && photo.height > 0 ? CGSize(width: photo.width, height: photo.height) : scroll.bounds.size
        let fitted = AVMakeRect(aspectRatio: shape, insideRect: scroll.bounds).size
        photoView.frame = CGRect(origin: .zero, size: CGSize(width: fitted.width.rounded(), height: fitted.height.rounded()))
        scroll.contentSize = photoView.frame.size
        centrePhoto()
        scroll.contentOffset = CGPoint(x: -scroll.contentInset.left, y: -scroll.contentInset.top)
        // The first image is asked for at once. After that the size is changing: turning the phone changes it
        // once, but dragging an iPad window's edge passes through a new size on every frame, so the request waits
        // for the size to settle rather than starting and cancelling a full-screen image each time.
        resizeRequest?.cancel()
        if isFirst { requestImage(); return }
        let request = DispatchWorkItem { [weak self] in self?.requestImage() }
        resizeRequest = request
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.resizeSettle, execute: request)
    }

    /// Asks for the photo at exactly the screen's pixels: smaller to download from iCloud than the extra detail
    /// zooming needs, which is fetched only when someone zooms in. The viewer preheats neighbours at this same size.
    private func requestImage() {
        let scale = traitCollection.displayScale
        requestedZoomDetail = false
        photoView.show(photo, library: library, size: CGSize(width: scroll.bounds.width * scale, height: scroll.bounds.height * scale),
                       fullSize: true, placeholder: placeholder, progress: { [weak self] progress in self?.imageProgress = progress })
        placeholder = nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centrePhoto() }

    /// Keeps the photo centred while it's smaller than the screen in either direction, such as a wide photo's
    /// height before it's zoomed in far enough to fill it.
    private func centrePhoto() {
        let horizontal = max(0, (scroll.bounds.width - scroll.contentSize.width) / 2)
        let vertical = max(0, (scroll.bounds.height - scroll.contentSize.height) / 2)
        scroll.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    /// Fetches the extra detail as soon as a pinch starts, so the photo sharpens while it's held enlarged.
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        guard !requestedZoomDetail else { return }
        resizeRequest?.cancel()
        requestedZoomDetail = true
        let pixels = traitCollection.displayScale * 3
        photoView.show(photo, library: library, size: CGSize(width: scroll.bounds.width * pixels, height: scroll.bounds.height * pixels),
                       fullSize: true, progress: { [weak self] progress in self?.imageProgress = progress })
    }

    /// Pinching enlarges the photo only while it's held: letting go springs it back to the whole photo, so a
    /// photo or video never stays zoomed in.
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard scale != 1 else { return }
        if UIAccessibility.isReduceMotionEnabled { scroll.setZoomScale(1, animated: false); return }
        UIView.animate(springDuration: 0.28, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.scroll.zoomScale = 1
        }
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
        // The extra detail fetched for zooming is several times the size of the screen's own image. The pager
        // keeps this page for swiping back to, so it returns to the screen-sized one.
        if requestedZoomDetail { requestImage() }
    }

    /// The image on screen, for the viewer's closing animation.
    var displayedImage: UIImage? { photoView.imageView.image }

    /// Where the photo's pixels are on screen, allowing for zoom and any drag, in `target`'s coordinates.
    func imageFrame(in target: UIView) -> CGRect {
        let shape = photoView.imageView.image?.size ?? photoView.bounds.size
        return photoView.convert(AVMakeRect(aspectRatio: shape, insideRect: photoView.bounds), to: target)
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

    @objc private func singleTapped() { onTap?() }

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
        backgroundColor = .secondarySystemBackground.withAlphaComponent(0.9)
        for shape in [track, fill] {
            shape.fillColor = nil
            shape.lineWidth = 2.5
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        fill.strokeEnd = 0
        updateRingColors()
        // Layers take fixed colours, so they need resolving again when light or dark mode changes.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.updateRingColors() }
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

    private func updateRingColors() {
        let ink = UIColor.label.resolvedColor(with: traitCollection)
        track.strokeColor = ink.withAlphaComponent(0.25).cgColor
        fill.strokeColor = ink.cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        // Starts at twelve o'clock and fills clockwise.
        let ring = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: 9,
                                startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        track.path = ring
        fill.path = ring
    }

    /// How long a download has to run before the ring appears, so a photo that arrives quickly never flashes it.
    private static let appearDelay: TimeInterval = 0.4
    private var pendingAppear: DispatchWorkItem?

    /// Shows a download's progress from 0 to 1, or fades out with `nil`.
    func show(_ progress: Double?) {
        guard let progress else {
            pendingAppear?.cancel()
            pendingAppear = nil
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
        // A sliver from the start, so a download that has only just begun still reads as a ring.
        fill.strokeEnd = max(0.04, min(progress, 1))
        accessibilityValue = progress.formatted(.percent.precision(.fractionLength(0)))
        // Already showing, or fading in: the new progress is enough.
        guard alpha == 0 else { return }
        // PhotoKit reports progress for media already on the device too: 0 while it prepares a video, 1 for a
        // photo it already has. Only a download that's actually moving brings the ring in.
        guard progress > 0, progress < 1, pendingAppear == nil else { return }
        let appear = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingAppear = nil
            self.accessibilityElementsHidden = false
            UIView.animate(withDuration: 0.2) { self.alpha = 1 }
        }
        pendingAppear = appear
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.appearDelay, execute: appear)
    }
}

/// A full-screen layer for controls that only takes touches on the controls themselves, so drags,
/// swipes and pinches anywhere else reach the photo underneath.
private final class PassthroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// Presents the viewer with a system navigation bar for its Back and sound buttons. The status bar follows the
/// viewer, which hides it along with the buttons.
private final class ViewerNavigationController: UINavigationController {
    override var childForStatusBarHidden: UIViewController? { topViewController }
    override var childForStatusBarStyle: UIViewController? { topViewController }
}
