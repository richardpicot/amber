import Photos
import UIKit

final class LibraryViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDataSourcePrefetching {
    private enum Item {
        case photo(Photo), period(PhotoGroup), book(PhotoGroup, Int)
        var photo: Photo? {
            switch self { case .photo(let photo): return photo; case .period(let group), .book(let group, _): return group.photos.first }
        }
    }
    private struct Section { let title: String; let items: [Item] }
    private let library: PhotoLibrary
    private let layout = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var permission: PermissionViewController?
    private var sections: [Section] = []
    private var scale: Timescale = .all
    private var books = false
    private var lastIDs: [String] = []
    private var observer: NSObjectProtocol?
    private var menuButton: UIBarButtonItem!
    private var pinchAnchor: String?
    private var lastWidth: CGFloat = 0
    private var timelinePhotos: [Photo] = []
    private var scrollToLatestOnLayout = false
    private lazy var header = PhotoLibraryHeader(scrollView: collection)
    private var isPhotoMode: Bool { !books && permission == nil && library.canBrowse && !library.photos.isEmpty }
    override var preferredStatusBarStyle: UIStatusBarStyle { isPhotoMode ? .lightContent : .default }

    init(library: PhotoLibrary) { self.library = library; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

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
        view.addSubview(header)
        header.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        header.isHidden = true
        collection.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        menuButton = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: nil)
        menuButton.accessibilityLabel = "View options"
        menuButton.accessibilityIdentifier = "viewOptions"
        navigationItem.rightBarButtonItem = menuButton
        observer = NotificationCenter.default.addObserver(forName: PhotoLibrary.didChange, object: library, queue: .main) { [weak self] _ in self?.libraryChanged() }
        libraryChanged()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateChromeStyle()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if lastWidth != collection.bounds.width {
            lastWidth = collection.bounds.width
            layout.invalidateLayout()
        }
        if isPhotoMode {
            // The grid starts below the header and scrolls up behind it, into the soft scroll edge.
            let insets = UIEdgeInsets(top: header.frame.maxY, left: 0, bottom: view.safeAreaInsets.bottom + 8, right: 0)
            if collection.contentInset != insets { collection.contentInset = insets }
        }
        if scrollToLatestOnLayout && collection.bounds.width > 0 && !sections.isEmpty {
            scrollToLatestOnLayout = false
            collection.layoutIfNeeded()
            let bottom = max(-collection.adjustedContentInset.top, collection.contentSize.height - collection.bounds.height + collection.adjustedContentInset.bottom)
            collection.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        }
        updateVisibleMonth()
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
            if changed || sections.isEmpty { rebuild() }
        }
    }

    private func rebuild(anchor: String? = nil) {
        timelinePhotos = Array(library.photos.reversed())
        let years = PhotoGrouping.groups(library.photos, by: .year)
        let timelineYears = PhotoGrouping.groups(timelinePhotos, by: .year)
        if books {
            sections = [Section(title: "", items: years.enumerated().map { .book($0.element, $0.offset) })]
        } else {
            switch scale {
            case .all:
                sections = [Section(title: "", items: timelinePhotos.map(Item.photo))]
            case .months:
                sections = timelineYears.map { year in Section(title: year.title, items: PhotoGrouping.groups(year.photos, by: .month).map(Item.period)) }
            case .years:
                sections = [Section(title: "", items: timelineYears.map(Item.period))]
            }
        }
        library.stopCaching()
        updateChromeStyle()
        collection.reloadData()
        layout.invalidateLayout()
        collection.layoutIfNeeded()
        if let anchor, path(for: anchor) != nil { reveal(anchor) }
        else if books { collection.setContentOffset(CGPoint(x: 0, y: -collection.adjustedContentInset.top), animated: false) }
        else { scrollToLatestOnLayout = true }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        updateVisibleMonth()
        updateMenu()
    }

    /// Photo mode swaps the navigation bar for `PhotoLibraryHeader` over a black grid, like iOS Photos.
    /// The bookshelf and permission screens keep the paper-coloured navigation bar from `SceneDelegate`.
    private func updateChromeStyle() {
        let photoMode = isPhotoMode
        header.isHidden = !photoMode
        navigationController?.setNavigationBarHidden(photoMode, animated: false)
        // The grid is dark in both system appearances, as in Photos. This also gives the scroll edge
        // effect and the glass button their dark treatment.
        overrideUserInterfaceStyle = photoMode ? .dark : .unspecified
        collection.backgroundColor = photoMode ? .black : Palette.paper
        view.backgroundColor = photoMode ? .black : Palette.paper
        collection.contentInsetAdjustmentBehavior = photoMode ? .never : .automatic
        if !photoMode { collection.contentInset = .init(top: 0, left: 0, bottom: 28, right: 0) }
        setNeedsStatusBarAppearanceUpdate()
    }

    private func leadingVisiblePath() -> IndexPath? {
        let visibleTop = collection.contentOffset.y + collection.adjustedContentInset.top
        return collection.indexPathsForVisibleItems.sorted().first { path in
            guard let frame = collection.layoutAttributesForItem(at: path)?.frame else { return false }
            return frame.midY >= visibleTop
        } ?? collection.indexPathsForVisibleItems.sorted().last
    }

    private func updateVisibleMonth() {
        guard isPhotoMode, let path = leadingVisiblePath(), sections.indices.contains(path.section),
              sections[path.section].items.indices.contains(path.item) else { return }
        let photo = sections[path.section].items[path.item].photo
        let month = photo?.date?.formatted(.dateTime.month(.wide)) ?? "Undated"
        let year = photo?.date?.formatted(.dateTime.year()) ?? "Date unknown"
        let count = library.photos.count.formatted()
        let detail = "\(year) · \(count) \(library.authorization == .limited ? "selected photos" : "photos")"
        header.title.text = month
        header.subtitle.text = detail
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateVisibleMonth() }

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
        menuButton.menu = UIMenu(title: "Browse your memories", children: books ? [browse] : [browse, timescales])
        header.menuButton.menu = menuButton.menu
    }

    private func visibleAnchor() -> String? {
        guard let path = leadingVisiblePath() else { return nil }
        return sections[path.section].items[path.item].photo?.id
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
            let size = self.collectionView(collectionView, layout: layout, sizeForItemAt: indexPath)
            let scale = view.window?.screen.scale ?? 3
            cell.photoView.show(photo, library: library, size: CGSize(width: size.width * scale, height: size.height * scale))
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
            let viewer = PhotoViewerController(photos: timelinePhotos, selectedID: photo.id, library: library)
            viewer.onPhotoChanged = { [weak self] id in self?.reveal(id) }
            viewer.configureZoom { [weak self, weak viewer] in
                guard let self, let id = viewer?.currentPhoto.id, let path = self.path(for: id) else { return nil }
                self.reveal(id)
                return (self.collection.cellForItem(at: path) as? PhotoCell)?.photoView
            }
            present(viewer, animated: true)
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
        if scale != .all {
            let columns: CGFloat = width > 650 ? 3 : 2
            let itemWidth = floor((width - 32 - (columns - 1) * 12) / columns)
            return CGSize(width: itemWidth, height: itemWidth * (scale == .years ? 1.3 : 1.12))
        }
        let columns: CGFloat = width > 650 ? 6 : 3
        let side = (width - (columns - 1)) / columns
        return CGSize(width: side, height: side)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        let side: CGFloat = books ? 22 : (scale == .all ? 0 : 16)
        return .init(top: 0, left: side, bottom: books ? 24 : (scale == .all ? 0 : 12), right: side)
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { books ? 30 : (scale == .all ? 1 : 12) }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { books ? 24 : (scale == .all ? 1 : 12) }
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
