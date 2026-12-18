// Renders the README screenshots into docs/screenshots.
//
//   ./Scripts/make_screenshots.sh [output-dir]
//
// The bar is the app's real SidebarView, fed made-up remotes. Everything around it
// (the desktop, the Screen Sharing windows and what the remotes show) is drawn here,
// so no real screen, remote or name ends up in a picture. Rendered off-screen.

import AppKit
import SwiftUI

// MARK: - Made-up remotes

enum Scene { case editor, terminal, dashboard }

struct DemoRemote {
    let name: String       // computer name, as in the window title
    let title: String      // label in the bar
    let color: String
    let scene: Scene
}

let studio = DemoRemote(name: "studio", title: "Studio", color: "#AF52DE", scene: .editor)
let buildBox = DemoRemote(name: "build-box", title: "Build box", color: "#FF9F0A", scene: .terminal)
let macMini = DemoRemote(name: "mac-mini", title: "Mac mini", color: "#30B0C7", scene: .dashboard)
let oldIMac = DemoRemote(name: "old-imac", title: "Old iMac", color: "#FF375F", scene: .editor)

func accent(_ remote: DemoRemote) -> Color { Color(nsColor: NSColor(hex: remote.color)!) }

// MARK: - Desktop

let canvas = CGSize(width: 1600, height: 1000)
let menuBarHeight: CGFloat = 28
let gap: CGFloat = 8

/// Soft glows made of radial gradients: SwiftUI's blur doesn't render off-screen.
struct Wallpaper: View {
    private func glow(_ color: Color, _ opacity: Double, x: CGFloat, y: CGFloat, radius: CGFloat) -> some View {
        RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: UnitPoint(x: x, y: y),
                       startRadius: 0, endRadius: radius)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.27), Color(red: 0.04, green: 0.04, blue: 0.10)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            glow(Color(red: 0.58, green: 0.28, blue: 0.90), 0.75, x: 0.18, y: 0.20, radius: 900)
            glow(Color(red: 1.0, green: 0.55, blue: 0.20), 0.55, x: 0.92, y: 0.95, radius: 820)
            glow(Color(red: 0.15, green: 0.65, blue: 0.85), 0.45, x: 0.78, y: 0.05, radius: 700)
        }
        .frame(width: canvas.width, height: canvas.height)
        .clipped()
    }
}

struct MenuBar: View {
    let badge: Int
    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: "apple.logo").font(.system(size: 14))
            Text("Screen Sharing").fontWeight(.bold)
            ForEach(["File", "Edit", "View", "Window", "Help"], id: \.self) { Text($0) }
            Spacer()
            HStack(spacing: 3) {
                Image(systemName: "rectangle.leadinghalf.inset.filled")
                if badge > 0 { Text("\(badge)") }
            }
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            Text("Fri 18 Dec  10:42")
        }
        .font(.system(size: 13))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(width: canvas.width, height: menuBarHeight)
        .background(Color.black.opacity(0.25))
    }
}

