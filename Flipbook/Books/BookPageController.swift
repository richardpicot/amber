import UIKit

final class BookPageController: UIViewController {
    let index: Int
    private let group: PhotoGroup
    private let photos: [Photo]
    private let library: PhotoLibrary
    private let colorIndex: Int
    private var tiles: [PhotoImageView] = []
    private var requestedSize = CGSize.zero
    private let month = label(font: .systemFont(ofSize: 11, weight: .medium), color: UIColor(white: 0.38, alpha: 1))
    private let folio = label(font: .systemFont(ofSize: 10, weight: .regular), color: UIColor(white: 0.38, alpha: 1))
    var onPhoto: ((Photo) -> Void)?
    var onOpen: (() -> Void)?

    init(index: Int, group: PhotoGroup, photos: [Photo], colorIndex: Int, library: PhotoLibrary) {
        self.index = index; self.group = group; self.photos = photos; self.colorIndex = colorIndex; self.library = library
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 1)
        if index == 0 {
            let cover = BookCoverView()
            cover.configure(group, colorIndex: colorIndex, library: library)
            view.addSubview(cover)
            cover.pin(to: view)
            let button = UIButton(type: .custom)
            button.accessibilityLabel = "Open \(group.title) photo book"
            button.accessibilityIdentifier = "openBook"
            button.addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchUpInside)
            view.addSubview(button)
            button.pin(to: view)
        } else {
            month.text = photos.first?.date?.formatted(.dateTime.month(.wide).year()).uppercased() ?? "MEMORIES"
            folio.text = "\(index)"
            folio.textAlignment = .center
            view.addSubview(month)
            view.addSubview(folio)
            for (position, photo) in photos.enumerated() {
                let tile = PhotoImageView()
                tile.tag = position
                tile.isAccessibilityElement = true
                tile.accessibilityTraits = .button
                tile.accessibilityLabel = photo.accessibleTitle
                tile.accessibilityHint = "View full photo"
                tile.accessibilityIdentifier = "collagePhoto-\(position)"
                tile.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
                view.addSubview(tile)
                tiles.append(tile)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard index > 0 else { return }
        let inset = max(18, view.bounds.width * 0.065)
        month.frame = CGRect(x: inset, y: 18, width: view.bounds.width - inset * 2, height: 26)
        folio.frame = CGRect(x: 0, y: view.bounds.height - 30, width: view.bounds.width, height: 16)
        let area = CGRect(x: inset, y: 58, width: view.bounds.width - inset * 2, height: max(0, view.bounds.height - 104))
        let frames = Self.frames(count: photos.count, in: area, alternate: index % 2 == 0)
        for (tile, frame) in zip(tiles, frames) { tile.frame = frame }
        if requestedSize != view.bounds.size {
            requestedSize = view.bounds.size
            let screenScale = view.window?.screen.scale ?? 3
            for (tile, photo) in zip(tiles, photos) {
                tile.show(photo, library: library, size: CGSize(width: tile.bounds.width * screenScale, height: tile.bounds.height * screenScale))
            }
        }
    }

    func source(for id: String) -> UIView? {
        guard let index = photos.firstIndex(where: { $0.id == id }), tiles.indices.contains(index) else { return nil }
        return tiles[index]
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard let index = gesture.view?.tag else { return }
        onPhoto?(photos[index])
    }

    /// Deterministic collage templates: no overlap, no cropped page edges, and no more than six tiles.
    static func frames(count: Int, in rect: CGRect, alternate: Bool) -> [CGRect] {
        guard count > 0 else { return [] }
        let gap: CGFloat = 8
        let w = rect.width, h = rect.height
        func frame(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: rect.minX + x, y: rect.minY + y, width: width, height: height)
        }
        if count == 1 { return [rect] }
        if count == 2 {
            return [frame(0, 0, w, (h - gap) / 2), frame(0, (h + gap) / 2, w, (h - gap) / 2)]
        }
        if count == 3 {
            let hero = (h - gap) * 0.61
            return [frame(0, 0, w, hero), frame(0, hero + gap, (w - gap) / 2, h - hero - gap), frame((w + gap) / 2, hero + gap, (w - gap) / 2, h - hero - gap)]
        }
        if count == 5 {
            let hero = (h - gap * 2) * 0.43
            let small = (h - hero - gap * 2) / 2
            return [frame(0, 0, w, hero)] + (0..<4).map { i in
                frame(CGFloat(i % 2) * (w + gap) / 2, hero + gap + CGFloat(i / 2) * (small + gap), (w - gap) / 2, small)
            }
        }
        let rows = count == 4 ? 2 : 3
        let rowHeight = (h - CGFloat(rows - 1) * gap) / CGFloat(rows)
        return (0..<min(count, 6)).map { i in
            let leftWidth = (w - gap) * (alternate ? 0.58 : 0.5)
            return frame(i % 2 == 0 ? 0 : leftWidth + gap, CGFloat(i / 2) * (rowHeight + gap), i % 2 == 0 ? leftWidth : w - leftWidth - gap, rowHeight)
        }
    }
}
