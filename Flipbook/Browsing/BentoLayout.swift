import CoreGraphics

/// Lays out the small bento of photos on a year or month card: one feature photo and a few smaller ones,
/// picked from across the period so the card reads as a cross-section rather than its first few shots.
enum BentoLayout {
    /// The most photos a card shows. Cards are half the screen wide, so more would be too small to read.
    static let maxTiles = 5

    /// Templates on a 6 × 6 grid, keyed by how many photos they hold. The first rect is the feature photo.
    /// Each count has a few arrangements so neighbouring cards don't all look the same.
    static let templates: [Int: [[CGRect]]] = [
        1: [[r(0, 0, 6, 6)]],
        2: [[r(0, 0, 3, 6), r(3, 0, 3, 6)],
            [r(0, 0, 6, 4), r(0, 4, 6, 2)]],
        3: [[r(0, 0, 4, 6), r(4, 0, 2, 3), r(4, 3, 2, 3)],
            [r(2, 0, 4, 6), r(0, 0, 2, 3), r(0, 3, 2, 3)],
            [r(0, 0, 6, 4), r(0, 4, 3, 2), r(3, 4, 3, 2)]],
        4: [[r(0, 0, 6, 4), r(0, 4, 2, 2), r(2, 4, 2, 2), r(4, 4, 2, 2)],
            [r(0, 0, 4, 4), r(4, 0, 2, 4), r(0, 4, 3, 2), r(3, 4, 3, 2)],
            [r(0, 0, 3, 6), r(3, 0, 3, 2), r(3, 2, 3, 2), r(3, 4, 3, 2)]],
        5: [[r(0, 0, 4, 4), r(4, 0, 2, 2), r(4, 2, 2, 2), r(0, 4, 3, 2), r(3, 4, 3, 2)],
            [r(2, 0, 4, 4), r(0, 0, 2, 2), r(0, 2, 2, 2), r(0, 4, 3, 2), r(3, 4, 3, 2)],
            [r(0, 0, 3, 3), r(3, 0, 3, 3), r(0, 3, 2, 3), r(2, 3, 2, 3), r(4, 3, 2, 3)],
            [r(0, 0, 3, 4), r(3, 0, 3, 2), r(3, 2, 3, 2), r(0, 4, 3, 2), r(3, 4, 3, 2)]]
    ]

    private static func r(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    /// Indices of `count` photos spread evenly through `total`, from the middle of each equal slice,
    /// so a month card shows its start, middle and end rather than one afternoon.
    static func crossSection(of total: Int, count: Int) -> [Int] {
        let count = min(count, total)
        guard count > 0 else { return [] }
        return (0..<count).map { min(total - 1, Int((Double($0) + 0.5) * Double(total) / Double(count))) }
    }

    /// The template for a card, chosen from the card's id so it keeps the same arrangement on every launch.
    static func template(photoCount: Int, id: String) -> [CGRect] {
        let count = min(max(photoCount, 1), maxTiles)
        let options = templates[count] ?? [[r(0, 0, 6, 6)]]
        return options[Int(StableHash.of(id) % UInt64(options.count))]
    }

    /// Converts a template's grid rects into frames in a `size` area, with `gap` points between tiles
    /// and none at the outer edges.
    static func frames(for template: [CGRect], in size: CGSize, gap: CGFloat) -> [CGRect] {
        func edge(_ unit: CGFloat, along length: CGFloat, leading: Bool) -> CGFloat {
            if unit <= 0 { return 0 }
            if unit >= 6 { return length }
            return (unit / 6 * length + (leading ? gap / 2 : -gap / 2)).rounded()
        }
        return template.map { unit in
            let minX = edge(unit.minX, along: size.width, leading: true)
            let maxX = edge(unit.maxX, along: size.width, leading: false)
            let minY = edge(unit.minY, along: size.height, leading: true)
            let maxY = edge(unit.maxY, along: size.height, leading: false)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }
}

/// FNV-1a: a tiny hash that, unlike Swift's `hashValue`, gives the same answer on every launch, so layouts
/// chosen from an id stay put.
enum StableHash {
    static func of(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return hash
    }
}
