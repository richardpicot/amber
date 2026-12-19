import UIKit

/// A masonry ("waterfall") grid: equal-width columns where each tile keeps its photo's shape,
/// and each tile goes into whichever column is currently shortest. The column ends stay ragged,
/// so the grid reads as a loose collage rather than rows of squares.
final class MasonryLayout: UICollectionViewLayout {
    /// The height-to-width ratio for each item, such as 1.33 for a portrait photo.
    var heightRatio: (IndexPath) -> CGFloat = { _ in 1 }
    var spacing: CGFloat = 8

    private var attributes: [UICollectionViewLayoutAttributes] = []
    private var contentHeight: CGFloat = 0
    private var tallestItem: CGFloat = 0
    /// The items that end a column, with nothing below them: the last one placed in each.
    private(set) var columnEnds: Set<Int> = []

    /// A tile's height ratio: the photo's own shape, nudged taller or shorter by a variation picked from
    /// its identifier. Most camera photos share one shape, so without the nudge the columns line up
    /// into rigid rows. The pick is stable, so a photo keeps its tile across launches and new photos.
    /// The result stays between 0.66 (landscape) and 1.6 (tall portrait); the thumbnail is cropped to fit.
    static func tileRatio(width: Int, height: Int, id: String) -> CGFloat {
        guard width > 0, height > 0 else { return 1 }
        let variations: [CGFloat] = [0.8, 0.9, 1, 1.15, 1.3]
        let ratio = CGFloat(height) / CGFloat(width) * variations[Int(StableHash.of(id) % UInt64(variations.count))]
        return min(max(ratio, 0.66), 1.6)
    }

