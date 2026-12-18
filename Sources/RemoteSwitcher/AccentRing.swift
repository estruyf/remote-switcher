import AppKit

/// A glowing outline in the remote's colour around the Screen Sharing window that
/// has the keyboard. Screen Sharing's own windows can't be styled, so this is a
/// separate transparent window that sits just outside the remote window's edge
/// and lets every click through.
final class AccentRing {
    /// Room around the remote window for the stroke and its glow.
    private static let padding: CGFloat = 16
    /// How far outside the window's edge the stroke runs.
    private static let outset: CGFloat = 3
    /// Corner radius of a Screen Sharing window (a window with a toolbar).
    static var windowCornerRadius: CGFloat = 16

    private let window: RingPanel
    private let view = RingView()
    private var shownFor: String?

    init() {
        window = RingPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        window.contentView = view
    }

    /// Draws the ring around `rect` (AppKit coordinates). Switching to another
    /// remote fades the new ring in.
    func show(around rect: NSRect, color: NSColor, for name: String) {
        let frame = rect.insetBy(dx: -Self.padding, dy: -Self.padding)
        if window.frame != frame { window.setFrame(frame, display: false) }
        view.inset = Self.padding - Self.outset
        view.radius = Self.windowCornerRadius + Self.outset
        if view.color != color { view.color = color }
        view.needsDisplay = true

        if shownFor != name || !window.isVisible {
            shownFor = name
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                window.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        guard window.isVisible else { return }
        shownFor = nil
        window.orderOut(nil)
    }
}

/// macOS moves windows down so they don't overlap a display's menu bar. The ring
/// reaches 16 points above the window it surrounds, so around a window at the top
/// of the screen (the top row of the side-by-side grid) it got pushed down and sat
/// off-centre. It never takes clicks, so it can safely go anywhere.
private final class RingPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class RingView: NSView {
    var color: NSColor = .controlAccentColor
    var inset: CGFloat = 13
    var radius: CGFloat = 19

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        // A soft glow first, then the crisp line on top.
        NSGraphicsContext.saveGraphicsState()
        let glow = NSShadow()
        glow.shadowColor = color.withAlphaComponent(0.9)
        glow.shadowBlurRadius = 12
        glow.shadowOffset = .zero
        glow.set()
        color.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 4
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()

        color.setStroke()
        path.lineWidth = 2.5
        path.stroke()
    }
}
