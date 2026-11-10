import UIKit

final class BookViewController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private let group: PhotoGroup
    private let pages: [[Photo]]
    private let colorIndex: Int
    private let library: PhotoLibrary
    private let pager: UIPageViewController
    private let canvas = UIView()
    private let pageLabel = label(font: .preferredFont(forTextStyle: .subheadline), color: Palette.secondary)
    private let hint = label(font: .preferredFont(forTextStyle: .caption1), color: Palette.secondary)
    private var previous: UIButton!
    private var nextButton: UIButton!
    private var turning = false
    private var currentIndex: Int { (pager.viewControllers?.first as? BookPageController)?.index ?? 0 }
    var bookFrame: CGRect { canvas.frame }

    init(group: PhotoGroup, colorIndex: Int, library: PhotoLibrary) {
        self.group = group; self.pages = PhotoGrouping.bookPages(group.photos); self.colorIndex = colorIndex; self.library = library
        pager = UIPageViewController(transitionStyle: UIAccessibility.isReduceMotionEnabled ? .scroll : .pageCurl, navigationOrientation: .horizontal, options: [.spineLocation: UIPageViewController.SpineLocation.min.rawValue])
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = group.title
        view.backgroundColor = Palette.paper
        navigationItem.largeTitleDisplayMode = .never
        view.addSubview(canvas)
        canvas.layer.shadowColor = UIColor.black.cgColor
        canvas.layer.shadowOpacity = 0.16
        canvas.layer.shadowRadius = 20
        canvas.layer.shadowOffset = CGSize(width: 0, height: 8)
        addChild(pager)
        canvas.addSubview(pager.view)
        pager.view.pin(to: canvas)
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self
        pager.isDoubleSided = false
        pager.setViewControllers([page(0)], direction: .forward, animated: false)
        previous = circleButton(symbol: "chevron.left", title: "Previous page") { [weak self] in self?.turn(-1) }
        nextButton = circleButton(symbol: "chevron.right", title: "Next page") { [weak self] in self?.turn(1) }
        nextButton.accessibilityIdentifier = "nextPage"
        previous.accessibilityIdentifier = "previousPage"
        pageLabel.textAlignment = .center
        pageLabel.accessibilityIdentifier = "bookPageCount"
        hint.textAlignment = .center
        [previous!, nextButton!, pageLabel, hint].forEach { view.addSubview($0) }
        updateFooter()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.bounds.inset(by: view.safeAreaInsets)
        let availableHeight = max(160, safe.height - 132)
        let width = min(safe.width - 40, availableHeight * 0.7, 620)
        let height = width / 0.7
        canvas.frame = CGRect(x: (view.bounds.width - width) / 2, y: safe.minY + max(18, (availableHeight - height) / 2), width: width, height: height)
        let y = canvas.frame.maxY + 22
        previous.frame = CGRect(x: max(20, canvas.frame.minX), y: y, width: 48, height: 48)
        nextButton.frame = CGRect(x: min(view.bounds.width - 68, canvas.frame.maxX - 48), y: y, width: 48, height: 48)
        pageLabel.frame = CGRect(x: previous.frame.maxX + 4, y: y, width: nextButton.frame.minX - previous.frame.maxX - 8, height: 48)
        hint.frame = CGRect(x: 24, y: y + 56, width: view.bounds.width - 48, height: 34)
        canvas.layer.shadowPath = UIBezierPath(rect: canvas.bounds).cgPath
    }

    private func page(_ index: Int) -> BookPageController {
        let controller = BookPageController(index: index, group: group, photos: index == 0 ? [] : pages[index - 1], colorIndex: colorIndex, library: library)
        controller.onOpen = { [weak self] in self?.turn(1) }
        controller.onPhoto = { [weak self] photo in self?.open(photo) }
        return controller
    }

    private func turn(_ delta: Int) {
        let target = currentIndex + delta
        guard !turning, target >= 0, target <= pages.count else { return }
        turning = true
        pager.setViewControllers([page(target)], direction: delta > 0 ? .forward : .reverse, animated: !UIAccessibility.isReduceMotionEnabled) { [weak self] _ in
            self?.turning = false
            self?.updateFooter()
        }
        updateFooter()
    }

    private func updateFooter() {
        pageLabel.text = currentIndex == 0 ? "\(group.title) · \(pages.count) pages" : "\(currentIndex) of \(pages.count)"
        hint.text = currentIndex == 0 ? "Open a year of memories." : "Swipe to turn. Tap a photo to explore."
        previous.isEnabled = !turning && currentIndex > 0
        nextButton.isEnabled = !turning && currentIndex < pages.count
    }

    private func open(_ photo: Photo) {
        guard !turning else { return }
        let viewer = PhotoViewerController(photos: pages.flatMap { $0 }, selectedID: photo.id, library: library)
        viewer.onPhotoChanged = { [weak self] id in
            guard let self, let pageIndex = self.pages.firstIndex(where: { $0.contains(where: { $0.id == id }) }) else { return }
            if self.currentIndex != pageIndex + 1 {
                self.pager.setViewControllers([self.page(pageIndex + 1)], direction: .forward, animated: false)
                self.pager.view.layoutIfNeeded()
                self.updateFooter()
            }
        }
        viewer.configureTransition { [weak self, weak viewer] in
            guard let self, let viewer else { return nil }
            return (self.pager.viewControllers?.first as? BookPageController)?.source(for: viewer.currentPhoto.id)
        }
        // The viewer animates its own opening, out of the photo on the page.
        present(viewer, animated: false)
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let current = viewController as? BookPageController, current.index > 0 else { return nil }
        return page(current.index - 1)
    }
    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let current = viewController as? BookPageController, current.index < pages.count else { return nil }
        return page(current.index + 1)
    }
    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) { turning = true; updateFooter() }
    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) { turning = false; updateFooter() }
}