    /// How far the tiles keep in from each side of `view`: its safe area, such as the Dynamic Island and rounded
    /// corners of an iPhone in landscape, except on the edge holding iPhone Duo's vertical status bar. Photos run
    /// under that, as they do under the status bar at the top.
    static func sideInsets(of view: UIView) -> (left: CGFloat, right: CGFloat) {
        var left = view.safeAreaInsets.left, right = view.safeAreaInsets.right
        if #available(iOS 27.1, *) {
            let rightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            switch view.traitCollection.verticalBarEdge {
            case .leading: if rightToLeft { right = 0 } else { left = 0 }
            case .trailing: if rightToLeft { left = 0 } else { right = 0 }
            default: break
            }
        }
        return (left, right)
    }

    /// Two columns on iPhone and in narrow iPad windows, three on a portrait iPad, and four once the width is past
    /// any portrait iPad (the 13-inch is 1032 points), which in practice means a landscape iPad or a wide window.
    static func columns(for width: CGFloat) -> Int { width > 1050 ? 4 : width > 650 ? 3 : 2 }

    /// Places tiles of the given height ratios into columns. Pure and deterministic, so it can be tested
    /// without a collection view. Frames come out in placement order, and their `minY` never decreases.
    static func frames(ratios: [CGFloat], width: CGFloat, columns: Int, spacing: CGFloat) -> [CGRect] {
        guard columns > 0, width > 0 else { return [] }
        // A few photos would leave the columns lopsided, with a gap under the shorter one, so they get a
        // composed layout instead.
        if ratios.count <= 3 { return smallFrames(ratios: ratios, width: width, spacing: spacing) }
        let columnWidth = (width - spacing * CGFloat(columns + 1)) / CGFloat(columns)
        var bottoms = Array(repeating: spacing, count: columns)
        return ratios.map { ratio in
            // `min` with `firstIndex` breaks ties to the left, so the first two photos sit side by side.
            let column = bottoms.firstIndex(of: bottoms.min()!)!
            let height = (columnWidth * ratio).rounded()
            let frame = CGRect(x: spacing + CGFloat(column) * (columnWidth + spacing), y: bottoms[column], width: columnWidth, height: height)
            bottoms[column] = frame.maxY + spacing
            return frame
        }
    }

    /// One to three photos, laid out to fill the width: one photo on its own; two side by side, the same
    /// size; three as one wide photo over a matching pair. Photos are cropped to fit their tiles.
    static func smallFrames(ratios: [CGFloat], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        let inner = width - spacing * 2
        switch ratios.count {
        case 0:
            return []
        case 1:
            return [CGRect(x: spacing, y: spacing, width: inner, height: (inner * ratios[0]).rounded())]
        case 2:
            return row(ratios, y: spacing, width: inner, spacing: spacing)
        default:
            // The first photo across the top, kept no taller than it is wide so the pair below stays in view.
            let top = CGRect(x: spacing, y: spacing, width: inner, height: (inner * min(ratios[0], 1)).rounded())
            return [top] + row(Array(ratios[1...2]), y: top.maxY + spacing, width: inner, spacing: spacing)
        }
    }

    /// Photos side by side in equal-width tiles of one shared height, filling `width`. The height follows
    /// the photos' average shape, so a pair of portraits stays tall and a pair of landscapes stays wide.
    private static func row(_ ratios: [CGFloat], y: CGFloat, width: CGFloat, spacing: CGFloat) -> [CGRect] {
        let count = CGFloat(ratios.count)
        let tileWidth = ((width - spacing * (count - 1)) / count).rounded(.down)
        let height = (tileWidth * ratios.reduce(0, +) / count).rounded()
        return ratios.indices.map { index in
            let x = spacing + CGFloat(index) * (tileWidth + spacing)
            // The last tile takes up any rounding, so the row always reaches the margin.
            let isLast = index == ratios.count - 1
            return CGRect(x: x, y: y, width: isLast ? spacing + width - x : tileWidth, height: height)
        }
    }

    /// Whether the photos have changed since the tiles were last placed.
    private var dataChanged = true
    /// The width and side insets the tiles were last placed for.
    private var placedFor: (width: CGFloat, left: CGFloat, right: CGFloat) = (-1, 0, 0)

    override func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        super.invalidateLayout(with: context)
        if context.invalidateDataSourceCounts { dataChanged = true }
    }

    /// Places every tile, but only when the photos, the width or the side insets have changed. The collection
    /// view also asks for a new layout whenever its insets change, which happens on every frame while the
    /// navigation bar tucks away or comes back; placing every tile again each time made scrolling judder.
    override func prepare() {
        super.prepare()
        guard let collectionView, collectionView.numberOfSections > 0 else {
            attributes = []; contentHeight = 0; dataChanged = true; return
        }
        // Turning the phone the other way round swaps the sides without changing the width, so both sides are
        // part of what the placement depends on.
        let insets = Self.sideInsets(of: collectionView)
        let key = (width: collectionView.bounds.width, left: insets.left, right: insets.right)
        guard dataChanged || key != placedFor else { return }
        dataChanged = false
        placedFor = key
        let width = key.width - key.left - key.right
        let count = collectionView.numberOfItems(inSection: 0)
        let paths = (0..<count).map { IndexPath(item: $0, section: 0) }
        let frames = Self.frames(ratios: paths.map(heightRatio), width: width, columns: Self.columns(for: width), spacing: spacing)
            .map { $0.offsetBy(dx: key.left, dy: 0) }
        attributes = zip(paths, frames).map { path, frame in
            let item = UICollectionViewLayoutAttributes(forCellWith: path)
            item.frame = frame
            return item
        }
        tallestItem = frames.map(\.height).max() ?? 0
        contentHeight = (frames.map(\.maxY).max() ?? 0) + spacing
        columnEnds = Self.columnEnds(frames)
    }

    /// The indices of `frames` that end a column: in each column, by its left edge, the last one placed.
    static func columnEnds(_ frames: [CGRect]) -> Set<Int> {
        var last: [CGFloat: Int] = [:]
        for (index, frame) in frames.enumerated() { last[frame.minX.rounded()] = index }
        return Set(last.values)
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: contentHeight)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        // Tiles are placed top-down, so their tops are sorted. A binary search skips everything that ends
        // above the rect: no tile starting more than one tile-height above it can reach into it.
        var low = 0, high = attributes.count
        let earliestTop = rect.minY - tallestItem
        while low < high {
            let middle = (low + high) / 2
            if attributes[middle].frame.minY < earliestTop { low = middle + 1 } else { high = middle }
        }
        var visible: [UICollectionViewLayoutAttributes] = []
        for item in attributes[low...] {
            if item.frame.minY > rect.maxY { break }
            if item.frame.intersects(rect) { visible.append(item) }
        }
        return visible
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        indexPath.section == 0 && attributes.indices.contains(indexPath.item) ? attributes[indexPath.item] : nil
    }

    /// Scrolling keeps the layout; rotating or resizing the window recomputes it.
    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }
}
