import AppKit
import SwiftUI

/// The preview that pops up beside the strip while the pointer rests on a dot:
/// the remote's live picture, name and status, so you can tell the dots apart
/// before clicking. It never takes clicks; the strip underneath keeps them.
final class PeekPanel: NSPanel {
    static let width: CGFloat = 260
    private static let imageHeight: CGFloat = width * 9 / 16 - 20
    static let height: CGFloat = 10 + imageHeight + 8 + 34 + 4
    private let model = PeekModel()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .ignoresCycle, .transient]

        let hosting = NSHostingView(rootView: PeekView(model: model, imageHeight: Self.imageHeight))
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 16
            glass.contentView = hosting
            contentView = insetContainer(glass, margin: SidebarPanel.margin)
            hasShadow = false
        } else {
            let background = NSVisualEffectView()
            background.material = .popover
            background.blendingMode = .behindWindow
            background.state = .active
            background.wantsLayer = true
            background.layer?.cornerRadius = 12
            background.layer?.masksToBounds = true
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
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    private(set) var showing: String?

    /// Shows `item` beside `dot` (a cell of the strip, screen coordinates), on the
    /// side away from the screen edge the strip is on.
    func show(_ item: RemoteItem, image: NSImage?, beside dot: NSRect, edge: BarEdge, on screen: NSScreen) {
        model.item = item
        model.image = image
        let w = Self.width, h = Self.height, gap: CGFloat = 10, v = screen.visibleFrame
        var origin: CGPoint
        switch edge {
        case .left:   origin = CGPoint(x: dot.maxX + gap + 6, y: dot.midY - h / 2)
        case .right:  origin = CGPoint(x: dot.minX - gap - 6 - w, y: dot.midY - h / 2)
        case .top:    origin = CGPoint(x: dot.midX - w / 2, y: dot.minY - gap - h)
        case .bottom: origin = CGPoint(x: dot.midX - w / 2, y: dot.maxY + gap)
        }
        origin.x = min(max(origin.x, v.minX + 4), v.maxX - 4 - w)
        origin.y = min(max(origin.y, v.minY + 4), v.maxY - 4 - h)
        let frame = NSRect(origin: origin, size: CGSize(width: w, height: h))
            .insetBy(dx: -SidebarPanel.margin, dy: -SidebarPanel.margin)
        setFrame(frame, display: true)
        if showing == nil {
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
        }
        showing = item.name
    }

    /// Keeps the picture and status current while it's up.
    func update(_ item: RemoteItem, image: NSImage?) {
        guard showing == item.name else { return }
        if model.item != item { model.item = item }
        if model.image !== image { model.image = image }
    }

    func hide() {
        guard showing != nil else { return }
        showing = nil
        orderOut(nil)
    }
}

final class PeekModel: ObservableObject {
    @Published var item: RemoteItem?
    @Published var image: NSImage?
}

struct PeekView: View {
    @ObservedObject var model: PeekModel
    let imageHeight: CGFloat

    var body: some View {
        if let item = model.item {
            let accent = Color(nsColor: NSColor(hex: item.color) ?? .controlAccentColor)
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07))
                    if let image = model.image, item.status.hasWindow {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "display").font(.system(size: 26, weight: .light))
                            Text(item.status.hasWindow ? "No preview" : "Click to connect")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(height: imageHeight)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(item.isFront ? accent : Color.primary.opacity(0.1), lineWidth: item.isFront ? 1.5 : 0.5))

                HStack(spacing: 7) {
                    Circle().fill(accent).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(item.statusText)
                            .font(.system(size: 11, weight: item.hasActivity ? .medium : .regular))
                            .foregroundStyle(item.hasActivity ? accent : .secondary)
                    }
                    Spacer(minLength: 0)
                    if let shortcut = item.shortcut {
                        Text(shortcut).font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(10)
        }
    }
}
