import AppKit
import SwiftUI

// MARK: - Model

/// A connected remote in the switcher. `rect` is where its preview sits, in the
/// overlay's coordinates (origin top-left).
struct SwitcherTile: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let title: String
    let color: String
    let number: Int?
    let activity: Bool
    let rect: CGRect
}

/// A remote without a window, offered as a chip to connect.
struct SwitcherChip: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let title: String
    let number: Int?
    let status: RemoteStatus
}

final class SwitcherModel: ObservableObject {
    @Published var tiles: [SwitcherTile] = []
    @Published var chips: [SwitcherChip] = []
    @Published var images: [String: NSImage] = [:]
    @Published var highlighted: String?
    /// The tile that's zooming into its window, and the window's rect.
    @Published var zoom: (name: String, rect: CGRect)?
    /// Drives the entrance and exit animation.
    @Published var shown = false
    var columns = 1

    var onPick: (String) -> Void = { _ in }
    var onConnect: (String) -> Void = { _ in }
    var onDismiss: () -> Void = {}
}

// MARK: - Window

/// Full-screen overlay. Non-activating, so Screen Sharing stays the active app,
/// but it can become key to take the keyboard while it's up.
final class SwitcherPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }

    init(model: SwitcherModel) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]

        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        let hosting = NSHostingView(rootView: SwitcherView(model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        blur.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: blur.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        contentView = blur
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }
}

// MARK: - Controller

/// Shows every connected remote as a large live preview, Exposé-style. Picking one
/// zooms its preview onto where its window will be, then hands over to the window.
final class Switcher {
    let model = SwitcherModel()
    private lazy var panel: SwitcherPanel = {
        let panel = SwitcherPanel(model: model)
        panel.onKey = { [weak self] event in self?.handle(event) ?? false }
        return panel
    }()
    private(set) var screen: NSScreen?

    var isVisible: Bool { panel.isVisible }

    /// Grid spacing and margins, in points.
    private static let gap: CGFloat = 44
    private static let labelHeight: CGFloat = 40

    /// The overlay's area in Accessibility coordinates (origin top-left of the
    /// main display), to place tiles over windows.
    var screenAXFrame: CGRect { Coordinates.toAX(screen?.frame ?? .zero) }

    func show(on screen: NSScreen, windows: [(name: String, title: String, color: String, number: Int?, activity: Bool, size: CGSize)],
              chips: [SwitcherChip], highlight: String?, images: [String: NSImage]) {
        self.screen = screen
        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let bottomMargin: CGFloat = chips.isEmpty ? 90 : 150
        let area = CGRect(x: 80, y: 96, width: bounds.width - 160, height: bounds.height - 96 - bottomMargin)
        let (rects, columns) = Self.layout(windows.map(\.size), in: area)

        model.zoom = nil
        model.columns = columns
        model.tiles = windows.enumerated().map { index, window in
            SwitcherTile(name: window.name, title: window.title, color: window.color, number: window.number,
                         activity: window.activity, rect: rects[index])
        }
        model.chips = chips
        model.images = images
        model.highlighted = highlight ?? model.tiles.first?.name
        model.shown = false

        panel.setFrame(screen.frame, display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { self.model.shown = true }
        }
    }

    func updateImages(_ images: [String: NSImage]) {
        model.images.merge(images) { _, new in new }
    }

    /// Zooms `name`'s preview onto `target` (Accessibility coordinates), then runs
    /// `completion` and closes.
    func zoom(_ name: String, to target: CGRect, completion: @escaping () -> Void) {
        let origin = screenAXFrame.origin
        let local = CGRect(x: target.minX - origin.x, y: target.minY - origin.y, width: target.width, height: target.height)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) { model.zoom = (name, local) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
            completion()
            // Let the window come forward under the overlay before it goes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self.hide(animated: false) }
        }
    }

    func hide(animated: Bool = true) {
        guard panel.isVisible else { return }
        guard animated else {
            panel.orderOut(nil)
            model.zoom = nil
            return
        }
        withAnimation(.easeOut(duration: 0.16)) { model.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            self.panel.orderOut(nil)
            self.model.zoom = nil
        }
    }

    // MARK: Keyboard

    /// Esc closes; 1-9 pick by the bar's number; arrows move; Return or Space opens.
    private func handle(_ event: NSEvent) -> Bool {
        let tiles = model.tiles
        let index = tiles.firstIndex { $0.name == model.highlighted }
        switch event.keyCode {
        case 53: // Esc
            model.onDismiss()
            return true
        case 36, 76, 49: // Return, Enter, Space
            if let name = model.highlighted { model.onPick(name) }
            return true
        case 123, 124, 125, 126: // left, right, down, up
            guard !tiles.isEmpty else { return true }
            let step: Int
            switch event.keyCode {
            case 123: step = -1
            case 124: step = 1
            case 125: step = model.columns
            default: step = -model.columns
            }
            let next = min(max((index ?? 0) + step, 0), tiles.count - 1)
            withAnimation(.easeOut(duration: 0.12)) { model.highlighted = tiles[next].name }
            return true
        default:
            guard let character = event.charactersIgnoringModifiers, let number = Int(character), number > 0 else { return false }
            if let tile = tiles.first(where: { $0.number == number }) {
                model.onPick(tile.name)
            } else if let chip = model.chips.first(where: { $0.number == number }) {
                model.onConnect(chip.name)
            }
            return true
        }
    }

    // MARK: Layout

    /// Grid of previews, Exposé-style: every column count is tried and the one that
    /// shows the windows largest wins. Previews keep each window's shape, never get
    /// larger than the window itself, and rows are centred.
    static func layout(_ sizes: [CGSize], in area: CGRect) -> ([CGRect], Int) {
        guard !sizes.isEmpty else { return ([], 1) }
        let count = sizes.count
        func cell(_ columns: Int) -> CGSize {
            let rows = (count + columns - 1) / columns
            return CGSize(width: (area.width - gap * CGFloat(columns - 1)) / CGFloat(columns),
                          height: (area.height - gap * CGFloat(rows - 1)) / CGFloat(rows) - labelHeight)
        }
        func scale(_ size: CGSize, in cell: CGSize) -> CGFloat {
            min(1, cell.width / max(size.width, 1), cell.height / max(size.height, 1))
        }
        let columns = (1...count).max { a, b in
            sizes.map { scale($0, in: cell(a)) }.min()! < sizes.map { scale($0, in: cell(b)) }.min()!
        }!
        let rows = (count + columns - 1) / columns
        let size = cell(columns)
        let gridHeight = CGFloat(rows) * (size.height + labelHeight) + CGFloat(rows - 1) * gap
        // When the previews are capped at their natural size, centre the grid.
        let used = sizes.map { $0.height * scale($0, in: size) }.max() ?? size.height
        let rowHeight = used + labelHeight
        let totalHeight = CGFloat(rows) * rowHeight + CGFloat(rows - 1) * gap
        let top = area.minY + max(0, (min(gridHeight, area.height) - totalHeight) / 2)

        var rects: [CGRect] = []
        for (index, natural) in sizes.enumerated() {
            let row = index / columns, column = index % columns
            let inRow = row == rows - 1 ? count - row * columns : columns
            let rowWidth = CGFloat(inRow) * size.width + CGFloat(inRow - 1) * gap
            let cellX = area.minX + (area.width - rowWidth) / 2 + CGFloat(column) * (size.width + gap)
            let cellY = top + CGFloat(row) * (rowHeight + gap)
            let s = scale(natural, in: size)
            let width = (natural.width * s).rounded(), height = (natural.height * s).rounded()
            rects.append(CGRect(x: (cellX + (size.width - width) / 2).rounded(), y: (cellY + (used - height) / 2).rounded(),
                                width: width, height: height))
        }
        return (rects, columns)
    }
}

