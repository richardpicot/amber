import Photos
import UIKit

final class LibraryViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    private enum Item {
        case photo(Photo), period(PhotoGroup)
        var photo: Photo? {
            switch self {
            case .photo(let photo): return photo
            case .period(let group): return group.photos.first
            }
        }
    }
    private struct Section { let title: String; let items: [Item] }
    private let library: PhotoLibrary
    private let layout = PeriodLayout()
    /// All photos uses a two-column masonry grid; years and months use the flow layout.
    private let masonry = MasonryLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var permission: PermissionViewController?
    /// Shown while iOS is asked for photo access: placeholder tiles behind the grid, and an overlay in
    /// front of it. Both go once the photos have filled in, or access is declined.
    private var placeholders: PlaceholderGridView?
    private var accessOverlay: PhotoAccessOverlay?
    /// Set when access is granted from the overlay, or when the app opens with access, so the first photos to
    /// arrive fill in top to bottom. On opening, the grid stays invisible until the reveal, so the photos are
    /// never seen before they fade in.
    private var revealPhotosOnArrival = false
    private var sections: [Section] = []
    private var scale: Timescale = .all
    /// The library's photos as of the last change, to tell what the next change is.
    private var lastPhotos: [Photo] = []
    /// Set when the person changes the album, sort order or screenshots, so the grid opens at the start of the
    /// new set: the top for newest on top, the bottom for oldest on top. Other library updates, such as iCloud
    /// syncing, keep the grid where it is.
    private var startAtStart = false
    private var observer: NSObjectProtocol?
    private var editObserver: NSObjectProtocol?
    /// The photo to put back at the top of the screen once the grid is laid out at its new width.
    private var restoreOnLayout: String?
    private var menuButton: UIBarButtonItem!
    private var pinchAnchor: String?
    /// Where a level was when it was zoomed out of.
    private struct LeftPlace {
        /// The photo that stood for where you were: the card holding it is the one zoomed out to.
        let anchor: String
        /// The photo or card at the top of the screen, and how far down the screen it sat.
        let item: String
        let top: CGFloat
    }
    /// What's remembered about a level, so that moving between levels comes back to where you were.
    private struct LevelMemory {
        /// How far the level was scrolled when a card on it was zoomed into, so zooming back out to it returns
        /// to the same spot.
        var returnOffset: CGFloat?
        /// The photo the level was zoomed into at: where you came in, for when you zoom back out from the end
        /// of the level, or without having scrolled.
        var enteredAnchor: String?
        /// How far the grid was scrolled once it had landed on that photo.
        var enteredOffset: CGFloat?
        /// Where the level was when it was zoomed out of, so that changing back to it returns there rather
        /// than to a card's first photo.
        var left: LeftPlace?
    }
    /// Forgotten for every level when the photos change, and for a level that's skipped over or entered afresh.
    private var memory: [Timescale: LevelMemory] = [:]
    /// Swiping in from the leading edge goes up a level: all photos to months, months to years.
    private lazy var edgeSwipe = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwiped))
    /// Whether this edge swipe has already gone up a level.
    private var edgeSwipeHandled = false
    /// Decided when an edge swipe begins: whether it goes up a level, or rubber-bands because there's none.
    /// Fixed for the whole swipe, since going up a level changes what's above partway through.
    private var edgeSwipeRubberBands = false
    /// A firm tap felt as the rubber-banded screen springs back and lands on the edge, as if it touches down.
    private lazy var landingFeedback = UIImpactFeedbackGenerator(style: .rigid, view: view)
    /// The pending landing tap, cancelled if another swipe catches the screen before it lands.
    private var landingHaptic: DispatchWorkItem?
    /// The tile being pressed and held, which plays whatever the motion previews setting.
    private var heldPath: IndexPath?
    /// A tap felt when a press and hold starts a video or Live Photo, as in Photos.
    private lazy var holdFeedback = UIImpactFeedbackGenerator(style: .medium, view: collection)
    /// A light tap felt as a tapped tile or card lifts and the screen moves on: opening the viewer or zooming in.
    private lazy var openFeedback = UIImpactFeedbackGenerator(style: .light, view: collection)
    private var lastWidth: CGFloat = 0
    private var timelinePhotos: [Photo] = []
    /// Whether the grid is showing `timelinePhotos` as tiles, rather than year or month cards. Set along with
    /// `sections`, which `scale` runs a step ahead of during a change of level.
    private var showsPhotos = false
    /// The years and months the library's photos fall into. Grouping a large library takes several milliseconds,
    /// so it's done once for each set of photos rather than on every change of level.
    private struct Periods {
        let photos: [Photo]
        let years: [PhotoGroup]
        /// Whether the photos cover more than one month.
        let spansMonths: Bool
        private var monthsByYear: [[PhotoGroup]]?
        init(_ photos: [Photo]) {
            self.photos = photos
            years = PhotoGrouping.groups(photos, by: .year)
            if years.count == 1 {
                let months = PhotoGrouping.groups(years[0].photos, by: .month)
                monthsByYear = [months]
                spansMonths = months.count > 1
            } else {
                spansMonths = years.count > 1
            }
        }
        /// Each year's months, in the order of `years`. Worked out the first time Months is shown.
        mutating func months() -> [[PhotoGroup]] {
            if let monthsByYear { return monthsByYear }
            let months = years.map { PhotoGrouping.groups($0.photos, by: .month) }
            monthsByYear = months
            return months
        }
    }
    private var periods: Periods?
    /// Each tile's shape in All photos, kept with the photos it was worked out from for the same reason.
    private var tileRatios: (photos: [Photo], values: [CGFloat]) = ([], [])
    /// Locked, the photos that are free to see. A year or month card is open if any of its photos are.
    private var freeIDs: Set<String> = []
    /// Whether a card's photos can be seen: always with the full version, and locked when any of them are free.
    private func isOpen(_ photos: [Photo]) -> Bool { !isLocked || photos.contains { freeIDs.contains($0.id) } }
    /// The photo a card zooms in to: its latest one that can be seen, which is its first with newest on top and
    /// its last with oldest on top. Either way you arrive at the end of the month or year that the grid itself
    /// opens at, and scroll back through it.
    private func entry(to group: PhotoGroup) -> Photo? {
        let canBeSeen = { (photo: Photo) in !self.isLocked || self.freeIDs.contains(photo.id) }
        return library.oldestFirst ? group.photos.last(where: canBeSeen) : group.photos.first(where: canBeSeen)
    }
    private var scrollToStartOnLayout = false
    /// True while the zoom between years, months and all photos is animating, so a pinch can't stack zooms.
    private var isZooming = false
    private static let motionPreviewsKey = "motionPreviews"
    /// Play silent previews by default and preserve an explicit choice in Settings.
    private var motionPreviews = (UserDefaults.standard.object(forKey: LibraryViewController.motionPreviewsKey) as? Bool) ?? true
    /// A safety limit on previews playing at once, to spare battery and decoding work. A phone screen
    /// rarely shows more than this many videos at a time.
    private static let maxMotionPreviews = 4
    /// The photo grid and its bar. Shown while the library is still loading too, so a fresh launch goes straight
    /// to the real screen and photos fill in, rather than to a separate loading screen.
    private var isPhotoMode: Bool { permission == nil && library.canBrowse && !library.isKnownEmpty }
    /// Whether the photos shown cover more than one year, or more than one month. Months and Years are only
    /// offered when they'd group something: an album from a single holiday shows all photos, with the other
    /// levels greyed out. Worked out each time the grid rebuilds.
    private var spansYears = false
    private var spansMonths = false
    private func isAvailable(_ level: Timescale) -> Bool {
        switch level {
        case .all: true
        case .months: spansMonths
        case .years: spansYears
        }
    }
    /// Months are grouped by year, with the year as a large title where the grid breaks between years. Months
    /// that all fall in one year need no year titles.
    private var showsYearTitles: Bool { scale == .months && spansYears }
    /// Without Full Library: the newest photos of the whole library, at All photos only (see `FreeTier`).
    private var isLocked: Bool { !Store.shared.isUnlocked }
    /// Whether the grid was last built locked, to tell an unlock or a refund from other store updates.
    private var builtLocked = !Store.shared.isUnlocked
    private var storeObserver: NSObjectProtocol?
    /// Past the last free photo, in the overscroll: "Upgrade for older photos".
    private let moreHint = MorePhotosHint()
    /// With oldest on top, returns to the latest photos at the bottom.
    private lazy var scrollToBottomButton = ScrollToBottomButton { [weak self] in self?.scrollToLatest() }
    /// How far from the bottom the grid must be for the button to show, so a nudge doesn't bring it in.
    private static let scrollToBottomDistance: CGFloat = 120
    /// True while the grid is scrolling to the bottom after a tap on the button.
    private var isScrollingToBottom = false
    private var scrollToBottomUpdatePending = false

    init(library: PhotoLibrary) { self.library = library; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { [observer, editObserver, storeObserver].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Amber"
        // As in Photos, the screen follows the system appearance: white in light mode, black in dark mode.
        view.backgroundColor = .systemBackground
        navigationItem.backButtonTitle = "Library"
        collection.backgroundColor = .systemBackground
        collection.alwaysBounceVertical = true
        // Cells highlight the instant a finger lands, so photos and cards press in on touch down. Scrolling
        // still works: a drag cancels the highlight and the cell springs back.
        collection.delaysContentTouches = false
        collection.dataSource = self
        collection.delegate = self
        collection.prefetchDataSource = self
        collection.contentInset.bottom = 28
        // Month and year cards keep clear of a side safe area: the Dynamic Island of an iPhone in landscape, or the
        // vertical status bar on iPhone Duo. All photos runs edge to edge underneath it, as in Photos.
        layout.sectionInsetReference = .fromSafeArea
        collection.accessibilityIdentifier = "photoLibrary"
        collection.register(PhotoCell.self, forCellWithReuseIdentifier: "photo")
        collection.register(PeriodCell.self, forCellWithReuseIdentifier: "period")
        collection.register(YearHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "year")
        collection.addSubview(moreHint)
        view.addSubview(collection)
        collection.pin(to: view)
        view.addSubview(scrollToBottomButton)
        NSLayoutConstraint.activate([
            // The middle of the screen, like the grid itself, not of the safe area: iPhone Duo's status bar takes
            // up one side of that.
            scrollToBottomButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scrollToBottomButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
        collection.topEdgeEffect.style = .soft
        collection.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        edgeSwipe.edges = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        edgeSwipe.delegate = self
        view.addGestureRecognizer(edgeSwipe)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        collection.addGestureRecognizer(hold)
        menuButton = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: nil)
        menuButton.accessibilityLabel = "More"
        menuButton.accessibilityIdentifier = "viewOptions"
        navigationItem.rightBarButtonItem = menuButton
        observer = NotificationCenter.default.addObserver(forName: PhotoLibrary.didChange, object: library, queue: .main) { [weak self] _ in self?.libraryChanged() }
        editObserver = NotificationCenter.default.addObserver(forName: PhotoLibrary.photosEdited, object: library, queue: .main) { [weak self] note in
            self?.photosEdited(note.userInfo?[PhotoLibrary.editedIDsKey] as? Set<String> ?? [])
        }
        // Albums come with the full version.
        if isLocked { library.forgetSelectedAlbum() }
        storeObserver = NotificationCenter.default.addObserver(forName: Store.didChange, object: Store.shared, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.storeChanged() }
        }
        // Opening with access: the photos fill in the same way as when access is first granted.
        if library.canBrowse {
            revealPhotosOnArrival = true
            collection.alpha = 0
        }
        library.start()
        libraryChanged()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateChromeStyle()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // So the menu bar's View commands and their shortcuts reach this screen (see `AppDelegate.buildMenu`).
        // UIKit hands first responder back when something presented over the library is dismissed.
        becomeFirstResponder()
        updateMotionPreviews()
        showWelcomeIfNeeded()
        // Photos that arrived before the screen showed fill in now, where they can be seen.
        if revealPhotosOnArrival && !library.photos.isEmpty { revealPhotos() }
    }

    /// The first-run screens, shown while iOS hasn't asked for photo access yet: in practice, the first run.
    /// They appear without animation, as the app's first screen, and fade away once the person has answered;
    /// if they declined, the screen underneath explains what to do.
    private func showWelcomeIfNeeded() {
        // Once per launch: the library reappears as the welcome fades away, while access is still undecided.
        guard !hasShownWelcome, library.authorization == .notDetermined, presentedViewController == nil else { return }
        hasShownWelcome = true
        // The welcome fades to the library, with its placeholders and overlay. iOS asks when Continue is tapped.
        let welcome = Onboarding.make { [weak self] in
            guard let self else { return }
            self.welcomeFinished = true
            self.updateAccessGate()
            self.updateTitle()
            self.accessOverlay?.reveal(after: WelcomeUnveil.revealDelay)
            self.dismiss(animated: true)
        }
        present(welcome, animated: false)
    }
    private var hasShownWelcome = false
    /// Whether Get Started has been tapped. The access overlay waits for it, so it never shows behind the
    /// welcome as the app opens.
    private var welcomeFinished = false

    /// The placeholders and overlay while access is undecided or declined. Once access is granted, the overlay
    /// fades straight away and the placeholders wait under the grid for the photos to fill in over them. If it's
    /// declined, the overlay stays and says access is off, with a button to Settings; opening Amber with access
    /// already off shows it the same way.
    private func updateAccessGate() {
        let declined = library.authorization == .denied
        if library.authorization == .notDetermined || declined {
            if let overlay = accessOverlay {
                overlay.isDeclined = declined
                return
            }
            // Before iOS has asked, it waits for Get Started on the welcome.
            guard declined || welcomeFinished else { return }
            let grid = PlaceholderGridView()
            view.insertSubview(grid, belowSubview: collection)
            grid.pin(to: view)
            // The placeholders show through a clear grid, now and until the photos are in.
            collection.backgroundColor = .clear
            let overlay = PhotoAccessOverlay { [weak self] in self?.library.requestAccess() }
            overlay.isDeclined = declined
            view.addSubview(overlay)
            overlay.pin(to: view)
            placeholders = grid
            accessOverlay = overlay
            // Opened with access already off: no welcome to clear, so the content rises in straight away.
            if declined { overlay.reveal(after: 0.1) }
            return
        }
        guard let overlay = accessOverlay else { return }
        accessOverlay = nil
        UIView.animate(withDuration: Motion.fade * 1.6, delay: 0, options: [.curveEaseOut]) {
            overlay.alpha = 0
        } completion: { _ in overlay.removeFromSuperview() }
        if library.canBrowse {
            revealPhotosOnArrival = true
        } else {
            removePlaceholders(after: 0)
        }
    }

    private func removePlaceholders(after delay: TimeInterval) {
        guard let grid = placeholders else { return }
        placeholders = nil
        UIView.animate(withDuration: Motion.fade, delay: delay, options: [.curveEaseOut]) {
            grid.alpha = 0
        } completion: { _ in
            grid.removeFromSuperview()
            self.collection.backgroundColor = .systemBackground
        }
    }

    /// The first photos fade in from the top of the screen to the bottom, over the placeholders, which then go.
    /// Waits until the screen is showing.
    private func revealPhotos() {
        guard view.window != nil else { return }
        revealPhotosOnArrival = false
        // Settles where the grid opens first (the start is applied in layout), so the photos that fill in are
        // the ones that stay on screen.
        view.setNeedsLayout()
        view.layoutIfNeeded()
        collection.layoutIfNeeded()
        collection.alpha = 1
        let top = collection.contentOffset.y + collection.adjustedContentInset.top
        let height = max(1, collection.bounds.height)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        // Down the screen in about half a second, each photo taking a little longer to settle.
        let sweep: TimeInterval = reduceMotion ? 0 : 0.5, duration: TimeInterval = 0.45
        for cell in collection.visibleCells {
            let delay = sweep * Double(min(1, max(0, (cell.frame.minY - top) / height)))
            cell.contentView.alpha = 0
            if !reduceMotion { cell.contentView.transform = CGAffineTransform(translationX: 0, y: 10) }
            UIView.animate(withDuration: duration, delay: delay, options: [.curveEaseOut, .allowUserInteraction]) {
                cell.contentView.alpha = 1
                cell.contentView.transform = .identity
            }
        }
        removePlaceholders(after: sweep + duration)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopMotionPreviews()
    }

    /// Months and Years keep clear of a side safe area, which can come and go without the width changing, as when
    /// iPhone Duo's vertical status bar moves between screens, so the cards lay out again whenever it changes.
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        collection.collectionViewLayout.invalidateLayout()
    }

    /// Turning the phone or resizing the window changes how many photos fit across, which moves everything
    /// below the top of the grid up or down it. Where the grid was is noted before the size changes, so the same
    /// photo can be put back at the top afterwards, or the grid kept at its start.
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        guard isViewLoaded, !sections.isEmpty, collection.bounds.width > 0, placeBeforeResize == nil else { return }
        let atStart = abs(collection.contentOffset.y - startOffset().y) < 1
        placeBeforeResize = (atStart, atStart ? nil : visibleAnchor())
        // Forgotten if the width didn't change after all, so it can't be applied to a later, unrelated change.
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.placeBeforeResize = nil }
    }
    private var placeBeforeResize: (atStart: Bool, anchor: String?)?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if lastWidth != collection.bounds.width {
            let isFirst = lastWidth == 0
            lastWidth = collection.bounds.width
            collection.collectionViewLayout.invalidateLayout()
            if let place = placeBeforeResize, !scrollToStartOnLayout, restoreOnLayout == nil {
                if place.atStart { scrollToStartOnLayout = true } else { restoreOnLayout = place.anchor }
            }
            placeBeforeResize = nil
            if !isFirst { refreshTilesAfterResize() }
        }
        if scrollToStartOnLayout && collection.bounds.width > 0 && !sections.isEmpty {
            scrollToStartOnLayout = false
            collection.layoutIfNeeded()
            collection.setContentOffset(startOffset(), animated: false)
        }
        if let id = restoreOnLayout, collection.bounds.width > 0, !sections.isEmpty {
            restoreOnLayout = nil
            collection.layoutIfNeeded()
            scrollToTop(of: id)
        }
        updateMoreHint()
        updateScrollToBottom()
    }

    /// A photo edited in Photos in a way that keeps its shape, such as with a filter, keeps its tile, so nothing
    /// is rebuilt. A tile on screen asks for its thumbnail again; one off screen does anyway when it next appears.
    private func photosEdited(_ ids: Set<String>) {
        // The glow under a tile is cached by photo, so it's made again from the edited picture.
        AmbientGlow.photosEdited(ids)
        for (cell, photo, path) in visibleTiles() where ids.contains(photo.id) {
            cell.photoView.show(photo, library: library, size: thumbnailSize(at: path))
        }
    }

    /// The photo tile at `path`, if there is one. The collection view can ask about items it last knew of before
    /// it's told they've changed, so the path is checked against what's there now.
    private func tilePhoto(at path: IndexPath) -> Photo? {
        guard sections.indices.contains(path.section), sections[path.section].items.indices.contains(path.item),
              case .photo(let photo) = sections[path.section].items[path.item] else { return nil }
        return photo
    }

    /// The photo tiles on screen, with their photos. Empty at Years and Months.
    private func visibleTiles() -> [(cell: PhotoCell, photo: Photo, path: IndexPath)] {
        collection.indexPathsForVisibleItems.compactMap { path in
            guard let cell = collection.cellForItem(at: path) as? PhotoCell, let photo = tilePhoto(at: path) else { return nil }
            return (cell, photo, path)
        }
    }

    /// Tiles on screen were given thumbnails for their old size, and know whether they ended a column in the
    /// old arrangement. Both are brought up to date once the width has settled: dragging an iPad window's edge
    /// passes through a new width on every frame.
    private func refreshTilesAfterResize() {
        tileRefresh?.cancel()
        let refresh = DispatchWorkItem { [weak self] in
            guard let self else { return }
            for (cell, photo, path) in self.visibleTiles() {
                // The photo already showing stays until the sharper one arrives.
                cell.photoView.show(photo, library: self.library, size: self.thumbnailSize(at: path))
                cell.endsColumn = self.masonry.columnEnds.contains(path.item)
            }
        }
        tileRefresh = refresh
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.resizeSettle, execute: refresh)
    }
    private var tileRefresh: DispatchWorkItem?

    /// Scrolls so the photo or card holding `id` sits at the top of the grid, just below the bar, the same
    /// distance down as the level's first photo or card when the grid opens; as far as the content allows. A
    /// month in the first row of its year brings the year's title with it.
    private func scrollToTop(of id: String) {
        guard let path = path(for: id), let frame = collection.layoutAttributesForItem(at: path)?.frame else { return }
        var top = frame.minY
        if scale == .all {
            // Photos start one gap down from the top of the grid.
            top -= masonry.spacing
        } else if let first = collection.layoutAttributesForItem(at: IndexPath(item: 0, section: path.section))?.frame,
                  abs(first.minY - frame.minY) < 1,
                  let header = collection.layoutAttributesForSupplementaryElement(ofKind: UICollectionView.elementKindSectionHeader,
                                                                                at: IndexPath(item: 0, section: path.section)),
                  let firstHeader = collection.layoutAttributesForSupplementaryElement(ofKind: UICollectionView.elementKindSectionHeader,
                                                                                     at: IndexPath(item: 0, section: 0)),
                  header.frame.height > 0 {
            // Later year titles have extra room above them, so the title lines up where the first year's sits.
            top = header.frame.maxY - firstHeader.frame.height
        }
        collection.setContentOffset(clampedOffset(top - collection.adjustedContentInset.top - Self.scrollEdgeClearance), animated: false)
        collection.layoutIfNeeded()
    }

    /// Scrolls so the photo or card holding `id` sits at the bottom of the screen, the same distance up as the
    /// level's last photo or card when the grid is scrolled to its end; as far as the content allows.
    private func scrollToBottom(of id: String) {
        guard let path = path(for: id), let frame = collection.layoutAttributesForItem(at: path)?.frame else { return }
        var gap = masonry.spacing
        if scale != .all, let section = sections.indices.last, !sections[section].items.isEmpty,
           let last = collection.layoutAttributesForItem(at: IndexPath(item: sections[section].items.count - 1, section: section)) {
            gap = collection.contentSize.height - last.frame.maxY
        }
        let bottom = frame.maxY + gap + collection.adjustedContentInset.bottom
        collection.setContentOffset(clampedOffset(bottom - collection.bounds.height), animated: false)
        collection.layoutIfNeeded()
    }

    /// How far below the bar a card or photo lands, so it's clear of the bar's soft scroll edge, where content
    /// blurs as it passes underneath. At the start of a level the grid simply sits at the top.
    private static let scrollEdgeClearance: CGFloat = 16

    /// A scroll position at `y`, kept within the content.
    private func clampedOffset(_ y: CGFloat) -> CGPoint {
        let insets = collection.adjustedContentInset
        let highest = -insets.top
        let lowest = max(highest, collection.contentSize.height + insets.bottom - collection.bounds.height)
        return CGPoint(x: 0, y: min(max(y, highest), lowest))
    }

    /// Positions a level that's just been zoomed to. Zooming back out, it returns to where that level was,
    /// then scrolls only as far as it takes to bring the card holding `anchor` (the photo at the top of the
    /// screen you came from) fully into view: not at all if you stayed in the month you went into, a little if
    /// you scrolled into a neighbour. Zooming out to a level with nothing remembered, that card goes to the top.
    ///
    /// Zooming in (`entering`), `anchor` is the latest photo or month of the card entered. It lands at the end
    /// of the screen the grid opens at: the top with newest on top, to scroll down through the month, and the
    /// bottom with oldest on top, to scroll up through it.
    private func land(on anchor: String?, entering: Bool, returningTo returnOffset: CGFloat?) {
        guard let anchor else {
            if let returnOffset { collection.setContentOffset(clampedOffset(returnOffset), animated: false) }
            return
        }
        if entering && library.oldestFirst { scrollToBottom(of: anchor); return }
        guard let returnOffset, let path = path(for: anchor),
              let card = collection.layoutAttributesForItem(at: path)?.frame else { scrollToTop(of: anchor); return }
        let insets = collection.adjustedContentInset
        let offset = clampedOffset(returnOffset)
        let visibleTop = offset.y + insets.top + Self.scrollEdgeClearance
        let visibleBottom = offset.y + collection.bounds.height - insets.bottom
        if card.minY < visibleTop {
            // Above the remembered spot: it goes to the top, as when zooming in.
            scrollToTop(of: anchor)
            return
        }
        // Below it: scroll down just far enough to show the whole card, with a gap under it.
        let below = card.maxY + Self.scrollEdgeClearance - visibleBottom
        collection.setContentOffset(clampedOffset(offset.y + max(0, below)), animated: false)
        collection.layoutIfNeeded()
    }

    /// Where the grid opens: at the newest photos. With newest on top that's the top; with oldest on top it's
    /// the bottom, as in the Photos app, so the latest photos are under your thumb and you scroll up through time.
    private func startOffset() -> CGPoint {
        let top = -collection.adjustedContentInset.top
        guard library.oldestFirst else { return CGPoint(x: 0, y: top) }
        let bottom = collection.contentSize.height + collection.adjustedContentInset.bottom - collection.bounds.height
        return CGPoint(x: 0, y: max(top, bottom))
    }

    /// The viewer, while a photo is open.
    private var openViewer: PhotoViewerController? {
        (presentedViewController as? UINavigationController)?.viewControllers.first as? PhotoViewerController
    }

    /// The photo or card at the top of the screen and how far down the screen it sits, to put it back exactly
    /// there after the grid is rebuilt.
    private func placeOnScreen() -> (id: String, top: CGFloat)? {
        guard let path = leadingVisiblePath(), let id = sections[path.section].items[path.item].photo?.id,
              let frame = collection.layoutAttributesForItem(at: path)?.frame else { return nil }
        return (id, frame.minY - collection.contentOffset.y)
    }

    private func libraryChanged() {
        // Whole photos are compared, not just their identifiers: a photo cropped or rotated in Photos keeps its
        // identifier but needs a tile of its new shape.
        let photos = library.photos
        let changed = photos != lastPhotos
        // The rest of the library arriving after the first screenful: with newest on top, the same photos at the
        // top and more below. Oldest on top, they arrive above instead, and the grid is put back at its start
        // or on the photo at the top of the screen like any other change: the masonry grid is built from the
        // newest photos in that order, so the tiles on screen keep their places.
        let extended = !library.oldestFirst && !lastPhotos.isEmpty && photos.count > lastPhotos.count && photos.starts(with: lastPhotos)
        if !library.canBrowse {
            // Access was revoked while browsing, so nothing stays open. The first-run screens stay: they're what
            // asks for access.
            if !(navigationController?.presentedViewController is OnboardingFlow) {
                navigationController?.dismiss(animated: false)
            }
            navigationController?.popToRootViewController(animated: false)
        } else if changed, !library.isLoading, let viewer = openViewer, !photos.contains(viewer.currentPhoto) {
            // The open photo has been deleted or edited. Any other change, such as new photos arriving from
            // iCloud, leaves the viewer open on the photos it has.
            navigationController?.dismiss(animated: false)
        }
        lastPhotos = photos
        updateAccessGate()
        // Loading counts as having photos: the grid shows straight away and fills in. The empty screen waits
        // until a finished read has found nothing.
        let needsPermission = !library.canBrowse || library.isKnownEmpty
        collection.isHidden = needsPermission
        // While access is undecided or declined, the placeholders and overlay stand in for the screen behind them.
        let gated = library.authorization == .notDetermined || library.authorization == .denied
        if needsPermission && !gated {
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
            updateMenu()
        } else if needsPermission {
            updateChromeStyle()
            updateMenu()
        } else {
            permission?.willMove(toParent: nil)
            permission?.view.removeFromSuperview()
            permission?.removeFromParent()
            permission = nil
            // Albums can change without the visible photos changing, so the menu always refreshes.
            if extended {
                rebuild(keepingPosition: true)
            } else if changed || sections.isEmpty {
                // A different set of photos: places saved for zooming back out no longer apply.
                memory = [:]
                // On launch, or when the person has asked for a different set, the grid opens at the start.
                // Otherwise the library changed by itself, such as photos arriving from iCloud, and the grid
                // stays where it is: at the start if it was there, so new photos show, and elsewhere with the
                // photo at the top of the screen kept exactly in place.
                let atStart = sections.isEmpty || abs(collection.contentOffset.y - startOffset().y) < 1
                let place = startAtStart || atStart ? nil : placeOnScreen()
                if !library.isLoading { startAtStart = false }
                rebuild(anchor: place?.id)
                if let place, let path = path(for: place.id), let frame = collection.layoutAttributesForItem(at: path)?.frame {
                    collection.setContentOffset(clampedOffset(frame.minY - place.top), animated: false)
                }
                if revealPhotosOnArrival && !library.photos.isEmpty { revealPhotos() }
            } else {
                if !library.isLoading { startAtStart = false }
                updateMenu(); updateTitle()
            }
        }
    }

    /// Rebuilds the grid from the library. With `keepingPosition`, the grid stays where it is: used when more
    /// photos arrive below the ones already shown, so nothing on screen moves. With an `anchor` that's in the
    /// new grid, the caller goes on to put the grid in place around that photo. Otherwise the grid opens at
    /// its start.
    private func rebuild(anchor: String? = nil, keepingPosition: Bool = false) {
        // Oldest on top by default: years, months and photos all run forwards in time, and the grid opens at the
        // bottom on the latest photos, as in the Photos app. Newest on top opens on the latest photos at the top,
        // as in Instagram or Substack. The library hands over its photos in the order chosen.
        // Locked, All photos holds just the newest photos. Years and Months still show the whole library, as
        // dimmed cards that offer the full version, so people see what it opens.
        let locked = isLocked
        builtLocked = locked
        timelinePhotos = locked ? FreeTier.free(library.photos, oldestFirst: library.oldestFirst) : library.photos
        freeIDs = locked ? Set(timelinePhotos.map(\.id)) : []
        let offset = collection.contentOffset
        // Array comparison returns at once when both sides share storage, as they do when nothing has changed.
        if periods?.photos != library.photos { periods = Periods(library.photos) }
        let years = periods?.years ?? []
        spansYears = years.count > 1
        spansMonths = periods?.spansMonths ?? false
        // A level the photos don't span falls back to the next more detailed one: years to months to all. Not
        // while photos are still arriving, when what they span isn't known yet.
        if !library.isLoading {
            while !isAvailable(scale), let next = Timescale(rawValue: scale.rawValue + 1) { scale = next }
        }
        switch scale {
        case .all:
            sections = [Section(title: "", items: timelinePhotos.map(Item.photo))]
            if tileRatios.photos != timelinePhotos {
                tileRatios = (timelinePhotos, timelinePhotos.map { MasonryLayout.tileRatio(width: $0.width, height: $0.height, id: $0.id) })
            }
            // Built from the newest photos, which arrive first: see `MasonryLayout.show`.
            masonry.show(ratios: tileRatios.values, buildingFromEnd: library.oldestFirst)
        case .months:
            let months = periods?.months() ?? []
            sections = zip(years, months).map { year, months in Section(title: year.title, items: months.map(Item.period)) }
        case .years:
            sections = [Section(title: "", items: years.map(Item.period))]
        }
        showsPhotos = scale == .all
        library.stopCaching()
        updateChromeStyle()
        let target: UICollectionViewLayout = scale == .all ? masonry : layout
        if collection.collectionViewLayout !== target { collection.setCollectionViewLayout(target, animated: false) }
        collection.reloadData()
        collection.collectionViewLayout.invalidateLayout()
        collection.layoutIfNeeded()
        if keepingPosition { collection.contentOffset = offset }
        else if anchor.flatMap(path(for:)) == nil { scrollToStartOnLayout = true }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        updateTitle()
        updateMenu()
        updateMotionPreviews()
    }

    /// Places the "Upgrade for older photos" hint just past the free photos (above them, oldest on top) and lets it
    /// follow how far the grid is pulled past that end. Only while there are more photos than the free ones.
    private func updateMoreHint() {
        let shows = isLocked && isPhotoMode && scale == .all && library.photos.count > timelinePhotos.count
        moreHint.isHidden = !shows
        guard shows, collection.bounds.width > 0 else { return }
        let inset = collection.adjustedContentInset
        let content = collection.contentSize.height
        let width = min(collection.bounds.width - 48, 360)
        let size = moreHint.fittingSize(width: width)
        let gap: CGFloat = 14
        let atTop = library.oldestFirst
        // Just past the photos; at rest it's out of sight or clear, and comes into view as the grid is pulled.
        moreHint.frame = CGRect(x: (collection.bounds.width - size.width) / 2, y: atTop ? -gap - size.height : content + gap,
                                width: size.width, height: size.height)
        let top = -inset.top
        let bottom = max(top, content + inset.bottom - collection.bounds.height)
        let offset = collection.contentOffset.y
        moreHint.update(overscroll: atTop ? top - offset : offset - bottom)
    }

    /// Full Library was bought, restored, refunded or its price arrived.
    private func storeChanged() {
        updateMenu()
        guard isLocked != builtLocked, isPhotoMode else { return }
        if isLocked {
            // Refunded, or no longer shared by the family: back to the whole library's newest photos.
            if library.selectedAlbum != nil { startAtStart = true; library.selectAlbum(nil) }
            let anchor = visibleAnchor()
            rebuild(anchor: anchor)
            if let anchor { reveal(anchor) }
            return
        }
        openUpGrid()
    }

    /// After unlocking: the rest of the library appears past the free photos, without
    /// moving the photos on screen. Oldest on top, the older photos arrive above, so the scroll position moves
    /// with them. A cross-fade, which suits Reduce Motion too.
    private func openUpGrid() {
        guard !isLocked, builtLocked else { return }
        // Years and Months show the whole library either way, so only All photos has a place to keep.
        let anchor = showsPhotos ? placeOnScreen() : nil
        let snapshot = view.window == nil ? nil : collection.snapshotView(afterScreenUpdates: false)
        if let snapshot {
            snapshot.frame = collection.frame
            view.insertSubview(snapshot, aboveSubview: collection)
        }
        rebuild(keepingPosition: true)
        if let anchor, let path = path(for: anchor.id), let frame = collection.layoutAttributesForItem(at: path)?.frame {
            collection.setContentOffset(clampedOffset(frame.minY - anchor.top), animated: false)
        }
        guard let snapshot else { return }
        UIView.animate(withDuration: Motion.fade * 2.4, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            snapshot.alpha = 0
        } completion: { _ in snapshot.removeFromSuperview() }
    }

    /// Shows Full Library: what it opens, its price and Restore Purchase.
    private func presentUnlock() {
        guard presentedViewController == nil else { return }
        present(UnlockSheetController(), animated: true)
    }

    /// The navigation bar is clear over the page, like iOS Photos (see `AppDelegate`), and stays in place while
    /// scrolling, so the menu is always in reach.
    private func updateChromeStyle() {
        let photoMode = isPhotoMode
        updateTitle()
        collection.contentInset = .init(top: 0, left: 0, bottom: photoMode ? 8 : 28, right: 0)
    }

    /// The card or photo at the top of the screen. For cards, the first at least half below the bar. For photos,
    /// the first whose top edge is below the bar: the columns are staggered, so the photo ending a month in one
    /// column can sit higher than the photo starting the next month in the other, and it shouldn't count as
    /// where you are.
    private func leadingVisiblePath() -> IndexPath? {
        let visibleTop = collection.contentOffset.y + collection.adjustedContentInset.top
        let visible = collection.indexPathsForVisibleItems.sorted()
        let tolerance = scale == .all ? masonry.spacing : 0
        return visible.first { path in
            guard let frame = collection.layoutAttributesForItem(at: path)?.frame else { return false }
            return scale == .all ? frame.minY >= visibleTop - tolerance : frame.midY >= visibleTop
        } ?? visible.first { path in
            (collection.layoutAttributesForItem(at: path)?.frame.midY ?? 0) >= visibleTop
        } ?? visible.last
    }

    /// The bar names what's being browsed: "Library", or the selected album. Elsewhere it says "Amber".
    private func updateTitle() {
        // While asking for access, the bar already reads as the library it's about to show. Before Get Started
        // it's empty, so nothing shows behind the welcome as the app opens.
        if library.authorization == .notDetermined { navigationItem.title = welcomeFinished ? "Library" : nil; return }
        if library.authorization == .denied { navigationItem.title = "Library"; return }
        navigationItem.title = isPhotoMode ? library.selectedAlbum?.title ?? "Library" : "Amber"
    }

    private func updateMenu() {
        // Nothing to offer while photo access is being asked for, or without photos to browse.
        menuButton.isHidden = !isPhotoMode || library.authorization == .notDetermined
        guard isPhotoMode else { return }
        // Most detailed first. Levels the photos don't span are greyed out.
        let levels = UIMenu(options: .displayInline, children: Timescale.allCases.reversed().map { level in
            UIAction(title: level.title, image: UIImage(systemName: level.symbol),
                     attributes: isAvailable(level) ? [] : .disabled,
                     state: scale == level ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.zoom(to: level, anchor: self.anchor(forChoosing: level))
            }
        })
        // Hints at anything being left out, so it's visible without opening Settings.
        var hidden: [String] = []
        if library.excludesScreenCaptures { hidden.append("Screenshots hidden") }
        if !motionPreviews { hidden.append(hidden.isEmpty ? "Motion previews off" : "motion previews off") }
        let album = UIMenu(options: .displayInline, children: [albumMenu()].compactMap { $0 })
        // With a symbol like the rows around it, so its title lines up with theirs.
        let settingsRow = UIAction(title: "Settings", subtitle: hidden.isEmpty ? nil : hidden.joined(separator: ", "),
                                   image: UIImage(systemName: "gearshape")) { [weak self] _ in self?.presentSettings() }
        settingsRow.accessibilityIdentifier = "settingsMenuItem"
        let settings = UIMenu(options: .displayInline, children: [sortMenu(), settingsRow])
        var groups = [album, levels, settings]
        if isLocked {
            let unlock = UIAction(title: FreeTier.Copy.menuTitle, subtitle: FreeTier.Copy.menuSubtitle(price: Store.shared.product?.displayPrice),
                                  image: UIImage(systemName: "lock.open")) { [weak self] _ in self?.presentUnlock() }
            unlock.accessibilityIdentifier = "unlockMenuItem"
            groups.append(UIMenu(options: .displayInline, children: [unlock]))
        }
        menuButton.menu = UIMenu(children: groups)
    }

    /// The Settings sheet: the Show switches, Full Library, and About with the privacy policy.
    private func presentSettings() {
        guard presentedViewController == nil else { return }
        let model = SettingsSheetController.Model(
            screenshotsShown: !library.excludesScreenCaptures,
            motionPreviews: motionPreviews,
            isLocked: isLocked,
            price: Store.shared.product?.displayPrice,
            setScreenshotsShown: { [weak self] shown in self?.setScreenshotsShown(shown) },
            setMotionPreviews: { [weak self] on in self?.setMotionPreviews(on) },
            unlock: { settings in
                settings.present(UnlockSheetController(onUnlocked: { [weak settings] in settings?.lockChanged(isLocked: false) }), animated: true)
            })
        present(SettingsSheetController.sheet(model: model), animated: true)
    }

    private func setMotionPreviews(_ on: Bool) {
        motionPreviews = on
        UserDefaults.standard.set(on, forKey: Self.motionPreviewsKey)
        updateMenu()
        updateMotionPreviews()
    }

    /// Plays videos and Live Photos while any part of them is on screen, and stops them once they've left.
    /// A preview that's playing keeps playing until its tile scrolls away, so previews don't flicker on
    /// and off mid-scroll. New previews start nearest the middle of the screen first, up to a limit.
    /// Runs on every scroll, so it only looks at the handful of cells on screen. With `startingNew` off, as
    /// during a fast scroll, previews that have left still stop but none start.
    private func updateMotionPreviews(startingNew: Bool = true) {
        let enabled = motionPreviews && isPhotoMode && scale == .all
            && view.window != nil && presentedViewController == nil
        let viewport = collection.bounds
        var waiting: [(cell: PhotoCell, photo: Photo, distance: CGFloat)] = []
        var playing = 0
        for path in collection.indexPathsForVisibleItems {
            guard let cell = collection.cellForItem(at: path) as? PhotoCell else { continue }
            // A held tile keeps playing until the finger lifts, even with motion previews off.
            if path == heldPath { if cell.motion.isPlaying { playing += 1 }; continue }
            guard enabled, let photo = tilePhoto(at: path), Self.previews(photo),
                  cell.frame.intersects(viewport) else { cell.motion.stop(); continue }
            // A preview with nothing to play, such as one still in iCloud on mobile data, doesn't count towards the
            // limit, so a tile that can play takes its place.
            if cell.motion.isPlaying { if !cell.motion.didFail { playing += 1 } }
            else { waiting.append((cell, photo, abs(cell.frame.midY - viewport.midY))) }
        }
        guard startingNew else { return }
        for next in waiting.sorted(by: { $0.distance < $1.distance }).prefix(max(0, Self.maxMotionPreviews - playing)) {
            next.cell.motion.play(next.photo, library: library)
        }
    }

    /// Videos shorter than this stay still in the grid: a clip that short loops too fast to read
    /// as anything but a flicker. They still play when opened, or pressed and held.
    private static let shortestPreviewedVideo: TimeInterval = 1

    /// Whether a photo plays on its own as the grid scrolls: Live Photos, and videos that aren't too short.
    private static func previews(_ photo: Photo) -> Bool {
        guard photo.hasMotion else { return false }
        return (photo.duration ?? .infinity) >= shortestPreviewedVideo
    }

    private func stopMotionPreviews() {
        for case let cell as PhotoCell in collection.visibleCells { cell.motion.stop() }
    }

    /// Chooses whether the newest or the oldest photos sit at the top of the grid, years and months.
    private func sortMenu() -> UIMenu {
        let options = [(title: "Newest on top", symbol: "arrow.up", oldest: false),
                       (title: "Oldest on top", symbol: "arrow.down", oldest: true)].map { option in
            UIAction(title: option.title, image: UIImage(systemName: option.symbol),
                     state: library.oldestFirst == option.oldest ? .on : .off) { [weak self] _ in self?.sort(oldestFirst: option.oldest) }
        }
        return UIMenu(title: "Sort by", subtitle: library.oldestFirst ? "Oldest on top" : "Newest on top",
                      image: UIImage(systemName: "arrow.up.arrow.down"), children: options)
    }

    private func sort(oldestFirst: Bool) {
        guard library.oldestFirst != oldestFirst else { return }
        // The library re-reads in the new order; the grid then opens at its start.
        startAtStart = true
        library.setOldestFirst(oldestFirst)
    }

    // MARK: Menu bar

    // The View menu's commands on iPad, built in `AppDelegate.buildMenu`, with ⌘1, ⌘2 and ⌘3 for the levels.
    // They do what the same rows in the bar button's menu do, and are greyed out whenever those rows are, or
    // while something covers the grid, such as the viewer or the welcome.
    override var canBecomeFirstResponder: Bool { true }

    /// Shows a level; the command's property list is the level's raw value.
    @objc func showTimescale(_ sender: UICommand) {
        guard let raw = sender.propertyList as? Int, let level = Timescale(rawValue: raw) else { return }
        zoom(to: level, anchor: anchor(forChoosing: level))
    }

    /// Sets the sort order; the command's property list is whether the oldest photos go on top.
    @objc func sortOldestFirst(_ sender: UICommand) {
        guard let oldest = sender.propertyList as? Bool else { return }
        sort(oldestFirst: oldest)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        let browsing = isPhotoMode && library.authorization != .notDetermined && presentedViewController == nil && !isZooming
        if action == #selector(showTimescale(_:)) {
            guard browsing, let raw = (sender as? UICommand)?.propertyList as? Int, let level = Timescale(rawValue: raw) else { return false }
            return isAvailable(level)
        }
        if action == #selector(sortOldestFirst(_:)) { return browsing }
        return super.canPerformAction(action, withSender: sender)
    }

    /// Ticks the current level and sort order.
    override func validate(_ command: UICommand) {
        super.validate(command)
        if command.action == #selector(showTimescale(_:)), let raw = command.propertyList as? Int {
            command.state = raw == scale.rawValue ? .on : .off
        } else if command.action == #selector(sortOldestFirst(_:)), let oldest = command.propertyList as? Bool {
            command.state = library.oldestFirst == oldest ? .on : .off
        }
    }

    /// Off by default: screenshots and screen recordings are hidden.
    private func setScreenshotsShown(_ shown: Bool) {
        guard library.excludesScreenCaptures == shown else { return }
        startAtStart = true
        library.excludeScreenCaptures(!shown)
    }

    /// Lets the person choose which album the grid shows. Hidden when there are no albums.
    private func albumMenu() -> UIMenu? {
        guard !library.albums.isEmpty else { return nil }
        let selected = library.selectedAlbum
        let librarySymbol = "photo.on.rectangle", albumSymbol = "rectangle.stack"
        let wholeLibrary = UIAction(title: "Library", image: UIImage(systemName: librarySymbol),
                                    state: selected == nil ? .on : .off) { [weak self] _ in self?.startAtStart = true; self?.library.selectAlbum(nil) }
        let albums = library.albums.map { album in
            UIAction(title: album.title, image: UIImage(systemName: albumSymbol),
                     state: album == selected ? .on : .off) { [weak self] _ in
                guard let self else { return }
                // Albums come with the full version; the grid stays as it is.
                if self.isLocked { self.presentUnlock(); return }
                self.startAtStart = true
                self.library.selectAlbum(album)
            }
        }
        // The icon matches what's chosen: the library's when it's the whole library, an album's otherwise.
        return UIMenu(title: "Album", subtitle: selected?.title ?? "Library",
                      image: UIImage(systemName: selected == nil ? librarySymbol : albumSymbol),
                      children: [UIMenu(options: .displayInline, children: [wholeLibrary]),
                                 UIMenu(options: .displayInline, children: albums)])
    }

    private func visibleAnchor() -> String? {
        guard let path = leadingVisiblePath() else { return nil }
        return sections[path.section].items[path.item].photo?.id
    }

    /// The photo a level opens at when it's chosen from the menu or the keyboard, where no card is picked. Going
    /// to a more detailed level, that's where you last were in it, or in a level more detailed still, as long as
    /// the card holding that place is on screen. Otherwise, and going to a coarser level, it's where you are now.
    private func anchor(forChoosing level: Timescale) -> String? {
        guard level.rawValue > scale.rawValue else { return currentAnchor() }
        let onScreen = pathsOnScreen()
        let remembered = Timescale.allCases.filter { $0.rawValue >= level.rawValue }.compactMap { memory[$0]?.left }
        let place = remembered.first { place in path(for: place.anchor).map(onScreen.contains) ?? false }
        return place?.anchor ?? currentAnchor()
    }

    /// The cards or photos showing below the bar, in order.
    private func pathsOnScreen() -> [IndexPath] {
        let visible = visibleArea()
        return collection.indexPathsForVisibleItems.sorted().filter { path in
            guard let frame = collection.layoutAttributesForItem(at: path)?.frame else { return false }
            return collection.convert(frame, to: view).intersects(visible)
        }
    }

    /// Where you are in a level: usually the photo at the top of the screen. At the bottom end of a level
    /// that scrolls, the top of the screen isn't where you are: the grid stops there because there's nothing
    /// further, so the cards above the one you're looking at fill the screen. For example, with Oldest on top the
    /// grid opens at the bottom on the latest photos, and entering a small month near the end of the library lands
    /// at the end with other months above it. There, it's the photo you came in at if it's still on screen, and
    /// otherwise the last one on screen.
    ///
    /// A level that hasn't been scrolled since it was entered is still where you came in. With Oldest on top
    /// that photo lands at the bottom of the screen, with earlier months above it.
    private func currentAnchor() -> String? {
        let offset = collection.contentOffset.y
        let entered = memory[scale]?.enteredAnchor
        if let entered, let enteredOffset = memory[scale]?.enteredOffset, abs(offset - enteredOffset) < 1,
           path(for: entered) != nil { return entered }
        let atTop = abs(offset - clampedOffset(-.greatestFiniteMagnitude).y) < 1
        let atBottom = abs(offset - clampedOffset(.greatestFiniteMagnitude).y) < 1
        guard atBottom, !atTop else { return visibleAnchor() }
        let onScreen = pathsOnScreen()
        if let entered, let path = path(for: entered), onScreen.contains(path) { return entered }
        guard let last = onScreen.last else { return visibleAnchor() }
        return sections[last.section].items[last.item].photo?.id
    }

    /// The video or Live Photo at a point in the grid, if there is one there.
    private func motionItem(at point: CGPoint) -> (path: IndexPath, photo: Photo)? {
        guard let path = collection.indexPathForItem(at: point), let photo = tilePhoto(at: path), photo.hasMotion else { return nil }
        return (path, photo)
    }

    /// Press and hold only engages on videos and Live Photos, so holding a still photo still opens it on release.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // The edge swipe always begins, even with no level above: the screen then rubber-bands instead.
        if gestureRecognizer === edgeSwipe { return !isZooming }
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

    /// Goes up one level once the swipe has travelled a short way in from the edge, zooming out to the card
    /// holding the photo at the top of the screen. One level per swipe.
    @objc private func edgeSwiped(_ gesture: UIScreenEdgePanGestureRecognizer) {
        let up = Timescale(rawValue: scale.rawValue - 1).flatMap { isAvailable($0) ? $0 : nil }
        // With no level above (Years, or an album that doesn't span enough), the screen follows the finger with
        // growing resistance and springs back, like pulling past the end of a scroll view.
        if gesture.state == .began { edgeSwipeRubberBands = up == nil }
        if edgeSwipeRubberBands { rubberBand(gesture); return }
        switch gesture.state {
        case .began:
            edgeSwipeHandled = false
        case .changed:
            let travel = abs(gesture.translation(in: view).x)
            guard !edgeSwipeHandled, travel > 40, let up else { return }
            edgeSwipeHandled = true
            zoom(to: up, anchor: nil)
        default:
            break
        }
    }

    /// Pulls the whole screen sideways with the swipe, with the same diminishing pull as a scroll view's
    /// bounce, showing the black behind it as if there were nothing underneath, then springs it back when the
    /// finger lifts. While it's pulled aside, its corners round to match the display's. In dark mode, where the
    /// screen and the black behind it would merge, a faint ring marks its edge.
    private func rubberBand(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let screen: UIView = navigationController?.view ?? view
        switch gesture.state {
        case .began, .changed:
            let travel = gesture.translation(in: view).x
            // UIKit's bounce curve, made stiffer: the further the pull, the less the screen moves, never passing
            // `limit`, a third of the width.
            let limit = view.bounds.width / 3
            let stretched = (1 - 1 / (abs(travel) * 0.5 / limit + 1)) * limit
            // A slight tilt towards where the finger is: pulling low pushes the bottom of the screen further than
            // the top, and pulling high the reverse. Up to about a degree, growing with the pull.
            let height = view.bounds.height
            let offCentre = max(-1, min(1, (gesture.location(in: view).y - height / 2) / (height / 2)))
            let angle = -offCentre * (stretched / limit) * 1.2 * .pi / 180
            if gesture.state == .began {
                screen.layer.cornerRadius = Self.displayCornerRadius
                screen.layer.cornerCurve = .continuous
                screen.clipsToBounds = true
                landingHaptic?.cancel()
                // A pull that catches the screen on its way back shows its own ring, not the last one fading out.
                screen.layer.removeAnimation(forKey: "pullRingFade")
                // Readies the haptic engine, so the landing tap isn't late.
                landingFeedback.prepare()
            }
            let direction: CGFloat = travel < 0 ? -1 : 1
            screen.transform = CGAffineTransform(translationX: direction * stretched, y: 0).rotated(by: direction * angle)
            if traitCollection.userInterfaceStyle == .dark {
                // Fades in over the first few points, so it doesn't flash along the top and bottom of the display.
                screen.layer.borderWidth = Self.pullRingWidth
                screen.layer.borderColor = pullRingColour(strength: min(1, stretched / 16))
            }
        default:
            let bounce: CGFloat = 0.2
            // The tap lands when the screen first reaches the edge on its way back, before the small overshoot.
            // Skipped for a pull too small to feel like it left the edge.
            if abs(screen.transform.tx) > 4 {
                let haptic = DispatchWorkItem { [weak self] in self?.landingFeedback.impactOccurred(intensity: 0.7) }
                landingHaptic = haptic
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.firstArrival(duration: Motion.close, bounce: bounce),
                                              execute: haptic)
            }
            if screen.layer.borderWidth > 0 {
                // Gone by the time the screen meets the edge, so it never rests along the display's edges.
                let fade = CABasicAnimation(keyPath: "borderColor")
                fade.fromValue = screen.layer.borderColor
                fade.duration = Self.firstArrival(duration: Motion.close, bounce: bounce)
                screen.layer.borderColor = pullRingColour(strength: 0)
                screen.layer.add(fade, forKey: "pullRingFade")
            }
            UIView.animate(springDuration: Motion.close, bounce: bounce, initialSpringVelocity: 0, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                screen.transform = .identity
            } completion: { _ in
                guard screen.transform == .identity else { return }
                screen.layer.cornerRadius = 0
                screen.layer.borderWidth = 0
                screen.clipsToBounds = false
            }
        }
    }

    /// The ring around the pulled-aside screen in dark mode: the same tertiary background grey as the cards' ring.
    private static let pullRingWidth: CGFloat = 1
    private func pullRingColour(strength: CGFloat) -> CGColor {
        UIColor.tertiarySystemBackground.resolvedColor(with: traitCollection).withAlphaComponent(strength).cgColor
    }

    /// How long a spring released from rest takes to first reach its target. A UIKit spring of `duration` and
    /// `bounce` swings at 2π ÷ duration and has a damping ratio of 1 − bounce; with any bounce it reaches the
    /// target, overshoots and settles back. With none it only eases in, so it arrives at about the end.
    private static func firstArrival(duration: TimeInterval, bounce: CGFloat) -> TimeInterval {
        let natural = 2 * .pi / duration
        let damping = 1 - Double(bounce)
        guard damping < 1 else { return duration }
        let swing = natural * (1 - damping * damping).squareRoot()
        return (.pi - atan(swing / (damping * natural))) / swing
    }

    /// Close to the corner radius of current iPhone displays, so the pulled-aside screen's corners line up
    /// with the hardware. UIKit doesn't publish the exact value, so this is an approximation.
    private static let displayCornerRadius: CGFloat = 55

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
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
        guard let next, next != scale, isAvailable(next), !isZooming else { return }
        zoom(to: next, anchor: pinchAnchor)
        gesture.scale = 1
        if !UIAccessibility.isReduceMotionEnabled { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// Moves between years, months and all photos by zooming into or out of a card, as in Photos.
    ///
    /// Zooming in, `anchor` is any photo of the card being entered (a tapped card, the one under a pinch, or
    /// the one at the top of the screen), and the level opens on that card's latest month or photo: just below
    /// the bar with newest on top, at the bottom of the screen with oldest on top. Zooming out, it's the photo
    /// at the top of the screen, so the card it belongs to sits at the top: back where you were. Without Full
    /// Library, zooming in to All photos opens it at the start instead, on the latest photo. Reduce Motion swaps
    /// levels without the zoom.
    ///
    /// Zooming out and back in to the same card is a round trip: the level returns to exactly where it was left.
    /// That holds for changing level (the menu, the keyboard, a pinch), not for a tap on a card, which asks for
    /// that month or year and so passes `fromStart` to open on its latest photo.
    private func zoom(to level: Timescale, anchor: String?, fromStart: Bool = false) {
        guard level != scale else { return }
        let zoomingIn = level.rawValue > scale.rawValue
        let anchor = zoomingIn ? anchor : currentAnchor() ?? anchor
        var returning: LeftPlace?
        if zoomingIn {
            // The same card as was zoomed out to: both photos are found in it on this, coarser, level.
            if !fromStart, let place = memory[level]?.left, let anchor, let card = path(for: anchor),
               card == path(for: place.anchor) {
                returning = place
            }
            // Every level entered or passed through starts afresh from here.
            for passed in Timescale.allCases where passed.rawValue > scale.rawValue && passed.rawValue <= level.rawValue {
                memory[passed] = nil
            }
        } else {
            if let anchor, let place = placeOnScreen() {
                memory[scale, default: LevelMemory()].left = LeftPlace(anchor: anchor, item: place.id, top: place.top)
            }
            // A level skipped on the way out wasn't where you were.
            for skipped in Timescale.allCases where skipped.rawValue > level.rawValue && skipped.rawValue < scale.rawValue {
                memory[skipped] = nil
            }
        }
        // The card entered opens on its latest photo. Locked, All photos holds only the newest photos, so it
        // opens at its start, on the latest photo (the top with newest on top, the bottom with oldest on top),
        // whichever card it's entered from.
        var landing = anchor
        if let returning {
            landing = returning.anchor
        } else if zoomingIn {
            let card = anchor.flatMap(path(for:)).map { sections[$0.section].items[$0.item] }
            if level == .all && isLocked { landing = nil }
            else if case .period(let group)? = card { landing = entry(to: group)?.id ?? anchor }
        }
        var returnOffset: CGFloat?
        if zoomingIn {
            memory[scale, default: LevelMemory()].returnOffset = collection.contentOffset.y
            memory[level, default: LevelMemory()].enteredAnchor = landing
        } else {
            // Leaving this level, so where it was entered no longer applies.
            memory[scale]?.enteredAnchor = nil
            memory[scale]?.enteredOffset = nil
            returnOffset = memory[level]?.returnOffset
            memory[level]?.returnOffset = nil
        }
        animateLevelChange(zoomingIn: zoomingIn, anchor: anchor) {
            // Swaps the grid to the new level and puts it in place.
            scale = level
            rebuild(anchor: landing)
            land(on: landing, entering: zoomingIn, returningTo: returnOffset)
            if let returning { restore(returning) }
            if zoomingIn { memory[level, default: LevelMemory()].enteredOffset = collection.contentOffset.y }
        }
    }

    /// Runs `arrive`, which swaps the grid to another level, inside the zoom between the two.
    ///
    /// Zooming in, the card you're entering grows to fill the screen while the level inside it settles into
    /// place from the card's size. Zooming out, the whole screen shrinks into the card it belongs to on the
    /// coarser level. The old level is a snapshot and the new level is the live grid; both move by the same
    /// mapping between the card and the screen, so they stay lined up throughout. `anchor` is a photo of that
    /// card. Reduce Motion swaps levels without the zoom.
    private func animateLevelChange(zoomingIn: Bool, anchor: String?, arrive: () -> Void) {
        guard !UIAccessibility.isReduceMotionEnabled, view.window != nil, !isZooming,
              let snapshot = collection.snapshotView(afterScreenUpdates: false) else {
            arrive()
            return
        }
        let screen = visibleArea()
        // Zooming in, the card is on the level being left; zooming out, it's on the level arriving.
        let cardBefore = zoomingIn ? anchor.flatMap(cardFrame(for:)) : nil
        snapshot.frame = collection.frame
        view.insertSubview(snapshot, aboveSubview: collection)
        arrive()
        let cardAfter = zoomingIn ? nil : anchor.flatMap(cardFrame(for:))

        // Without a card to follow, zoom about the middle of the screen.
        let card = (zoomingIn ? cardBefore : cardAfter) ?? screen.insetBy(dx: screen.width * 0.3, dy: screen.height * 0.3)
        // The whole screen fits inside the card, so the level visibly folds into it (or opens out of it) whatever
        // the card's shape: a square month, or a wide full-width year that's nearly as wide as the screen.
        let fit = min(card.width / screen.width, card.height / screen.height)
        let intoCard = Self.transform(scale: fit, from: screen, to: card, in: snapshot.frame)
        let outOfCard = Self.transform(scale: 1 / fit, from: card, to: screen, in: snapshot.frame)
        let outgoing = zoomingIn ? outOfCard : intoCard
        collection.transform = zoomingIn ? intoCard : outOfCard
        collection.alpha = 0
        isZooming = true
        // Same timing as opening and closing a photo: in with `Motion.open`, out with `Motion.close`. The
        // crossfade takes most of that, so the two levels aren't seen overlapping for long.
        let duration = zoomingIn ? Motion.open : Motion.close
        UIView.animate(springDuration: duration, bounce: 0) {
            self.collection.transform = .identity
            snapshot.transform = outgoing
        } completion: { _ in
            snapshot.removeFromSuperview()
            self.isZooming = false
        }
        UIView.animate(withDuration: duration * 0.7, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            self.collection.alpha = 1
            snapshot.alpha = 0
        }
    }

    /// Puts a level back where it was when it was zoomed out of: the same photo or card, the same distance down
    /// the screen. Measured from that item rather than kept as a scroll position, so it holds if the layout has
    /// changed in between, as when the phone was turned.
    private func restore(_ place: LeftPlace) {
        guard let path = path(for: place.item), let frame = collection.layoutAttributesForItem(at: path)?.frame else { return }
        collection.setContentOffset(clampedOffset(frame.minY - place.top), animated: false)
        collection.layoutIfNeeded()
    }

    /// The part of the screen the grid shows, below the navigation bar, in this view's coordinates.
    private func visibleArea() -> CGRect {
        collection.frame.inset(by: UIEdgeInsets(top: collection.adjustedContentInset.top, left: 0,
                                                bottom: collection.adjustedContentInset.bottom, right: 0))
    }

    /// Where the card or tile holding a photo sits on screen, in this view's coordinates. For a year or month
    /// card it's the bento, not the title underneath.
    private func cardFrame(for id: String) -> CGRect? {
        guard let path = path(for: id), let frame = collection.layoutAttributesForItem(at: path)?.frame else { return nil }
        guard case .period = sections[path.section].items[path.item] else { return collection.convert(frame, to: view) }
        let bento = CGSize(width: frame.width, height: PeriodCell.mosaicHeight(inCardOfHeight: frame.height, largeTitle: scale == .years))
        return collection.convert(CGRect(origin: frame.origin, size: bento), to: view)
    }

    /// A transform for a view occupying `frame` that scales it uniformly by `scale` and moves `source`'s centre
    /// onto `target`'s. Transforms apply about the view's centre, which the translation accounts for.
    private static func transform(scale: CGFloat, from source: CGRect, to target: CGRect, in frame: CGRect) -> CGAffineTransform {
        guard scale.isFinite, scale > 0 else { return .identity }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        let x = target.midX - centre.x + scale * (centre.x - source.midX)
        let y = target.midY - centre.y + scale * (centre.y - source.midY)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x, ty: y)
    }

    /// Where a photo is in the grid: its own tile, or the month or year card that holds it.
    private func path(for id: String) -> IndexPath? {
        // All photos is one section of `timelinePhotos` in order, and the plain array is much the quicker to search.
        if showsPhotos { return timelinePhotos.firstIndex { $0.id == id }.map { IndexPath(item: $0, section: 0) } }
        for (section, group) in sections.enumerated() {
            for (item, entry) in group.items.enumerated() {
                switch entry {
                case .photo(let photo) where photo.id == id: return IndexPath(item: item, section: section)
                case .period(let period) where period.photos.contains(where: { $0.id == id }): return IndexPath(item: item, section: section)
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
            cell.photoView.show(photo, library: library, size: thumbnailSize(at: indexPath))
            cell.showBadge(for: photo)
            cell.endsColumn = masonry.columnEnds.contains(indexPath.item)
            cell.isAccessibilityElement = true
            cell.accessibilityElementsHidden = false
            cell.accessibilityLabel = photo.accessibleTitle
            cell.accessibilityIdentifier = "photo-\(indexPath.section)-\(indexPath.item)"
            return cell
        case .period(let group):
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "period", for: indexPath) as! PeriodCell
            cell.configure(group, library: library, months: scale == .months)
            cell.locked = !isOpen(group.photos)
            cell.accessibilityIdentifier = "period-\(indexPath.section)-\(indexPath.item)"
            return cell
        }
    }

    /// Readies the haptic engine while the finger is down, so the tap on release isn't late.
    func collectionView(_ collectionView: UICollectionView, didHighlightItemAt indexPath: IndexPath) {
        openFeedback.prepare()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // A tap opens something rather than choosing it, so nothing stays selected: otherwise VoiceOver goes on
        // reading the card or photo as Selected once you're back.
        collectionView.deselectItem(at: indexPath, animated: false)
        // Called as the finger lifts, so the tap lands with the start of the transition.
        if let cell = collectionView.cellForItem(at: indexPath) {
            openFeedback.impactOccurred(at: cell.center)
        }
        switch sections[indexPath.section].items[indexPath.item] {
        case .period(let group):
            // Locked, a card with none of the free photos offers the full version instead of opening.
            guard isOpen(group.photos) else { presentUnlock(); return }
            // Zoom into this card. Any of its photos stands for it: `zoom` picks where in it to open.
            zoom(to: scale == .years ? .months : .all, anchor: group.photos.first?.id, fromStart: true)
        case .photo:
            // The tile's thumbnail is already loaded and sharper than PhotoKit's quick first image.
            let thumbnail = (collectionView.cellForItem(at: indexPath) as? PhotoCell)?.photoView.imageView.image
            let viewer = PhotoViewerController(photos: timelinePhotos, index: indexPath.item, library: library, placeholder: thumbnail)
            viewer.onPhotoChanged = { [weak self] id in self?.reveal(id) }
            viewer.onClose = { [weak self] in self?.updateMotionPreviews() }
            // The tile's photo, with its play or Live Photo badge, and its shadow, which the viewer fades back in as
            // the photo lands.
            viewer.configureTransition { [weak self, weak viewer] in
                guard let self, let id = viewer?.currentPhoto.id, let path = self.path(for: id) else { return nil }
                // Scrolled into view first, so the tile's cell exists.
                self.reveal(id)
                guard let cell = self.collection.cellForItem(at: path) as? PhotoCell else { return nil }
                return (cell.clip, cell.shadow)
            }
            // The viewer animates its own opening, out of the tile.
            present(viewer.presentable(), animated: false)
            stopMotionPreviews()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // During a fast scroll a tile is gone in a fraction of a second, and starting its preview means reading
        // a video, or copying one out of a Live Photo, that's never seen. Previews start once the grid slows.
        let now = CACurrentMediaTime(), offset = scrollView.contentOffset.y
        var isFast = false
        if let last = lastScroll, now > last.time, scrollView.isDragging || scrollView.isDecelerating {
            isFast = abs(offset - last.offset) / (now - last.time) > scrollView.bounds.height
        }
        lastScroll = (offset, now)
        updateMotionPreviews(startingNew: !isFast && !isScrollingToBottom)
        updateMoreHint()
        updateScrollToBottom()
    }
    /// The grid's position and the time at the last scroll, for its speed.
    private var lastScroll: (offset: CGFloat, time: CFTimeInterval)?

    // MARK: Scrolling to the bottom

    /// Shows the button while the grid is away from its end. Only with oldest on top, where the end is where the
    /// grid opens, on the latest photos. Rebuilding the grid passes through other positions before it settles, so
    /// this waits for the current work to finish and looks once.
    private func updateScrollToBottom() {
        guard !scrollToBottomUpdatePending else { return }
        scrollToBottomUpdatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scrollToBottomUpdatePending = false
            let distance = self.clampedOffset(.greatestFiniteMagnitude).y - self.collection.contentOffset.y
            self.scrollToBottomButton.setShowing(self.library.oldestFirst && self.isPhotoMode && !self.sections.isEmpty
                                                 && !self.isScrollingToBottom && distance > Self.scrollToBottomDistance)
        }
    }

    private func scrollToLatest() {
        let target = clampedOffset(.greatestFiniteMagnitude)
        if UIAccessibility.isReduceMotionEnabled {
            collection.setContentOffset(target, animated: false)
            updateMotionPreviews()
        } else {
            isScrollingToBottom = true
            collection.setContentOffset(target, animated: true)
        }
        updateScrollToBottom()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        // A touch stops the scroll to the bottom, leaving the grid wherever it had got to.
        isScrollingToBottom = false
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard isScrollingToBottom else { return }
        isScrollingToBottom = false
        updateMotionPreviews()
        updateScrollToBottom()
    }

    // A scroll stopped dead, by a touch or by reaching the end, sends no further scroll to start previews from.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { updateMotionPreviews() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { updateMotionPreviews() }
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? PhotoCell)?.motion.stop()
    }

    /// The year titles in Months. Only asked for when they show: other levels give headers no height.
    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "year", for: indexPath) as! YearHeader
        header.title.text = sections[indexPath.section].title
        // A year with none of the free photos has a fainter title, like its months' names.
        header.title.textColor = sections[indexPath.section].items.contains { item in
            if case .period(let group) = item { return isOpen(group.photos) } else { return true }
        } ? .label : .tertiaryLabel
        return header
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = collectionView.bounds.width - collectionView.safeAreaInsets.left - collectionView.safeAreaInsets.right
        // Years and months. All photos uses `MasonryLayout` instead of these flow layout sizes. Months have as many
        // columns of square cards as All photos has photos; years have one fewer, of wide cards: one column on
        // iPhone, up to three on a landscape iPad.
        let years = scale == .years
        let months = CGFloat(MasonryLayout.columns(for: width))
        let columns = years ? months - 1 : months
        let itemWidth = floor((width - 2 * PeriodCell.margin - (columns - 1) * PeriodCell.columnSpacing) / columns)
        return CGSize(width: itemWidth, height: PeriodCell.height(forWidth: itemWidth, aspect: years ? 0.75 : 1, largeTitle: years))
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        .init(top: 0, left: PeriodCell.margin, bottom: 16, right: PeriodCell.margin)
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat { PeriodCell.rowSpacing(years: scale == .years) }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat { PeriodCell.columnSpacing }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> CGSize {
        guard showsYearTitles else { return .zero }
        // The first year sits under the bar; later ones get extra room above, so the break reads clearly.
        return CGSize(width: collectionView.bounds.width, height: YearHeader.font.lineHeight + (section == 0 ? 12 : 40))
    }
    /// A grid tile's thumbnail size in pixels. Prefetching and the tile itself must ask for exactly the same
    /// size, so what's prepared ahead of time is what the tile gets.
    private func thumbnailSize(at path: IndexPath) -> CGSize {
        let size = collection.collectionViewLayout.layoutAttributesForItem(at: path)?.size ?? CGSize(width: 200, height: 200)
        let scale = view.window?.screen.scale ?? traitCollection.displayScale
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// The photo tiles among `paths`, with their thumbnail sizes. Year and month cards load their own photos.
    private func thumbnails(at paths: [IndexPath]) -> [(photo: Photo, size: CGSize)] {
        paths.compactMap { path in tilePhoto(at: path).map { ($0, thumbnailSize(at: path)) } }
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        library.preheat(thumbnails(at: indexPaths))
    }
    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        library.preheat(thumbnails(at: indexPaths), stop: true)
    }
}

/// The flow layout behind Years and Months. Card sizes come from the grid's width, so a change of width asks
/// for them again as part of the bounds change itself. Waiting for the view controller's next layout pass is
/// not enough: shrinking an iPad window quickly could leave cards sized for the wider window.
private final class PeriodLayout: UICollectionViewFlowLayout {
    override func invalidationContext(forBoundsChange newBounds: CGRect) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        if let context = context as? UICollectionViewFlowLayoutInvalidationContext, newBounds.width != collectionView?.bounds.width {
            context.invalidateFlowLayoutDelegateMetrics = true
        }
        return context
    }
}
