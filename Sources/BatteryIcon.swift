import AppKit
import CoreGraphics

/// Draws a battery icon filled to `percent` (0–100) with optional range label inside.
func makeBatteryIcon(percent: Int, range: String? = nil) -> NSImage {
    enum Layout {
        static let height: CGFloat = 16
        static let minBodyWidth: CGFloat = 26
        static let cornerRadius: CGFloat = 3.0
        static let strokeWidth: CGFloat = 1.5
        static let fillPadding: CGFloat = 3.0
        static let fillCornerRadius: CGFloat = 1.5
        static let nubWidth: CGFloat = 3
        static let nubHeightRatio: CGFloat = 0.38
        static let fontSize: CGFloat = 9
        static let textPadding: CGFloat = 14
        static let textVerticalNudge: CGFloat = 0.5
    }

    let label = range.map { $0.components(separatedBy: " ").first ?? $0 }

    let font = NSFont.monospacedDigitSystemFont(ofSize: Layout.fontSize, weight: .semibold)
    let attrs: [NSAttributedString.Key: Any] = [.font: font]
    let textW = label.map { ($0 as NSString).size(withAttributes: attrs).width } ?? 0

    let bodyW = max(Layout.minBodyWidth, textW + Layout.textPadding)
    let inset = Layout.strokeWidth / 2

    let image = NSImage(size: NSSize(width: bodyW + Layout.nubWidth + 1, height: Layout.height))
    image.lockFocus()

    // Battery outline
    let bodyRect = NSRect(x: inset, y: inset,
                          width: bodyW - inset * 2, height: Layout.height - inset * 2)
    let outline = NSBezierPath(roundedRect: bodyRect, xRadius: Layout.cornerRadius, yRadius: Layout.cornerRadius)
    outline.lineWidth = Layout.strokeWidth
    NSColor.black.setStroke()
    outline.stroke()

    // Fill bar
    let fillMaxW = bodyW - inset * 2 - Layout.fillPadding * 2
    let fillW = fillMaxW * CGFloat(max(0, min(100, percent))) / 100.0
    if fillW > 0 {
        let fillRect = NSRect(x: inset + Layout.fillPadding, y: inset + Layout.fillPadding,
                              width: fillW, height: Layout.height - inset * 2 - Layout.fillPadding * 2)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: fillRect, xRadius: Layout.fillCornerRadius, yRadius: Layout.fillCornerRadius).fill()
    }

    // Range label (knocked out from fill, drawn on unfilled area)
    if let label {
        let textSize = (label as NSString).size(withAttributes: attrs)
        let pt = NSPoint(x: (bodyW - textSize.width) / 2,
                         y: (Layout.height - textSize.height) / 2 + Layout.textVerticalNudge)
        let fillEdge = inset + Layout.fillPadding + fillW
        var blackAttrs = attrs; blackAttrs[.foregroundColor] = NSColor.black

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        (label as NSString).draw(at: pt, withAttributes: blackAttrs)
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: fillEdge, y: 0, width: bodyW - fillEdge, height: Layout.height)).setClip()
        (label as NSString).draw(at: pt, withAttributes: blackAttrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    // Positive terminal nub
    let nubH = Layout.height * Layout.nubHeightRatio
    NSColor.black.setFill()
    NSBezierPath(roundedRect: NSRect(x: bodyW + inset, y: (Layout.height - nubH) / 2,
                                     width: Layout.nubWidth, height: nubH),
                 xRadius: 1, yRadius: 1).fill()

    image.unlockFocus()
    image.isTemplate = true
    return image
}