// MARK: - Views

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(model.zoom == nil ? 0.35 : 0)
                .contentShape(Rectangle())
                .onTapGesture { model.onDismiss() }

            Text(model.tiles.isEmpty ? "No remotes connected" : "Click a remote or press its number  ·  arrows and Return  ·  Esc to close")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity)
                .padding(.top, 44)
                .opacity(model.zoom == nil ? 1 : 0)

            ForEach(model.tiles) { tile in
                let zooming = model.zoom?.name == tile.name
                let rect = zooming ? model.zoom!.rect : tile.rect
                SwitcherTileView(tile: tile, image: model.images[tile.name],
                                 highlighted: model.highlighted == tile.name && model.zoom == nil,
                                 zooming: zooming)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .opacity(model.zoom != nil && !zooming ? 0 : 1)
                    .scaleEffect(model.shown || zooming ? 1 : 0.92)
                    .zIndex(zooming ? 1 : 0)
                    .onHover { inside in
                        if inside && model.zoom == nil {
                            withAnimation(.easeOut(duration: 0.12)) { model.highlighted = tile.name }
                        }
                    }
                    .onTapGesture { model.onPick(tile.name) }
            }

            if !model.chips.isEmpty {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        ForEach(model.chips) { chip in
                            SwitcherChipView(chip: chip)
                                .onTapGesture { model.onConnect(chip.name) }
                        }
                    }
                    .padding(.bottom, 56)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(model.zoom == nil ? 1 : 0)
            }
        }
        .opacity(model.shown || model.zoom != nil ? 1 : 0)
        .environment(\.colorScheme, .dark)
    }
}

struct SwitcherTileView: View {
    let tile: SwitcherTile
    let image: NSImage?
    let highlighted: Bool
    let zooming: Bool

    private var accent: Color { Color(nsColor: NSColor(hex: tile.color) ?? .controlAccentColor) }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.14))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "display").font(.system(size: 34, weight: .light))
                    Text(tile.title).font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.6))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(highlighted ? accent : Color.white.opacity(0.14), lineWidth: highlighted ? 3 : 1)
        }
        .shadow(color: highlighted ? accent.opacity(0.75) : .black.opacity(0.45), radius: highlighted ? 18 : 22, y: highlighted ? 0 : 10)
        .overlay(alignment: .bottom) {
            // Number, colour, name and any activity sit under the preview, so the
            // preview itself shows the window as it is.
            HStack(spacing: 8) {
                if let number = tile.number, number <= 9 {
                    Text("\(number)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(highlighted ? accent : Color.white.opacity(0.16)))
                }
                Circle().fill(accent).frame(width: 9, height: 9)
                Text(tile.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                if tile.activity {
                    HStack(spacing: 5) {
                        StatusDot(color: accent, pulsing: true, size: 6)
                        Text("New activity").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(accent)
                }
            }
            .fixedSize()
            .offset(y: 30)
            .opacity(zooming ? 0 : 1)
        }
    }
}

struct SwitcherChipView: View {
    let chip: SwitcherChip

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(chip.status == .available ? Color.green : Color.gray).frame(width: 8, height: 8)
            Text(chip.title).font(.system(size: 13, weight: .medium))
            Text(chip.status == .available ? "Connect" : chip.status == .offline ? "Offline" : "Connect")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
            if let number = chip.number, number <= 9 {
                Text("\(number)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.45))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.white.opacity(0.10)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .opacity(chip.status == .offline ? 0.55 : 1)
        .contentShape(Capsule())
    }
}
