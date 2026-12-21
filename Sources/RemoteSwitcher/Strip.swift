import AppKit
import SwiftUI

/// What's left of the bar while auto-hide has it tucked away: a small glass pill
/// at the bar's edge with a dot per remote, in its colour, like a page indicator.
/// The remote you're in is a longer pill, one with new activity pulses, one that
/// isn't connected is faded.
/// Resting on a dot shows a preview of that remote (PeekPanel); clicking it
/// switches to it without opening the bar. Clicking the strip between dots opens
/// the bar, right-clicking it opens a menu to hide it.
final class StripPanel: NSPanel {
    /// Across the strip: a dot cell and the padding around it.
    static let thickness: CGFloat = 28
    /// Along the strip: room for a dot, or for the longer pill of the remote you're in.
    static let cell: CGFloat = 14
    static let frontCell: CGFloat = 30
    static let spacing: CGFloat = 2
    static let padding: CGFloat = 9

    private let onMenu: (NSEvent) -> Void

    init(model: SidebarModel, onSelect: @escaping (String) -> Void, onOpen: @escaping () -> Void,
         onMenu: @escaping (NSEvent) -> Void) {
        self.onMenu = onMenu
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.thickness, height: Self.thickness),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        backgroundColor = .clear
        isOpaque = false
        collectionBehavior = [.fullScreenNone, .ignoresCycle]

        let hosting = NSHostingView(rootView: StripView(model: model, onSelect: onSelect, onOpen: onOpen))
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.thickness / 2
            glass.contentView = hosting
            contentView = insetContainer(glass, margin: SidebarPanel.margin)
            hasShadow = false
        } else {
            let background = NSVisualEffectView()
            background.material = .sidebar
            background.blendingMode = .behindWindow
            background.state = .active
            background.wantsLayer = true
            background.layer?.cornerRadius = Self.thickness / 2
            background.layer?.masksToBounds = true
            background.layer?.borderWidth = 0.5
            background.layer?.borderColor = NSColor.separatorColor.cgColor
            hosting.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(hosting)
            NSLayoutConstraint.activate([
                hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
                hosting.topAnchor.constraint(equalTo: background.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            ])
            contentView = insetContainer(background, margin: SidebarPanel.margin)
            hasShadow = true
        }
    }

    override var canBecomeKey: Bool { false }

    /// A right-click (or ⌃-click) anywhere on the strip, dots included, is for its menu.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            onMenu(event)
        } else {
            super.sendEvent(event)
        }
    }

    /// The strip itself: the window minus the transparent margin around it.
    var stripFrame: NSRect { frame.insetBy(dx: SidebarPanel.margin, dy: SidebarPanel.margin) }

    /// The dot under `point` (screen coordinates) and its cell, if any. Follows the
    /// same layout as StripView: cells centred along the strip, first at the top
    /// or left.
    func dot(at point: NSPoint, items: [RemoteItem], edge: BarEdge) -> (index: Int, rect: NSRect)? {
        let strip = stripFrame
        guard !items.isEmpty, strip.insetBy(dx: -2, dy: -2).contains(point) else { return nil }
        let cells = items.map { $0.isFront ? Self.frontCell : Self.cell }
        let total = cells.reduce(0, +) + CGFloat(cells.count - 1) * Self.spacing
        var offset = ((edge.isVertical ? strip.height : strip.width) - total) / 2
        let slack = Self.spacing / 2 + 0.5
        for (index, length) in cells.enumerated() {
            let rect = edge.isVertical
                ? NSRect(x: strip.minX, y: strip.maxY - offset - length, width: strip.width, height: length)
                : NSRect(x: strip.minX + offset, y: strip.minY, width: length, height: strip.height)
            if rect.insetBy(dx: -slack, dy: -slack).contains(point) { return (index, rect) }
            offset += length + Self.spacing
        }
        return nil
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        let m = SidebarPanel.margin
        return super.constrainFrameRect(frameRect.insetBy(dx: m, dy: m), to: screen).insetBy(dx: -m, dy: -m)
    }

    /// Puts the strip against the outer side of where the bar docks (`bar`, the
    /// bar's frame), centred along it.
    func dock(along bar: NSRect, edge: BarEdge, items: [RemoteItem]) {
        let cells = items.isEmpty ? [Self.cell] : items.map { $0.isFront ? Self.frontCell : Self.cell }
        let length = 2 * Self.padding + cells.reduce(0, +) + CGFloat(cells.count - 1) * Self.spacing
        let t = Self.thickness
        let frame: NSRect
        switch edge {
        case .left:   frame = NSRect(x: bar.minX, y: bar.midY - length / 2, width: t, height: length)
        case .right:  frame = NSRect(x: bar.maxX - t, y: bar.midY - length / 2, width: t, height: length)
        case .top:    frame = NSRect(x: bar.midX - length / 2, y: bar.maxY - t, width: length, height: t)
        case .bottom: frame = NSRect(x: bar.midX - length / 2, y: bar.minY, width: length, height: t)
        }
        let window = frame.insetBy(dx: -SidebarPanel.margin, dy: -SidebarPanel.margin)
        if self.frame != window { setFrame(window, display: true) }
    }
}

struct StripView: View {
    @ObservedObject var model: SidebarModel
    let onSelect: (String) -> Void
    let onOpen: () -> Void

    var body: some View {
        let vertical = model.edge.isVertical
        let layout = vertical ? AnyLayout(VStackLayout(spacing: StripPanel.spacing))
                              : AnyLayout(HStackLayout(spacing: StripPanel.spacing))
        layout {
            ForEach(model.items) { item in
                StripDot(item: item, vertical: vertical)
                    .onTapGesture { onSelect(item.name) }
                    .help(item.title)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }
}

struct StripDot: View {
    let item: RemoteItem
    let vertical: Bool
    private static let size: CGFloat = 8

    private var accent: Color { Color(nsColor: NSColor(hex: item.color) ?? .controlAccentColor) }

    var body: some View {
        let long = item.isFront ? StripPanel.frontCell - 6 : Self.size
        let cell = item.isFront ? StripPanel.frontCell : StripPanel.cell
        ZStack {
            if item.hasActivity {
                StatusDot(color: accent, pulsing: true, size: Self.size)
            }
            Capsule()
                .fill(accent.opacity(item.status.hasWindow ? 1 : item.status == .offline ? 0.25 : 0.45))
                .frame(width: vertical ? Self.size : long, height: vertical ? long : Self.size)
        }
        .frame(width: vertical ? StripPanel.thickness : cell, height: vertical ? cell : StripPanel.thickness)
        .contentShape(Rectangle())
    }
}
