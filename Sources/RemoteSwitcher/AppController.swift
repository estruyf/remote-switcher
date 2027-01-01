import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Ties it together: keeps the sidebar list in step with Screen Sharing's windows,
/// snaps every remote window into the area right of the sidebar, and brings the
/// chosen one to the front. Stacked in the same spot, switching looks like tabs.
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = RemoteStore()
    private let windows = ScreenSharingWindows()
    private let previews = Previews()
    private let model = SidebarModel()
    private var panel: SidebarPanel!
    private var strip: StripPanel!
    private var statusItem: NSStatusItem!
    private var hotKeys: HotKeys?
    private let ring = AccentRing()
    private let activityDetector = ActivityDetector()
    private let reachability = Reachability()
    private let switcher = Switcher()
    private let permissions = PermissionsWindow()
    private let peek = PeekPanel()
    private let updater = Updater()
    /// The dot the pointer is on, and since when, before its preview shows.
    private var peekCandidate: (name: String, since: Date)?
    /// Focus mode (⌃⌥F): the remote in front gets the whole display and the bar
    /// steps aside until focus mode is turned off.
    private var focusMode = false
    /// The layout applied last, ticked in the Layouts menu.
    private var activeLayout: String?
    /// Remotes that had a window at the last refresh; one that closes is checked at once.
    private var lastOpen: Set<String> = []
    /// Remotes whose screen changed while you were in another one.
    private var activity: Set<String> = []

    /// The frame each window ended up with after the last snap, so a move by the
    /// user can be told apart from the window settling into place.
    private var homeFrames: [String: CGRect] = [:]
    private var snapBackWork: [String: DispatchWorkItem] = [:]
    /// Sizes the user gave a window by resizing it. The window keeps that size and is
    /// only centred again; side by side, only while it is the one remote in the grid.
    private var userSizes: [String: CGSize] = [:]
    /// Remotes whose window the user is moving or resizing: it moved while a mouse
    /// button was down, or right after a click on its title bar (a double-click zooms it).
    private var draggedByUser: Set<String> = []
    /// The last click in another app: where (Accessibility coordinates), when it was
    /// released, and whether it was a double-click.
    private var lastClick: (point: CGPoint, time: TimeInterval, double: Bool)?
    private var snapCounts: [String: (count: Int, since: Date)] = [:]
    private var connecting: (name: String, since: Date)?
    private var timers: [Timer] = []

    private let defaults = UserDefaults.standard
    private var keepInPlace: Bool {
        get { defaults.object(forKey: "keepInPlace") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "keepInPlace") }
    }
    /// Off: each window keeps its remote's natural size, centred in the area.
    /// On: windows fill the whole area (for High Performance connections with
    /// Dynamic Resolution, where the remote adapts to the window).
    private var fillArea: Bool {
        get { defaults.bool(forKey: "fillArea") }
        set { defaults.set(newValue, forKey: "fillArea") }
    }
    /// Windows that were open before launch. A previous run may already have
    /// stretched them, so their current size isn't learned as their natural size.
    private var openAtLaunch: Set<String> = []
    private var edge: BarEdge {
        get { BarEdge(rawValue: defaults.string(forKey: "edge") ?? "") ?? .left }
        set { defaults.set(newValue.rawValue, forKey: "edge"); model.edge = newValue }
    }
    /// On: every open remote side by side in a grid. Off: stacked, one in front.
    private var showAll: Bool {
        get { defaults.bool(forKey: "showAll") }
        set { defaults.set(newValue, forKey: "showAll"); model.showAll = newValue }
    }
    /// The windows the last snapAll laid out; the grid changes when this does.
    private var laidOut: [String] = []
    /// Live pictures of the remotes in the bar.
    private var showPreviews: Bool {
        get { defaults.object(forKey: "showPreviews") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "showPreviews")
            model.showPreviews = newValue
            if newValue { previews.refresh() } else { model.previews = [:] }
        }
    }
    /// The glowing outline in the remote's colour around the window you're in.
    private var showRing: Bool {
        get { defaults.object(forKey: "showRing") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showRing"); updateRing() }
    }
    /// Pulse a remote in the bar when its screen changes while you're elsewhere.
    private var activityAlerts: Bool {
        get { defaults.object(forKey: "activityAlerts") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "activityAlerts")
            if !newValue { activity = []; refresh() }
        }
    }
    /// In the Dock (with a Dock menu, a badge for activity and a menu bar while
    /// active) or only in the menu bar. Off by default.
    private var showInDock: Bool {
        get { defaults.bool(forKey: "showInDock") }
        set { defaults.set(newValue, forKey: "showInDock"); applyActivationPolicy() }
    }
    /// Captures feed both the previews and the activity alerts; off when neither is on.
    private var capturing: Bool { showPreviews || activityAlerts }
    /// Auto-hide: the bar fades to a strip of dots at its edge, and comes back when
    /// the pointer rests on the strip or pushes against the edge, or with ⌃⌥B.
    private var autoHide: Bool {
        get { defaults.bool(forKey: "autoHide") }
        set { defaults.set(newValue, forKey: "autoHide"); applyAutoHide() }
    }
    /// While auto-hiding: the bar is tucked away and the strip shows.
    private var barTucked = false
    /// "Hide bar" in the menu: neither the bar nor the strip shows.
    private var barOff = false {
        didSet { if !barOff { hiddenWith = nil } }
    }
    /// Hidden from the strip's menu: the remotes that were open then. One that isn't
    /// among them has just connected, and brings the strip back.
    private var hiddenWith: Set<String>?
    /// On: the bar and the strip only show while a remote is connected or connecting.
    private var hideWhenIdle: Bool {
        get { defaults.bool(forKey: "hideWhenIdle") }
        set {
            defaults.set(newValue, forKey: "hideWhenIdle")
            shownWhileIdle = false
            barTucked = autoHide
            applyBarVisibility()
        }
    }
    /// No remote is connected or connecting, and since when that has been so.
    private var idle = false
    private var idleSince: Date?
    /// Brought back by hand while idle, to connect to a remote: until it tucks away,
    /// is hidden again, or a remote connects.
    private var shownWhileIdle = false
    private var hiddenForIdle: Bool { hideWhenIdle && idle && !shownWhileIdle }
    private var barHidden: Bool { barOff || hiddenForIdle }
    private var hoverSince: Date?
    private var outsideSince: Date?
    /// Opened with ⌃⌥B or the Dock icon: stays until the pointer has been in and left.
    private var revealedByKey: Date?
    /// The display the bar belongs on: the one you chose, or else the one it started
    /// on. It stays set while that display is away (asleep, unplugged), so the bar
    /// goes back as soon as it returns.
    private var homeDisplay: String?
    private var settleWork: DispatchWorkItem?
    private var sidebarOnTop: Bool {
        get { defaults.object(forKey: "sidebarOnTop") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "sidebarOnTop"); applyPanelLevel() }
    }

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMainMenu()
        applyActivationPolicy()

        wireModel()
        model.edge = edge
        model.showAll = showAll
        model.showPreviews = showPreviews
        panel = SidebarPanel(model: model)
        strip = StripPanel(model: model, onSelect: { [weak self] name in
            self?.select(name)
        }, onOpen: { [weak self] in
            self?.reveal(byKey: true)
        }, onMenu: { [weak self] event in
            self?.popUpStripMenu(with: event)
        })
        homeDisplay = savedDisplay()
        let screen = homeScreen ?? firstScreen()
        if homeDisplay == nil { homeDisplay = screen.displayUUID }
        panel.dock(on: screen, edge: edge)
        applyAutoHide(snap: false)

        setUpStatusItem()
        hotKeys = HotKeys { [weak self] index in
            switch index {
            case HotKeys.showAllID: self?.toggleShowAll()
            case HotKeys.switcherID: self?.toggleSwitcher()
            case HotKeys.barID: self?.barShortcut()
            case HotKeys.focusID: self?.toggleFocus()
            default: self?.selectRemote(at: index)
            }
        }

        windows.onChange = { [weak self] in self?.refresh() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            let mouse = event.cgEvent?.location
                ?? CGPoint(x: NSEvent.mouseLocation.x, y: Coordinates.mainHeight - NSEvent.mouseLocation.y)
            self?.lastClick = (mouse, event.timestamp, event.clickCount >= 2)
        }
        windows.onMoved = { [weak self] name in
            self?.scheduleSnapBack(name)
            self?.updateRing()
        }
        previews.onUpdate = { [weak self] images in self?.captured(images) }
        reachability.onChange = { [weak self] in self?.refresh() }

        // The ring only shows while Screen Sharing is the app in front.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        // Remotes on another Space aren't listed: look again as soon as you're back.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.displaysChanged()
        }

        updater.relaunch = { Previews.relaunch() }
        setUpPermissions()
        // First launch, or Accessibility (which everything else needs) is off.
        if !AXIsProcessTrusted() || !defaults.bool(forKey: "setupShown") { permissions.show() }

        openAtLaunch = Set(windows.windows().map(\.name))
        refresh()
        snapAll()
        if capturing { previews.refresh() }
        timers = [
            Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() },
            // Recheck remotes that aren't connected.
            Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.reachability.check(self.store.remotes.filter { !self.lastOpen.contains($0.name) })
            },
            Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                guard let self, self.panel.isVisible || self.strip.isVisible, self.capturing else { return }
                self.previews.refresh()
            },
            Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.autoHideTick() },
        ]
    }

    private func setUpPermissions() {
        permissions.localNetwork = { [weak self] in self?.reachability.localNetwork ?? .unknown }
        permissions.model.onCheckNetwork = { [weak self] in
            guard let self else { return }
            self.reachability.check(self.store.remotes.filter { !self.lastOpen.contains($0.name) })
        }
        permissions.model.onDone = { [weak self] in self?.permissions.close() }
        permissions.onClose = { [weak self] in
            self?.defaults.set(true, forKey: "setupShown")
            self?.refresh()
        }
    }

    private func wireModel() {
        model.onPermissions = { [weak self] in self?.permissions.show() }
        model.onSelect = { [weak self] name in self?.select(name) }
        model.onDisconnect = { [weak self] name in
            guard let self, let window = self.windows.windows().first(where: { $0.name == name }) else { return }
            self.windows.close(window.element)
        }
        model.onForget = { [weak self] name in
            self?.store.remove(name: name)
            self?.refresh()
        }
        model.onAdd = { [weak self] in self?.askForRemote() }
        model.onToggleShowAll = { [weak self] in self?.toggleShowAll() }
        model.onSwitcher = { [weak self] in self?.toggleSwitcher() }
        switcher.model.onDismiss = { [weak self] in self?.switcher.hide() }
        switcher.model.onConnect = { [weak self] name in
            self?.switcher.hide()
            self?.select(name)
        }
        switcher.model.onPick = { [weak self] name in self?.pickFromSwitcher(name) }
        model.onRename = { [weak self] name in self?.askForLabel(name) }
        model.onMove = { [weak self] name, target in
            self?.store.move(name, to: target)
            self?.refresh()
        }
        model.onSetColor = { [weak self] name, hex in
            self?.store.setColor(name: name, hex: hex)
            self?.refresh()
        }
        model.onMenu = { [weak self] view in self?.popUpMenu(under: view) }
        model.onDrag = { [weak self] event in self?.dragPanel(with: event) }
    }

    // MARK: State

    private func refresh() {
        model.accessibilityAllowed = AXIsProcessTrusted()
        model.previewsAllowed = Previews.allowed
        let open = windows.windows()

        for window in open { store.learn(name: window.name, document: window.document) }

        let openNames = Set(open.map(\.name))
        for name in homeFrames.keys where !openNames.contains(name) { homeFrames[name] = nil }
        for name in userSizes.keys where !openNames.contains(name) { userSizes[name] = nil }

        for window in open where homeFrames[window.name] == nil { learnNaturalSize(window) }
        if showAll {
            // Side by side: a remote opening or closing changes the whole grid.
            // The grid starts over then, without the sizes given to a remote that was alone.
            if layoutNames(open) != laidOut {
                userSizes = [:]
                snapAll()
            }
        } else {
            // Snap windows we haven't placed yet: new connections and ones opened outside the app.
            for window in open where homeFrames[window.name] == nil && !window.fullScreen {
                if keepInPlace || connecting?.name == window.name { snap(window) }
            }
        }
        if let pending = connecting {
            if let window = open.first(where: { $0.name == pending.name }) {
                connecting = nil
                windows.raise(window.element)
            } else if Date().timeIntervalSince(pending.since) > 30 {
                connecting = nil
            }
        }

        // A remote that just disconnected (or was never open) gets checked right away.
        let openNow = Set(open.map(\.name))
        let unchecked = store.remotes.filter {
            !openNow.contains($0.name) && (lastOpen.contains($0.name) || reachability.state(of: $0.name) == nil)
        }
        if !unchecked.isEmpty { reachability.check(unchecked) }
        lastOpen = openNow
        showStripIfConnected(openNow)
        updateIdle(openNow)

        let front = open.first(where: { !$0.minimized })?.name
        // Seeing a remote clears its alert; a closed remote has nothing to report.
        if let front { activity.remove(front) }
        activity.formIntersection(Set(open.map(\.name)))

        let items: [RemoteItem] = store.remotes.enumerated().map { index, remote in
            let window = open.first { $0.name == remote.name }
            let status: RemoteStatus
            // Screen Sharing's "Locked" subtitle doesn't follow the remote's real
            // lock state (it showed on unlocked Macs), so it isn't used here.
            if window != nil { status = .connected }
            else if connecting?.name == remote.name { status = .connecting }
            else {
                switch reachability.state(of: remote.name) {
                case .online: status = .available
                case .offline: status = .offline
                case .checking, nil: status = .notConnected
                }
            }
            return RemoteItem(name: remote.name, title: remote.title, status: status,
                              isFront: window != nil && remote.name == front,
                              shortcut: index < 9 ? "\(HotKeys.modifierSymbol)\(index + 1)" : nil,
                              color: remote.color ?? Palette.colors[0].hex,
                              hasActivity: activity.contains(remote.name))
        }
        if model.items != items {
            model.items = items
            dockStrip()
        }
        if let name = peek.showing, let item = items.first(where: { $0.name == name }) {
            peek.update(item, image: model.previews[name])
        }
        // A drag dropped outside the bar never reports its end: clear it once the
        // mouse is up, so that remote doesn't stay dimmed.
        if model.dragging != nil && NSEvent.pressedMouseButtons == 0 { model.dragging = nil }
        updateStatusBadge()
        updateRing(open)
    }

    // MARK: Switcher

    /// Opens the Exposé-style switcher on the bar's display, or closes it.
    private func toggleSwitcher() {
        if switcher.isVisible {
            switcher.hide()
            return
        }
        let open = windows.windows().filter { !$0.fullScreen }
        let status = Dictionary(model.items.map { ($0.name, $0.status) }, uniquingKeysWith: { a, _ in a })
        var tiles: [(name: String, title: String, color: String, number: Int?, activity: Bool, size: CGSize)] = []
        var chips: [SwitcherChip] = []
        for (index, remote) in store.remotes.enumerated() {
            let number = index < 9 ? index + 1 : nil
            if let window = open.first(where: { $0.name == remote.name }) {
                tiles.append((remote.name, remote.title, remote.color ?? Palette.colors[0].hex, number,
                              activity.contains(remote.name), window.frame.size))
            } else {
                chips.append(SwitcherChip(name: remote.name, title: remote.title, number: number,
                                          status: status[remote.name] ?? .notConnected))
            }
        }
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens[0]
        switcher.show(on: screen, windows: tiles, chips: chips,
                      highlight: open.first(where: { !$0.minimized })?.name, images: model.previews)

        // The bar's previews are small: show them at once, then sharper ones.
        guard Previews.allowed else { return }
        Task {
            let images = await previews.capture(width: 1400)
            await MainActor.run {
                self.switcher.updateImages(images.mapValues { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) })
            }
        }
    }

    /// Zooms the chosen preview onto where its window goes, then brings the window up.
    private func pickFromSwitcher(_ name: String) {
        guard switcher.model.zoom == nil else { return }
        guard let window = windows.windows().first(where: { $0.name == name }) else {
            switcher.hide()
            select(name)
            return
        }
        let target = (keepInPlace || showAll) && !window.fullScreen ? targetFrame(for: name) : window.frame
        switcher.zoom(name, to: target) { [weak self] in self?.select(name) }
    }

    // MARK: Previews, activity and the ring

    private func captured(_ images: [String: CGImage]) {
        if showPreviews {
            model.previews = images.mapValues { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
        guard activityAlerts else { return }
        let front = windows.windows().first(where: { !$0.minimized })?.name
        let changed = activityDetector.changed(in: images).subtracting(front.map { [$0] } ?? [])
        guard !changed.isSubset(of: activity) else { return }
        activity.formUnion(changed)
        refresh()
    }

    /// Puts the ring around the window in front, in its remote's colour, while
    /// Screen Sharing is the active app; hides it otherwise.
    private func updateRing(_ open: [ScreenSharingWindows.Window]? = nil) {
        guard showRing,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ScreenSharingWindows.bundleID,
              let front = (open ?? windows.windows()).first(where: { !$0.minimized }),
              !front.fullScreen, front.frame.width > 0,
              // A dialog of Screen Sharing's in front (connecting to another remote,
              // a password prompt): the ring would sit on top of it.
              windows.focusedWindow().map({ CFEqual($0, front.element) }) ?? true else {
            ring.hide()
            return
        }
        ring.show(around: Coordinates.fromAX(front.frame), color: store.color(of: front.name), for: front.name)
    }

    /// The menu bar icon shows how many remotes have new activity.
    private func updateStatusBadge() {
        guard let button = statusItem?.button else { return }
        let title = activity.isEmpty ? "" : " \(activity.count)"
        if button.title != title {
            button.title = title
            button.imagePosition = activity.isEmpty ? .imageOnly : .imageLeading
        }
        let badge = activity.isEmpty ? nil : "\(activity.count)"
        if NSApp.dockTile.badgeLabel != badge { NSApp.dockTile.badgeLabel = badge }
    }

    // MARK: Dock

    private func applyActivationPolicy() {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        if !showInDock { NSApp.dockTile.badgeLabel = nil } else { updateStatusBadge() }
    }

    /// Clicking the Dock icon goes back to the remotes: the bar comes back if it was
    /// hidden and the remote in front gets the keyboard.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if barHidden { unhideBar() }
        if autoHide { reveal(byKey: true) }
        if let front = windows.windows().first(where: { !$0.minimized }) { windows.raise(front.element) }
        return false
    }

    /// Right-clicking the Dock icon lists the remotes.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for item in model.items {
            let entry = MenuItem(title: item.hasActivity ? "\(item.title) — new activity" : item.title) { [weak self] in
                self?.select(item.name)
            }
            entry.state = item.isFront ? .on : .off
            menu.addItem(entry)
        }
        if !model.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(MenuItem(title: "Switcher…") { [weak self] in self?.toggleSwitcher() })
        let all = MenuItem(title: "Show all side by side") { [weak self] in self?.toggleShowAll() }
        all.state = showAll ? .on : .off
        menu.addItem(all)
        menu.addItem(MenuItem(title: "Add remote…") { [weak self] in self?.askForRemote() })
        return menu
    }

    /// The menu bar while the app is active (only possible when it's in the Dock):
    /// the usual app menu, and a Remotes menu with everything the gear menu has.
    private func setUpMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Remote Switcher")
        appMenu.addItem(withTitle: "About Remote Switcher",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(MenuItem(title: "Check for updates…") { [weak self] in self?.updater.check() })
        appMenu.addItem(.separator())
        appMenu.addItem(MenuItem(title: "Permissions…") { [weak self] in self?.permissions.show() })
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Remote Switcher", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Remote Switcher", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let remotesItem = NSMenuItem()
        let remotesMenu = NSMenu(title: "Remotes")
        remotesMenu.delegate = self
        remotesItem.submenu = remotesMenu
        main.addItem(remotesItem)
        NSApp.mainMenu = main
    }

    // MARK: Switching

    private func selectRemote(at index: Int) {
        guard index < store.remotes.count else { return }
        select(store.remotes[index].name)
    }

    private func select(_ name: String) {
        if let window = windows.windows().first(where: { $0.name == name }) {
            if (keepInPlace || focusMode) && !window.fullScreen { snap(window) }
            windows.raise(window.element)
            refresh()
        } else if let remote = store.remote(named: name) {
            connect(remote)
        }
    }

    private func connect(_ remote: RemoteConfig) {
        connecting = (remote.name, Date())
        hiddenWith?.remove(remote.name)
        refresh()
        let fallback = { [weak self] in
            // No host set: use the address that answered the last check (for example
            // the Tailscale name), not a guessed name.local.
            var target = remote
            if remote.host?.isEmpty != false, let host = self?.reachability.reachableHost(of: remote.name) {
                target.host = host
            }
            guard let url = target.vncURL else { self?.connecting = nil; return }
            NSWorkspace.shared.open(url)
        }
        // A .vncloc you saved keeps Screen Sharing's settings for that remote (user,
        // quality, display). Only open one that's there: a missing file makes Screen
        // Sharing show "can't be found" on top of the vnc:// connection.
        if let document = remote.document, !RemoteStore.isScreenSharingPrivate(document),
           let url = URL(string: document), url.isFileURL, FileManager.default.fileExists(atPath: url.path),
           let app = windows.appURL {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if error != nil { DispatchQueue.main.async(execute: fallback) }
            }
        } else {
            fallback()
        }
    }

    // MARK: Placing windows

    /// Where remote windows go, in Accessibility coordinates: beside the bar, or
    /// the whole display in focus mode.
    private var area: CGRect { Coordinates.toAX(focusMode ? panel.fullArea : panel.contentArea) }

    /// Where a remote's window goes. Stacked: its natural size, no larger than the
    /// area, centred in it (or the whole area when filling or while the size is
    /// unknown). Side by side: its cell in the grid of open remotes. A size the user
    /// gave the window by resizing it wins, side by side only while it is alone.
    private func targetFrame(for name: String, open: [ScreenSharingWindows.Window]? = nil) -> CGRect {
        let open = open ?? windows.windows()
        // Focus mode stacks them all in the full area, the front one on top.
        if showAll && !focusMode {
            return gridFrames(layoutNames(open), open: open)[name] ?? area
        }
        if let size = userSizes[name] { return centre(size, in: area) }
        return fit(name, in: area, open: open)
    }

    /// A size the user chose, centred in `rect`, made smaller (keeping its shape) if it doesn't fit.
    private func centre(_ size: CGSize, in rect: CGRect) -> CGRect {
        let scale = min(1, rect.width / size.width, rect.height / size.height)
        let width = (size.width * scale).rounded(.down), height = (size.height * scale).rounded(.down)
        return CGRect(x: (rect.midX - width / 2).rounded(), y: (rect.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    /// The largest window Screen Sharing accepts inside `rect`, centred in it. The
    /// window keeps the remote screen's shape (its height follows its width), and
    /// unless filling it stops at the remote's natural size, since Screen Sharing
    /// never draws a remote larger than that.
    private func fit(_ name: String, in rect: CGRect, open: [ScreenSharingWindows.Window]) -> CGRect {
        let natural = store.remote(named: name)?.windowSize ?? CGSize(width: 1920, height: 1132)
        let chrome = open.first(where: { $0.name == name })?.chromeHeight ?? 52
        let ratio = natural.width / max(natural.height - chrome, 1)
        var width = min(rect.width, (rect.height - chrome) * ratio)
        if !fillArea { width = min(width, natural.width) }
        let size = CGSize(width: width.rounded(.down), height: (width / ratio + chrome).rounded(.down))
        return CGRect(x: (rect.midX - size.width / 2).rounded(), y: (rect.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }

    /// Open remotes that take part in the layout, in the bar's order.
    private func layoutNames(_ open: [ScreenSharingWindows.Window]) -> [String] {
        let names = Set(open.filter { !$0.fullScreen && !$0.minimized }.map(\.name))
        return store.remotes.map(\.name).filter(names.contains)
    }

    /// A grid for the open remotes: tries every column count and keeps the one that
    /// shows the remotes largest. Windows keep their aspect ratio, are never made
    /// larger than their natural size, and sit centred in their cell; a last row
    /// with fewer remotes is centred too.
    private func gridFrames(_ names: [String], open: [ScreenSharingWindows.Window]) -> [String: CGRect] {
        guard !names.isEmpty else { return [:] }
        let area = self.area, gap = SidebarPanel.gap, count = names.count
        let sizes = names.map { store.remote(named: $0)?.windowSize ?? CGSize(width: 1920, height: 1132) }

        func cell(columns: Int) -> CGSize {
            let rows = (count + columns - 1) / columns
            return CGSize(width: (area.width - gap * CGFloat(columns - 1)) / CGFloat(columns),
                          height: (area.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
        }
        let columns = (1...count).max { a, b in
            let ca = cell(columns: a), cb = cell(columns: b)
            let sa = sizes.map { min(ca.width / $0.width, ca.height / $0.height) }.min()!
            let sb = sizes.map { min(cb.width / $0.width, cb.height / $0.height) }.min()!
            return sa < sb
        }!
        let rows = (count + columns - 1) / columns
        let size = cell(columns: columns)

        var frames: [String: CGRect] = [:]
        for (index, name) in names.enumerated() {
            let row = index / columns, column = index % columns
            let inRow = row == rows - 1 ? count - row * columns : columns
            let rowWidth = CGFloat(inRow) * size.width + CGFloat(inRow - 1) * gap
            let x = area.minX + (area.width - rowWidth) / 2 + CGFloat(column) * (size.width + gap)
            let y = area.minY + CGFloat(row) * (size.height + gap)
            let cellRect = CGRect(x: x, y: y, width: size.width, height: size.height)
            // A remote alone in the grid keeps a size the user gave it.
            let userSize = count == 1 ? userSizes[name] : nil
            frames[name] = userSize.map { centre($0, in: cellRect) } ?? fit(name, in: cellRect, open: open)
        }
        return frames
    }

    private func toggleShowAll() {
        showAll.toggle()
        snapAll()
        if !showAll, let front = windows.windows().first { windows.raise(front.element) }
        refresh()
    }

    private func learnNaturalSize(_ window: ScreenSharingWindows.Window) {
        guard store.remote(named: window.name)?.windowSize == nil,
              window.frame.width >= 640, window.frame.height >= 400,
              !(openAtLaunch.contains(window.name) && Self.close(window.frame, area)) else { return }
        store.learnSize(name: window.name, size: window.frame.size)
    }

    private func snap(_ window: ScreenSharingWindows.Window, open: [ScreenSharingWindows.Window]? = nil) {
        let target = targetFrame(for: window.name, open: open)
        windows.setFrame(window.element, target)
        homeFrames[window.name] = windows.frame(of: window.element) ?? target
        let element = window.element
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.windows.fitContent(element) }
    }

    private func snapAll() {
        homeFrames = [:]
        let open = windows.windows()
        laidOut = layoutNames(open)
        for window in open where !window.fullScreen && !window.minimized { snap(window, open: open) }
    }

    /// A remote window moved. Once the user lets go, put it back, unless it is
    /// full screen or keeps refusing (a window that resizes itself each time).
    /// A window the user resized keeps its new size and is only centred again.
    private func scheduleSnapBack(_ name: String) {
        guard keepInPlace, homeFrames[name] != nil else { return }
        let moved = ProcessInfo.processInfo.systemUptime
        if NSEvent.pressedMouseButtons != 0 || titleBarClicked(name, before: moved) { draggedByUser.insert(name) }
        snapBackWork[name]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons != 0 {
                self.scheduleSnapBack(name)
                return
            }
            // Checked again: the move can be reported before the click that caused it.
            let clicked = self.titleBarClicked(name, before: moved)
            let byUser = self.draggedByUser.remove(name) != nil || clicked
            guard let window = self.windows.windows().first(where: { $0.name == name }),
                  !window.fullScreen, !window.minimized,
                  let home = self.homeFrames[name] else { return }
            guard !Self.close(window.frame, home) else { return }
            let resized = abs(window.frame.width - home.width) >= 3 || abs(window.frame.height - home.height) >= 3
            if byUser && resized {
                // Used up: the moves that placing the window causes aren't the user's.
                self.lastClick = nil
                self.userSizes[name] = window.frame.size
                self.snap(window)
                return
            }
            var entry = self.snapCounts[name] ?? (0, Date())
            if Date().timeIntervalSince(entry.since) > 5 { entry = (0, Date()) }
            entry.count += 1
            self.snapCounts[name] = entry
            guard entry.count <= 4 else { return }
            self.snap(window)
        }
        snapBackWork[name] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Whether a click on the window's title bar came just before it moved at `time`.
    /// A double-click there zooms the window after the button is up again, and the
    /// move is only reported once the animation is done and the remote is redrawn,
    /// which can take a second or more: a double-click counts for longer.
    private func titleBarClicked(_ name: String, before time: TimeInterval) -> Bool {
        guard let home = homeFrames[name], let click = lastClick,
              time - click.time < (click.double ? 3 : 0.6) else { return false }
        return CGRect(x: home.minX, y: home.minY, width: home.width, height: 52).contains(click.point)
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    // MARK: Sidebar

    /// The display chosen in an earlier run. Versions up to 0.3.1 saved its display
    /// ID, which macOS can give to another display after a reconnect or restart.
    private func savedDisplay() -> String? {
        if let uuid = defaults.string(forKey: "displayUUID") { return uuid }
        guard let id = defaults.object(forKey: "displayID") as? UInt32,
              let uuid = NSScreen.screens.first(where: { $0.displayID == id })?.displayUUID else { return nil }
        defaults.set(uuid, forKey: "displayUUID")
        return uuid
    }

    /// The bar's own display, or nil while it isn't connected.
    private var homeScreen: NSScreen? {
        guard let homeDisplay else { return nil }
        return NSScreen.screens.first { $0.displayUUID == homeDisplay }
    }

    /// No display chosen, or it isn't connected at launch: the display that holds the
    /// remotes now.
    private func firstScreen() -> NSScreen {
        if let first = windows.windows().first {
            let center = Coordinates.fromAX(first.frame)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: center.midX, y: center.midY)) }) {
                return screen
            }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    /// Displays came, went or moved. Waking up, they return one by one, and macOS
    /// moves windows around while they do: dock right away, and once more when it
    /// has been quiet for a moment.
    private func displaysChanged() {
        redock()
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.redock() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// Docks the bar on its own display. Only while that one is away does it stay
    /// where macOS put it. With no display at all (asleep) there's nothing to do.
    private func redock() {
        guard let screen = homeScreen ?? panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        panel.dock(on: screen, edge: edge)
        dockStrip()
        if keepInPlace || showAll { snapAll() }
    }

    /// Makes `screen` the bar's display, also after sleep and in later runs.
    private func setHome(_ screen: NSScreen) {
        guard let uuid = screen.displayUUID else { return }
        homeDisplay = uuid
        defaults.set(uuid, forKey: "displayUUID")
    }

    private func dragPanel(with event: NSEvent) {
        let before = panel.screen?.displayID
        panel.performDrag(with: event)
        // performDrag returns once the mouse is released: dock to that display.
        let center = CGPoint(x: panel.barFrame.midX, y: panel.barFrame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? panel.screen ?? NSScreen.screens.first else { return }
        // A click on the header, or a drag within the display, chooses nothing: the
        // bar's own display may just be away.
        if screen.displayID != before { setHome(screen) }
        panel.dock(on: screen, edge: edge)
        dockStrip()
        if keepInPlace { snapAll() }
    }

    /// The displays, numbered from left to right (then top to bottom). The one the
    /// bar is on is ticked.
    private func displayMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for (index, screen) in NSScreen.leftToRight.enumerated() {
            let uuid = screen.displayUUID
            let entry = MenuItem(title: "Display \(index + 1): \(screen.modelName)") { [weak self] in
                // Look it up again: the displays may have changed while the menu was open.
                guard let self, let screen = NSScreen.screens.first(where: { $0.displayUUID == uuid }) else { return }
                self.setHome(screen)
                self.redock()
            }
            entry.state = panel.screen?.displayID == screen.displayID ? .on : .off
            menu.addItem(entry)
        }
        item.submenu = menu
        return item
    }

    private func applyPanelLevel() {
        // Auto-hiding, the bar opens on top of the windows, so it has to float.
        let level: NSWindow.Level = sidebarOnTop || autoHide ? .floating : .normal
        panel?.level = level
        strip?.level = level
    }

    private func toggleSidebar() {
        if barHidden {
            unhideBar()
            // The strip would have nothing to show: open the bar, to connect from.
            if shownWhileIdle && autoHide { reveal(byKey: true) }
        } else {
            // Shown while idle, it goes back to waiting for a connection.
            if shownWhileIdle { shownWhileIdle = false } else { barOff = true }
            applyBarVisibility()
        }
    }

    /// Brings back the bar (or its strip), whatever it was hidden for.
    private func unhideBar() {
        barOff = false
        shownWhileIdle = hideWhenIdle && idle
        if autoHide { barTucked = true }
        applyBarVisibility()
    }

    // MARK: Auto-hide

    private func popUpStripMenu(with event: NSEvent) {
        guard let view = strip.contentView else { return }
        peek.hide()
        peekCandidate = nil
        let menu = NSMenu()
        menu.addItem(MenuItem(title: "Hide until a remote connects") { [weak self] in self?.hideUntilConnected() })
        menu.addItem(hideWhenIdleMenuItem())
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func hideWhenIdleMenuItem() -> NSMenuItem {
        let item = MenuItem(title: "Hide when no remote is connected") { [weak self] in self?.hideWhenIdle.toggle() }
        item.state = hideWhenIdle ? .on : .off
        return item
    }

    /// Hides the bar once the last remote has disconnected, and brings it back when
    /// one connects (see `hideWhenIdle`).
    private func updateIdle(_ open: Set<String>) {
        // Without Accessibility no window is ever listed, and the bar says so.
        if open.isEmpty && connecting == nil && AXIsProcessTrusted() {
            idleSince = idleSince ?? Date()
        } else {
            idleSince = nil
        }
        // The list can come back empty for a moment, so wait for a second look.
        let nowIdle = idleSince.map { Date().timeIntervalSince($0) >= 1 } ?? false
        guard nowIdle != idle else { return }
        let wasHidden = barHidden
        idle = nowIdle
        // An open auto-hiding bar tucks away by itself when the pointer leaves.
        shownWhileIdle = hideWhenIdle && idle && !barOff && autoHide && !barTucked
        guard barHidden != wasHidden else { return }
        barTucked = autoHide
        applyBarVisibility()
    }

    /// Hides the strip until a remote connects; ⌃⌥B or "Show bar" in the menu bar
    /// icon's menu brings it back sooner.
    private func hideUntilConnected() {
        barOff = true
        hiddenWith = lastOpen
        applyBarVisibility()
    }

    /// Compares with the remotes open when it was hidden, not with the last refresh:
    /// windows can drop out of the list and come back (switching Spaces) without
    /// a new connection.
    private func showStripIfConnected(_ open: Set<String>) {
        guard let known = hiddenWith else { return }
        if windows.runningApp == nil {
            hiddenWith = []   // Screen Sharing quit: whatever opens next is new.
        } else if !open.isSubset(of: known) {
            barOff = false
            barTucked = autoHide
            applyBarVisibility()
        }
    }

    private func applyAutoHide(snap: Bool = true) {
        panel.stripThickness = autoHide ? StripPanel.thickness : nil
        applyPanelLevel()
        dockStrip()
        barTucked = autoHide
        applyBarVisibility()
        if snap { snapAll() }
    }

    private func dockStrip() {
        strip?.dock(along: panel.barFrame, edge: edge, items: model.items)
    }

    /// Shows the bar, the strip or neither, without animating.
    private func applyBarVisibility() {
        peek.hide()
        if barHidden || focusMode {
            panel.orderOut(nil)
            strip.orderOut(nil)
        } else if autoHide && barTucked {
            panel.orderOut(nil)
            panel.alphaValue = 0
            strip.alphaValue = 1
            strip.ignoresMouseEvents = false
            strip.orderFrontRegardless()
        } else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            strip.orderOut(nil)
        }
    }

    /// ⌃⌥B: open or tuck away the bar while auto-hiding; otherwise show or hide it.
    private func barShortcut() {
        if focusMode { toggleFocus(); return }
        guard autoHide else { toggleSidebar(); return }
        if barHidden { unhideBar() }
        if barTucked { reveal(byKey: true) } else { tuck() }
    }

    private func reveal(byKey: Bool = false) {
        revealedByKey = byKey ? Date() : nil
        outsideSince = nil
        guard barTucked else { return }
        barTucked = false
        peek.hide()
        peekCandidate = nil
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        strip.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 1
            strip.animator().alphaValue = 0
        }
    }

    private func tuck() {
        guard autoHide, !barTucked else { return }
        barTucked = true
        hoverSince = nil
        revealedByKey = nil
        shownWhileIdle = false
        let hidden = barHidden
        if !hidden { strip.orderFrontRegardless() }
        strip.ignoresMouseEvents = hidden
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            panel.animator().alphaValue = 0
            strip.animator().alphaValue = hidden ? 0 : 1
        }, completionHandler: { [weak self] in
            guard let self, self.barTucked else { return }
            self.panel.orderOut(nil)
            if self.barHidden { self.strip.orderOut(nil) }
        })
    }

    /// Runs every 80 ms while auto-hiding. Shows a preview while the pointer rests
    /// on a dot, opens the bar after it pushes against the screen edge beside it
    /// (0.15 s), and tucks the bar away 0.6 s after the pointer leaves it. Timers
    /// don't fire while a menu or dialog is open, so the bar stays for those.
    private func autoHideTick() {
        guard autoHide, !barHidden, !focusMode, let screen = panel.screen else { return }
        let mouse = NSEvent.mouseLocation
        let buttonDown = NSEvent.pressedMouseButtons != 0
        if barTucked {
            updatePeek(mouse, screen: screen)
            guard isPushingEdge(mouse, screen: screen) && !buttonDown else { hoverSince = nil; return }
            let since = hoverSince ?? Date()
            hoverSince = since
            if Date().timeIntervalSince(since) >= 0.15 {
                hoverSince = nil
                reveal()
            }
        } else {
            let inside = panel.barFrame.insetBy(dx: -6, dy: -6).contains(mouse)
            if inside { revealedByKey = nil }
            let held = revealedByKey.map { Date().timeIntervalSince($0) < 2.5 } ?? false
            if inside || held || buttonDown || model.dragging != nil {
                outsideSince = nil
                return
            }
            let since = outsideSince ?? Date()
            outsideSince = since
            if Date().timeIntervalSince(since) >= 0.6 { tuck() }
        }
    }

    /// The preview beside the strip: shows after the pointer rests on a dot for a
    /// moment, follows it straight away from dot to dot, and goes when it leaves.
    private func updatePeek(_ mouse: CGPoint, screen: NSScreen) {
        guard let hit = strip.dot(at: mouse, items: model.items, edge: edge) else {
            peekCandidate = nil
            peek.hide()
            return
        }
        let item = model.items[hit.index]
        if peek.showing == item.name {
            peek.update(item, image: model.previews[item.name])
            return
        }
        if peekCandidate?.name != item.name { peekCandidate = (item.name, Date()) }
        let wait = peek.showing == nil ? 0.15 : 0
        if let candidate = peekCandidate, Date().timeIntervalSince(candidate.since) >= wait {
            peek.show(item, image: model.previews[item.name], beside: hit.rect, edge: edge, on: screen)
        }
    }

    // MARK: Focus mode

    private func toggleFocus() {
        focusMode.toggle()
        applyBarVisibility()
        snapAll()
        if let front = windows.windows().first(where: { !$0.minimized }) { windows.raise(front.element) }
        refresh()
    }

    // MARK: Layouts

    /// Puts the remotes as the layout says: connects the ones that aren't open,
    /// brings back minimized ones, minimizes open remotes that aren't in it, sets
    /// stacked or side by side, and puts its first remote in front.
    private func applyLayout(_ layout: RemoteLayout) {
        let open = windows.windows()
        let wanted = layout.remotes.filter { store.remote(named: $0) != nil }
        for window in open where !wanted.contains(window.name) && !window.fullScreen && !window.minimized {
            windows.minimize(window.element)
        }
        showAll = layout.sideBySide
        activeLayout = layout.name
        // The front one last, so it ends on top (and is the one being connected).
        for name in wanted.reversed() {
            if let window = open.first(where: { $0.name == name }) {
                windows.raise(window.element)
            } else if let remote = store.remote(named: name) {
                connect(remote)
            }
        }
        // Windows coming back from the Dock are still animating: lay out after.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            self.snapAll()
            if let front = wanted.first, let window = self.windows.windows().first(where: { $0.name == front }) {
                self.windows.raise(window.element)
            }
            self.refresh()
        }
    }

    /// Saves the open remotes (not minimized), the one in front and stacked or
    /// side by side as a layout.
    private func saveCurrentLayout() {
        let open = windows.windows().filter { !$0.minimized && !$0.fullScreen }
        guard let front = open.first?.name else {
            let alert = NSAlert()
            alert.messageText = "No remotes open"
            alert.informativeText = "Open the remotes you want in the layout, arrange them, then save it."
            NSApp.activate()
            alert.runModal()
            return
        }
        var names = store.remotes.map(\.name).filter { name in open.contains { $0.name == name } }
        names.removeAll { $0 == front }
        names.insert(front, at: 0)
        let titles = names.map { store.remote(named: $0)?.title ?? $0 }

        let alert = NSAlert()
        alert.messageText = "Save layout"
        alert.informativeText = "\(titles.joined(separator: ", ")), \(showAll ? "side by side" : "stacked"), \(titles[0]) in front. A layout with the same name is replaced."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = activeLayout ?? "Layout \(store.layouts.count + 1)"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.saveLayout(RemoteLayout(name: name, remotes: names, sideBySide: showAll))
        activeLayout = name
    }

    private func layoutsMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Layouts", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for layout in store.layouts {
            let titles = layout.remotes.map { store.remote(named: $0)?.title ?? $0 }
            let entry = MenuItem(title: layout.name) { [weak self] in self?.applyLayout(layout) }
            entry.state = activeLayout == layout.name ? .on : .off
            entry.toolTip = "\(titles.joined(separator: ", ")), \(layout.sideBySide ? "side by side" : "stacked")"
            menu.addItem(entry)
        }
        if !store.layouts.isEmpty { menu.addItem(.separator()) }
        menu.addItem(MenuItem(title: "Save current layout…") { [weak self] in self?.saveCurrentLayout() })
        if !store.layouts.isEmpty {
            let delete = NSMenuItem(title: "Delete layout", action: nil, keyEquivalent: "")
            let deleteMenu = NSMenu()
            for layout in store.layouts {
                deleteMenu.addItem(MenuItem(title: layout.name) { [weak self] in
                    self?.store.removeLayout(named: layout.name)
                    if self?.activeLayout == layout.name { self?.activeLayout = nil }
                })
            }
            delete.submenu = deleteMenu
            menu.addItem(delete)
        }
        item.submenu = menu
        return item
    }

    /// The pointer is against the screen edge the bar docks to, alongside the bar.
    private func isPushingEdge(_ point: CGPoint, screen: NSScreen) -> Bool {
        let f = screen.frame, bar = panel.barFrame
        switch edge {
        case .left:   return point.x <= f.minX + 1 && (bar.minY...bar.maxY).contains(point.y)
        case .right:  return point.x >= f.maxX - 1 && (bar.minY...bar.maxY).contains(point.y)
        case .top:    return point.y >= f.maxY - 1 && (bar.minX...bar.maxX).contains(point.x)
        case .bottom: return point.y <= f.minY + 1 && (bar.minX...bar.maxX).contains(point.x)
        }
    }

    private func askForRemote() {
        let alert = NSAlert()
        alert.messageText = "Add a remote"
        alert.informativeText = "Enter the computer name or address, such as mac-mini.local or 192.168.1.20."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "mac-mini.local"
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let host = field.stringValue.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "vnc://", with: "")
        guard !host.isEmpty else { return }
        // Screen Sharing titles the window with the computer's name, usually the
        // host without ".local"; it gets corrected once the window shows up.
        var name = host
        if name.hasSuffix(".local") { name = String(name.dropLast(6)) }
        store.add(name: name, host: host)
        if let remote = store.remote(named: name) { connect(remote) }
    }

    private func askForLabel(_ name: String) {
        guard let remote = store.remote(named: name) else { return }
        let alert = NSAlert()
        alert.messageText = "Rename \(remote.title)"
        alert.informativeText = "This only changes how it shows in the bar and menus; the computer stays \(name). Leave empty to use the computer name."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = remote.label ?? ""
        field.placeholderString = name
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.setLabel(name: name, label: field.stringValue)
        refresh()
    }

    /// macOS hands .json files to Xcode once Xcode is installed, so the file's own
    /// default isn't a text editor. Prefer a code editor, then the default app
    /// for plain text, then whatever opens .json.
    private func openInEditor(_ file: URL) {
        let workspace = NSWorkspace.shared
        let editors = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
                       "dev.zed.Zed", "com.sublimetext.4", "com.barebones.bbedit"]
        let editor = editors.lazy.compactMap { workspace.urlForApplication(withBundleIdentifier: $0) }.first
            ?? workspace.urlForApplication(toOpen: .plainText)
        guard let editor else {
            workspace.open(file)
            return
        }
        workspace.open([file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Menu

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.leadinghalf.inset.filled", accessibilityDescription: "Remote Switcher")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func popUpMenu(under view: NSView?) {
        let menu = NSMenu()
        menuNeedsUpdate(menu)
        if let view {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    private func headerMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let view = NSHostingView(rootView: MenuHeader())
        view.frame.size = view.fittingSize
        item.view = view
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // The menu bar's Remotes menu sits next to the app menu, which has these already.
        if menu.supermenu == nil {
            menu.addItem(headerMenuItem())
            let update = MenuItem(title: updater.menuTitle) { [weak self] in self?.updater.check() }
            if updater.state != .idle { update.action = nil }
            menu.addItem(update)
            menu.addItem(.separator())
        }
        for (index, item) in model.items.enumerated() {
            let entry = MenuItem(title: item.title) { [weak self] in self?.select(item.name) }
            entry.state = item.isFront ? .on : .off
            if index < 9 {
                entry.keyEquivalent = "\(index + 1)"
                entry.keyEquivalentModifierMask = [.control, .option]
            }
            menu.addItem(entry)
        }
        if !model.items.isEmpty { menu.addItem(.separator()) }
        let switcherItem = MenuItem(title: "Switcher…") { [weak self] in self?.toggleSwitcher() }
        switcherItem.keyEquivalent = " "
        switcherItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(switcherItem)
        let all = MenuItem(title: "Show all side by side") { [weak self] in self?.toggleShowAll() }
        all.state = showAll ? .on : .off
        all.keyEquivalent = "0"
        all.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(all)
        let focus = MenuItem(title: "Focus mode") { [weak self] in self?.toggleFocus() }
        focus.state = focusMode ? .on : .off
        focus.keyEquivalent = "f"
        focus.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(focus)
        menu.addItem(layoutsMenuItem())
        menu.addItem(.separator())
        let position = NSMenuItem(title: "Bar position", action: nil, keyEquivalent: "")
        let positions = NSMenu()
        for option in BarEdge.allCases {
            let item = MenuItem(title: option.title) { [weak self] in
                guard let self else { return }
                self.edge = option
                self.redock()
            }
            item.state = edge == option ? .on : .off
            positions.addItem(item)
        }
        position.submenu = positions
        menu.addItem(position)
        menu.addItem(displayMenuItem())
        let barItem = MenuItem(title: barHidden ? "Show bar" : "Hide bar") { [weak self] in self?.toggleSidebar() }
        if !autoHide {
            barItem.keyEquivalent = "b"
            barItem.keyEquivalentModifierMask = [.control, .option]
        }
        menu.addItem(barItem)
        let autoHideItem = MenuItem(title: "Auto-hide bar") { [weak self] in self?.autoHide.toggle() }
        autoHideItem.state = autoHide ? .on : .off
        menu.addItem(autoHideItem)
        menu.addItem(hideWhenIdleMenuItem())
        // Also back to each remote's own size, undoing resizes.
        menu.addItem(MenuItem(title: "Snap all windows now") { [weak self] in
            self?.userSizes = [:]
            self?.snapAll()
        })
        let keep = MenuItem(title: "Keep windows in place") { [weak self] in
            guard let self else { return }
            self.keepInPlace.toggle()
            if self.keepInPlace { self.snapAll() }
        }
        keep.state = keepInPlace ? .on : .off
        menu.addItem(keep)
        let fill = MenuItem(title: "Fill the whole area") { [weak self] in
            guard let self else { return }
            self.fillArea.toggle()
            self.userSizes = [:]
            self.snapAll()
        }
        fill.state = fillArea ? .on : .off
        menu.addItem(fill)
        let showPreviewsItem = MenuItem(title: "Show previews") { [weak self] in self?.showPreviews.toggle() }
        showPreviewsItem.state = showPreviews ? .on : .off
        menu.addItem(showPreviewsItem)
        let ringItem = MenuItem(title: "Accent ring around the active remote") { [weak self] in self?.showRing.toggle() }
        ringItem.state = showRing ? .on : .off
        menu.addItem(ringItem)
        let alertsItem = MenuItem(title: "Activity alerts") { [weak self] in self?.activityAlerts.toggle() }
        alertsItem.state = activityAlerts ? .on : .off
        menu.addItem(alertsItem)
        let onTop = MenuItem(title: "Keep bar on top") { [weak self] in self?.sidebarOnTop.toggle() }
        onTop.state = sidebarOnTop ? .on : .off
        menu.addItem(onTop)
        let dock = MenuItem(title: "Show in Dock") { [weak self] in self?.showInDock.toggle() }
        dock.state = showInDock ? .on : .off
        menu.addItem(dock)
        menu.addItem(.separator())
        menu.addItem(MenuItem(title: "Permissions…") { [weak self] in self?.permissions.show() })
        menu.addItem(MenuItem(title: "Add remote…") { [weak self] in self?.askForRemote() })
        menu.addItem(MenuItem(title: "Edit remotes.json…") { [weak self] in
            guard let self else { return }
            self.store.save()
            self.openInEditor(self.store.fileURL)
        })
        menu.addItem(MenuItem(title: "Reload remotes.json") { [weak self] in
            self?.store.load()
            self?.refresh()
        })
        menu.addItem(.separator())
        menu.addItem(MenuItem(title: "Quit Remote Switcher") { NSApp.terminate(nil) })
    }
}

/// The top of the menu: which app this is, and its version.
private struct MenuHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("Remote Switcher").font(.system(size: 13, weight: .semibold))
                Text("Version \(Updater.currentVersion)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// An NSMenuItem that runs a closure.
final class MenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}

extension NSScreen {
    var displayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Identifies the display itself, across sleep, reconnects and restarts.
    var displayUUID: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// The name without the "(1)" or "(2)" macOS adds to displays of the same model:
    /// next to the menu's own numbers that would only confuse.
    var modelName: String {
        localizedName.replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression)
    }

    /// The displays as they're arranged in System Settings, left to right, then top
    /// to bottom.
    static var leftToRight: [NSScreen] {
        screens.sorted { ($0.frame.minX, -$0.frame.maxY) < ($1.frame.minX, -$1.frame.maxY) }
    }
}