/// Stand-in for Liquid Glass, which doesn't render off-screen: the wallpaper
/// behind the bar, blurred and lightened.
struct Glass: View {
    let rect: CGRect
    var body: some View {
        ZStack {
            Wallpaper()
                .offset(x: canvas.width / 2 - rect.midX, y: canvas.height / 2 - rect.midY)
                .frame(width: rect.width, height: rect.height)
            Color.white.opacity(0.12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }
}

// MARK: - What the remotes show

/// A remote Mac's screen, designed at 1280×720 and scaled to fit.
struct RemoteScreen: View {
    let remote: DemoRemote
    let width: CGFloat

    var body: some View {
        content
            .frame(width: 1280, height: 720)
            .clipped()
            .scaleEffect(width / 1280, anchor: .topLeading)
            .frame(width: width, height: width * 9 / 16, alignment: .topLeading)
    }

    private var wallpaper: LinearGradient {
        switch remote.scene {
        case .editor: return LinearGradient(colors: [Color(red: 0.35, green: 0.20, blue: 0.55), Color(red: 0.12, green: 0.10, blue: 0.25)], startPoint: .top, endPoint: .bottom)
        case .terminal: return LinearGradient(colors: [Color(red: 0.55, green: 0.32, blue: 0.10), Color(red: 0.20, green: 0.10, blue: 0.05)], startPoint: .top, endPoint: .bottom)
        case .dashboard: return LinearGradient(colors: [Color(red: 0.12, green: 0.45, blue: 0.55), Color(red: 0.05, green: 0.18, blue: 0.25)], startPoint: .top, endPoint: .bottom)
        }
    }

    private var content: some View {
        ZStack(alignment: .top) {
            wallpaper
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "apple.logo")
                    Text(appName).fontWeight(.bold)
                    Text("File"); Text("Edit"); Text("View")
                    Spacer()
                    Text("10:42")
                }
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 26)
                .background(Color.black.opacity(0.25))
                Spacer(minLength: 0)
            }
            app
                .frame(width: 1120, height: 600)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
                .padding(.top, 70)
        }
    }

    private var appName: String {
        switch remote.scene {
        case .editor: return "Code"
        case .terminal: return "Terminal"
        case .dashboard: return "Dashboard"
        }
    }

    @ViewBuilder private var app: some View {
        switch remote.scene {
        case .editor: Editor()
        case .terminal: TerminalApp()
        case .dashboard: DashboardApp()
        }
    }
}

struct TrafficLights: View {
    var active = true
    var body: some View {
        HStack(spacing: 8) {
            ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) {
                Circle().fill(active ? $0 : Color.gray.opacity(0.45)).frame(width: 12, height: 12)
            }
        }
    }
}

struct Editor: View {
    let lines: [[(CGFloat, Color)]] = {
        let keyword = Color(red: 0.98, green: 0.45, blue: 0.70), type = Color(red: 0.45, green: 0.80, blue: 0.95)
        let text = Color.white.opacity(0.75), string = Color(red: 0.95, green: 0.65, blue: 0.40), comment = Color.white.opacity(0.3)
        return [
            [(70, keyword), (120, type)], [],
            [(150, comment), (220, comment)],
            [(60, keyword), (110, type), (20, text), (90, type), (14, text)],
            [(30, text), (60, keyword), (90, text), (16, text), (140, string)],
            [(30, text), (60, keyword), (120, text), (18, text), (70, type), (30, text)],
            [(30, text), (90, text), (16, text), (180, string)],
            [(14, text)], [],
            [(60, keyword), (100, type), (20, text), (130, type), (14, text)],
            [(30, text), (40, keyword), (80, text), (24, text), (110, text)],
            [(60, text), (90, type), (14, text), (60, string), (20, text)],
            [(60, text), (150, text), (18, text)],
            [(30, text), (14, text)],
            [(30, text), (70, keyword), (100, text), (40, text)],
            [(14, text)],
        ]
    }()

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                TrafficLights().padding(.bottom, 12)
                ForEach(["Sources", "  App.swift", "  Layout.swift", "  Remote.swift", "Tests", "README.md", "Package.swift"], id: \.self) { name in
                    Text(name).font(.system(size: 13)).foregroundStyle(.white.opacity(name == "  Layout.swift" ? 1 : 0.6))
                }
                Spacer()
            }
            .padding(18)
            .frame(width: 230, alignment: .leading)
            .background(Color(white: 0.14))
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 0) {
                    Text("Layout.swift").font(.system(size: 12)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color(white: 0.11))
                    Text("Remote.swift").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).padding(.horizontal, 14)
                    Spacer()
                }
                .background(Color(white: 0.16))
                ForEach(lines.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        Text("\(index + 1)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.25)).frame(width: 24, alignment: .trailing)
                        ForEach(lines[index].indices, id: \.self) { token in
                            Capsule().fill(lines[index][token].1).frame(width: lines[index][token].0, height: 9)
                        }
                    }
                    .frame(height: 18)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.11))
        }
    }
}

