import Observation
import SwiftUI
import UIKit

/// Starts the welcome's entrance. The welcome screen sets `started` once it has appeared, so the timing runs from
/// when the screen is first seen rather than from when its views were made.
@Observable
final class WelcomeEntrance {
    var started = false
}

/// The welcome's gem, title and description, and their entrance. In SwiftUI because UIKit can't blur a view's own
/// drawing: here each part comes into focus with a real blur as it fades in and rises.
///
/// Timed from the hero entrance that animations.dev's "Train your judgement" lesson picks as the better one
/// (version A), measured frame by frame: every part takes the same second on CSS's `ease` curve, from a 10-point
/// blur, and what differs is when it starts. The gem leads, as the hero, growing slightly as it comes into focus.
/// The title follows 0.3 s later and the description 0.3 s after that. The Get Started button, which stays in UIKit,
/// comes last.
///
/// The blur is SwiftUI's `blur` modifier, which it hands to Core Animation to draw outside the app. Drawing a blur
/// itself, as a `TextRenderer` does to reveal text a line at a time, makes SwiftUI compile GPU shaders on the main
/// thread the first time, which froze this entrance for about a second on the first launch, the only launch that
/// shows it.
struct WelcomeHeader: View {
    let entrance: WelcomeEntrance
    /// The gem from the app icon. A UIKit view, shared with the unlock sheet, with its own press and glow.
    let gem: GemView

    static let duration: TimeInterval = 1
    static let blur: CGFloat = 10
    /// When each part starts, counted from the screen appearing.
    static let gemStart: TimeInterval = 0.2
    static let titleStart: TimeInterval = 0.5
    static let descriptionStart: TimeInterval = 0.8

    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24

    var body: some View {
        let started = entrance.started
        VStack(spacing: 0) {
            GemRepresentable(gem: gem)
                .modifier(Arrival(started: started, start: Self.gemStart, rise: 9, scale: 0.9))
                .padding(.bottom, 60)

            Text("Welcome to Amber")
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
                .modifier(Arrival(started: started, start: Self.titleStart, rise: 9))
                .padding(.bottom, 10)

            Text("A simple, view-only photo library for little ones to explore freely, with no option to delete, edit, or share.")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(maxWidth: 300)
                .modifier(Arrival(started: started, start: Self.descriptionStart, rise: 12))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One part's entrance: from hidden, blurred, lower down and optionally smaller, to in place, all on one curve.
private struct Arrival: ViewModifier {
    var started: Bool
    /// Seconds after the entrance starts.
    var start: TimeInterval
    /// How far below its place it starts, in points.
    var rise: CGFloat
    var scale: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Reduce Motion: no blur, movement or delay; every part simply fades in together.
        let still = started || reduceMotion
        content
            .opacity(started ? 1 : 0)
            .blur(radius: still ? 0 : WelcomeHeader.blur)
            .scaleEffect(still ? 1 : scale)
            .offset(y: still ? 0 : rise)
            .animation(reduceMotion ? .easeOut(duration: 0.5)
                                    : .timingCurve(0.25, 0.1, 0.25, 1, duration: WelcomeHeader.duration).delay(start),
                       value: started)
    }
}

/// The UIKit gem, placed in SwiftUI at its own size.
private struct GemRepresentable: UIViewRepresentable {
    let gem: GemView

    func makeUIView(context: Context) -> GemView { gem }
    func updateUIView(_ uiView: GemView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GemView, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }
}
