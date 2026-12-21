import AppKit
import SwiftUI

// MARK: - Model

/// The screen edge the bar is docked to.
enum BarEdge: String, CaseIterable {
    case left, right, top, bottom

    var isVertical: Bool { self == .left || self == .right }
    var title: String { rawValue.capitalized }
}

final class SidebarModel: ObservableObject {
    @Published var items: [RemoteItem] = []
    @Published var previews: [String: NSImage] = [:]
    @Published var accessibilityAllowed = AXIsProcessTrusted()
    @Published var previewsAllowed = Previews.allowed
    @Published var edge: BarEdge = .left
    @Published var showAll = false
    @Published var showPreviews = true
    var onPermissions: () -> Void = {}
    /// The remote being dragged to a new place in the bar.
    @Published var dragging: String?

    var onSelect: (String) -> Void = { _ in }
    var onDisconnect: (String) -> Void = { _ in }
    var onForget: (String) -> Void = { _ in }
    var onSetColor: (String, String) -> Void = { _, _ in }
    var onRename: (String) -> Void = { _ in }
    var onMove: (String, String) -> Void = { _, _ in }
    var onAdd: () -> Void = {}
    var onToggleShowAll: () -> Void = {}
    var onSwitcher: () -> Void = {}
    var onMenu: (NSView?) -> Void = { _ in }
    var onDrag: (NSEvent) -> Void = { _ in }
}

// MARK: - Panel

/// The bar window: a borderless panel docked to one edge of a display.
/// It doesn't activate the app when clicked, so focus stays with Screen Sharing.
final class SidebarPanel: NSPanel {
    static let width: CGFloat = 230     // docked left or right
    static let height: CGFloat = 64     // docked top or bottom
    static let gap: CGFloat = 8
    /// Transparent room around the glass inside the window. The glass casts a soft
    /// shadow past its edge; a window exactly its size cuts that shadow off, which
    /// shows as a dark line around the bar and broken corners.
    static let margin: CGFloat = 20

    private(set) var edge: BarEdge = .left
    /// Set while auto-hiding: windows get the room beside the strip, not beside the
    /// bar, which opens on top of them.
    var stripThickness: CGFloat?

