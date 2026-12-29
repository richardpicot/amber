import CoreImage
import UIKit

/// A soft, blurred copy of a photo or card that sits behind it and peeks out below like a shadow, so the
/// shadow takes on some of the photo's colour, as if lit by it. The card in front always covers the middle,
/// so only the blurred edge shows. Made from a tiny copy of the pictures, blurred once off the main thread
/// and cached, so it costs almost nothing to draw while scrolling.
enum AmbientGlow {
    /// One picture in the glow: its image and where it sits, in points, within the card or tile.
    struct Piece {
        let image: UIImage
        let frame: CGRect
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let queue = DispatchQueue(label: "AmbientGlow", qos: .utility)
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 500
        return cache
    }()

    /// How strong the glow is: off in dark mode, where coloured light around photos on a black page reads as
    /// a glow rather than a shadow.
    @MainActor static func opacity(for traits: UITraitCollection) -> CGFloat {
        traits.userInterfaceStyle == .dark ? 0 : ShadowStyle.values.glowOpacity
    }

    /// Where the glow view goes behind a card or tile filling `bounds`: the room left for the blur, pulled in
    /// a little and dropped, so the colour shows mostly below, like a shadow.
    @MainActor static func frame(around bounds: CGRect) -> CGRect {
        let values = ShadowStyle.values
        let spread = padding(values) * values.glowResolution - values.glowInset
        return bounds.insetBy(dx: -spread, dy: -spread).offsetBy(dx: 0, dy: values.glowDrop)
    }

    /// Room around the pictures for the blur to fade out fully, in whole glow pixels: three times the blur, by
    /// which point a Gaussian blur has all but vanished, so the glow never ends in a hard edge.
    private static func padding(_ values: ShadowValues) -> CGFloat {
        max(1, (3 * values.glowBlur / values.glowResolution).rounded(.up))
    }

    /// Puts a glow in its view. One that had to be made fades in, as late photos do, so it doesn't pop; one
    /// from the cache just shows, so scrolling stays crisp.
    @MainActor static func show(_ glow: UIImage?, in view: UIImageView, fading: Bool) {
        guard fading else { view.image = glow; return }
        UIView.transition(with: view, duration: fadeIn, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            view.image = glow
        }
    }
    private static let fadeIn: TimeInterval = 0.25

    /// How many times each photo has been edited while the app has been open. Part of a tile's cache key, so a
    /// photo edited in Photos gets a glow made from its new picture rather than the cached one.
    @MainActor private static var edits: [String: Int] = [:]
    @MainActor static func photosEdited(_ ids: Set<String>) { for id in ids { edits[id, default: 0] += 1 } }
    /// The cache key for a photo's own glow.
    @MainActor static func key(for id: String) -> String { edits[id].map { "\(id)@\($0)" } ?? id }

    /// Makes the glow for `pieces` laid out in a card or tile of `size` points, with the card's or tile's own
    /// `cornerRadius` so no colour pokes out past its corners, then calls back on the main thread. `key` names what's shown, so a glow is only made once.
    @MainActor static func make(key: String, size: CGSize, cornerRadius: CGFloat, pieces: [Piece], completion: @escaping @MainActor (UIImage?) -> Void) {
        // A Swift string crosses to the background queue; the cache compares keys by value, so a fresh NSString
        // made from it finds the same glow.
        let cacheKey = "\(key)|\(Int(size.width))x\(Int(size.height))"
        if let cached = cache.object(forKey: cacheKey as NSString) { completion(cached); return }
        // A tile asks twice in quick succession, as its quick first image and then its sharp one arrive. If the
        // first glow is still being made, the second waits for it rather than making another.
        if waiting[cacheKey] != nil { waiting[cacheKey]?.append(completion); return }
        waiting[cacheKey] = [completion]
        let values = ShadowStyle.values
        queue.async {
            let glow = render(size: size, cornerRadius: cornerRadius, pieces: pieces, values: values)
            if let glow { cache.setObject(glow, forKey: cacheKey as NSString) }
            DispatchQueue.main.async {
                for completion in waiting.removeValue(forKey: cacheKey) ?? [] { completion(glow) }
            }
        }
    }
    /// Who is waiting for each glow that's being made, by cache key.
    @MainActor private static var waiting: [String: [@MainActor (UIImage?) -> Void]] = [:]

    private static func render(size: CGSize, cornerRadius: CGFloat, pieces: [Piece], values: ShadowValues) -> UIImage? {
        guard size.width > 0, size.height > 0, !pieces.isEmpty, values.glowResolution > 0 else { return nil }
        let scale = 1 / values.glowResolution
        let padding = padding(values)
        let canvas = CGSize(width: (size.width * scale).rounded(.up) + 2 * padding,
                            height: (size.height * scale).rounded(.up) + 2 * padding)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        // The pictures, shrunk onto a clear canvas with room around them, so the blur fades out at the edges.
        let small = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            let shape = CGRect(x: padding, y: padding, width: size.width * scale, height: size.height * scale)
            UIBezierPath(roundedRect: shape, cornerRadius: cornerRadius * scale).addClip()
            for piece in pieces {
                let rect = CGRect(x: padding + piece.frame.minX * scale, y: padding + piece.frame.minY * scale,
                                  width: piece.frame.width * scale, height: piece.frame.height * scale)
                context.cgContext.saveGState()
                context.cgContext.clip(to: rect)
                piece.image.draw(in: aspectFill(piece.image.size, in: rect))
                context.cgContext.restoreGState()
            }
        }
        guard let input = CIImage(image: small) else { return nil }
        let extent = input.extent
        let glow = input
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: values.glowSaturation])
            .applyingGaussianBlur(sigma: values.glowBlur / values.glowResolution)
            .cropped(to: extent)
        guard let image = context.createCGImage(glow, from: extent) else { return nil }
        return UIImage(cgImage: image)
    }

    /// `size` scaled to cover `rect`, centred, as a photo fills its tile.
    private static func aspectFill(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let fill = max(rect.width / size.width, rect.height / size.height)
        let drawn = CGSize(width: size.width * fill, height: size.height * fill)
        return CGRect(x: rect.midX - drawn.width / 2, y: rect.midY - drawn.height / 2, width: drawn.width, height: drawn.height)
    }
}
