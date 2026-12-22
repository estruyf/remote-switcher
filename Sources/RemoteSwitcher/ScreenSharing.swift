import AppKit
import ApplicationServices

/// Finds, moves and raises Screen Sharing's windows through the Accessibility API,
/// and reports when they appear, close, move or change title.
final class ScreenSharingWindows {
    static let bundleID = "com.apple.ScreenSharing"

    struct Window {
        let element: AXUIElement
        let name: String
        let locked: Bool
        let document: String?
        let fullScreen: Bool
        let minimized: Bool
        let frame: CGRect   // Accessibility coordinates: origin top-left of the main display
        /// Window height minus the remote screen's height: the toolbar and title bar.
        let chromeHeight: CGFloat
    }

    /// Something changed: a window opened, closed or was renamed.
    var onChange: (() -> Void)?
    /// A window was moved or resized, by the user or by Screen Sharing.
    var onMoved: ((String) -> Void)?

    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var observedWindows: [AXUIElement] = []

    var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first
    }

    var appURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID)
    }

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.bundleID else { return }
                self?.attach()
                self?.onChange?()
            }
        }
    }

    // MARK: Reading

    /// Remote windows, front to back.
    func windows() -> [Window] {
        guard AXIsProcessTrusted(), let app = runningApp else { return [] }
        attach()
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let elements: [AXUIElement] = copy(appElement, kAXWindowsAttribute) ?? []
        var result: [Window] = []
        for element in elements {
            guard (copy(element, kAXSubroleAttribute) as String?) == (kAXStandardWindowSubrole as String),
                  let title: String = copy(element, kAXTitleAttribute),
                  let parsed = WindowTitle.parse(title) else { continue }
            // The connection browser is also a standard window titled after the selected group.
            let children: [AXUIElement] = copy(element, kAXChildrenAttribute) ?? []
            guard let screen = children.first(where: { (copy($0, kAXRoleAttribute) as String?) == "AXSharedScreen" }) else { continue }
            let document: String? = copy(element, kAXDocumentAttribute)
            let windowFrame = frame(of: element) ?? .zero
            result.append(Window(
                element: element,
                name: parsed.name,
                locked: parsed.locked,
                document: document,
                fullScreen: (copy(element, "AXFullScreen") as Bool?) ?? false,
                minimized: (copy(element, kAXMinimizedAttribute) as Bool?) ?? false,
                frame: windowFrame,
                chromeHeight: chromeHeight(of: screen, windowHeight: windowFrame.height)
            ))
            observe(element)
        }
        return result
    }

    /// Screen Sharing keeps the remote screen's aspect ratio: the window's height
    /// follows its width. Knowing the chrome above the screen lets a layout pick
    /// sizes the window will accept.
    private func chromeHeight(of screen: AXUIElement, windowHeight: CGFloat) -> CGFloat {
        guard let sizeValue: AXValue = copy(screen, kAXSizeAttribute) else { return 52 }
        var size = CGSize.zero
        AXValueGetValue(sizeValue, .cgSize, &size)
        let chrome = windowHeight - size.height
        return chrome > 0 && chrome < 200 ? chrome : 52
    }

    func frame(of element: AXUIElement) -> CGRect? {
        guard let positionValue: AXValue = copy(element, kAXPositionAttribute),
              let sizeValue: AXValue = copy(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(positionValue, .cgPoint, &point)
        AXValueGetValue(sizeValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    // MARK: Acting

    /// Moves and resizes a window. Size, position, size again: a window moving to
    /// another display can be clamped by the size it had on the old one.
    func setFrame(_ element: AXUIElement, _ rect: CGRect) {
        if (copy(element, kAXMinimizedAttribute) as Bool?) == true {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        var size = rect.size, origin = rect.origin
        let sizeValue = AXValueCreate(.cgSize, &size)!
        let originValue = AXValueCreate(.cgPoint, &origin)!
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, originValue)
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, sizeValue)
    }

    /// Brings one window to the front and makes Screen Sharing the active app.
    /// The window that has the keyboard in Screen Sharing: a remote's window, or a
    /// dialog such as "Select Screen Sharing Type" or a password prompt.
    func focusedWindow() -> AXUIElement? {
        guard let app = runningApp else { return nil }
        var value: CFTypeRef?
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// Sends a window to the Dock. Its session stays connected.
    func minimize(_ element: AXUIElement) {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    func raise(_ element: AXUIElement) {
        if (copy(element, kAXMinimizedAttribute) as Bool?) == true {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        guard let app = runningApp else { return }
        // An accessory app can't always activate another app on macOS 14+;
        // setting AXFrontmost through Accessibility always works.
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    /// Presses "Scale to fit window" in the toolbar. Screen Sharing doesn't lay out
    /// the remote screen again after another app resizes its window, which left the
    /// picture in a corner; this redraws it centred and scaled down to fit.
    func fitContent(_ element: AXUIElement) {
        let children: [AXUIElement] = copy(element, kAXChildrenAttribute) ?? []
        for toolbar in children where (copy(toolbar, kAXRoleAttribute) as String?) == (kAXToolbarRole as String) {
            let items: [AXUIElement] = copy(toolbar, kAXChildrenAttribute) ?? []
            for item in items {
                let help: String? = copy(item, kAXHelpAttribute)
                let description: String? = copy(item, kAXDescriptionAttribute)
                if help == "Scale to fit window" || description == "Zoom to Fit" {
                    AXUIElementPerformAction(item, kAXPressAction as CFString)
                    return
                }
            }
        }
    }

    /// Presses the window's close button, which ends that Screen Sharing session.
    func close(_ element: AXUIElement) {
        if let button: AXUIElement = copy(element, kAXCloseButtonAttribute) {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    // MARK: Notifications

    /// Starts observing Screen Sharing when it runs and Accessibility is allowed.
    func attach() {
        guard AXIsProcessTrusted() else { return }
        guard let app = runningApp else {
            detach()
            return
        }
        guard app.processIdentifier != observedPID || observer == nil else { return }
        detach()

        var newObserver: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, refcon in
            guard let refcon else { return }
            let me = Unmanaged<ScreenSharingWindows>.fromOpaque(refcon).takeUnretainedValue()
            me.handle(notification as String, element: element)
        }
        guard AXObserverCreate(app.processIdentifier, callback, &newObserver) == .success,
              let newObserver else { return }
        observer = newObserver
        observedPID = app.processIdentifier
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
            AXObserverAddNotification(newObserver, appElement, name as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .defaultMode)
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        observedPID = 0
        observedWindows = []
    }

    private func observe(_ window: AXUIElement) {
        guard let observer, !observedWindows.contains(where: { CFEqual($0, window) }) else { return }
        observedWindows.append(window)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXMovedNotification, kAXResizedNotification, kAXTitleChangedNotification,
                     kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification] {
            AXObserverAddNotification(observer, window, name as CFString, refcon)
        }
    }

    private func handle(_ notification: String, element: AXUIElement) {
        switch notification {
        case kAXMovedNotification, kAXResizedNotification:
            if let title: String = copy(element, kAXTitleAttribute), let parsed = WindowTitle.parse(title) {
                onMoved?(parsed.name)
            }
        case kAXUIElementDestroyedNotification:
            observedWindows.removeAll { CFEqual($0, element) }
            onChange?()
        default:
            onChange?()
        }
    }

    // MARK: Helpers

    private func copy<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        if T.self == String.self, CFGetTypeID(value) == CFURLGetTypeID() {
            return ((value as! URL).absoluteString) as? T
        }
        return value as? T
    }
}

/// Converts between AppKit screen coordinates (origin bottom-left of the main
/// display) and Accessibility coordinates (origin top-left of the main display).
enum Coordinates {
    static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func toAX(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func fromAX(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
