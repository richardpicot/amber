import UIKit

/// A masonry ("waterfall") grid: equal-width columns where each tile keeps its photo's shape,
/// and each tile goes into whichever column is currently shortest. The column ends stay ragged,
/// so the grid reads as a loose collage rather than rows of squares.
final class MasonryLayout: UICollectionViewLayout {
    var spacing: CGFloat = 8

    /// Sets what the grid shows. `ratios` is the height-to-width ratio of each tile in order, such as 1.33 for
    /// a portrait photo: see `tileRatio`. `buildingFromEnd` is which end of them the grid is built from. Tiles
    /// are placed one at a time, each depending on those before it, so the end that's built from keeps its
    /// arrangement when photos are added at the other end. That end should be the newest photos, which are read
    /// first and shown while the rest arrive: the first tile with newest on top, the last with oldest on top.
    ///
    /// Call it alongside `reloadData()`. Tiles are placed again only if something here has changed, so going
    /// back to the same photos costs nothing.
    func show(ratios: [CGFloat], buildingFromEnd: Bool) {
        guard ratios != self.ratios || buildingFromEnd != buildsFromEnd else { return }
        self.ratios = ratios
        buildsFromEnd = buildingFromEnd
        needsPlacing = true
    }

    private var ratios: [CGFloat] = []
    private var buildsFromEnd = false
    /// Every tile's frame at the current width.
    private var frames: [CGRect] = []
    /// Layout attributes for the tiles the collection view has asked about, by item: the few on screen, out of
    /// what can be tens of thousands of tiles.
    private var attributes: [Int: UICollectionViewLayoutAttributes] = [:]
    private var contentHeight: CGFloat = 0
    private var tallestItem: CGFloat = 0
    /// The items that end a column, with nothing below them.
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

    /// The same grid built from the last photo instead of the first: the tiles are placed in reverse order, then
    /// the whole grid is turned upside down and left to right. The last photo sits at the bottom right with the
    /// one before it to its left, the bottom edge is flush and the top is ragged. However many photos come
    /// before them, the last ones keep the same arrangement, measured from the bottom. Frames come out in the
    /// photos' order, and their `maxY` never decreases.
    static func framesFromEnd(ratios: [CGFloat], width: CGFloat, columns: Int, spacing: CGFloat) -> [CGRect] {
        // The composed layouts for a few photos read top to bottom either way.
        if ratios.count <= 3 { return frames(ratios: ratios, width: width, columns: columns, spacing: spacing) }
        let placed = frames(ratios: ratios.reversed(), width: width, columns: columns, spacing: spacing)
        let height = (placed.map(\.maxY).max() ?? 0) + spacing
        return placed.reversed().map { frame in
            CGRect(x: width - frame.maxX, y: height - frame.maxY, width: frame.width, height: frame.height)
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

    /// Whether what's shown has changed since the tiles were last placed.
    private var needsPlacing = true
    /// The width the tiles were last placed for.
    private var placedFor: CGFloat = -1
    /// Whether `frames` is in order of the tiles' bottom edges rather than their tops.
    private var sortedByBottom = false

    /// Places every tile, but only when the photos or the width have changed. The tiles span the collection view's
    /// whole width, ignoring the safe area at its sides, so the grid runs edge to edge as it does in Photos: under
    /// the Dynamic Island of an iPhone in landscape and under iPhone Duo's vertical status bar. The collection
    /// view also asks for a new layout whenever its insets change, which moves no tile, so there's nothing to
    /// place again then.
    override func prepare() {
        super.prepare()
        guard let collectionView, collectionView.numberOfSections > 0 else {
            frames = []; attributes = [:]
            contentHeight = 0; tallestItem = 0; columnEnds = []; needsPlacing = true
            return
        }
        let width = collectionView.bounds.width
        let count = collectionView.numberOfItems(inSection: 0)
        guard needsPlacing || width != placedFor || count != frames.count else { return }
        needsPlacing = false
        placedFor = width
        // One ratio for each item. They're set together, so the counts match; were they ever not to, a tile
        // without a ratio is square rather than a crash.
        let ratios = ratios.count == count ? ratios : (0..<count).map { $0 < ratios.count ? ratios[$0] : 1 }
        let columns = Self.columns(for: width)
        frames = buildsFromEnd ? Self.framesFromEnd(ratios: ratios, width: width, columns: columns, spacing: spacing)
            : Self.frames(ratios: ratios, width: width, columns: columns, spacing: spacing)
        sortedByBottom = buildsFromEnd && ratios.count > 3
        attributes = [:]
        tallestItem = frames.map(\.height).max() ?? 0
        contentHeight = (frames.map(\.maxY).max() ?? 0) + spacing
        columnEnds = Self.columnEnds(frames)
    }

    private func attributes(at item: Int) -> UICollectionViewLayoutAttributes {
        if let made = attributes[item] { return made }
        let made = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: item, section: 0))
        made.frame = frames[item]
        attributes[item] = made
        return made
    }

    /// The indices of `frames` that end a column: in each column, by its left edge, the one reaching lowest.
    static func columnEnds(_ frames: [CGRect]) -> Set<Int> {
        var lowest: [CGFloat: Int] = [:]
        for (index, frame) in frames.enumerated() {
            let column = frame.minX.rounded()
            if let current = lowest[column], frames[current].maxY >= frame.maxY { continue }
            lowest[column] = index
        }
        return Set(lowest.values)
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: contentHeight)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        // Built from the first photo, the tiles' tops are in order; built from the last, their bottoms are.
        // Either way a binary search skips to the first tile that could reach into the rect, and the scan stops
        // at the first that's past it. A tile is at most `tallestItem` high, which bounds how far its other
        // edge can be from the one that's in order.
        let edge: (CGRect) -> CGFloat = sortedByBottom ? { $0.maxY } : { $0.minY }
        let first = sortedByBottom ? rect.minY : rect.minY - tallestItem
        let last = sortedByBottom ? rect.maxY + tallestItem : rect.maxY
        var low = 0, high = frames.count
        while low < high {
            let middle = (low + high) / 2
            if edge(frames[middle]) < first { low = middle + 1 } else { high = middle }
        }
        var visible: [UICollectionViewLayoutAttributes] = []
        for item in low..<frames.count {
            if edge(frames[item]) > last { break }
            if frames[item].intersects(rect) { visible.append(attributes(at: item)) }
        }
        return visible
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        indexPath.section == 0 && frames.indices.contains(indexPath.item) ? attributes(at: indexPath.item) : nil
    }

    /// Scrolling keeps the layout; rotating or resizing the window recomputes it.
    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }
}
