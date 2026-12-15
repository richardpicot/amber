import UIKit

/// Three printed photos fanned out, each the app icon's hill-and-sun picture in a different light. Drawn
/// rather than bundled, so it stays sharp at any size. Decorative, so VoiceOver skips it.
final class PhotoFanView: UIView {
    /// Back left, back right, then front: dusk, a blue day, and the icon's own green.
    private static let scenes = [
        PhotoScene(sky: rgb(0.92, 0.79, 0.65), hill: rgb(0.71, 0.51, 0.37), sun: rgb(1, 0.95, 0.87)),
        PhotoScene(sky: rgb(0.66, 0.78, 0.85), hill: rgb(0.44, 0.56, 0.37), sun: rgb(0.96, 0.82, 0.48)),
        PhotoScene(sky: rgb(0.18, 0.32, 0.27), hill: rgb(0.62, 0.71, 0.57), sun: rgb(0.86, 0.67, 0.43)),
    ]
    /// Each card's turn in degrees and its offset from the centre, as a share of the card's size.
    private static let poses: [(angle: CGFloat, x: CGFloat, y: CGFloat)] = [(-9, -0.42, 0.04), (8, 0.42, 0.06), (-1, 0, 0)]
    private let cards = PhotoFanView.scenes.map { PrintedPhotoView(scene: $0) }
    private static let height: CGFloat = 250

    init() {
        super.init(frame: .zero)
        for card in cards { addSubview(card) }
        accessibilityElementsHidden = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Self.height) }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Portrait prints, sized to leave room for the turn and the shadow.
        let cardHeight = bounds.height * 0.82
        let cardWidth = cardHeight * 0.8
        for (card, pose) in zip(cards, Self.poses) {
            // Placed by bounds and centre, which a transform leaves alone, rather than by frame.
            card.bounds = CGRect(x: 0, y: 0, width: cardWidth, height: cardHeight)
            card.center = CGPoint(x: bounds.midX + pose.x * cardWidth, y: bounds.midY + pose.y * cardHeight)
            card.transform = CGAffineTransform(rotationAngle: pose.angle * .pi / 180)
        }
    }

    private static func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: 1)
    }
}

/// One picture's colours.
private struct PhotoScene {
    let sky: UIColor
    let hill: UIColor
    let sun: UIColor
}

/// A printed photo: a cream border around a simple landscape, with a soft shadow.
private final class PrintedPhotoView: UIView {
    private let picture = UIView()
    private let hill = CAShapeLayer()
    private let sun = CAShapeLayer()
    /// The icon's cream, in both light and dark mode, like a real print.
    private static let paper = UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1)
    private static let cornerRadius: CGFloat = 14

    init(scene: PhotoScene) {
        super.init(frame: .zero)
        backgroundColor = Self.paper
        layer.cornerRadius = Self.cornerRadius
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 8)
        // Rotated layers' straight edges aren't smoothed unless asked.
        layer.allowsEdgeAntialiasing = true
        picture.backgroundColor = scene.sky
        picture.layer.cornerRadius = 4
        picture.layer.cornerCurve = .continuous
        picture.clipsToBounds = true
        picture.layer.allowsEdgeAntialiasing = true
        hill.fillColor = scene.hill.cgColor
        sun.fillColor = scene.sun.cgColor
        picture.layer.addSublayer(sun)
        picture.layer.addSublayer(hill)
        addSubview(picture)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.cornerRadius).cgPath
        // A deeper border along the bottom, like an instant photo.
        let border = bounds.width * 0.08
        picture.frame = CGRect(x: border, y: border, width: bounds.width - 2 * border, height: bounds.height - border * 3.2)
        let size = picture.bounds.size
        // A hill rising from the left, dipping, then lifting at the right edge, as in the icon.
        let ground = UIBezierPath()
        ground.move(to: CGPoint(x: 0, y: size.height * 0.78))
        ground.addCurve(to: CGPoint(x: size.width, y: size.height * 0.74),
                        controlPoint1: CGPoint(x: size.width * 0.3, y: size.height * 0.42),
                        controlPoint2: CGPoint(x: size.width * 0.7, y: size.height * 0.98))
        ground.addLine(to: CGPoint(x: size.width, y: size.height))
        ground.addLine(to: CGPoint(x: 0, y: size.height))
        ground.close()
        let radius = size.width * 0.1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hill.path = ground.cgPath
        sun.path = UIBezierPath(ovalIn: CGRect(x: size.width * 0.72 - radius, y: size.height * 0.3 - radius,
                                               width: radius * 2, height: radius * 2)).cgPath
        CATransaction.commit()
    }
}