struct TerminalApp: View {
    let lines: [(String, Color)] = [
        ("~/project ❯ swift build -c release", .white),
        ("Building for production...", .white.opacity(0.6)),
        ("[1/42] Compiling Core Layout.swift", .white.opacity(0.6)),
        ("[18/42] Compiling App Remote.swift", .white.opacity(0.6)),
        ("[42/42] Linking App", .white.opacity(0.6)),
        ("Build complete! (21.4s)", Color(red: 0.35, green: 0.85, blue: 0.45)),
        ("~/project ❯ swift test", .white),
        ("Test Suite 'All tests' started", .white.opacity(0.6)),
        ("✔ LayoutTests (24 tests)", Color(red: 0.35, green: 0.85, blue: 0.45)),
        ("✔ RemoteTests (41 tests)", Color(red: 0.35, green: 0.85, blue: 0.45)),
        ("✔ ActivityTests (12 tests)", Color(red: 0.35, green: 0.85, blue: 0.45)),
        ("Executed 77 tests, with 0 failures in 3.2s", .white),
        ("~/project ❯ ", .white),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack { TrafficLights(); Spacer(); Text("zsh — 120×36").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)); Spacer() }
                .padding(.bottom, 10)
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index].0).font(.system(size: 15, design: .monospaced)).foregroundStyle(lines[index].1)
            }
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(white: 0.07))
    }
}

struct DashboardApp: View {
    let bars: [CGFloat] = [0.35, 0.5, 0.42, 0.66, 0.58, 0.8, 0.72, 0.9, 0.62, 0.75, 0.86, 0.95]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { TrafficLights(); Spacer() }
            Text("Overview").font(.system(size: 26, weight: .bold)).foregroundStyle(.black.opacity(0.85))
            HStack(spacing: 16) {
                ForEach([("Uptime", "99.98%"), ("Requests", "1.2M"), ("Latency", "84 ms"), ("Errors", "0.02%")], id: \.0) { metric in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(metric.0).font(.system(size: 13)).foregroundStyle(.black.opacity(0.5))
                        Text(metric.1).font(.system(size: 24, weight: .semibold)).foregroundStyle(.black.opacity(0.85))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.04)))
                }
            }
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(bars.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(red: 0.19, green: 0.69, blue: 0.78).opacity(0.5 + bars[index] / 2))
                        .frame(height: 260 * bars[index])
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.04)))
        }
        .padding(24)
        .background(Color(white: 0.97))
    }
}

// MARK: - Screen Sharing windows

let chrome: CGFloat = 44

/// Size of a Screen Sharing window as wide as `width`: 16:9 screen plus the toolbar.
func windowSize(width: CGFloat) -> CGSize { CGSize(width: width, height: width * 9 / 16 + chrome) }

struct ScreenSharingWindow: View {
    let remote: DemoRemote
    let width: CGFloat
    let active: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                TrafficLights(active: active)
                Text(remote.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(active ? 0.95 : 0.6))
                Spacer()
                HStack(spacing: 16) {
                    Image(systemName: "cursorarrow.rays")
                    Image(systemName: "square.grid.3x3")
                    Image(systemName: "rectangle.split.2x1")
                    Image(systemName: "plus.magnifyingglass")
                }
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(active ? 0.75 : 0.45))
            }
            .padding(.horizontal, 14)
            .frame(height: chrome)
            .background(Color(white: 0.16))
            RemoteScreen(remote: remote, width: width)
        }
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
        .overlay {
            if active {
                // The accent ring, as AccentRing draws it: 3 pt outside the window.
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .stroke(accent(remote), lineWidth: 2.5)
                    .padding(-3)
                    .shadow(color: accent(remote).opacity(0.9), radius: 10)
            }
        }
    }
}

// MARK: - Scenes

/// A remote in the bar, with how it should look.
struct BarEntry {
    let remote: DemoRemote
    let status: RemoteStatus
    var front = false
    var activity = false
}

