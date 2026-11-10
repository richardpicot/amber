import Photos
import UIKit

final class LibraryViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    private enum Item {
        case photo(Photo), period(PhotoGroup), book(PhotoGroup, Int)
        var photo: Photo? {
            switch self { case .photo(let photo): return photo; case .period(let group), .book(let group, _): return group.photos.first }
        }
    }
    private struct Section { let title: String; let items: [Item] }
    private let library: PhotoLibrary
    private let layout = UICollectionViewFlowLayout()
    /// All photos uses a two-column masonry grid; years, months and the bookshelf use the flow layout.
    private let masonry = MasonryLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var permission: PermissionViewController?
    private var sections: [Section] = []
    private var scale: Timescale = .all
    private var books = false
    /// Photo books are switched off in the UI until they're ready. The bookshelf, cover and page code stays
    /// in place; setting this to `true` brings back the Photo library / Photo books choice in the menu.
    private static let showsPhotoBooks = false
    private var lastIDs: [String] = []
    private var observer: NSObjectProtocol?
    private var autoplayObserver: NSObjectProtocol?
    private var menuButton: UIBarButtonItem!
    private var pinchAnchor: String?
    /// The tile being pressed and held, which plays whatever the motion previews setting.
    private var heldPath: IndexPath?
    /// A tap felt when a press and hold starts a video or Live Photo, as in Photos.
    private lazy var holdFeedback = UIImpactFeedbackGenerator(style: .medium, view: collection)
    private var lastWidth: CGFloat = 0
    private var timelinePhotos: [Photo] = []
    private var scrollToTopOnLayout = false
    /// The person's own on/off choice for motion previews, or `nil` until they make one.
    private var motionPreviewsChoice = UserDefaults.standard.object(forKey: LibraryViewController.motionPreviewsKey) as? Bool
    private static let motionPreviewsKey = "motionPreviews"
    /// Videos and Live Photos play silently in the grid as they scroll into view. Until the person chooses,
    /// this follows Settings › Accessibility › Motion › Auto-Play Video Previews, including later changes to it.
    private var motionPreviews: Bool { motionPreviewsChoice ?? UIAccessibility.isVideoAutoplayEnabled }
    /// A safety limit on previews playing at once, to spare battery and decoding work. A phone screen
    /// rarely shows more than this many videos at a time.
    private static let maxMotionPreviews = 4
    private lazy var header = PhotoLibraryHeader(scrollView: collection)
    private var isPhotoMode: Bool { !books && permission == nil && library.canBrowse && !library.photos.isEmpty }
    /// White over the header's dark wash once photos scroll under it; otherwise it follows the system.
    override var preferredStatusBarStyle: UIStatusBarStyle { isPhotoMode && header.isOverContent ? .lightContent : .default }

    init(library: PhotoLibrary) { self.library = library; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { [observer, autoplayObserver].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Flipbook"
        view.backgroundColor = Palette.paper
        navigationItem.backButtonTitle = "Library"
        collection.backgroundColor = Palette.paper
        collection.alwaysBounceVertical = true
        collection.showsVerticalScrollIndicator = false
        collection.dataSource = self
        collection.delegate = self
        collection.prefetchDataSource = self
        collection.contentInset.bottom = 28
        collection.accessibilityIdentifier = "photoLibrary"
        collection.register(PhotoCell.self, forCellWithReuseIdentifier: "photo")
        collection.register(PeriodCell.self, forCellWithReuseIdentifier: "period")
        collection.register(BookCell.self, forCellWithReuseIdentifier: "book")
        collection.register(LibraryHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "header")
        view.addSubview(collection)
        collection.pin(to: view)
        collection.topEdgeEffect.style = .soft
        masonry.heightRatio = { [weak self] path in
            guard let self, let photo = self.sections[path.section].items[path.item].photo else { return 1 }
            return MasonryLayout.tileRatio(width: photo.width, height: photo.height, id: photo.id)
        }
        view.addSubview(header)
        header.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        header.isHidden = true
        collection.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        collection.addGestureRecognizer(hold)
        menuButton = UIBarButtonItem(image: UIImage(systemName: "ellipsis", withConfiguration: Palette.symbol), menu: nil)
        menuButton.accessibilityLabel = "View options"
        menuButton.accessibilityIdentifier = "viewOptions"
        navigationItem.rightBarButtonItem = menuButton
        observer = NotificationCenter.default.addObserver(forName: PhotoLibrary.didChange, object: library, queue: .main) { [weak self] _ in self?.libraryChanged() }
        // Auto-Play Video Previews sets the default, so follow it while the person hasn't chosen in the app.
        autoplayObserver = NotificationCenter.default.addObserver(forName: UIAccessibility.videoAutoplayStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateMenu()
            self?.updateMotionPreviews()
        }
        libraryChanged()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateChromeStyle()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updateMotionPreviews()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopMotionPreviews()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if lastWidth != collection.bounds.width {
            lastWidth = collection.bounds.width
            collection.collectionViewLayout.invalidateLayout()
        }
        if isPhotoMode {
            // The grid starts below the header and scrolls up behind it, into the soft scroll edge.
            let insets = UIEdgeInsets(top: header.frame.maxY, left: 0, bottom: view.safeAreaInsets.bottom + 8, right: 0)
            if collection.contentInset != insets { collection.contentInset = insets }
        }
        if scrollToTopOnLayout && collection.bounds.width > 0 && !sections.isEmpty {
            scrollToTopOnLayout = false
            collection.layoutIfNeeded()
            collection.setContentOffset(CGPoint(x: 0, y: -collection.adjustedContentInset.top), animated: false)
        }
    }

    private func libraryChanged() {
        let ids = library.photos.map(\.id)
        let changed = ids != lastIDs
        if !library.canBrowse || (changed && !library.isLoading) {
            // Access may have been revoked or the visible asset removed while browsing.
            navigationController?.dismiss(animated: false)
            navigationController?.popToRootViewController(animated: false)
        }
        lastIDs = ids
        let needsPermission = !library.canBrowse || library.photos.isEmpty
        collection.isHidden = needsPermission
        menuButton.isHidden = needsPermission
        if needsPermission {
            if permission == nil {
                let controller = PermissionViewController(library: library)
                addChild(controller)
                view.addSubview(controller.view)
                controller.view.pin(to: view)
                controller.didMove(toParent: self)
                permission = controller
            }
            permission?.update()
            updateChromeStyle()
        } else {
            permission?.willMove(toParent: nil)
            permission?.view.removeFromSuperview()
            permission?.removeFromParent()
            permission = nil
            // Albums can change without the visible photos changing, so the menu always refreshes.
            if changed || sections.isEmpty { rebuild() } else { updateMenu(); updateHeader() }
        }
    }

    private func rebuild(anchor: String? = nil) {
        // Newest first, as in Instagram or Substack: the grid opens on the latest photos at the top.
        timelinePhotos = library.photos
        let years = PhotoGrouping.groups(timelinePhotos, by: .year)
        if books {
            sections = [Section(title: "", items: years.enumerated().map { .book($0.element, $0.offset) })]
        } else {
            switch scale {
            case .all:
                sections = [Section(title: "", items: timelinePhotos.map(Item.photo))]
            case .months:
                sections = years.map { year in Section(title: year.title, items: PhotoGrouping.groups(year.photos, by: .month).map(Item.period)) }
            case .years:
                sections = [Section(title: "", items: years.map(Item.period))]
            }
        }
        library.stopCaching()
        updateChromeStyle()
        let target: UICollectionViewLayout = !books && scale == .all ? masonry : layout
        if collection.collectionViewLayout !== target { collection.setCollectionViewLayout(target, animated: false) }
        collection.reloadData()
        collection.collectionViewLayout.invalidateLayout()
        collection.layoutIfNeeded()
        if let anchor, path(for: anchor) != nil { reveal(anchor) }
        else { scrollToTopOnLayout = true }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        updateHeader()
        updateMenu()
        updateMotionPreviews()
    }

    /// Photo mode swaps the navigation bar for `PhotoLibraryHeader` over a plain grid, like iOS Photos.
    /// The bookshelf and permission screens keep the paper-coloured navigation bar from `SceneDelegate`.
    private func updateChromeStyle() {
        let photoMode = isPhotoMode
        header.isHidden = !photoMode
        navigationController?.setNavigationBarHidden(photoMode, animated: false)
        // As in Photos, the grid follows the system appearance: white in light mode, black in dark mode.
        // The header and status bar switch to a dark style while photos are scrolled under the header.
        let background = photoMode ? UIColor.systemBackground : Palette.paper
        collection.backgroundColor = background
        view.backgroundColor = background
        collection.contentInsetAdjustmentBehavior = photoMode ? .never : .automatic
        if !photoMode { collection.contentInset = .init(top: 0, left: 0, bottom: 28, right: 0) }
        updateHeaderStyle(animated: false)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func leadingVisiblePath() -> IndexPath? {
        let visibleTop = collection.contentOffset.y + collection.adjustedContentInset.top
        return collection.indexPathsForVisibleItems.sorted().first { path in
            guard let frame = collection.layoutAttributesForItem(at: path)?.frame else { return false }
            return frame.midY >= visibleTop
        } ?? collection.indexPathsForVisibleItems.sorted().last
    }

    /// The header names what's being browsed: "Library", or the selected album.
    private func updateHeader() {
        header.showAlbum(library.selectedAlbum?.title ?? "Library")
    }

    private func updateMenu() {
        let browse = UIMenu(options: .displayInline, children: [
            UIAction(title: "Photo library", image: UIImage(systemName: "square.grid.3x3"), state: books ? .off : .on) { [weak self] _ in
                guard let self else { return }; self.books = false; self.rebuild()
            },
            UIAction(title: "Photo books", image: UIImage(systemName: "books.vertical"), state: books ? .on : .off) { [weak self] _ in
                guard let self else { return }; self.books = true; self.rebuild()
            }
        ])
        let timescales = UIMenu(title: "Show", options: .displayInline, children: Timescale.allCases.map { level in
            UIAction(title: level.title, state: !books && scale == level ? .on : .off) { [weak self] _ in
                guard let self else { return }
                let anchor = self.visibleAnchor()
                self.books = false
                self.scale = level
                self.rebuild(anchor: anchor)
            }
        })
        var children: [UIMenuElement] = Self.showsPhotoBooks ? [browse] : []
        // What's shown: the album, and whether screenshots are included. Applies to photo books too.
        children.append(UIMenu(options: .displayInline, children: [albumMenu(), screenCaptureToggle()].compactMap { $0 }))
        if !books { children.append(timescales); children.append(motionMenu()) }
        menuButton.menu = UIMenu(title: "Browse your memories", children: children)
        header.menuButton.menu = menuButton.menu
    }

    /// The motion previews switch. Its starting state comes from Auto-Play Video Previews; once the person
    /// flips it, their choice is saved and wins over the system setting.
    private func motionMenu() -> UIMenu {
        let toggle = UIAction(title: "Motion previews", subtitle: "Videos and Live Photos play as you scroll",
                              image: UIImage(systemName: "livephoto"), state: motionPreviews ? .on : .off) { [weak self] _ in
            guard let self else { return }
            let choice = !self.motionPreviews
            self.motionPreviewsChoice = choice
            UserDefaults.standard.set(choice, forKey: Self.motionPreviewsKey)
            self.updateMenu()
            self.updateMotionPreviews()
        }
        return UIMenu(options: .displayInline, children: [toggle])
    }

    /// Plays videos and Live Photos while any part of them is on screen, and stops them once they've left.
    /// A preview that's playing keeps playing until its tile scrolls away, so previews don't flicker on
    /// and off mid-scroll. New previews start nearest the middle of the screen first, up to a limit.
    /// Runs on every scroll, so it only looks at the handful of cells on screen.
    private func updateMotionPreviews() {
        let enabled = motionPreviews && isPhotoMode && scale == .all
            && view.window != nil && presentedViewController == nil
        let viewport = collection.bounds
        var waiting: [(cell: PhotoCell, photo: Photo, distance: CGFloat)] = []
        var playing = 0
        for path in collection.indexPathsForVisibleItems {
            guard let cell = collection.cellForItem(at: path) as? PhotoCell else { continue }
            // A held tile keeps playing until the finger lifts, even with motion previews off.
            if path == heldPath { if cell.motion.isPlaying { playing += 1 }; continue }
            guard enabled, sections.indices.contains(path.section), sections[path.section].items.indices.contains(path.item),
                  case .photo(let photo) = sections[path.section].items[path.item], photo.hasMotion,
                  cell.frame.intersects(viewport) else { cell.motion.stop(); continue }
            if cell.motion.isPlaying { playing += 1 }
            else { waiting.append((cell, photo, abs(cell.frame.midY - viewport.midY))) }
        }
        for next in waiting.sorted(by: { $0.distance < $1.distance }).prefix(max(0, Self.maxMotionPreviews - playing)) {
            next.cell.motion.play(next.photo, library: library)
        }
    }

    private func stopMotionPreviews() {
        for case let cell as PhotoCell in collection.visibleCells { cell.motion.stop() }
    }

    /// Hides screenshots and screen recordings from the grid, photo books and album list.
    private func screenCaptureToggle() -> UIAction {
        UIAction(title: "Hide screenshots", subtitle: "Includes screen recordings", image: UIImage(systemName: "camera.viewfinder"),
                 state: library.excludesScreenCaptures ? .on : .off) { [weak self] _ in
            guard let self else { return }
            self.library.excludeScreenCaptures(!self.library.excludesScreenCaptures)
        }
    }

    /// Lets the person choose which album the grid and photo books show. Hidden when there are no albums.
    private func albumMenu() -> UIMenu? {
        guard !library.albums.isEmpty else { return nil }
        let selected = library.selectedAlbum
        let wholeLibrary = UIAction(title: "Library", image: UIImage(systemName: "photo.on.rectangle"),
                                    state: selected == nil ? .on : .off) { [weak self] _ in self?.library.selectAlbum(nil) }
        let albums = library.albums.map { album in
            UIAction(title: album.title, image: UIImage(systemName: "rectangle.stack"),
                     state: album == selected ? .on : .off) { [weak self] _ in self?.library.selectAlbum(album) }
        }
        return UIMenu(title: "Album", subtitle: selected?.title ?? "Library", image: UIImage(systemName: "rectangle.stack"),
                      children: [UIMenu(options: .displayInline, children: [wholeLibrary]),
                                 UIMenu(options: .displayInline, children: albums)])
    }

    private func visibleAnchor() -> String? {
        guard let path = leadingVisiblePath() else { return nil }
        return sections[path.section].items[path.item].photo?.id
    }

    /// The video or Live Photo at a point in the grid, if there is one there.
    private func motionItem(at point: CGPoint) -> (path: IndexPath, photo: Photo)? {
        guard let path = collection.indexPathForItem(at: point), sections.indices.contains(path.section),
              sections[path.section].items.indices.contains(path.item),
              case .photo(let photo) = sections[path.section].items[path.item], photo.hasMotion else { return nil }
        return (path, photo)
    }

    /// Press and hold only engages on videos and Live Photos, so holding a still photo still opens it on release.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer is UILongPressGestureRecognizer else { return true }
        return motionItem(at: gestureRecognizer.location(in: collection)) != nil
    }

    /// Warms up the haptic engine as a finger lands on a video or Live Photo, so the tap is felt the
    /// moment the press and hold starts playback rather than a beat later.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer, motionItem(at: touch.location(in: collection)) != nil {
            holdFeedback.prepare()
        }
        return true
    }

    /// Press and hold a video or Live Photo to play it, as in Photos, whether or not motion previews are on.
    /// When the finger lifts, the motion previews setting decides whether it carries on playing.
    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard let item = motionItem(at: gesture.location(in: collection)),
                  let cell = collection.cellForItem(at: item.path) as? PhotoCell else { return }
            heldPath = item.path
            holdFeedback.impactOccurred(at: gesture.location(in: collection))
            cell.motion.play(item.photo, library: library)
        case .ended, .cancelled, .failed:
            heldPath = nil
            updateMotionPreviews()
        default:
            break
        }
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        guard !books else { return }
        if gesture.state == .began {
            let point = gesture.location(in: collection)
            if let path = collection.indexPathForItem(at: point) { pinchAnchor = sections[path.section].items[path.item].photo?.id }
            else { pinchAnchor = visibleAnchor() }
        }
        guard gesture.state == .changed else { return }
        let next: Timescale?
        if gesture.scale > 1.3 { next = Timescale(rawValue: min(scale.rawValue + 1, 2)) }
        else if gesture.scale < 0.75 { next = Timescale(rawValue: max(scale.rawValue - 1, 0)) }
        else { return }
        guard let next, next != scale else { return }
        scale = next
        rebuild(anchor: pinchAnchor)
        gesture.scale = 1
        if !UIAccessibility.isReduceMotionEnabled { UISelectionFeedbackGenerator().selectionChanged() }
    }

    private func path(for id: String) -> IndexPath? {
        for (section, group) in sections.enumerated() {
            for (item, entry) in group.items.enumerated() {
                switch entry {
                case .photo(let photo) where photo.id == id: return IndexPath(item: item, section: section)
                case .period(let period) where period.photos.contains(where: { $0.id == id }): return IndexPath(item: item, section: section)
                case .book(let book, _) where book.photos.contains(where: { $0.id == id }): return IndexPath(item: item, section: section)
                default: continue
                }
            }
        }
        return nil
    }

    private func reveal(_ id: String) {
        guard let path = path(for: id) else { return }
        let frame = collection.layoutAttributesForItem(at: path)?.frame ?? .zero
        let unobscuredTop = collection.contentOffset.y + collection.adjustedContentInset.top
        if !collection.indexPathsForVisibleItems.contains(path) || frame.maxY <= unobscuredTop {
            collection.scrollToItem(at: path, at: .centeredVertically, animated: false)
            collection.layoutIfNeeded()
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        switch sections[indexPath.section].items[indexPath.item] {
        case .photo(let photo):
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "photo", for: indexPath) as! PhotoCell
            let size = collectionView.collectionViewLayout.layoutAttributesForItem(at: indexPath)?.size ?? CGSize(width: 200, height: 200)
            let scale = view.window?.screen.scale ?? 3
            cell.photoView.show(photo, library: library, size: CGSize(width: size.width * scale, height: size.height * scale))
            cell.showBadge(for: photo)
            cell.accessibilityLabel = photo.accessibleTitle
            cell.accessibilityIdentifier = "photo-\(indexPath.section)-\(indexPath.item)"
            return cell
        case .period(let group):
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "period", for: indexPath) as! PeriodCell
            cell.configure(group, library: library, months: scale == .months)
            cell.accessibilityIdentifier = "period-\(indexPath.section)-\(indexPath.item)"
            return cell
        case .book(let group, let index):
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "book", for: indexPath) as! BookCell
            cell.configure(group, index: index, library: library)
            cell.accessibilityIdentifier = "book-\(indexPath.item)"
            return cell
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        switch sections[indexPath.section].items[indexPath.item] {
        case .period(let group):
            scale = scale == .years ? .months : .all
            rebuild(anchor: group.photos.first?.id)
        case .photo(let photo):
            // The tile's thumbnail is already loaded and sharper than PhotoKit's quick first image.
            let thumbnail = (collectionView.cellForItem(at: indexPath) as? PhotoCell)?.photoView.imageView.image
            let viewer = PhotoViewerController(photos: timelinePhotos, selectedID: photo.id, library: library, placeholder: thumbnail)
            viewer.onPhotoChanged = { [weak self] id in self?.reveal(id) }
            viewer.onClose = { [weak self] in self?.updateMotionPreviews() }
            // The whole tile, so its play or Live Photo badge hides along with the photo.
            viewer.configureTransition { [weak self, weak viewer] in
                guard let self, let id = viewer?.currentPhoto.id, let path = self.path(for: id) else { return nil }
                self.reveal(id)
                return (self.collection.cellForItem(at: path) as? PhotoCell)?.contentView
            }
            // The viewer animates its own opening, out of the tile.
            present(viewer, animated: false)
            stopMotionPreviews()
        case .book(let group, let index):
            let reader = BookViewController(group: group, colorIndex: index, library: library)
            if !UIAccessibility.isReduceMotionEnabled {
                let options = UIViewController.Transition.ZoomOptions()
                options.alignmentRectProvider = { [weak reader] _ in reader?.bookFrame }
                reader.preferredTransition = .zoom(options: options) { [weak self] _ in
                    (self?.collection.cellForItem(at: indexPath) as? BookCell)?.cover
                }
            }
            navigationController?.pushViewController(reader, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateMotionPreviews()
        updateHeaderStyle(animated: true)
    }

    /// The header turns dark as soon as photos start passing under it, and back as they leave.
    private func updateHeaderStyle(animated: Bool) {
        let overContent = isPhotoMode && collection.contentOffset.y > -collection.adjustedContentInset.top + 1
        guard overContent != header.isOverContent else { return }
        header.setOverContent(overContent, animated: animated)
        if animated { UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() } }
        else { setNeedsStatusBarAppearanceUpdate() }
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? PhotoCell)?.motion.stop()
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "header", for: indexPath) as! LibraryHeader
        let first = indexPath.section == 0
        header.heading.isHidden = !books || !first
        header.subtitle.isHidden = !books || !first
        header.heading.text = books ? "The bookshelf" : "Your photos"
        let count = library.photos.count.formatted()
        header.subtitle.text = books ? "A little life, one year at a time." : "\(count) memories. Free to explore."
        if library.authorization == .limited && !books { header.subtitle.text = "\(count) selected photos. Free to explore." }
        header.section.text = sections[indexPath.section].title
        header.section.isHidden = sections[indexPath.section].title.isEmpty
        return header
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = collectionView.bounds.width
        if books {
            let columns: CGFloat = width > 650 ? 3 : 2
            let itemWidth = floor((width - 44 - (columns - 1) * 24) / columns)
            return CGSize(width: itemWidth, height: itemWidth * 1.5 + 52)
        }
        // Years and months. All photos uses `MasonryLayout` instead of these flow layout sizes.
        let columns: CGFloat = width > 650 ? 3 : 2
        let itemWidth = floor((width - 32 - (columns - 1) * 12) / columns)
        return CGSize(width: itemWidth, height: itemWidth * (scale == .years ? 1.3 : 1.12))
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        let side: CGFloat = books ? 22 : 16
        return .init(top: 0, left: side, bottom: books ? 24 : 12, right: side)
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { books ? 30 : 12 }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { books ? 24 : 12 }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        let factor = min(traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1.5 : 1, 1.5)
        if !books { return .zero }
        return CGSize(width: collectionView.bounds.width, height: (section == 0 ? (sections[section].title.isEmpty ? 124 : 158) : 60) * factor)
    }
    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        library.preheat(indexPaths.compactMap { sections[$0.section].items[$0.item].photo }, size: CGSize(width: 420, height: 420))
    }
    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        library.preheat(indexPaths.compactMap { path in
            guard sections.indices.contains(path.section), sections[path.section].items.indices.contains(path.item) else { return nil }
            return sections[path.section].items[path.item].photo
        }, size: CGSize(width: 420, height: 420), stop: true)
    }
}
