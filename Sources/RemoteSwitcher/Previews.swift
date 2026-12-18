import AppKit
import ScreenCaptureKit

/// Small live pictures of each remote window for the sidebar, taken with
/// ScreenCaptureKit every few seconds. Windows behind other windows are captured
/// too; minimized ones are not. Needs the Screen Recording permission.
final class Previews {
    var onUpdate: (([String: CGImage]) -> Void)?
    private var busy = false

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// CGRequestScreenCaptureAccess only shows its prompt the first time an app asks,
    /// and often not even then, so a click could do nothing. Trying a capture adds the
    /// app to the Screen Recording list; then open that list so it can be switched on.
    static func requestAccess() {
        if CGRequestScreenCaptureAccess() { return }
        Task { _ = try? await SCShareableContent.current }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    /// Screen Recording is usually only granted to a process started after it was allowed.
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }

    func refresh() {
        guard Self.allowed, !busy else { return }
        busy = true
        Task {
            let images = await capture()
            await MainActor.run {
                self.busy = false
                self.onUpdate?(images)
            }
        }
    }

    /// Captures every remote window `width` pixels wide: 320 for the bar, larger
    /// for the switcher.
    func capture(width: Double = 320) async -> [String: CGImage] {
        guard Self.allowed else { return [:] }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else {
            return [:]
        }
        // Screen Sharing keeps more than one window per remote; the real one is the
        // largest that is on screen.
        var best: [String: SCWindow] = [:]
        for window in content.windows where window.owningApplication?.bundleIdentifier == ScreenSharingWindows.bundleID {
            guard window.frame.width > 200, let title = window.title,
                  let parsed = WindowTitle.parse(title) else { continue }
            if let current = best[parsed.name] {
                let better = (window.isOnScreen && !current.isOnScreen)
                    || (window.isOnScreen == current.isOnScreen && window.frame.width * window.frame.height > current.frame.width * current.frame.height)
                if !better { continue }
            }
            best[parsed.name] = window
        }

        var images: [String: CGImage] = [:]
        for (name, window) in best {
            let configuration = SCStreamConfiguration()
            configuration.width = Int(width)
            configuration.height = Int(width * window.frame.height / max(window.frame.width, 1))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) {
                images[name] = image
            }
        }
        return images
    }
}