    init(model: SidebarModel) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 600),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.fullScreenNone, .ignoresCycle]

        let hosting = NSHostingView(rootView: SidebarView(model: model))
        if #available(macOS 26.0, *) {
            // Liquid Glass: the desktop and windows behind the bar show through,
            // refracted, the way the Dock and sidebars look on macOS 26 and later.
            let glass = NSGlassEffectView()
            glass.cornerRadius = 20
            glass.contentView = hosting
            contentView = insetContainer(glass, margin: Self.margin)
            // The glass draws its own edge and depth, like the Dock. A window shadow
            // on top is worked out from the window's shape before the glass has
            // drawn, and comes out with square corners around the rounded bar.
            hasShadow = false
        } else {
            let background = NSVisualEffectView()
            background.material = .sidebar
            background.blendingMode = .behindWindow
            background.state = .active
            background.wantsLayer = true
            background.layer?.cornerRadius = 12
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
            contentView = insetContainer(background, margin: Self.margin)
        }
    }

    override var canBecomeKey: Bool { true }

    /// The bar itself: the window minus the transparent margin around it.
    var barFrame: NSRect { frame.insetBy(dx: Self.margin, dy: Self.margin) }

    /// macOS keeps windows out of the menu bar; apply that to the bar, not to the
    /// margin around it, which may reach into the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        let bar = frameRect.insetBy(dx: Self.margin, dy: Self.margin)
        return super.constrainFrameRect(bar, to: screen).insetBy(dx: -Self.margin, dy: -Self.margin)
    }

    /// Puts the bar along one edge of a display.
    func dock(on screen: NSScreen, edge: BarEdge) {
        self.edge = edge
        let v = screen.visibleFrame, g = Self.gap
        let frame: NSRect
        switch edge {
        case .left:   frame = NSRect(x: v.minX + g, y: v.minY + g, width: Self.width, height: v.height - 2 * g)
        case .right:  frame = NSRect(x: v.maxX - g - Self.width, y: v.minY + g, width: Self.width, height: v.height - 2 * g)
        case .top:    frame = NSRect(x: v.minX + g, y: v.maxY - g - Self.height, width: v.width - 2 * g, height: Self.height)
        case .bottom: frame = NSRect(x: v.minX + g, y: v.minY + g, width: v.width - 2 * g, height: Self.height)
        }
        setFrame(frame.insetBy(dx: -Self.margin, dy: -Self.margin), display: true)
    }

    /// Focus mode: the whole width (docked left or right) or height (top or bottom)
    /// of the display, with the bar out of the way.
    var fullArea: NSRect {
        let v = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? barFrame, g = Self.gap
        let bar = barFrame
        switch edge {
        case .left, .right: return NSRect(x: v.minX + g, y: bar.minY, width: v.width - 2 * g, height: bar.height)
        case .top:          return NSRect(x: bar.minX, y: v.minY + g, width: bar.width, height: bar.maxY - (v.minY + g))
        case .bottom:       return NSRect(x: bar.minX, y: bar.minY, width: bar.width, height: v.maxY - g - bar.minY)
        }
    }

    /// The area beside the bar where remote windows go, in AppKit coordinates.
    /// It runs exactly as far as the bar does: macOS can keep windows below a menu
    /// bar that visibleFrame doesn't report, and the bar's own frame shows that.
    var contentArea: NSRect {
        let v = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? barFrame, g = Self.gap
        let frame = barFrame
        if let t = stripThickness {
            switch edge {
            case .left:
                let x = frame.minX + t + g
                return NSRect(x: x, y: frame.minY, width: v.maxX - g - x, height: frame.height)
            case .right:
                return NSRect(x: v.minX + g, y: frame.minY, width: frame.maxX - t - g - (v.minX + g), height: frame.height)
            case .top:
                return NSRect(x: frame.minX, y: v.minY + g, width: frame.width, height: frame.maxY - t - g - (v.minY + g))
            case .bottom:
                let y = frame.minY + t + g
                return NSRect(x: frame.minX, y: y, width: frame.width, height: v.maxY - g - y)
            }
        }
        switch edge {
        case .left:   return NSRect(x: frame.maxX + g, y: frame.minY, width: v.maxX - g - (frame.maxX + g), height: frame.height)
        case .right:  return NSRect(x: v.minX + g, y: frame.minY, width: frame.minX - g - (v.minX + g), height: frame.height)
        case .top:    return NSRect(x: frame.minX, y: v.minY + g, width: frame.width, height: frame.minY - g - (v.minY + g))
        case .bottom: return NSRect(x: frame.minX, y: frame.maxY + g, width: frame.width, height: v.maxY - g - (frame.maxY + g))
        }
    }
}

/// `content` inside a clear view, `margin` in from each side.
func insetContainer(_ content: NSView, margin: CGFloat) -> NSView {
    let container = NSView()
    content.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(content)
    NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: margin),
        content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -margin),
        content.topAnchor.constraint(equalTo: container.topAnchor, constant: margin),
        content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -margin),
    ])
    return container
}

// MARK: - Views

struct SidebarView: View {
    @ObservedObject var model: SidebarModel
    @Namespace private var selection

    private var frontName: String? { model.items.first(where: \.isFront)?.name }

    var body: some View {
        if model.edge.isVertical { vertical } else { horizontal }
    }

    // Docked left or right: a list.
    private var vertical: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Remotes")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                switcherButton
                showAllButton
                gearButton
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(DragArea(onDrag: model.onDrag))