@MainActor
func barModel(_ entries: [BarEntry], edge: BarEdge, showAll: Bool) -> SidebarModel {
    let model = SidebarModel()
    model.accessibilityAllowed = true
    model.previewsAllowed = true
    model.edge = edge
    model.showAll = showAll
    model.items = entries.enumerated().map { index, entry in
        RemoteItem(name: entry.remote.name, title: entry.remote.title, status: entry.status, isFront: entry.front,
                   shortcut: "\(HotKeys.modifierSymbol)\(index + 1)", color: entry.remote.color, hasActivity: entry.activity)
    }
    for entry in entries where entry.status.hasWindow {
        let renderer = ImageRenderer(content: RemoteScreen(remote: entry.remote, width: 320))
        renderer.scale = 2
        if let image = renderer.nsImage { model.previews[entry.remote.name] = image }
    }
    return model
}

struct Placed: View {
    let rect: CGRect
    let content: AnyView
    var body: some View {
        content.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
    }
}

struct DesktopScene: View {
    let model: SidebarModel
    let barRect: CGRect
    let windows: [(DemoRemote, CGRect, Bool)]
    let badge: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            Wallpaper()
            ForEach(windows.indices, id: \.self) { index in
                let (remote, rect, active) = windows[index]
                Placed(rect: rect, content: AnyView(ScreenSharingWindow(remote: remote, width: rect.width, active: active)))
            }
            Placed(rect: barRect, content: AnyView(
                SidebarView(model: model)
                    .background(Glass(rect: barRect))
                    .environment(\.colorScheme, .dark)
            ))
            MenuBar(badge: badge)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }
}

/// The area next to a bar docked at `edge`, as the app computes it.
func areaBeside(_ bar: CGRect, edge: BarEdge) -> CGRect {
    let visible = CGRect(x: 0, y: menuBarHeight, width: canvas.width, height: canvas.height - menuBarHeight)
    switch edge {
    case .left: return CGRect(x: bar.maxX + gap, y: bar.minY, width: visible.maxX - gap - bar.maxX - gap, height: bar.height)
    case .top: return CGRect(x: bar.minX, y: bar.maxY + gap, width: bar.width, height: visible.maxY - gap - bar.maxY - gap)
    default: return visible
    }
}

func centred(_ size: CGSize, in rect: CGRect) -> CGRect {
    CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
}

func largestWindow(in rect: CGRect, natural: CGFloat = 1240) -> CGSize {
    windowSize(width: min(natural, rect.width, (rect.height - chrome) * 16 / 9).rounded(.down))
}

let leftBar = CGRect(x: gap, y: menuBarHeight + gap, width: SidebarPanel.width, height: canvas.height - menuBarHeight - 2 * gap)
let topBar = CGRect(x: gap, y: menuBarHeight + gap, width: canvas.width - 2 * gap, height: SidebarPanel.height)

@MainActor
func stackedScene() -> some View {
    let area = areaBeside(leftBar, edge: .left)
    let front = centred(largestWindow(in: area, natural: 1180), in: area)
    let model = barModel([
        BarEntry(remote: studio, status: .connected, front: true),
        BarEntry(remote: buildBox, status: .connected, activity: true),
        BarEntry(remote: macMini, status: .available),
        BarEntry(remote: oldIMac, status: .offline),
    ], edge: .left, showAll: false)
    return DesktopScene(model: model, barRect: leftBar, windows: [(studio, front, true)], badge: 1)
}

