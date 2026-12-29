import UIKit

/// Every number behind the grid's shadows, in one place.
struct ShadowValues: Equatable, Sendable {
    // The coloured glow: a blurred copy of the photos peeking out below them.
    /// How strong the glow is. Light mode only: on a black page it reads as a glow of light, not a shadow.
    var glowOpacity = 0.35
    /// The glow's blur, in points. It fades out over about three times this past the photo's edge.
    var glowBlur = 8.0
    /// Pulls the glow in from the edge of its fade, in points, so less of it shows around the sides.
    var glowInset = 10.0
    /// How far the glow sits below the photo, in points.
    var glowDrop = 7.0
    /// Extra colour, since blurring and fading mutes it. 1 is the photo's own.
    var glowSaturation = 1.2
    /// Screen points per pixel of the glow image. Higher is coarser and cheaper.
    var glowResolution = 6.0

    // The soft grey shadow under every photo and card.
    var softOpacity = 0.06
    var softRadius = 18.0
    var softOffset = 8.0

    // The fine edge shadows, in light mode. Dark mode keeps only the ring, in a system colour.
    var ringOpacity = 0.1
    var nearOpacity = 0.04
    var nearRadius = 5.0
    var nearOffset = 5.0
    var farOpacity = 0.07
    var farRadius = 12.5
    var farOffset = 10.0
    /// How much stronger the edge shadows get while a photo or card is pressed.
    var pressedFactor = 4.0 / 3
}

@MainActor
enum ShadowStyle {
    /// The values in use.
    static let values = ShadowValues()
}