            if !model.accessibilityAllowed { accessibilityNotice }
            ScrollView {
                VStack(spacing: 2) {
                    rows
                    if model.items.isEmpty {
                        Text("Open a Screen Sharing window, or add a remote below.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(8)
                    }
                }
            }
            Spacer(minLength: 0)
            if model.accessibilityAllowed && model.showPreviews && !model.previewsAllowed { previewsNotice }
            Divider().padding(.vertical, 4)
            Button(action: model.onAdd) {
                Label("Add remote", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
    }

    // Docked top or bottom: a strip.
    private var horizontal: some View {
        HStack(spacing: 6) {
            // In a row, centred: a column filled the bar's height and put the top and
            // bottom buttons in its rounded corners.
            HStack(spacing: 12) {
                switcherButton
                showAllButton
                gearButton
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(maxHeight: .infinity)
            .background(DragArea(onDrag: model.onDrag))
            Divider().padding(.vertical, 12)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    rows.frame(width: 210)
                }
            }
            if !model.accessibilityAllowed {
                compactNotice("Allow Accessibility", icon: "hand.raised", action: model.onPermissions)
            } else if model.showPreviews && !model.previewsAllowed {
                compactNotice("Allow previews", icon: "photo", action: Previews.requestAccess)
            }
            Button(action: model.onAdd) { Image(systemName: "plus") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Add remote")
                .padding(.trailing, 16)
        }
    }

    private var rows: some View {
        ForEach(model.items) { item in
            RemoteRow(item: item, preview: model.previews[item.name], showThumbnail: model.showPreviews,
                      selection: selection)
                .contentShape(Rectangle())
                .opacity(model.dragging == item.name ? 0.35 : 1)
                .onTapGesture { model.onSelect(item.name) }
                .onDrag {
                    model.dragging = item.name
                    return NSItemProvider(object: item.name as NSString)
                }
                .onDrop(of: [.plainText], delegate: ReorderDrop(target: item.name, model: model))
                .help(item.title == item.name ? item.name : "\(item.title) (\(item.name))")
                .contextMenu {
                    Button("Rename…") { model.onRename(item.name) }
                    Divider()
                    if !item.status.hasWindow {
                        Button("Connect") { model.onSelect(item.name) }
                        Button("Remove from list") { model.onForget(item.name) }
                    } else {
                        Button("Bring to front") { model.onSelect(item.name) }
                        Button("Disconnect") { model.onDisconnect(item.name) }
                    }
                    Menu("Colour") {
                        ForEach(Palette.colors, id: \.hex) { option in
                            Button {
                                model.onSetColor(item.name, option.hex)
                            } label: {
                                Label {
                                    Text(option.name)
                                } icon: {
                                    Image(nsImage: Self.swatch(option.hex))
                                }
                            }
                        }
                    }
                }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: frontName)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.items.map(\.name))
    }

    /// A small round colour sample for the Colour menu (menus show images, not views).
    private static func swatch(_ hex: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            (NSColor(hex: hex) ?? .gray).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    private var switcherButton: some View {
        Button(action: model.onSwitcher) {
            Image(systemName: "rectangle.3.group").foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Switcher: all remotes at a glance (⌃⌥Space)")
    }

    private var showAllButton: some View {
        Button(action: model.onToggleShowAll) {
            Image(systemName: model.showAll ? "square.grid.2x2.fill" : "square.grid.2x2")
                .foregroundStyle(model.showAll ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
        .help(model.showAll ? "Stack the remotes (⌃⌥0)" : "Show all remotes side by side (⌃⌥0)")
    }

    private var gearButton: some View {
        MenuAnchor { view in
            Button { model.onMenu(view) } label: {
                Image(systemName: "gearshape").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .frame(width: 18, height: 18)
    }

    private var accessibilityNotice: some View {
        notice(icon: "hand.raised", text: "Allow Accessibility so Remote Switcher can move Screen Sharing windows.",
               action: "Set up…", perform: model.onPermissions)
    }

    private var previewsNotice: some View {
        notice(icon: "photo", text: "Live previews need Screen Recording. Switch on Remote Switcher there, then relaunch.",
               action: "Open settings", perform: Previews.requestAccess,
               secondary: "Relaunch", performSecondary: Previews.relaunch)
    }

    private func notice(icon: String, text: String, action: String, perform: @escaping () -> Void,
                        secondary: String? = nil, performSecondary: @escaping () -> Void = {}) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(text, systemImage: icon)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button(action, action: perform)
                if let secondary { Button(secondary, action: performSecondary) }
            }
            .controlSize(.small)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        .padding(.horizontal, 2)
        .padding(.bottom, 6)
    }

    private func compactNotice(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon) }
            .controlSize(.small)
            .tint(.orange)
    }
}

struct RemoteRow: View {
    let item: RemoteItem
    let preview: NSImage?
    var showThumbnail = true
    let selection: Namespace.ID

    private var accent: Color { Color(nsColor: NSColor(hex: item.color) ?? .controlAccentColor) }

    var body: some View {
        HStack(spacing: 8) {
            if showThumbnail {
                thumbnail
            } else {
                StatusDot(color: dotColor, pulsing: item.hasActivity, size: 8, hollow: item.status == .offline)
                    .padding(.horizontal, 2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: item.isFront ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 4) {
                    if showThumbnail { StatusDot(color: dotColor, pulsing: item.hasActivity, size: 6, hollow: item.status == .offline) }
                    Text(statusText)
                        .font(.system(size: 11, weight: item.hasActivity ? .medium : .regular))
                        .foregroundStyle(item.hasActivity ? accent : .secondary)
                }
            }
            Spacer(minLength: 0)
            if let shortcut = item.shortcut {
                Text(shortcut)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(6)
        .background {
            if item.isFront {
                // One highlight shared by all rows: switching slides it to the new remote.
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent.opacity(0.18))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1))
                    .matchedGeometryEffect(id: "selection", in: selection)
            }
        }
        .opacity(item.status == .offline ? 0.5 : item.status.hasWindow ? 1 : 0.8)
    }

    private var thumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06))
            if let preview, item.status.hasWindow {
                Image(nsImage: preview).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: item.status == .connecting ? "ellipsis" : "display")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(item.isFront || item.hasActivity ? accent : Color.primary.opacity(0.1),
                              lineWidth: item.isFront || item.hasActivity ? 1.5 : 0.5)
        )
        .shadow(color: item.hasActivity ? accent.opacity(0.7) : .clear, radius: 5)
    }

    private var statusText: String { item.statusText }

    private var dotColor: Color {
        if item.hasActivity { return accent }
        switch item.status {
        case .connected: return .green
        case .locked: return .orange
        case .notConnected: return .gray.opacity(0.5)
        case .connecting: return .blue
        case .available: return .gray
        case .offline: return .gray.opacity(0.6)
        }
    }
}