@MainActor
func sideBySideScene() -> some View {
    let area = areaBeside(leftBar, edge: .left)
    let cell = CGSize(width: (area.width - gap) / 2, height: (area.height - gap) / 2)
    let size = largestWindow(in: CGRect(origin: .zero, size: cell))
    let top = area.minY, bottom = area.minY + cell.height + gap
    let rects = [
        centred(size, in: CGRect(x: area.minX, y: top, width: cell.width, height: cell.height)),
        centred(size, in: CGRect(x: area.minX + cell.width + gap, y: top, width: cell.width, height: cell.height)),
        centred(size, in: CGRect(x: area.midX - cell.width / 2, y: bottom, width: cell.width, height: cell.height)),
    ]
    let model = barModel([
        BarEntry(remote: studio, status: .connected),
        BarEntry(remote: buildBox, status: .connected, front: true),
        BarEntry(remote: macMini, status: .connected),
        BarEntry(remote: oldIMac, status: .offline),
    ], edge: .left, showAll: true)
    return DesktopScene(model: model, barRect: leftBar,
                        windows: [(studio, rects[0], false), (buildBox, rects[1], true), (macMini, rects[2], false)], badge: 0)
}

@MainActor
func topBarScene() -> some View {
    let area = areaBeside(topBar, edge: .top)
    let front = centred(largestWindow(in: area, natural: 1240), in: area)
    let model = barModel([
        BarEntry(remote: studio, status: .connected),
        BarEntry(remote: buildBox, status: .connected),
        BarEntry(remote: macMini, status: .connected, front: true),
        BarEntry(remote: oldIMac, status: .available),
    ], edge: .top, showAll: false)
    return DesktopScene(model: model, barRect: topBar, windows: [(macMini, front, true)], badge: 0)
}

@MainActor
func switcherScene() -> some View {
    let remotes = [studio, buildBox, macMini]
    let natural = windowSize(width: 1180)
    let area = CGRect(x: 80, y: 96, width: canvas.width - 160, height: canvas.height - 96 - 150)
    let (rects, columns) = Switcher.layout(Array(repeating: natural, count: remotes.count), in: area)
    let model = SwitcherModel()
    model.columns = columns
    model.tiles = remotes.enumerated().map { index, remote in
        SwitcherTile(name: remote.name, title: remote.title, color: remote.color, number: index + 1,
                     activity: remote.name == buildBox.name, rect: rects[index])
    }
    model.chips = [SwitcherChip(name: oldIMac.name, title: oldIMac.title, number: 4, status: .available)]
    for (index, remote) in remotes.enumerated() {
        let renderer = ImageRenderer(content: ScreenSharingWindow(remote: remote, width: rects[index].width, active: false))
        renderer.scale = 2
        if let image = renderer.nsImage { model.images[remote.name] = image }
    }
    model.highlighted = studio.name
    model.shown = true
    return ZStack(alignment: .topLeading) {
        Wallpaper()
        Color.black.opacity(0.25)
        MenuBar(badge: 1)
        SwitcherView(model: model).frame(width: canvas.width, height: canvas.height)
    }
    .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    .environment(\.colorScheme, .dark)
}

// MARK: - Capture

/// Renders a view in a borderless window off-screen and returns its image.
@MainActor
func snapshot<V: View>(_ view: V, size: CGSize) -> NSBitmapImageRep? {
    let hosting = NSHostingView(rootView: view)
    hosting.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = hosting
    window.appearance = NSAppearance(named: .darkAqua)
    window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
    window.orderFront(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    hosting.layoutSubtreeIfNeeded()
    hosting.displayIfNeeded()
    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    window.orderOut(nil)
    return rep
}

@MainActor
func save(_ rep: NSBitmapImageRep?, _ url: URL) {
    guard let data = rep?.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
        exit(1)
    }
    try? data.write(to: url)
    print("  \(url.lastPathComponent)  \(rep!.pixelsWide)×\(rep!.pixelsHigh)")
}

@MainActor
func run() {
    let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots")
    try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    save(snapshot(stackedScene(), size: canvas), output.appendingPathComponent("stacked.png"))
    save(snapshot(sideBySideScene(), size: canvas), output.appendingPathComponent("side-by-side.png"))
    save(snapshot(topBarScene(), size: canvas), output.appendingPathComponent("top-bar.png"))
    save(snapshot(switcherScene(), size: canvas), output.appendingPathComponent("switcher.png"))
}

let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
MainActor.assumeIsolated { run() }
