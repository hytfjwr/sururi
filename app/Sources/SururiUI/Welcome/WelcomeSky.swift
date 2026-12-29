import AppKit
import Metal
import QuartzCore

/// Everything of the welcome that is not a control: the light over the screen, the thread, and pictures of
/// what is on its way out. It takes no clicks and no keys.
final class WelcomeSky: NSView {
    /// How far the picture of the thread goes beyond the page at the left and the top.
    static let margin = Point(60, 40)
    static func figureSize(_ place: WelcomePlace) -> Point { Point(940, 560 + Float(place.lift)) }
    /// From the top left of the screen.
    static func figureRect(_ place: WelcomePlace) -> CGRect {
        let size = figureSize(place)
        return CGRect(x: place.left - CGFloat(margin.x), y: place.top - CGFloat(margin.y), width: CGFloat(size.x), height: CGFloat(size.y))
    }
}
