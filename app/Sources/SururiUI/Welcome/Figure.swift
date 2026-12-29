import simd

/// What the thread draws on each page. All of them are one line, on the 820 by 520 points of the page.
enum Figure: CaseIterable {
    /// The mark, from the icon of the app.
    case mark
    /// What macOS asks is allowed.
    case check
    /// The key that switches the input source.
    case globe
    /// The line that is written on.
    case paper
    /// From a short text to a long one, twice.
    case short
    /// Around the icon in the menu bar, and on to the settings.
    case menu
    /// In the small page: from below its edge, and around the button that has to be pressed.
    case under, allow

    /// The path of the mark in art/mark/strokes.svg, on a square of 1000. Its brush is 88 wide.
    static let markPath = "M634 719 C619 649 604 579 588 509 C569 428 549 348 520 259 C506 215 490 169 472 169 C456 169 438 209 424 249 C397 326 385 399 368 469 C354 527 335 583 310 639 C291 680 269 722 234 731 C208 737 176 726 160 705 C141 680 144 641 158 609 C175 570 209 541 248 519 C297 491 355 474 414 463 C476 452 539 447 602 453 C661 458 719 473 768 503 C809 528 844 565 856 607 C866 642 861 680 848 713 C837 741 820 766 798 783 C779 798 757 806 734 815"
    /// The same for small sizes, `mark-small` in that file, as it is in the menu bar. Its brush is 104 wide.
    static let smallMarkPath = "M659 753 C642 672 625 591 607 513 C588 429 569 348 539 253 C522 200 503 143 483 143 C463 143 443 200 427 253 C399 342 382 417 363 493 C348 555 331 618 301 673 C280 711 252 745 215 753 C184 759 147 747 127 721 C103 690 104 641 121 603 C141 559 183 530 229 509 C285 483 346 468 409 459 C477 449 546 445 615 451 C680 457 744 473 797 507 C842 536 878 578 891 625 C902 664 896 705 881 741 C868 771 849 797 825 815 C805 830 782 840 759 849"
    static let markSide: Float = 312
    static let markOrigin = Point(470, 56)

    var stroke: Stroke {
        switch self {
        case .mark: Stroke(Self.markPath, brush: 0.044 * Self.markSide, scale: Self.markSide / 1000, at: Self.markOrigin)
        case .check: Self.checkPath
        case .globe: Self.globePath
        case .paper: Stroke("M48 316 C230 309 400 322 560 315 C650 311 720 314 772 316", brush: 2.4)
        case .short: Self.shortPath
        case .menu: Self.menuPath
        case .under: Stroke("M150 330 L160 310 L170 290", brush: 3)
        case .allow: Self.allowPath
        }
    }

    private static let centre = Point(626, 208), radius: Float = 100

    /// A part of the circle, in turns that begin at the right and go up. `wide` is half of its width.
    private static func arc(_ from: Float, _ to: Float, wide: Float = radius) -> [Point] {
        let count = Int(abs(to - from) * 130) + 2
        return (0...count).map { k in
            let turn = (from + (to - from) * Float(k) / Float(count)) * 2 * .pi
            return centre + Point(cos(turn) * wide, -sin(turn) * radius)
        }
    }

    /// Drawn with a swing, and round where it turns.
    private static let checkPath = Stroke(
        "M514 206 C536 232 558 260 578 288 C586 300 596 300 603 288 C640 222 684 160 738 104", brush: 0.044 * markSide)

    /// Along the equator, all the way around, and down and up again through the poles.
    private static let globePath: Stroke = {
        var stroke = Stroke("M0 0", brush: 7.5)
        stroke.points = (0..<40).map { k in
            let across = Float(k) / 20 - 1
            return centre + Point(across * radius, 0)
        }
        stroke.points += arc(0, 1.25)
        stroke.points += arc(0.25, 1.25, wide: 43).dropFirst()
        return stroke
    }()

    /// Under the short text, a loop, and under the long one; then the same again below.
    private static let shortPath = Stroke(
        "M430 122 C470 120 500 121 530 121 C568 121 584 96 566 84 C548 74 532 98 552 116 C580 142 690 118 744 126 C786 132 788 184 744 188 C660 194 520 184 454 192 C410 198 404 262 448 268 C480 272 506 269 530 269 C568 269 584 244 566 232 C548 222 532 246 552 264 C580 290 690 266 744 274 C786 280 788 332 744 336 C660 342 540 334 440 338",
        brush: 3.4)

    /// Where the icon of the input method is in the menu bar that is drawn there.
    static let icon = Point(556, 101)
    static let iconSide: Float = 1.14 * 16
    /// How long the thread is up to the ring.
    static let menuWay = Stroke(menuStart, brush: 1).length
    private static let menuStart = "M470 408 C500 340 474 270 484 206 C490 166 506 136 528 112"
    private static let menuPath: Stroke = {
        var stroke = Stroke(menuStart, brush: 3.2)
        let ring = (0...70).map { k in
            let turn = 0.56 - Float(k) / 70 * 1.06
            return icon + Point(cos(turn * 2 * .pi) * 25, -sin(turn * 2 * .pi) * 22)
        }
        let end = stroke.points[stroke.points.count - 1]
        stroke.points += Stroke.curve(end, end + Point(4, -4), ring[0] + Point(-2, 9), ring[1], 10).dropFirst()
        stroke.points += ring.dropFirst(2)
        return stroke
    }()

    /// The button in the picture of the question, in the small page.
    static let button = Point(242, 150)
    private static let allowPath: Stroke = {
        let points = (0...90).map { k in
            let turn = 0.70 - Float(k) / 90 * 0.955, grows = 1 + 0.03 * Float(k) / 90
            return button + Point(cos(turn * 2 * .pi) * 70 * grows, -sin(turn * 2 * .pi) * 22 * grows)
        }
        var stroke = Stroke("M0 0", brush: 2.6)
        stroke.points = points
        return stroke
    }()
}