/// A status dot; while pulsing, a ring keeps growing out of it and fading.
/// Driven by a timeline, not @State: the Command Line Tools can't expand SwiftUI's
/// @State macro, and this needs no stored state anyway.
struct StatusDot: View {
    let color: Color
    let pulsing: Bool
    let size: CGFloat
    /// An outline only: the remote is offline.
    var hollow = false
    private static let period = 1.4

    var body: some View {
        Circle()
            .fill(hollow ? Color.clear : color)
            .overlay { if hollow { Circle().strokeBorder(color, lineWidth: 1.2) } }
            .frame(width: size, height: size)
            .overlay {
                if pulsing {
                    TimelineView(.animation) { timeline in
                        let phase = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: Self.period) / Self.period
                        let eased = 1 - pow(1 - phase, 3)
                        Circle()
                            .stroke(color, lineWidth: 1.5)
                            .scaleEffect(1 + 1.6 * eased)
                            .opacity(0.9 * (1 - eased))
                    }
                }
            }
    }
}

/// Reorders while dragging: as the dragged remote passes over another, it takes
/// that one's place, so the list shows the new order before you let go.
struct ReorderDrop: DropDelegate {
    let target: String
    let model: SidebarModel

    func dropEntered(info: DropInfo) {
        guard let dragged = model.dragging, dragged != target else { return }
        model.onMove(dragged, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        model.dragging = nil
        return true
    }

    func dropExited(info: DropInfo) {}
}

/// Lets the bar be dragged to another display.
struct DragArea: NSViewRepresentable {
    let onDrag: (NSEvent) -> Void

    final class View: NSView {
        var onDrag: (NSEvent) -> Void = { _ in }
        override func mouseDown(with event: NSEvent) { onDrag(event) }
    }

    func makeNSView(context: Context) -> View {
        let view = View()
        view.onDrag = onDrag
        return view
    }

    func updateNSView(_ view: View, context: Context) { view.onDrag = onDrag }
}

/// Hands its NSView to the content, so an NSMenu can pop up under it.
struct MenuAnchor<Content: View>: NSViewRepresentable {
    let content: (NSView) -> Content

    func makeNSView(context: Context) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(content(host))
        return host
    }

    func updateNSView(_ host: NSHostingView<AnyView>, context: Context) {
        host.rootView = AnyView(content(host))
    }
}
